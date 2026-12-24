import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/files/domain/utils/path_display_utils.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/application/models/scan_models.dart';
import 'package:flutter_starter/features/library/domain/directory_move.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/library_root.dart';
import 'package:flutter_starter/features/library/presentation/pages/directory_content_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_comic_import_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_library_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';
import 'package:flutter_starter/features/library/presentation/providers/local_source_removal_provider.dart';
import 'package:flutter_starter/features/library/presentation/widgets/library_context_menu_area.dart';
import 'package:flutter_starter/features/library/presentation/widgets/library_location_action.dart';
import 'package:flutter_starter/features/library/presentation/widgets/local_removal_action.dart';
import 'package:flutter_starter/features/settings/domain/managed_library_export_name.dart';
import 'package:flutter_starter/features/settings/presentation/providers/managed_library_migration_provider.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart'
    show syncIncomingDirProvider;
import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/platform/security_scoped_access.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_dialog.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_switch_row.dart';
import 'package:flutter_starter/shared/widgets/settings_layout.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:go_router/go_router.dart';
import '../widgets/privacy_folder_access.dart';
import 'file_browser_dialog.dart';

enum FilesEntryAction {
  importArchive,
  addDirectory,
  openLibrary,
  createLibrary,
  exportLibrary,
}

/// 管理已授权的漫画目录，以及总集和隐私入口。
class FilesPage extends ConsumerStatefulWidget {
  const FilesPage({super.key, this.entryAction});

  final FilesEntryAction? entryAction;

  @override
  ConsumerState<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends ConsumerState<FilesPage> {
  /// 拖拽悬停高亮（仅桌面端）
  bool _dragging = false;
  bool _selecting = false;
  bool _importing = false;
  bool _exporting = false;

  bool get _busy => _selecting || _importing || _exporting;
  bool get _desktop => ref.read(platformCapabilitiesProvider).isDesktop;

  @override
  void initState() {
    super.initState();
    final initialAction = widget.entryAction;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(privacyFolderUnlockedProvider.notifier).lock();
      if (widget.entryAction == initialAction) _runEntryAction(initialAction);
    });
  }

  @override
  void didUpdateWidget(covariant FilesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final action = widget.entryAction;
    if (action == null || action == oldWidget.entryAction) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.entryAction == action) _runEntryAction(action);
    });
  }

  void _runEntryAction(FilesEntryAction? action) {
    if (action == null) return;
    if (_busy || ref.read(scanControllerProvider).isScanning) {
      _showSnackBar('请等待当前导入或扫描完成');
      return;
    }
    switch (action) {
      case FilesEntryAction.importArchive:
        _openArchive();
      case FilesEntryAction.addDirectory:
        if (_desktop) _openDirectory();
      case FilesEntryAction.openLibrary:
        if (_desktop) _chooseManagedLibrary();
      case FilesEntryAction.createLibrary:
        if (_desktop) _chooseManagedLibrary(create: true);
      case FilesEntryAction.exportLibrary:
        if (_desktop) _exportManagedLibrary();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ScanSession>(scanControllerProvider, (previous, next) {
      if (!mounted) return;
      final previousPhase = previous?.progress?.phase;
      final phase = next.progress?.phase;
      if (phase == previousPhase) return;

      if (phase == ScanPhase.failed) {
        _showSnackBar(next.progress?.error ?? '扫描失败');
        return;
      }
      if (phase == ScanPhase.completed &&
          (next.completed?.comicsScanned ?? 0) == 0) {
        _showSnackBar('扫描完成，但没有识别到漫画。请确认目录层级和文件格式是否符合规则。');
      }
    });

    final rootsAsync = ref.watch(libraryRootsProvider);
    final scanSession = ref.watch(scanControllerProvider);
    final capabilities = ref.watch(platformCapabilitiesProvider);
    final supportsDragDrop = capabilities.supportsDragAndDrop;
    final desktop = capabilities.isDesktop;
    final managedPath = desktop ? ref.watch(managedLibraryPathProvider) : null;
    final activeLibrary = desktop
        ? (
            name:
                ref.watch(managedLibraryNameProvider).valueOrNull ??
                defaultManagedLibraryDisplayName(managedPath),
            location:
                managedPath ?? ref.watch(builtInLibraryStorageDirProvider).path,
          )
        : null;
    final managedOpenError = desktop
        ? ref.watch(managedLibraryOpenErrorProvider)
        : null;
    final actionsEnabled = !_busy && !scanSession.isScanning;

    final gutter = appPageHorizontalGutter(context);
    final scaffold = SettingsScaffold(
      title: '漫画目录管理',
      backRoute: AppRoutes.librarySection('folders'),
      body: AppPageBody(
        horizontalPadding: 0,
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 14),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      UiButton.secondary(
                        onPressed: actionsEnabled ? _openArchive : null,
                        leading: const Icon(AppIcons.bookOpen),
                        child: Text(_importing ? '正在导入…' : '导入文件'),
                      ),
                      if (desktop)
                        UiButton(
                          onPressed: actionsEnabled ? _openDirectory : null,
                          leading: const Icon(AppIcons.folderPlus),
                          child: const Text('导入文件夹'),
                        ),
                    ],
                  ),
                ),
                if (scanSession.isScanning) ...[
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    child: _ScanProgressBar(session: scanSession),
                  ),
                  const SizedBox(height: 8),
                ],
                Expanded(
                  child: rootsAsync.when(
                    loading: () => const Center(child: UiLoading()),
                    error: (error, _) => _ErrorRetryView(
                      message: '读取目录失败：$error',
                      onRetry: () => ref.invalidate(libraryRootsProvider),
                    ),
                    data: (roots) => ListView(
                      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 8),
                      children: [
                        if (activeLibrary != null) ...[
                          SettingsGroup(
                            title: '管理书库',
                            child: Column(
                              children: [
                                SettingsLink(
                                  '打开当前书库位置',
                                  subtitle:
                                      '${activeLibrary.name}\n${activeLibrary.location}',
                                  onTap: actionsEnabled
                                      ? () => openCurrentLibraryLocation(
                                          context,
                                          ref,
                                          activeLibrary.location,
                                        )
                                      : null,
                                ),
                                SettingsLink(
                                  '切换书库',
                                  onTap: actionsEnabled
                                      ? _chooseManagedLibrary
                                      : null,
                                ),
                                if (managedOpenError != null)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      0,
                                      16,
                                      10,
                                    ),
                                    child: Text(
                                      managedOpenError,
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                  ),
                                if (managedPath != null ||
                                    managedOpenError != null)
                                  SettingsLink(
                                    '切换到应用内书库',
                                    onTap: actionsEnabled
                                        ? () => _switchManagedLibrary(null)
                                        : null,
                                  ),
                                SettingsLink(
                                  '创建书库',
                                  subtitle: '选择空文件夹建立独立书库',
                                  onTap: actionsEnabled
                                      ? () =>
                                            _chooseManagedLibrary(create: true)
                                      : null,
                                ),
                                SettingsLink(
                                  _exporting ? '正在导出书库…' : '导出书库',
                                  subtitle: '复制漫画和书库数据，导出后可选择是否切换',
                                  onTap: actionsEnabled
                                      ? _exportManagedLibrary
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (supportsDragDrop) ...[
                          SettingsGroup(
                            child: AppContentRow(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              leading: Icon(
                                AppIcons.upload,
                                size: 16,
                                color: context.theme.colors.mutedForeground,
                              ),
                              title: Text(
                                '拖入图片目录或 ZIP / CBZ / TAR / CBT 以导入书库',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              onTap: actionsEnabled ? _openArchive : null,
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        SettingsGroup(
                          child: Column(
                            children: [
                              _PrivacyFolderRow(
                                onOpen: () => openPrivacyFolder(context, ref),
                              ),
                              if (roots.any(
                                (root) =>
                                    root.name ==
                                    LibraryDirectoryNames.totalRootName,
                              ))
                                _TotalCollectionRow(roots: roots),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 16, bottom: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '已登记的来源目录',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ),
                              UiButton.outline(
                                leading: const Icon(AppIcons.refresh),
                                onPressed:
                                    actionsEnabled &&
                                        roots.any((root) => root.enabled)
                                    ? () => _scanAll(roots)
                                    : null,
                                child: const Text('扫描全部'),
                              ),
                            ],
                          ),
                        ),
                        if (roots.isEmpty)
                          const _EmptyRoots()
                        else
                          for (final (index, root) in roots.indexed)
                            Material(
                              key: ValueKey(root.id),
                              color: Theme.of(context).cardColor,
                              borderRadius: BorderRadius.vertical(
                                top: index == 0
                                    ? const Radius.circular(7)
                                    : Radius.zero,
                                bottom: index == roots.length - 1
                                    ? const Radius.circular(7)
                                    : Radius.zero,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: _RootTile(
                                ordinal: index + 1,
                                root: root,
                                onBrowse: () => _browseDirectory(root),
                                onMoveToTotal: () => _moveRootToTotal(root),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (_dragging)
              Positioned.fill(
                left: gutter,
                right: gutter,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.surface.withValues(alpha: 0.96),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary,
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(AppIcons.folderPlus, size: 28),
                        const SizedBox(height: 8),
                        Text(
                          '松开以导入文件夹或 ZIP / CBZ / TAR / CBT',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    // 桌面端启用拖拽导入；其他平台直接返回
    if (!supportsDragDrop) return scaffold;
    return DropTarget(
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (details) {
        setState(() => _dragging = false);
        _addDroppedItems(details.files);
      },
      child: scaffold,
    );
  }

  Future<void> _scanAll(List<LibraryRoot> roots) async {
    final controller = ref.read(scanControllerProvider.notifier);
    try {
      await Future.wait([
        for (final root in roots)
          if (root.enabled) controller.scan(root),
      ]);
    } catch (error) {
      _showSnackBar('扫描失败：$error');
    }
  }

  Future<void> _openArchive() async {
    if (_busy) return;
    setState(() => _selecting = true);
    try {
      final paths = await ref.read(archiveImportServiceProvider).pickArchives();
      if (paths.isEmpty || !mounted) return;
      final deleteOriginal = _desktop ? await _confirmImport(paths) : false;
      if (deleteOriginal == null || !mounted) return;
      await _importArchives(
        paths,
        openSingle: paths.length == 1,
        deleteOriginalPaths: deleteOriginal ? paths.toSet() : const {},
      );
    } catch (error) {
      _showSnackBar('选择文件失败：$error');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Future<void> _openDirectory() async {
    if (_busy) return;
    setState(() => _selecting = true);
    try {
      final files = ref.read(fileSystemServiceProvider);
      final paths = files is DirectoryImportPicker
          ? await (files as DirectoryImportPicker).pickImportDirectories()
          : <String>[?await files.pickDirectory()];
      if (paths.isEmpty || !mounted) return;
      final deleteOriginal = await _confirmImport(paths, hasFolder: true);
      if (deleteOriginal == null || !mounted) return;
      await _importDirectories(
        paths,
        deleteOriginalPaths: deleteOriginal ? paths.toSet() : const {},
      );
    } catch (error) {
      _showSnackBar('选择文件夹失败：$error');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Future<void> _chooseManagedLibrary({bool create = false}) async {
    if (_busy) return;
    setState(() => _selecting = true);
    try {
      final fileSystem = ref.read(fileSystemServiceProvider);
      final currentPath = ref.read(managedLibraryPathProvider);
      final path =
          currentPath != null &&
              fileSystem is DirectoryPickerWithInitialLocation
          ? await (fileSystem as DirectoryPickerWithInitialLocation)
                .pickDirectoryBeside(currentPath)
          : await fileSystem.pickDirectory();
      if (path == null || !mounted) return;
      await SecurityScopedAccess.saveBookmark(path);
      if (!mounted) return;
      final entries = await fileSystem.listDirectory(
        path,
        includeMetadata: false,
      );
      if (!mounted) return;
      final empty = entries.every(
        (entry) =>
            entry.name == '.DS_Store' && entry.type == FileEntryType.file,
      );
      if (create && !empty) {
        _showSnackBar('创建书库需要空文件夹。已有书库可通过「切换书库」访问。');
        return;
      }
      if (empty) {
        final confirmed = await AppDialog.confirm(
          context,
          title: '新建空白书库？',
          content:
              '此文件夹将作为独立书库，切换后书架为空。原有漫画和阅读记录可以切回原书库查看。'
              '\n\n${PathDisplayUtils.displayPath(path)}',
          cancelText: '留在当前书库',
          confirmText: '新建并切换',
        );
        if (!confirmed || !mounted) return;
      }
      await ref.read(switchManagedLibraryProvider)(path);
    } catch (error) {
      _showSnackBar(create ? '无法创建书库：$error' : '无法打开书库：$error');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Future<void> _switchManagedLibrary(String? path) async {
    if (_busy) return;
    setState(() => _selecting = true);
    try {
      await ref.read(switchManagedLibraryProvider)(path);
    } catch (error) {
      _showSnackBar('无法切换书库：$error');
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Future<void> _exportManagedLibrary() async {
    if (_busy) return;
    setState(() => _selecting = true);
    try {
      final options = await showUiDialog<_ManagedLibraryExportOptions>(
        context: context,
        builder: (_) => const _ManagedLibraryExportDialog(),
      );
      if (options == null || !mounted) return;
      if (options.includePrivate &&
          !await verifyPrivacyPassword(
            context,
            ref.read(privacyPasswordStoreProvider),
            message: '输入隐私密码以导出隐私漫画。',
          )) {
        return;
      }
      if (!mounted) return;
      final parent = await ref.read(fileSystemServiceProvider).pickDirectory();
      if (parent == null || !mounted) return;
      final service = ref.read(managedLibraryMigrationProvider);
      setState(() => _exporting = true);
      final result = await ref
          .read(managedLibraryOperationsProvider)
          .run(
            () => service.exportTo(
              parent,
              includePrivate: options.includePrivate,
              libraryName: options.libraryName,
            ),
          );
      if (!mounted) return;
      setState(() => _exporting = false);
      final source = result.fromBuiltIn ? '应用内书库' : '当前书库';
      final summary = '$source的数据已复制到以下目录。';
      final open = await AppDialog.confirm(
        context,
        title: '已导出 ${result.comicCount} 本漫画',
        content: '$summary\n\n${PathDisplayUtils.displayPath(result.path)}',
        cancelText: '留在当前书库',
        confirmText: '打开导出的书库',
      );
      if (open && mounted) {
        try {
          await SecurityScopedAccess.saveBookmark(result.path);
          if (mounted) {
            await ref.read(switchManagedLibraryProvider)(result.path);
          }
        } catch (error) {
          _showSnackBar('已导出，打开导出的书库失败：$error');
        }
      }
    } catch (error) {
      _showSnackBar('导出书库失败：$error');
    } finally {
      if (mounted) {
        setState(() {
          _selecting = false;
          _exporting = false;
        });
      }
    }
  }

  Future<void> _browseDirectory(LibraryRoot root) async {
    if (_busy) return;
    setState(() => _importing = true);
    try {
      await browsePublicLibraryRoot(context, ref, root);
    } catch (error) {
      _showSnackBar('无法打开目录：$error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _importArchives(
    List<String> paths, {
    required bool openSingle,
    Map<String, Uint8List> accessBookmarks = const {},
    Set<String> deleteOriginalPaths = const {},
  }) async {
    if (_importing || paths.isEmpty) return;
    setState(() => _importing = true);
    try {
      await _openArchivePaths(
        context,
        ref,
        paths,
        openSingle: openSingle,
        accessBookmarks: accessBookmarks,
        managedImport: true,
        deleteOriginalPaths: deleteOriginalPaths,
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _importDirectories(
    List<String> paths, {
    Map<String, Uint8List> accessBookmarks = const {},
    Set<String> deleteOriginalPaths = const {},
  }) async {
    if (_importing || paths.isEmpty) return;
    final importer = ref.read(managedComicImportProvider);
    setState(() => _importing = true);
    try {
      var imported = 0;
      final errors = <String>[];
      for (final path in paths) {
        try {
          imported += await importer.importDirectory(
            path,
            deleteOriginal: deleteOriginalPaths.contains(path),
            accessBookmark: accessBookmarks[path],
          );
        } catch (error) {
          errors.add(error.toString());
        }
      }
      if (!mounted) return;
      ref.invalidate(comicThumbnailProvider);
      if (errors.isEmpty) {
        AppToast.success(context, '已导入 $imported 本漫画');
      } else {
        AppToast.show(
          context,
          imported == 0
              ? errors.first
              : '已导入 $imported 本漫画，部分文件夹导入异常：${errors.first}',
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<bool?> _confirmImport(
    List<String> sourcePaths, {
    bool hasFolder = false,
  }) => showUiDialog<bool>(
    context: context,
    builder: (context) =>
        _ManagedImportDialog(sourcePaths: sourcePaths, hasFolder: hasFolder),
  );

  /// A file promise has no original path. It can still be imported normally.
  Future<void> _addDroppedItems(List<DropItem> items) async {
    if (_busy || ref.read(scanControllerProvider).isScanning) {
      _showSnackBar('请等待当前导入或扫描完成');
      return;
    }
    if (items.isEmpty) return;
    final directories = items.whereType<DropItemDirectory>().toList();
    final sources = items.where((item) => !item.fromPromise).toList();
    final sourcePaths = sources.map((item) => item.path).toList();
    final accessBookmarks = {
      for (final item in items) item.path: ?item.extraAppleBookmark,
    };
    setState(() => _selecting = true);
    try {
      final deleteOriginal = sources.isEmpty
          ? false
          : await _confirmImport(
              sourcePaths,
              hasFolder: sources.any((item) => item is DropItemDirectory),
            );
      if (deleteOriginal == null || !mounted) return;
      final deleteOriginalPaths = deleteOriginal
          ? sourcePaths.toSet()
          : <String>{};
      await _importArchives(
        [
          for (final item in items)
            if (item is! DropItemDirectory) item.path,
        ],
        openSingle: directories.isEmpty,
        accessBookmarks: accessBookmarks,
        deleteOriginalPaths: deleteOriginalPaths,
      );
      if (!mounted) return;
      await _importDirectories(
        directories.map((item) => item.path).toList(),
        accessBookmarks: accessBookmarks,
        deleteOriginalPaths: deleteOriginalPaths,
      );
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  /// 一键把根目录下全部漫画转移到总集文件夹
  Future<void> _moveRootToTotal(LibraryRoot root) async {
    if (!mounted) return;
    final confirmed = await AppDialog.confirm(
      context,
      title: '转移到总集文件夹？',
      content:
          '将把「${root.name}」下的全部漫画移动到「总集文件夹」，'
          '并更新目录结构。原目录下的漫画不再保留。',
      confirmText: '转移',
    );
    if (!confirmed || !mounted) return;

    final moveDirectory = ref.read(moveDirectoryUseCaseProvider);
    final baseDir = ref.read(managedBaseDirProvider);
    final comics =
        (await ref.read(comicRepositoryProvider).getComicsByRoot(root.id))
            .dataOrNull ??
        const <Comic>[];

    if (comics.isEmpty) {
      _showSnackBar('目录下没有可转移的漫画');
      return;
    }

    var moved = 0;
    var skipped = 0;
    for (final comic in comics) {
      final result = await moveDirectory(
        comicId: comic.id,
        baseDir: baseDir,
        folderName: LibraryDirectoryNames.totalFolderName,
        rootName: LibraryDirectoryNames.totalRootName,
        setPrivate: false,
      );
      if (result.rootId > 0) {
        result.moved ? moved++ : skipped++;
      }
    }
    ref.invalidate(libraryRootsProvider);
    if (mounted) {
      _showSnackBar(
        '已转移 $moved 本漫画到「总集文件夹」'
        '${skipped > 0 ? '，$skipped 本物理移动失败（仅标记）' : ''}',
      );
    }
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }
}

typedef _ManagedLibraryExportOptions = ({
  String libraryName,
  bool includePrivate,
});

class _ManagedLibraryExportDialog extends StatefulWidget {
  const _ManagedLibraryExportDialog();

  @override
  State<_ManagedLibraryExportDialog> createState() =>
      _ManagedLibraryExportDialogState();
}

class _ManagedLibraryExportDialogState
    extends State<_ManagedLibraryExportDialog> {
  final _name = TextEditingController(text: '漫画书库');
  bool _includePrivate = true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final libraryName = _name.text.trim();
    if (validateManagedLibraryExportName(libraryName) != null) return;
    Navigator.pop(context, (
      libraryName: libraryName,
      includePrivate: _includePrivate,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final error = validateManagedLibraryExportName(_name.text.trim());
    return Material(
      type: MaterialType.transparency,
      child: UiDialog(
        title: const Text('导出书库'),
        constraints: const BoxConstraints(maxWidth: 480),
        actions: [
          UiButton.outline(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          UiButton(
            enabled: error == null,
            onPressed: _submit,
            child: const Text('选择导出位置'),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('导出的书库可直接打开，包含漫画、阅读记录、收藏、书签、标签、可匹配的搜页索引和角色相册数据。'),
            const SizedBox(height: 12),
            UiInput(
              controller: _name,
              label: const Text('书库名称'),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 6),
            if (error == null)
              const Text('名称将用于导出文件夹。遇到同名文件夹会停止导出。')
            else
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            AppSwitchRow(
              title: const Text('包含隐私漫画'),
              subtitle: const Text('隐私漫画会写入导出文件夹，可在系统文件管理器中直接查看。'),
              value: _includePrivate,
              onChanged: (value) => setState(() => _includePrivate = value),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManagedImportDialog extends StatefulWidget {
  const _ManagedImportDialog({
    required this.sourcePaths,
    required this.hasFolder,
  });

  final List<String> sourcePaths;
  final bool hasFolder;

  @override
  State<_ManagedImportDialog> createState() => _ManagedImportDialogState();
}

class _ManagedImportDialogState extends State<_ManagedImportDialog> {
  bool _deleteOriginal = false;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: UiDialog(
      title: const Text('导入漫画到当前书库'),
      description: widget.sourcePaths.length > 1
          ? Text('已选择 ${widget.sourcePaths.length} 项')
          : null,
      constraints: const BoxConstraints(maxWidth: 480),
      actions: [
        UiButton.outline(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        UiButton(
          onPressed: () => Navigator.pop(context, _deleteOriginal),
          backgroundColor: _deleteOriginal
              ? Theme.of(context).colorScheme.error
              : null,
          child: Text(_deleteOriginal ? '导入并删除原素材' : '导入'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 160),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              primary: false,
              shrinkWrap: true,
              itemCount: widget.sourcePaths.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  PathDisplayUtils.displayPath(widget.sourcePaths[index]),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          ),
          AppSwitchRow(
            title: const Text('导入成功后删除原素材'),
            subtitle: widget.hasFolder
                ? const Text('仅移除已安全导入的素材，保留其余文件。')
                : null,
            value: _deleteOriginal,
            onChanged: (value) => setState(() => _deleteOriginal = value),
          ),
        ],
      ),
    ),
  );
}

/// Browse only authorized public content, then open the chosen archive copy.
Future<void> browsePublicLibraryRoot(
  BuildContext context,
  WidgetRef ref,
  LibraryRoot root,
) async {
  final comics = await ref.read(comicRepositoryProvider).getComics();
  if (!context.mounted) return;
  if (comics.isFailure) {
    AppToast.show(context, '无法读取隐私可见性，请稍后重试');
    return;
  }
  final hidden = {
    for (final comic in comics.dataOrNull!)
      if (comic.isPrivate) comic.sourcePath,
  };
  if (root.name == LibraryDirectoryNames.privacyRootName ||
      hidden.contains(root.path)) {
    AppToast.show(context, '请从隐私文件夹入口验证后访问');
    return;
  }
  final selected = await showUiDialog<String>(
    context: context,
    builder: (_) => FileBrowserDialog(
      rootPath: root.path,
      title: root.name,
      hiddenPaths: hidden,
    ),
  );
  if (selected != null && context.mounted) {
    await _openArchivePaths(context, ref, [selected], openSingle: true);
  }
}

Future<void> _openArchivePaths(
  BuildContext context,
  WidgetRef ref,
  List<String> paths, {
  required bool openSingle,
  Map<String, Uint8List> accessBookmarks = const {},
  bool managedImport = false,
  Set<String> deleteOriginalPaths = const {},
}) async {
  final importer = ref.read(openComicFileProvider);
  final thumbnails = ref.read(thumbnailServiceProvider);
  final chapters = ref.read(chapterRepositoryProvider);
  var imported = 0;
  Comic? lastComic;
  final errors = <String>[];
  for (final path in paths) {
    final result = await importer(
      path,
      accessBookmark: accessBookmarks[path],
      managedImport: managedImport,
      deleteOriginal: deleteOriginalPaths.contains(path),
    );
    final comic = result.dataOrNull;
    if (comic == null) {
      errors.add(result.failureOrNull?.displayMessage ?? '导入失败');
      continue;
    }
    imported++;
    lastComic = comic;
    // Cover generation is best effort; its failure does not invalidate a
    // readable, persisted book.
    try {
      final first = (await chapters.getChapters(
        comic.id,
      )).dataOrNull?.firstOrNull;
      await thumbnails.generate(comic, first);
    } catch (_) {}
  }
  if (!context.mounted) return;
  ref.invalidate(comicThumbnailProvider);
  if (imported == 1 && paths.length == 1 && openSingle && lastComic != null) {
    context.push(AppRoutes.readerPath(lastComic.id));
  } else {
    AppToast.show(
      context,
      imported > 0
          ? '已导入 $imported 个文件${errors.isEmpty ? '' : '，${errors.length} 个失败'}'
          : errors.firstOrNull ?? '没有可导入的漫画文件',
    );
  }
}

/// 隐私文件夹入口（默认锁定；解锁后可主动锁定）
class _PrivacyFolderRow extends ConsumerWidget {
  const _PrivacyFolderRow({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final unlocked = ref.watch(privacyFolderUnlockedProvider);
    final hasPassword = ref.watch(privacyPasswordStoreProvider).hasPassword;

    return AppContentRow(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      leading: AppIconBadge(
        icon: unlocked ? AppIcons.unlock : AppIcons.lock,
        size: 34,
      ),
      title: const Text('隐私文件夹'),
      subtitle: Text(
        unlocked
            ? '已解锁'
            : hasPassword
            ? '已锁定 · 需要密码'
            : '设置密码后启用',
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (unlocked)
            FTooltip(
              tipBuilder: (_, _) => const Text('锁定隐私文件夹'),
              child: UiIconButton.ghost(
                size: UiControlSize.compact,
                icon: const Icon(AppIcons.lock),
                foregroundColor: theme.colorScheme.onSurfaceVariant,
                onPressed: () {
                  ref.read(privacyFolderUnlockedProvider.notifier).lock();
                  AppToast.show(context, '隐私文件夹已锁定');
                },
              ),
            ),
          const Icon(AppIcons.chevronRight, size: 16),
        ],
      ),
      onTap: onOpen,
    );
  }
}

/// 总集文件夹入口（存在时展示）
class _TotalCollectionRow extends ConsumerWidget {
  const _TotalCollectionRow({required this.roots});

  final List<LibraryRoot> roots;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totalRoot = roots
        .where((r) => r.name == LibraryDirectoryNames.totalRootName)
        .firstOrNull;
    if (totalRoot == null) return const SizedBox.shrink();

    return AppContentRow(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      leading: const AppIconBadge(icon: AppIcons.folderOpen, size: 34),
      title: const Text('总集文件夹'),
      subtitle: const Text('应用内整理目录'),
      trailing: const Icon(AppIcons.chevronRight, size: 16),
      onTap: () => context.push(
        '/files/root/${totalRoot.id}',
        extra: DirectoryContentPage(
          title: '总集文件夹',
          rootId: totalRoot.id,
          onBrowse: browsePublicLibraryRoot,
        ),
      ),
    );
  }
}

/// 单个根目录条目
class _RootTile extends ConsumerWidget {
  const _RootTile({
    required this.ordinal,
    required this.root,
    required this.onMoveToTotal,
    required this.onBrowse,
  });

  final int ordinal;
  final LibraryRoot root;
  final VoidCallback onMoveToTotal;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scanSession = ref.watch(scanControllerProvider);
    final isScanningThis =
        scanSession.rootId == root.id && scanSession.isScanning;

    final scanLabel = isScanningThis
        ? '正在扫描'
        : !root.enabled
        ? '已暂停'
        : root.lastScanAt == null
        ? '未扫描'
        : '${root.lastScanAt!.month}/${root.lastScanAt!.day} 扫描';
    final status = FTooltip(
      tipBuilder: (_, _) => Text('上次扫描：${root.lastScanAt ?? '从未扫描'}'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isScanningThis) ...[
            const UiLoading(size: UiLoadingSize.small),
            const SizedBox(width: 6),
          ],
          Text(scanLabel, style: theme.textTheme.bodySmall),
        ],
      ),
    );
    final actions = [
      if (root.name != LibraryDirectoryNames.privacyRootName)
        UiMenuItem(
          leading: const Icon(AppIcons.folderOpen),
          onPressed: onBrowse,
          child: const Text('浏览文件'),
        ),
      UiMenuItem(
        leading: const Icon(AppIcons.refresh),
        onPressed: () => _onMenuSelected(context, ref, 'scan'),
        child: const Text('重新扫描'),
      ),
      UiMenuItem(
        dividerBefore: true,
        leading: const Icon(AppIcons.settings),
        child: const Text('目录设置'),
        children: [
          UiMenuItem(
            leading: const Icon(AppIcons.key),
            onPressed: () => _onMenuSelected(context, ref, 'reauthorize'),
            child: const Text('重新授权'),
          ),
          UiMenuItem(
            leading: Icon(root.enabled ? AppIcons.eyeOff : AppIcons.eye),
            onPressed: () => _onMenuSelected(context, ref, 'toggle'),
            child: Text(root.enabled ? '暂停目录' : '启用目录'),
          ),
          if (root.name != '同步漫画' &&
              root.name != LibraryDirectoryNames.totalRootName &&
              root.name != LibraryDirectoryNames.privacyRootName)
            UiMenuItem(
              leading: const Icon(AppIcons.folderTree),
              onPressed: () => _onMenuSelected(context, ref, 'toTotal'),
              child: const Text('转移到总集文件夹'),
            ),
        ],
      ),
      UiMenuItem(
        dividerBefore: true,
        leading: const Icon(AppIcons.trash),
        onPressed: () => _onMenuSelected(context, ref, 'delete'),
        child: const Text('移除目录配置'),
      ),
      if (ref.read(localSourceRemovalProvider).canDeleteRoot(root))
        deleteLocalRootAction(context, ref, root),
    ];
    final menu = UiMenu(
      menuAnchor: Alignment.topRight,
      childAnchor: Alignment.bottomRight,
      items: actions,
      builder: (_, menu) => FTooltip(
        tipBuilder: (_, _) => const Text('更多操作'),
        child: UiIconButton.ghost(
          size: UiControlSize.prominent,
          onPressed: menu.toggle,
          icon: const Icon(AppIcons.more),
        ),
      ),
    );
    return LibraryContextMenuArea(
      key: ValueKey(root.id),
      items: actions,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 540;
          return AppContentRow(
            ordinal: ordinal,
            primaryActionIcon: root.enabled ? AppIcons.folderOpen : null,
            leading: AppIconBadge(
              icon: root.enabled ? AppIcons.folder : AppIcons.folderX,
            ),
            title: Text(
              root.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: root.enabled
                  ? null
                  : TextStyle(color: theme.disabledColor),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  PathDisplayUtils.displayPath(root.path),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (compact) status,
              ],
            ),
            trailing: compact ? null : status,
            hoverActions: menu,
            onTap: root.enabled
                ? () => context.push(
                    '/files/root/${root.id}',
                    extra: DirectoryContentPage(
                      title: root.name,
                      rootId: root.id,
                      onBrowse: browsePublicLibraryRoot,
                    ),
                  )
                : null,
          );
        },
      ),
    );
  }

  Future<void> _onMenuSelected(
    BuildContext context,
    WidgetRef ref,
    String action,
  ) async {
    final rootRepo = ref.read(libraryRootRepositoryProvider);
    final scanController = ref.read(scanControllerProvider.notifier);

    switch (action) {
      case 'scan':
        scanController.scan(root);
      case 'toTotal':
        onMoveToTotal();
      case 'reauthorize':
        await _reauthorize(context, ref);
      case 'toggle':
        await rootRepo.updateRoot(
          LibraryRoot(
            id: root.id,
            path: root.path,
            name: root.name,
            enabled: !root.enabled,
            createdAt: root.createdAt,
            lastScanAt: root.lastScanAt,
          ),
        );
      case 'delete':
        if (context.mounted) {
          final deleteIndex = await showUiDialog<bool>(
            context: context,
            barrierDismissible: true,
            builder: (_) => Material(
              type: MaterialType.transparency,
              child: UiDialog(
                title: Text('移除「${root.name}」？'),
                constraints: const BoxConstraints(maxWidth: 400),
                actions: [
                  Builder(
                    builder: (dialogContext) => UiButton.secondary(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('保留漫画索引'),
                    ),
                  ),
                  Builder(
                    builder: (dialogContext) => UiButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('同时删除索引'),
                    ),
                  ),
                ],
                child: Text(
                  root.path == ref.read(syncIncomingDirProvider).path
                      ? '同步漫画由应用托管：选择「同时删除索引」会连同该目录下的同步缓存文件一并删除。'
                      : '不会删除磁盘上的文件，仅移除目录配置。',
                ),
              ),
            ),
          );
          if (deleteIndex != null) {
            await rootRepo.removeRoot(root.id, deleteIndex: deleteIndex);
          }
        }
    }
  }

  /// 重新授权：重选原目录恢复沙盒访问权（macOS bookmark 重建）+ 重扫
  Future<void> _reauthorize(BuildContext context, WidgetRef ref) async {
    final fs = ref.read(fileSystemServiceProvider);
    final scanController = ref.read(scanControllerProvider.notifier);

    final picked = await fs.pickDirectory();
    if (picked == null || !context.mounted) return;

    if (picked != root.path) {
      AppToast.warning(
        context,
        '请选择原目录以恢复授权：\n${PathDisplayUtils.displayPath(root.path)}',
      );
      return;
    }

    // 授权窗口内重建 bookmark
    final saved = await SecurityScopedAccess.saveBookmark(picked);
    if (context.mounted) {
      if (saved) {
        AppToast.success(context, '授权已恢复，开始重新扫描…');
      } else {
        AppToast.error(context, '授权失败，请重试');
      }
    }
    if (saved) {
      await SecurityScopedAccess.startAccessing(picked);
      scanController.scan(root);
    }
  }
}

/// 扫描进度条
class _ScanProgressBar extends ConsumerWidget {
  const _ScanProgressBar({required this.session});

  final ScanSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final progress = session.progress;
    final phaseText = switch (progress?.phase) {
      ScanPhase.walking => '正在扫描',
      ScanPhase.indexing => '正在建立索引',
      _ => '处理中',
    };

    return SettingsGroup(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            const UiLoading(size: UiLoadingSize.small),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '$phaseText「${session.rootName ?? ''}」'
                '${progress?.comicsFound ?? 0} 本 / ${progress?.chaptersFound ?? 0} 章',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ),
            UiButton.ghost(
              onPressed: ref.read(scanControllerProvider.notifier).cancel,
              size: UiControlSize.compact,
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyRoots extends StatelessWidget {
  const _EmptyRoots();

  @override
  Widget build(BuildContext context) => SettingsGroup(
    child: AppContentRow(
      contentPadding: const EdgeInsets.all(14),
      leading: const Icon(AppIcons.folderOpen, size: 20),
      title: const Text('暂无已登记的来源目录'),
    ),
  );
}

/// 错误重试视图
class _ErrorRetryView extends StatelessWidget {
  const _ErrorRetryView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          UiButton.secondary(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}
