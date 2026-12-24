import 'package:desktop_drop/desktop_drop.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/domain/contracts/archive_import_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/files/presentation/pages/files_page.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/services/managed_comic_import.dart';
import 'package:flutter_starter/features/library/data/services/managed_library_location.dart';
import 'package:flutter_starter/features/library/domain/contracts/thumbnail_service.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_comic_import_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_library_provider.dart';
import 'package:flutter_starter/features/settings/data/managed_library_migration.dart';
import 'package:flutter_starter/features/settings/domain/managed_library_export_name.dart';
import 'package:flutter_starter/features/settings/presentation/providers/managed_library_migration_provider.dart';
import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  late AppDatabase db;
  late LibraryLocalDataSource local;
  late _Picker imports;
  late _DirectoryPicker directories;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    local = LibraryLocalDataSource(db);
    imports = _Picker();
    directories = _DirectoryPicker();
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async => db.close());

  Future<void> showPage(
    WidgetTester tester, {
    bool desktop = false,
    FilesEntryAction? entryAction,
    String? managedPath,
    Future<void> Function(String?)? switchLibrary,
    ManagedLibraryMigration? migration,
    ManagedComicImport? directoryImport,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/files',
      routes: [
        GoRoute(
          path: '/files',
          builder: (_, _) => FilesPage(entryAction: entryAction),
        ),
        GoRoute(
          path: '/reader/:id',
          builder: (_, state) =>
              Scaffold(body: Text('阅读 ${state.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          libraryLocalDataSourceProvider.overrideWithValue(local),
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
          archiveImportServiceProvider.overrideWithValue(imports),
          fileSystemServiceProvider.overrideWithValue(directories),
          if (managedPath != null)
            managedLibraryPathProvider.overrideWithValue(managedPath),
          if (switchLibrary != null)
            switchManagedLibraryProvider.overrideWithValue(switchLibrary),
          if (migration != null)
            managedLibraryMigrationProvider.overrideWithValue(migration),
          if (directoryImport != null)
            managedComicImportProvider.overrideWithValue(directoryImport),
          thumbnailServiceProvider.overrideWithValue(_Thumbnails()),
          platformCapabilitiesProvider.overrideWithValue(
            desktop ? const DesktopCapabilities() : const MobileCapabilities(),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: withForuiTheme,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> closePage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }

  void mockBookmarks() {
    const channel = MethodChannel('comic_reader/scoped_bookmark');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  testWidgets('目录管理滚动视口占满宽度，内容保留边距', (tester) async {
    await showPage(tester);
    final list = find.byType(ListView);
    expect(tester.getRect(list).left, 0);
    expect(tester.getRect(list).right, 390);
    expect(tester.getTopLeft(find.text('漫画目录管理')).dx, greaterThanOrEqualTo(16));
    final padding = tester.widget<ListView>(list).padding! as EdgeInsets;
    expect(padding.left, 16);
    expect(padding.right, 16);
    tester.view.physicalSize = const Size(1200, 844);
    await tester.pump();
    expect(tester.getRect(list).right, 1200);
    final widePadding = tester.widget<ListView>(list).padding! as EdgeInsets;
    expect(widePadding.left, 36);
    expect(widePadding.right, 36);
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets('漫画目录的设置子菜单可在窄屏点选，暂停当前目录后两层菜单关闭', (tester) async {
    final root = await local.insertRoot('/comics/local', '本地漫画');
    await showPage(tester);
    await tester.tap(findForuiTooltip(tester, '更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('移除目录配置'), findsOneWidget);
    expect(find.text('删除本地文件夹'), findsOneWidget);
    expect(find.text('暂停目录'), findsNothing);

    await tester.tap(find.text('目录设置'));
    await tester.pumpAndSettle();
    expect(find.text('重新授权'), findsOneWidget);
    expect(find.text('转移到总集文件夹'), findsOneWidget);
    await tester.tap(find.text('暂停目录'));
    await tester.pumpAndSettle();

    expect((await local.getRoot(root.id))?.enabled, isFalse);
    expect(find.text('目录设置'), findsNothing);
    expect(find.text('暂停目录'), findsNothing);
    await tester.tap(findForuiTooltip(tester, '更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('目录设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('启用目录'));
    await tester.pumpAndSettle();
    expect((await local.getRoot(root.id))?.enabled, isTrue);
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets(
    '桌面来源操作随行显示，鼠标移入弹出菜单后仍能打开目录设置',
    (tester) async {
      await local.insertRoot('/comics/desktop', '桌面漫画');
      await showPage(tester, desktop: true);
      tester.view.physicalSize = const Size(1080, 800);
      await tester.pumpAndSettle();

      final label = find.text('桌面漫画');
      final more = findForuiTooltip(tester, '更多操作');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      expect(more.hitTestable(), findsNothing);
      await mouse.moveTo(tester.getCenter(label));
      await tester.pumpAndSettle();
      expect(more.hitTestable(), findsOneWidget);

      await mouse.moveTo(tester.getCenter(more));
      await mouse.down(tester.getCenter(more));
      await mouse.up();
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(find.text('目录设置')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('重新授权').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await closePage(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('文件页选择单文件后入库并直接打开阅读，窄屏无溢出', (tester) async {
    await showPage(tester);
    expect(find.text('导入文件'), findsOneWidget);
    expect(find.text('导入文件夹'), findsNothing);
    expect(find.text('打开当前书库位置'), findsNothing);
    expect(find.text('切换书库'), findsNothing);
    expect(find.text('创建书库'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('导入文件'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(imports.imported, ['/picked/book.cbz']);
    expect(find.textContaining('阅读 '), findsOneWidget);
    final comics = (await ComicRepositoryImpl(local).getComics()).dataOrNull!;
    expect(comics.single.title, '直接打开');
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets('取消选择不创建索引；无效包反馈后可重新选择', (tester) async {
    imports.selection = [];
    await showPage(tester);
    await tester.tap(find.text('导入文件'));
    await tester.pump();
    expect(imports.imported, isEmpty);
    expect((await ComicRepositoryImpl(local).getComics()).dataOrNull, isEmpty);
    imports.selection = ['/picked/book.cbz'];
    imports.fail = true;
    await tester.tap(find.text('导入文件'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('没有可阅读的图片'), findsOneWidget);
    expect(find.text('导入文件'), findsOneWidget);
    expect((await ComicRepositoryImpl(local).getComics()).dataOrNull, isEmpty);
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets('书架的导入入口直接启动一次文件选择', (tester) async {
    await showPage(tester, entryAction: FilesEntryAction.importArchive);
    await tester.pump(const Duration(milliseconds: 300));

    expect(imports.pickCount, 1);
    expect(imports.imported, ['/picked/book.cbz']);
    expect(find.textContaining('阅读 '), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets('桌面一次选择多个 ZIP 和 CBZ，确认后全部入库', (tester) async {
    imports.selection = ['/picked/第一本.cbz', '/picked/第二本.zip'];
    await showPage(tester, desktop: true);
    await tester.tap(find.text('导入文件'));
    await tester.pumpAndSettle();
    for (final path in imports.selection) {
      expect(find.text(path), findsOneWidget);
    }
    expect(imports.imported, isEmpty);
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(imports.imported, imports.selection);
    expect(
      (await ComicRepositoryImpl(local).getComics()).dataOrNull,
      hasLength(2),
    );
    expect(find.textContaining('阅读 '), findsNothing);
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets('批量导入文件夹可滚动确认列表并保留操作按钮', (tester) async {
    final importer = _RecordingDirectoryImport();
    final paths = [
      for (var index = 1; index <= 24; index++) '/picked/漫画 $index',
    ];
    directories.importSelection = paths;
    await showPage(tester, desktop: true, directoryImport: importer);
    await tester.tap(find.text('导入文件夹'));
    await tester.pumpAndSettle();

    expect(find.text('已选择 24 项'), findsOneWidget);
    expect(importer.imported, isEmpty);
    final list = find.descendant(
      of: find.byType(UiDialog),
      matching: find.byType(ListView),
    );
    await tester.scrollUntilVisible(
      find.text(paths.last),
      120,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();

    expect(importer.imported, paths);
    expect(find.text('已导入 24 本漫画'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets('桌面单文件拖入打开阅读并传递临时沙盒授权', (tester) async {
    await showPage(tester, desktop: true);
    expect(find.text('打开当前书库位置'), findsOneWidget);
    expect(find.text('切换书库'), findsOneWidget);
    expect(find.text('创建书库'), findsOneWidget);
    expect(find.text('导出书库'), findsOneWidget);
    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    target.onDragDone!(
      DropDoneDetails(
        files: [
          DropItemFile(
            '/drop/book.cbz',
            extraAppleBookmark: Uint8List.fromList([4, 5]),
          ),
        ],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('导入成功后删除原素材'), findsOneWidget);
    expect(find.text('导入并删除原素材'), findsNothing);
    expect(imports.imported, isEmpty);
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(imports.imported, ['/drop/book.cbz']);
    expect(imports.lastBookmark, [4, 5]);
    expect(find.textContaining('阅读 '), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets('桌面导入删除原素材须显式开启，取消后下次默认保留', (tester) async {
    await showPage(tester, desktop: true);
    await tester.tap(find.text('导入文件'));
    await tester.pumpAndSettle();
    final remove = find.text('导入成功后删除原素材');
    expect(find.text('/picked/book.cbz'), findsOneWidget);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('导入并删除原素材'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(imports.imported, isEmpty);

    await tester.tap(find.text('导入文件'));
    await tester.pumpAndSettle();
    expect(remove, findsOneWidget);
    expect(find.text('导入并删除原素材'), findsNothing);
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(imports.imported, ['/picked/book.cbz']);
    await closePage(tester);
  });

  testWidgets('桌面新建空白书库需确认，已有书库可直接打开', (tester) async {
    mockBookmarks();
    final selections = <String?>[];
    await showPage(
      tester,
      desktop: true,
      managedPath: '/books/current',
      switchLibrary: (path) async => selections.add(path),
    );
    final open = find.text('切换书库');
    final create = find.text('创建书库');
    expect(find.text('current\n/books/current'), findsOneWidget);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(selections, isEmpty);

    directories.selection = '/books/empty';
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text('新建空白书库？'), findsOneWidget);
    expect(selections, isEmpty);
    await tester.tap(find.text('留在当前书库'));
    await tester.pumpAndSettle();
    expect(selections, isEmpty);

    await tester.tap(create);
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建并切换'));
    await tester.pumpAndSettle();
    expect(selections, ['/books/empty']);

    directories.selection = '/books/other';
    directories.entries['/books/other'] = const [
      FileEntry(
        name: managedLibraryDatabaseName,
        path: '/books/other/$managedLibraryDatabaseName',
        type: FileEntryType.file,
      ),
    ];
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(selections, ['/books/empty']);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(selections, ['/books/empty', '/books/other']);
    expect(directories.pickerLocations, List.filled(5, '/books/current'));
    await tester.tap(find.text('切换到应用内书库'));
    await tester.pumpAndSettle();
    expect(selections, ['/books/empty', '/books/other', null]);
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets('导出后保留当前书库，确认打开才切换到生成的子目录', (tester) async {
    mockBookmarks();
    final selections = <String?>[];
    final migration = _Migration(db);
    late ProviderContainer container;
    await showPage(
      tester,
      desktop: true,
      managedPath: '/books/current',
      migration: migration,
      switchLibrary: (path) async {
        final operations = container.read(managedLibraryOperationsProvider);
        operations.beginSwitch();
        operations.endSwitch();
        selections.add(path);
      },
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(FilesPage)),
      listen: false,
    );
    final export = find.text('导出书库');
    directories.selection = '/books/destination';
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(find.textContaining('系统文件管理器中直接查看'), findsOneWidget);
    final nameField = find.byType(EditableText);
    expect(tester.widget<EditableText>(nameField).controller.text, '漫画书库');
    await tester.tap(find.text('选择导出位置'));
    await tester.pumpAndSettle();
    expect(find.text('已导出 3 本漫画'), findsOneWidget);
    expect(find.textContaining('应用内书库的数据'), findsOneWidget);
    expect(selections, isEmpty);
    await tester.tap(find.text('留在当前书库'));
    await tester.pumpAndSettle();
    expect(selections, isEmpty);

    await tester.tap(export);
    await tester.pumpAndSettle();
    const invalidName = '../其他书库';
    await tester.enterText(nameField, invalidName);
    await tester.pumpAndSettle();
    expect(
      find.text(validateManagedLibraryExportName(invalidName)!),
      findsOneWidget,
    );
    expect(
      tester.widget<UiButton>(find.widgetWithText(UiButton, '选择导出位置')).enabled,
      isFalse,
    );
    expect(migration.exportNames, ['漫画书库']);

    await tester.enterText(nameField, '  我的漫画  ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('包含隐私漫画'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择导出位置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开导出的书库'));
    await tester.pumpAndSettle();
    expect(migration.exportParents, [
      '/books/destination',
      '/books/destination',
    ]);
    expect(migration.includePrivateValues, [true, false]);
    expect(migration.exportNames, ['漫画书库', '我的漫画']);
    expect(selections, ['/books/destination/我的漫画']);
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });

  testWidgets('导出隐私漫画须通过本机已设密码验证', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await PrivacyPasswordStore(LocalStorage(prefs)).setPassword('test-pass');
    final migration = _Migration(db);
    directories.selection = '/books/destination';
    await showPage(tester, desktop: true, migration: migration);
    final export = find.text('导出书库');

    Future<void> requestExport() async {
      await tester.tap(export);
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择导出位置'));
      await tester.pumpAndSettle();
      expect(find.text('验证隐私密码'), findsOneWidget);
      expect(migration.exportParents, isEmpty);
    }

    await requestExport();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(migration.exportParents, isEmpty);

    await requestExport();
    await tester.enterText(find.byType(EditableText), 'test-pass');
    await tester.tap(find.text('验证'));
    await tester.pumpAndSettle();
    expect(find.text('已导出 3 本漫画'), findsOneWidget);
    expect(migration.includePrivateValues, [true]);
    await tester.tap(find.text('留在当前书库'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await closePage(tester);
  });
}

class _DirectoryPicker extends FileSystemServiceImpl {
  String? selection;
  List<String> importSelection = [];
  final entries = <String, List<FileEntry>>{};
  final pickerLocations = <String>[];

  @override
  Future<String?> pickDirectory() async => selection;

  @override
  Future<String?> pickDirectoryBeside(String directoryPath) {
    pickerLocations.add(directoryPath);
    return pickDirectory();
  }

  @override
  Future<List<String>> pickImportDirectories() async => importSelection;

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async => entries[path] ?? [];
}

class _RecordingDirectoryImport implements ManagedComicImport {
  final imported = <String>[];

  @override
  Future<int> importDirectory(
    String path, {
    bool deleteOriginal = false,
    Uint8List? accessBookmark,
  }) async {
    imported.add(path);
    return 1;
  }
}

class _Migration extends ManagedLibraryMigration {
  _Migration(AppDatabase db)
    : super(database: db, fileSystem: const FileSystemServiceImpl());

  final exportParents = <String>[];
  final exportNames = <String?>[];
  final includePrivateValues = <bool>[];

  @override
  Future<ManagedLibraryExportResult> exportTo(
    String parentPath, {
    bool includePrivate = false,
    String? libraryName,
  }) async {
    exportParents.add(parentPath);
    exportNames.add(libraryName);
    includePrivateValues.add(includePrivate);
    return ManagedLibraryExportResult(
      '$parentPath/${libraryName ?? '漫画书库-测试'}',
      3,
      fromBuiltIn: true,
    );
  }
}

class _Picker implements ArchiveImportService {
  List<String> selection = ['/picked/book.cbz'];
  bool fail = false;
  Uint8List? lastBookmark;
  int pickCount = 0;
  final imported = <String>[];

  @override
  Future<List<String>> pickArchives() async {
    pickCount++;
    return selection;
  }

  @override
  Future<ImportedArchive> importArchive(
    String path, {
    Uint8List? accessBookmark,
  }) async {
    imported.add(path);
    lastBookmark = accessBookmark;
    if (fail) throw const FormatException('没有可阅读的图片');
    return ImportedArchive(
      path: '/managed/imports/${path.split('/').last}',
      title: '直接打开',
      pageCount: 2,
      size: 20,
      modifiedAt: DateTime(2026),
    );
  }
}

class _Thumbnails implements ThumbnailService {
  @override
  Future<bool> generate(
    Comic comic,
    Chapter? firstChapter, {
    bool force = false,
  }) async => false;
  @override
  Future<bool> exists(int comicId) async => false;
  @override
  Future<String> pathFor(int comicId) async => '';
  @override
  Future<int> generateForLibrary(
    List<Comic> comics,
    Map<int, Chapter> firstChapters,
  ) async => 0;
  @override
  Future<void> clearAll() async {}
}
