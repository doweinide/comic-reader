import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'app/theme/app_colors.dart';
import 'core/storage/storage_providers.dart';
import 'core/storage/local_storage.dart';
import 'core/database/app_database.dart';
import 'core/database/database_providers.dart';
import 'features/files/presentation/providers/file_system_providers.dart'
    show
        builtInLibraryStorageDirProvider,
        fileSystemServiceProvider,
        managedStorageBaseDirProvider;
import 'features/library/data/services/managed_library_location.dart';
import 'features/library/data/local/keys/library_storage_keys.dart';
import 'features/library/presentation/providers/managed_library_provider.dart';
import 'features/library/presentation/providers/library_shelf_order.dart';
import 'features/library/presentation/providers/scan_controller.dart';
import 'features/settings/data/managed_library_migration.dart';
import 'features/settings/data/managed_library_sync_seed.dart';
import 'features/settings/presentation/providers/backup_providers.dart'
    show automaticBackupServiceProvider;
import 'features/sync/presentation/providers/device_providers.dart'
    show shutdownLibrarySyncProvider;
import 'app/sync_library_duplicate_repair.dart';
import 'features/sync/presentation/providers/sync_providers.dart'
    show
        deviceIdentityStoreProvider,
        metadataSyncServiceProvider,
        repairReceivedArchiveProvider,
        syncEventSinkProvider,
        syncIncomingDirProvider,
        syncStorageBaseDirProvider;
import 'platform/window_geometry.dart';
import 'platform/platform_file_bridge.dart';
import 'platform/security_scoped_access.dart';
import 'core/utils/logger.dart';
import 'shared/widgets/app_ui.dart' show UiLoading, UiLoadingSize;

/// 应用初始化引导
///
/// 在此完成所有异步初始化（SharedPreferences / 窗口几何恢复等），
/// 再通过 ProviderScope overrides 注入已就绪的依赖。
///
/// Drift 数据库通过 [appDatabaseProvider] 自动管理，无需在此初始化。
Future<void> bootstrap({List<String> launchArguments = const []}) async {
  WidgetsFlutterBinding.ensureInitialized()
    // 触摸位移按帧重采样，减少采样频率与刷新率不整除时的抖动。
    // 显式限制回看窗口，避免 SDK 默认的较大负偏移增加跟手延迟。
    // Flutter 只重采样 touch，鼠标和触控板仍走原有事件路径。
    ..samplingOffset = const Duration(milliseconds: -8)
    ..resamplingEnabled = true;

  // ---- 异步资源初始化 ----
  final sharedPreferences = await SharedPreferences.getInstance();
  final localStorage = LocalStorage(sharedPreferences);

  // ---- 同步存储目录（Phase 9/10：接收文件 / 上传临时目录）----
  final appSupportDir = await getApplicationSupportDirectory();
  await appSupportDir.create(recursive: true);

  // ---- 桌面端窗口几何恢复（Phase 7；实例由 windowManager 监听列表持有）----
  final windowGeometry = WindowGeometry(localStorage);
  await windowGeometry.restoreAndTrack();

  AppLogger.i('Bootstrap 完成，环境初始化成功');

  final bridge = MethodChannelPlatformFileBridge(
    launchArguments: launchArguments,
  );
  final sessions = LibrarySessions(
    localStorage,
    appSupportDir,
    bridge,
    waitForViewRemoval: () => WidgetsBinding.instance.endOfFrame,
  );
  await sessions.start();
  runApp(_LibraryHost(sessions));
}

const managedLibraryPendingRenameKey = 'managed_library_pending_rename';

final _closeManagedDatabaseProvider = Provider<Future<void> Function()>(
  (ref) => () async {},
);

class LibrarySessions extends ChangeNotifier {
  LibrarySessions(
    this._storage,
    this._builtIn,
    this._bridge, {
    this.waitForViewRemoval,
  });

  final LocalStorage _storage;
  final Directory _builtIn;
  final PlatformFileBridge _bridge;
  final Future<void> Function()? waitForViewRemoval;
  ProviderContainer? _current;
  ProviderContainer? get current => _current;
  bool _disposed = false;

  Future<void> start() async {
    final selected = supportsManagedLibrarySelection
        ? _storage.getString(managedLibraryActivePathKey)
        : null;
    try {
      final pending = supportsManagedLibrarySelection
          ? ManagedLibraryRename.tryParse(
              _storage.getString(managedLibraryPendingRenameKey),
            )
          : null;
      _current =
          pending != null &&
              (selected == pending.sourcePath ||
                  selected == pending.destinationPath)
          ? await _recoverRename(pending, selected!)
          : await _open(selected, allowCreate: false);
    } catch (error, stack) {
      AppLogger.w('无法打开已选书库', error, stack);
      _current = await _open(
        null,
        allowCreate: false,
        startupError: '无法访问已选书库「$selected」，暂时打开默认书库。请在设置中重新选择。',
      );
    }
  }

  Future<void> _switch(String? path) async {
    final previous = _current;
    if (previous == null) throw StateError('书库正在重新打开，请稍后重试');
    final operations = previous.read(managedLibraryOperationsProvider);
    operations.beginSwitch();
    ProviderContainer? replacement;
    try {
      final activePath = previous.read(managedLibraryPathProvider);
      if (path != null && activePath != null) {
        await SecurityScopedAccess.startAccessing(path);
        if (activePath == await Directory(path).resolveSymbolicLinks()) {
          if (!await _storage.setString(managedLibraryActivePathKey, path)) {
            throw StateError('保存书库选择失败');
          }
          await _clearPendingRename();
          return;
        }
      }
      replacement = await _open(path, allowCreate: true);
      final saved = path == null
          ? await _storage.remove(managedLibraryActivePathKey)
          : await _storage.setString(managedLibraryActivePathKey, path);
      if (!saved) throw StateError('保存书库选择失败');
      await _clearPendingRename();

      try {
        await previous.read(shutdownLibrarySyncProvider)();
      } catch (error, stack) {
        AppLogger.w('停止原书库的同步服务时遇到错误', error, stack);
      }
      operations.retire();
      _current = replacement;
      replacement = null;
      notifyListeners();
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    } finally {
      replacement?.dispose();
      operations.endSwitch();
    }
  }

  Future<void> _rename(ProviderContainer previous, String name) async {
    if (_current != previous) throw StateError('书库已切换，请重新打开改名窗口');
    final path = previous.read(managedLibraryPathProvider)!;
    final id = previous.read(managedLibraryIdProvider)!;
    final operations = previous.read(managedLibraryOperationsProvider);
    operations.beginSwitch();
    try {
      final previousName = await previous.read(
        managedLibraryNameProvider.future,
      );
      final rename = ManagedLibraryRename(
        sourcePath: path,
        name: name.trim(),
        libraryId: id,
        previousName: previousName,
      );
      if (rename.destinationPath == path) {
        await previous
            .read(appDatabaseProvider)
            .appSettingDao
            .set(LibraryStorageKeys.managedLibraryDisplayName, rename.name);
        previous.invalidate(managedLibraryNameProvider);
        return;
      }
      await _checkRenameDestination(rename);
      if (_storage.getString(managedLibraryActivePathKey) != path) {
        await _saveRenamedBookmark(path);
      }
      await _rememberActivePath(path);
      if (!await _storage.setString(
        managedLibraryPendingRenameKey,
        rename.toJson(),
      )) {
        throw StateError('无法保存书库改名记录');
      }
      await _renameClosedLibrary(previous, operations, rename);
    } finally {
      operations.endSwitch();
    }
  }

  Future<void> _renameClosedLibrary(
    ProviderContainer previous,
    ManagedLibraryOperations operations,
    ManagedLibraryRename rename,
  ) async {
    ProviderContainer? replacement;
    var moved = false;
    var detached = false;
    var readyToMove = false;
    try {
      // Shutdown prevents incoming sync writes. Unmounting and disposing the
      // old scope stops readers, directory watchers, and index controllers.
      final closeDatabase = previous.read(_closeManagedDatabaseProvider);
      final stopSync = previous.read(shutdownLibrarySyncProvider);
      final backup = previous.exists(automaticBackupServiceProvider)
          ? previous.read(automaticBackupServiceProvider)
          : null;
      final postScanTasks = previous.exists(scanControllerProvider)
          ? previous.read(scanControllerProvider.notifier).postScanTasks
          : Future<void>.value();
      operations.retire();
      _current = null;
      detached = true;
      notifyListeners();
      try {
        await Future.wait<void>([
          stopSync(),
          if (backup != null) backup.dispose(),
          if (waitForViewRemoval != null) waitForViewRemoval!(),
          postScanTasks,
        ]);
      } finally {
        previous.dispose();
        await closeDatabase();
      }
      if (_disposed) return;
      readyToMove = true;
      await _moveWithParentAccess(rename);
      moved = true;
      await _saveRenamedBookmark(rename.destinationPath);
      replacement = await _openRenamePath(rename, rename.destinationPath);
      await _rememberActivePath(rename.destinationPath);
      _current = replacement;
      replacement = null;
      await _clearPendingRename();
    } catch (error, stack) {
      if (!detached) {
        await _clearPendingRename();
        rethrow;
      }
      var canRestoreOldPath = true;
      if (replacement != null) {
        try {
          await _closeLibrary(replacement);
        } catch (closeError, closeStack) {
          AppLogger.w('无法关闭改名后的数据库', closeError, closeStack);
          canRestoreOldPath = false;
        }
      }
      if (_disposed) return;
      AppLogger.w('书库重命名失败', error, stack);
      var path = rename.sourcePath;
      var message = _renameFailureMessage(error, readyToMove: readyToMove);
      if (moved && canRestoreOldPath) {
        try {
          await renameManagedDirectory(
            source: rename.destinationPath,
            destination: rename.sourcePath,
          );
        } catch (rollbackError, rollbackStack) {
          AppLogger.w('无法恢复书库的原目录名', rollbackError, rollbackStack);
          path = rename.destinationPath;
          message = '书库已移动到新目录，但改名未能完成，请检查目录授权。';
        }
      } else if (moved) {
        path = rename.destinationPath;
        message = '书库已移动到新目录，请重新打开书库。';
      }
      try {
        _current = await _openRenamePath(rename, path, startupError: message);
        await _completeRenameRecovery(path);
      } catch (reopenError, reopenStack) {
        AppLogger.w('改名后无法重新打开书库', reopenError, reopenStack);
        _current = await _open(
          null,
          allowCreate: false,
          startupError: '$message 请在「切换书库」重新选择 $path',
        );
      }
      Error.throwWithStackTrace(error, stack);
    } finally {
      if (detached && !_disposed) notifyListeners();
    }
  }

  Future<void> _moveWithParentAccess(ManagedLibraryRename rename) async {
    Future<void> move() => renameManagedDirectory(
      source: rename.sourcePath,
      destination: rename.destinationPath,
    );
    try {
      await move();
    } on PathAccessException {
      if (!Platform.isMacOS) rethrow;
      final parent = Directory(rename.sourcePath).parent.path;
      final selected = await pickMacOSDirectory(
        title: '授权修改书库所在的文件夹',
        initialDirectory: parent,
      );
      if (selected == null) throw StateError('已取消授权，书库保留原名称');
      if (await Directory(selected).resolveSymbolicLinks() != parent) {
        throw const FormatException('请选择当前书库所在的上一级文件夹');
      }
      await move();
    }
  }

  Future<void> _checkRenameDestination(ManagedLibraryRename rename) async {
    final type = await FileSystemEntity.type(
      rename.destinationPath,
      followLinks: false,
    );
    if (type == FileSystemEntityType.notFound) return;
    if (type == FileSystemEntityType.directory &&
        await FileSystemEntity.identical(
          rename.sourcePath,
          rename.destinationPath,
        )) {
      // Case-only names can refer to the same directory. The platform
      // operation still checks the destination at the point of the move.
      return;
    }
    throw const FormatException('这个位置已经有同名的文件或文件夹');
  }

  String _renameFailureMessage(Object error, {required bool readyToMove}) =>
      switch (error) {
        _ when !readyToMove => '改名前无法关闭当前书库，请等待同步或备份结束后重试。',
        FormatException(:final message) => message,
        StateError(:final message) => message.toString(),
        PathExistsException() => '这个位置已经有同名的文件或文件夹',
        PathAccessException() => '没有权限修改书库所在的文件夹，请重新授权。',
        MissingPluginException() => '当前 macOS 版本无法请求目录授权，请运行重新构建的应用。',
        FileSystemException(osError: OSError(errorCode: 16))
            when Platform.isMacOS || Platform.isLinux =>
          '系统报告书库目录正忙，请关闭占用该目录的程序后重试。',
        _ => '无法重命名书库，请检查目录状态后重试。',
      };

  Future<ProviderContainer> _recoverRename(
    ManagedLibraryRename rename,
    String selected,
  ) async {
    // The original macOS bookmark may already point to the renamed folder.
    await SecurityScopedAccess.startAccessing(rename.sourcePath);
    final other = selected == rename.sourcePath
        ? rename.destinationPath
        : rename.sourcePath;
    try {
      if (await FileSystemEntity.identical(selected, other)) {
        // On a case-insensitive volume both spellings can open the same DB.
        // Prefer the literal directory entry during recovery when visible.
        await for (final entry in Directory(selected).parent.list()) {
          if (entry.path == other) return _recoverRenamePath(rename, other);
          if (entry.path == selected) break;
        }
      }
    } on FileSystemException {
      // One path may be gone, or the app may only have a child bookmark.
    }
    try {
      return await _recoverRenamePath(rename, selected);
    } catch (_) {
      return _recoverRenamePath(rename, other);
    }
  }

  Future<ProviderContainer> _recoverRenamePath(
    ManagedLibraryRename rename,
    String path,
  ) async {
    final session = await _openRenamePath(rename, path);
    await _completeRenameRecovery(path);
    return session;
  }

  Future<ProviderContainer> _openRenamePath(
    ManagedLibraryRename rename,
    String path, {
    String? startupError,
  }) => _open(
    path,
    allowCreate: false,
    expectedId: rename.libraryId,
    renamedTo: path == rename.destinationPath
        ? rename.name
        : rename.previousName,
    startupError: startupError,
  );

  Future<void> _completeRenameRecovery(String path) async {
    try {
      await _saveRenamedBookmark(path);
      await _rememberActivePath(path);
      await _clearPendingRename();
    } catch (error, stack) {
      AppLogger.w('书库已打开，改名记录保留到下次启动恢复', error, stack);
    }
  }

  Future<void> _saveRenamedBookmark(String path) async {
    if (!await SecurityScopedAccess.saveBookmark(path)) {
      throw StateError('无法保存改名后的书库目录授权');
    }
  }

  Future<void> _rememberActivePath(String path) async {
    if (!await _storage.setString(managedLibraryActivePathKey, path)) {
      throw StateError('无法保存当前书库的位置');
    }
  }

  Future<void> _clearPendingRename() async {
    try {
      if (_storage.getString(managedLibraryPendingRenameKey) != null &&
          !await _storage.remove(managedLibraryPendingRenameKey)) {
        AppLogger.w('无法清理书库改名记录');
      }
    } catch (error, stack) {
      AppLogger.w('无法清理书库改名记录', error, stack);
    }
  }

  Future<void> _closeLibrary(ProviderContainer session) async {
    final closeDatabase = session.read(_closeManagedDatabaseProvider);
    session.dispose();
    await closeDatabase();
  }

  Future<ProviderContainer> _open(
    String? path, {
    required bool allowCreate,
    String? startupError,
    String? expectedId,
    String? renamedTo,
  }) async {
    Directory? selected;
    String? libraryId;
    AppDatabase? selectedDatabase;
    if (path != null) {
      await SecurityScopedAccess.startAccessing(path);
      selected = await prepareManagedLibraryLocation(
        path,
        _builtIn,
        allowCreate: allowCreate,
      );
      if (expectedId != null &&
          await FileSystemEntity.type(
                '${selected.path}${Platform.pathSeparator}$managedLibraryDatabaseName',
                followLinks: false,
              ) !=
              FileSystemEntityType.file) {
        throw const FormatException('该目录不是原书库');
      }
      final db = AppDatabase(managedLibraryDatabaseExecutor(selected));
      try {
        libraryId = await initializeManagedLibrary(
          db,
          selected,
          expectedId: expectedId,
          renamedTo: renamedTo,
        );
        selectedDatabase = db;
      } catch (_) {
        await db.close();
        rethrow;
      }
    }
    final base = selected ?? _builtIn;
    final database = selectedDatabase;
    Future<void>? closingDatabase;
    Future<void> closeDatabase() =>
        closingDatabase ??= database?.close() ?? Future<void>.value();
    late final ProviderContainer container;
    Future<void> repairLibrary(int? comicId) async {
      await repairSyncLibrary(
        db: container.read(appDatabaseProvider),
        fs: container.read(fileSystemServiceProvider),
        importsDirectory: '${base.path}/imports',
        incomingDirectory: container.read(syncIncomingDirProvider).path,
        registeredComicId: comicId,
        restoreAnnotations: (key) =>
            container.read(metadataSyncServiceProvider).restoreProgress(key),
      );
    }

    container = ProviderContainer(
      overrides: [
        if (database != null)
          appDatabaseProvider.overrideWith((ref) {
            ref.onDispose(() => unawaited(closeDatabase()));
            return database;
          }),
        _closeManagedDatabaseProvider.overrideWithValue(closeDatabase),
        localStorageProvider.overrideWithValue(_storage),
        builtInLibraryStorageDirProvider.overrideWithValue(_builtIn),
        syncStorageBaseDirProvider.overrideWithValue(base),
        managedStorageBaseDirProvider.overrideWithValue(base),
        managedLibraryPathProvider.overrideWithValue(selected?.path),
        managedLibraryIdProvider.overrideWithValue(libraryId),
        managedLibraryOpenErrorProvider.overrideWithValue(startupError),
        switchManagedLibraryProvider.overrideWithValue(_switch),
        if (selected != null)
          renameManagedLibraryProvider.overrideWithValue(
            (name) => _rename(container, name),
          ),
        platformFileBridgeProvider.overrideWithValue(_bridge),
        repairReceivedArchiveProvider.overrideWithValue(repairLibrary),
      ],
    );
    try {
      if (selected != null) {
        final db = container.read(appDatabaseProvider);
        await ManagedLibraryMigration(
          database: db,
          fileSystem: container.read(fileSystemServiceProvider),
          events: container.read(syncEventSinkProvider),
        ).restoreIfPresent(selected.path);
        await loadManagedLibraryShelfOrders(
          db,
          container.read(libraryLocalStorageProvider),
        );
        try {
          final device = await container
              .read(deviceIdentityStoreProvider)
              .load();
          await seedManagedLibrarySyncMetadata(
            database: db,
            deviceId: device.deviceId,
          );
        } catch (error, stack) {
          AppLogger.w('迁移书库的同步记录初始化未完成', error, stack);
        }
      }
      try {
        await container.read(restoreScopedAccessProvider.future);
        await repairLibrary(null);
      } catch (error, stack) {
        AppLogger.w('旧同步副本整理未完成，下次启动重试', error, stack);
      }
      return container;
    } catch (_) {
      await _closeLibrary(container);
      rethrow;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _current?.dispose();
    unawaited(_bridge.dispose());
    super.dispose();
  }
}

class _LibraryHost extends StatefulWidget {
  const _LibraryHost(this.sessions);
  final LibrarySessions sessions;

  @override
  State<_LibraryHost> createState() => _LibraryHostState();
}

class _LibraryHostState extends State<_LibraryHost> {
  @override
  void dispose() {
    widget.sessions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.sessions,
    builder: (context, _) {
      final container = widget.sessions.current;
      if (container == null) {
        return const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: Center(
              child: UiLoading(
                size: UiLoadingSize.large,
                color: AppColors.primary,
              ),
            ),
          ),
        );
      }
      return UncontrolledProviderScope(
        key: ObjectKey(container),
        container: container,
        child: const App(),
      );
    },
  );
}
