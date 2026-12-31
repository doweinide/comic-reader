import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/theme/theme_provider.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_watch_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_content_row.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_grid_card.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/settings/presentation/providers/backup_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_store_provider.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_starter/features/characters/presentation/providers/character_providers.dart';
import 'package:flutter_starter/features/library/domain/ai_organization.dart';
import 'package:flutter_starter/features/library/presentation/providers/ai_organization_providers.dart';
import 'package:flutter_starter/shared/utils/image_header_size.dart';
import 'helpers/showcase_online.dart';
import 'helpers/image_region_decodes.dart';

const _export = bool.fromEnvironment('SHOWCASE');
const _art = 'test/fixtures/showcase';
const _line = '原本是複雜骨折的手';
const _mobile = Size(390, 844);
const _boundary = ValueKey('showcase-frame');

class _Devices extends DevicesController {
  @override
  DevicesState build() => const DevicesState(
    serviceRunning: true,
    paired: [
      Device(
        deviceId: 'phone',
        name: 'iPhone',
        platform: DevicePlatform.iOS,
        pairStatus: PairStatus.paired,
      ),
      Device(
        deviceId: 'pad',
        name: 'Android 平板',
        platform: DevicePlatform.android,
        pairStatus: PairStatus.paired,
      ),
    ],
    reachable: {'phone', 'pad'},
  );
}

class _Pages implements ReaderEngine, ComicSource {
  // Detail uses only the ten saved regions. No complete book is required.
  final poses = <int, Uint8List>{};
  final _covers = {
    for (var id = 1; id <= showcaseTitles.length; id++)
      '/demo/$id.cbz': File('$_art/$id.jpg').readAsBytesSync(),
  };
  final _page = File('$_art/page.jpg').readAsBytesSync();
  @override
  ComicSource sourceFor(String chapterPath) => this;
  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => [
    for (var i = 0; i < (chapterPath == '/demo/1.cbz' ? 848 : 24); i++)
      PageEntry(index: i, name: '$i.jpg'),
  ];
  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async =>
      chapterPath == '/demo/1.cbz'
      ? poses[pageIndex] ?? (pageIndex == 374 ? _page : _covers[chapterPath]!)
      : _covers[chapterPath]!;
  @override
  Future<void> dispose() async {}
}

// Only the explicit media build reads system fonts or writes frames.
Future<void> _fonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final entry in manifest) {
    // Forui labels otherwise use Inter without a CJK fallback in flutter_tester.
    if (entry['family'] == 'packages/forui/Inter') continue;
    final loader = FontLoader(entry['family']);
    for (final font in entry['fonts']) {
      loader.addFont(rootBundle.load(font['asset']));
    }
    await loader.load();
  }
  final bytes = File(
    Platform.environment['SHOWCASE_FONT'] ??
        '/System/Library/Fonts/STHeiti Light.ttc',
  ).readAsBytesSync();
  for (final family in [
    '.AppleSystemUIFont',
    'PingFang SC',
    'sans-serif',
    'packages/forui/Inter',
    'Roboto',
  ]) {
    await (FontLoader(
      family,
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }
}

Future<void> _settle(WidgetTester tester, {bool decoding = false}) async {
  // Native codecs and file reads finish outside the widget test clock.
  if (decoding) {
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 6)),
      );
    }
  }
  await tester.pumpAndSettle();
  final elapsed = Stopwatch()..start();
  while (imageCache.pendingImageCount > 0 &&
      elapsed.elapsed < const Duration(seconds: 5)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
    await tester.pump();
  }
  expect(imageCache.pendingImageCount, 0);
  await drainImageRegionDecodes(tester);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!_export) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundary),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/showcase/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
  expect(tester.takeException(), isNull);
}

Future<ProviderContainer> _open(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final dir = Directory.systemTemp.createTempSync('comic-showcase-');
  addTearDown(() => dir.deleteSync(recursive: true));
  SharedPreferences.setMockInitialValues({});
  final prefs = LocalStorage(await SharedPreferences.getInstance());
  for (final key in [
    LibraryStorageKeys.libraryGrouped,
    LibraryStorageKeys.pageColorIndexEnabled,
    LibraryStorageKeys.pageOcrIndexEnabled,
  ]) {
    await prefs.setBool(key, false);
  }
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final online = OnlineDatabase.inMemory();
  addTearDown(online.close);
  final container = ProviderContainer(
    overrides: [
      aiOrganizationClientFactoryProvider.overrideWithValue(
        (_) => ShowcaseSuggestions(),
      ),
      characterGroupsProvider.overrideWith(
        (_, comicId) => Stream.value(showcaseCharacters(comicId)),
      ),
      devicesControllerProvider.overrideWith(_Devices.new),
      onlineLibraryProvider.overrideWithValue(OnlineLibrary(online)),
      onlineSourceFactoryProvider.overrideWithValue(ShowcaseSource.new),
      onlineCoverProvider.overrideWith(
        (_, book) async => File('$_art/${book.id}.jpg').readAsBytesSync(),
      ),
      btClientProvider.overrideWithValue(
        (address) => ShowcaseDownloader(address, online),
      ),
      syncStorageBaseDirProvider.overrideWithValue(dir),
      managedStorageBaseDirProvider.overrideWithValue(dir),
      localStorageProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      readerEngineProvider.overrideWithValue(_Pages()),
      comicThumbnailProvider.overrideWith((ref, id) async {
        final file = File('$_art/$id.jpg');
        return (
          path: file.path,
          modified: file.lastModifiedSync(),
          size: file.lengthSync(),
        );
      }),
      libraryAutoRescanProvider.overrideWithValue(false),
      automaticBackupAutoStartProvider.overrideWith((_) async {}),
      syncServiceAutoStartProvider.overrideWith((_) async => false),
      syncSchedulerAutoStartProvider.overrideWith((_) async {}),
    ],
  );
  addTearDown(container.dispose);
  for (var id = 1; id <= showcaseTitles.length; id++) {
    final path = '/demo/$id.cbz';
    await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: showcaseTitles[id - 1],
            sortKey: '$id',
            sourcePath: path,
            favorite: Value([1, 4, 6].contains(id)),
          ),
        );
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: id,
            title: id == 1 ? '幻影之血' : '第一话',
            sortKey: '1',
            path: path,
            pageCount: Value(id == 1 ? 848 : 24),
            fileSize: Value(id == 1 ? 534662751 : 0),
          ),
        );
    final page = [374, 17, 0, 3, 20, 0, 7, 0][id - 1];
    if (page > 0) {
      await container
          .read(readingProgressRepositoryProvider)
          .saveProgress(
            ReadingProgress(
              comicId: id,
              chapterId: id,
              page: page,
              updatedAt: DateTime.utc(2026, 1, 10 - id),
            ),
          );
    }
  }
  final folders = container.read(collectionRepositoryProvider);
  for (final (name, id) in [('JOJO 收藏', 1), ('奇幻冒险', 4), ('经典刊物', 6)]) {
    final folder = (await folders.createCollection(name)).dataOrNull!;
    await folders.addComic(folder.id, id);
  }
  await tester.pumpWidget(
    RepaintBoundary(
      key: _boundary,
      child: UncontrolledProviderScope(
        container: container,
        child: const App(),
      ),
    ),
  );
  await _settle(tester);
  return container;
}

void main() {
  const mac = TargetPlatformVariant({TargetPlatform.macOS});
  if (_export) {
    TestWidgetsFlutterBinding.ensureInitialized();
    setUpAll(_fonts);
  }
  testWidgets('桌面切到窄屏后保留全书进度，保存新位置后两种布局都刷新', (tester) async {
    const desktop = Size(1720, 700);
    final c = await _open(tester, desktop);
    final card = find.byWidgetPredicate(
      (w) => w is ComicGridCard && w.item.comic.id == 1,
    );
    double? progress() =>
        tester.widget<ComicGridCard>(card).item.readingFraction;
    expect(progress(), closeTo(375 / 848, .001));
    await _capture(tester, 'shelf');
    tester.view.physicalSize = _mobile;
    await _settle(tester);
    expect(find.byKey(const ValueKey('mobile-tabs')), findsOneWidget);
    expect(progress(), closeTo(375 / 848, .001));
    await _capture(tester, 'mobile');
    await c
        .read(readingProgressRepositoryProvider)
        .saveProgress(ReadingProgress(comicId: 1, chapterId: 1, page: 591));
    await _settle(tester);
    expect(progress(), closeTo(592 / 848, .001));
    tester.view.physicalSize = desktop;
    await _settle(tester);
    expect(progress(), closeTo(592 / 848, .001));
    await unmountImagePreviews(tester);
  }, variant: mac);

  testWidgets('书架切换紧凑网格和列表，放大列表缩略图', (tester) async {
    await _open(tester, _mobile);
    final display = find.byKey(const ValueKey('shelf-display-options'));
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await _settle(tester, decoding: _export);
    }

    final card = find.byType(ComicGridCard).first;
    final original = tester.getSize(card).width;
    await tap(display);
    await tap(find.byKey(const ValueKey('shelf-layout-compact')));
    await tap(display);
    expect(tester.getSize(card).width, lessThan(original));
    await _capture(tester, 'shelf-compact');
    await tap(display);
    await tap(find.byKey(const ValueKey('shelf-layout-list')));
    await tap(display);
    expect(find.byType(ComicGridCard), findsNothing);
    await _capture(tester, 'shelf-list');
    await tap(display);
    final row = find.byType(ComicContentRow).first;
    final before = tester.getSize(row).height;
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byTooltip('放大缩略图'));
      await _settle(tester);
    }
    expect(tester.getSize(row).height, greaterThan(before));
    await _capture(tester, 'shelf-zoom');
    await tap(display);
    await _capture(tester, 'shelf-list-large');
    await unmountImagePreviews(tester);
  }, variant: mac);

  testWidgets('桌面漫画详情展示幻影之血的十个分镜选区', (tester) async {
    final c = await _open(tester, const Size(1860, 1024));
    await c
        .read(localStorageProvider)
        .setDouble(LibraryStorageKeys.detailChapterFraction, .28);
    final repo = c.read(bookmarkRepositoryProvider);
    final pages = c.read(readerEngineProvider) as _Pages;
    for (final (index, page) in [
      69,
      79,
      82,
      101,
      104,
      355,
      371,
      592,
      630,
      375,
    ].indexed) {
      final bytes = File('$_art/pose-$page.jpg').readAsBytesSync();
      pages.poses[page - 1] = bytes;
      final size = readImageHeaderSize(bytes)!;
      final result = await repo.save(
        Bookmark(
          id: 0,
          comicId: 1,
          chapterId: 1,
          page: page - 1,
          entryId: '$page'.padLeft(32, '0'),
          createdAt: DateTime.utc(2026, 12, 1, 0, index),
          updatedAt: DateTime.utc(2026, 12, 1, 0, index),
          coverCrop: BookmarkCoverCrop(
            left: 0,
            top: 0,
            width: 1,
            height: 1,
            aspectRatio: size.width / size.height,
          ),
        ),
      );
      expect(result.isSuccess, isTrue);
    }
    c.read(goRouterProvider).push<void>(AppRoutes.comicDetailPath(1));
    await _settle(tester, decoding: true);
    expect(find.text('书签'), findsWidgets);
    expect(find.text('10'), findsWidgets);
    await _capture(tester, 'detail');
    await unmountImagePreviews(tester);
  }, variant: mac);

  testWidgets('窄屏搜索已索引的台词，命中页优先于续读位置，返回仍保留关键词', (tester) async {
    final c = await _open(tester, _mobile);
    final db = c.read(appDatabaseProvider);
    await db.customStatement(
      'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
      [1, '/demo/1.cbz', 'sha256-file:${'a' * 64}'],
    );
    final store = PageOcrStore(db);
    final chapter = (await store.pendingChaptersAfter(0)).single;
    await store.beginChapter(chapter, 848);
    await store.savePage(chapter, 374, _line);
    await c
        .read(readingProgressRepositoryProvider)
        .saveProgress(ReadingProgress(comicId: 1, chapterId: 1, page: 370));
    await tester.tap(find.byKey(const ValueKey('shelf-open-search')));
    await _settle(tester);
    await tester.enterText(find.byType(EditableText), '骨折');
    await _settle(tester);
    expect(find.text(_line), findsOneWidget);
    await _capture(tester, 'search');
    await tester.tap(find.text(_line));
    await _settle(tester, decoding: true);
    final session = c.read(readerControllerProvider);
    expect(session.currentChapter?.id, 1);
    expect(session.pageIndex, 374);
    await _capture(tester, 'reader');
    c.read(goRouterProvider).pop();
    await _settle(tester);
    expect(find.text(_line), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '骨折',
    );
    await unmountImagePreviews(tester);
  }, variant: mac);

  testWidgets('深色书签瀑布流同页两处选区独立，删除一条仍显示另一条', (tester) async {
    final c = await _open(tester, _mobile);
    c.read(themeModeProvider.notifier).setThemeMode(ThemeMode.dark);
    final repo = c.read(bookmarkRepositoryProvider);
    for (final (index, id) in [4, 5, 6, 2, 1, 1].indexed) {
      final top = [.15, .1, .3, .25, .425, .01][index];
      final height = [.68, .7, .55, .52, .51, .40][index];
      final saved = await repo.save(
        Bookmark(
          id: 0,
          comicId: id,
          chapterId: id,
          page: id == 1 ? 374 : id * 2,
          entryId: '${index + 1}'.padLeft(32, '0'),
          note: [
            '阁楼里的橘猫',
            '飞过云层',
            '红衣飞行员',
            '追上来的巨龙',
            '乔纳森的姿势',
            '原本是複雜骨折的手',
          ][index],
          coverCrop: BookmarkCoverCrop(
            left: 0,
            top: top,
            width: 1,
            height: height,
            aspectRatio: (id == 1 ? 2 / 3 : .75) / height,
          ),
        ),
      );
      expect(saved.isSuccess, isTrue);
    }
    c.read(goRouterProvider).go(AppRoutes.bookmarks);
    await _settle(tester, decoding: _export);
    expect(find.text('乔纳森的姿势'), findsOneWidget);
    expect(find.text(_line), findsOneWidget);
    await _capture(tester, 'bookmarks');
    final display = find.byKey(const ValueKey('bookmark-display-options'));
    await tester.tap(display);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('bookmark-layout-grid')));
    await _settle(tester);
    await tester.tap(find.byTooltip('缩小缩略图'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('bookmark-fit-width-toggle')));
    await _settle(tester);
    await tester.tap(display);
    await _settle(tester, decoding: _export);
    await _capture(tester, 'bookmark-grid');
    await repo.remove(1, 1, 374, entryId: '5'.padLeft(32, '0'));
    await _settle(tester);
    expect(find.text('乔纳森的姿势'), findsNothing);
    expect(find.text(_line), findsOneWidget);
    expect((await repo.getAllAt(1, 1, 374)).dataOrNull!.single.note, _line);
    await unmountImagePreviews(tester);
  }, variant: mac);
  testWidgets('桌面右键框选原页并保存独立书签', (tester) async {
    final c = await _open(tester, const Size(1024, 900));
    c
        .read(goRouterProvider)
        .push<void>(AppRoutes.readerPath(1), extra: (chapterId: 1, page: 374));
    await _settle(tester, decoding: true);
    expect(c.read(readerControllerProvider).pageIndex, 374);
    await _capture(tester, 'desktop');
    final gesture = await tester.startGesture(
      const Offset(239, 382),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    if (_export) {
      for (var i = 1; i <= 12; i++) {
        final t = Curves.easeInOut.transform(i / 13);
        await gesture.moveTo(Offset(239 + 559 * t, 382 + 462 * t));
        await tester.pump(const Duration(milliseconds: 80));
        await _capture(tester, 'drag-$i');
      }
    }
    await gesture.moveTo(const Offset(798, 844));
    await tester.pump();
    await _capture(tester, 'selection');
    await gesture.up();
    await _settle(tester, decoding: true);
    expect(find.text('保存书签'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('bookmark-note')),
      '乔纳森 · 波纹',
    );
    await _settle(tester);
    await _capture(tester, 'editor');
    await tester.tap(find.text('保存书签'));
    await _settle(tester, decoding: true);
    final mark = (await c.read(bookmarkRepositoryProvider).getAllAt(1, 1, 374))
        .dataOrNull!
        .single;
    expect(mark.note, '乔纳森 · 波纹');
    expect(mark.coverCrop!.top, closeTo(.425, .02));
    expect(mark.coverCrop!.width, closeTo(.932, .02));
    tester.view.physicalSize = const Size(1200, 900);
    await c
        .read(readerControllerProvider.notifier)
        .updateConfig(const ReaderConfig(mode: ReaderMode.doublePage));
    await _settle(tester, decoding: true);
    await _capture(tester, 'spread');
    await unmountImagePreviews(tester);
  }, variant: mac);

  testWidgets('从演示漫画的真实像素建立色板，按蓝色定位原页', (tester) async {
    final c = await _open(tester, _mobile);
    final db = c.read(appDatabaseProvider);
    final store = c.read(pageColorIndexStoreProvider);
    for (var id = 1; id <= showcaseTitles.length; id++) {
      await db.customStatement(
        'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
        [id, '/demo/$id.cbz', 'sha256-file:${'$id' * 64}'],
      );
    }
    final source = c.read(readerEngineProvider).sourceFor('/demo/1.cbz');
    for (final chapter in await store.chaptersAfter(0)) {
      final page = chapter.id == 1 ? 374 : 0;
      final bytes = await source.readPage(chapter.path, page);
      final palette = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 96);
        final image = (await codec.getNextFrame()).image;
        final pixels = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        image.dispose();
        codec.dispose();
        return BookmarkImagePalette.fromRgba(pixels!.buffer.asUint8List());
      });
      await store.savePages(chapter, {page: palette});
    }
    const blue = 0xc8ecf4;
    final hits = await store.search(blue);
    expect(hits.any((h) => h.comicId == 1 && h.page == 374), isTrue);
    final router = c.read(goRouterProvider);
    router.go(AppRoutes.pageSearchPath(rgb: blue));
    await _settle(tester, decoding: true);
    expect(find.byTooltip('图片颜色 #C8ECF4'), findsOneWidget);
    await _capture(tester, 'blue');
    await tester.tap(find.byKey(const ValueKey('bookmark-image-color-filter')));
    await _settle(tester);
    await _capture(tester, 'picker');
    await unmountImagePreviews(tester);
  }, variant: mac);

  testWidgets('在线聚合搜索可从首个来源进入目录并加入追更', (tester) async {
    final c = await _open(tester, const Size(480, 844));
    final router = c.read(goRouterProvider)..go(AppRoutes.online);
    await _settle(tester);
    await tester.enterText(find.byType(EditableText), '幻影');
    await tester.tap(find.text('搜索'));
    await _settle(tester, decoding: true);
    await _capture(tester, 'online');
    await tester.tap(find.text('幻影之血').first);
    await _settle(tester, decoding: true);
    await tester.tap(find.text('加入追更'));
    await _settle(tester, decoding: true);
    expect(find.text('已追更'), findsOneWidget);
    await _capture(tester, 'chapters');
    await tester.tap(find.text('批量下载'));
    await _settle(tester);
    await tester.tap(find.text('第 1 话　石鬼面'));
    await tester.tap(find.text('第 2 话　宿命的相遇'));
    await _settle(tester);
    await _capture(tester, 'download');
    router.go(AppRoutes.onlineSources);
    await _settle(tester);
    await tester.tap(find.text('添加来源'));
    await _settle(tester);
    await tester.tap(find.text('Komga'));
    await _settle(tester);
    await _capture(tester, 'sources');
    await unmountImagePreviews(tester);
  }, variant: mac);

  testWidgets('角色相册可显示人工归组，AI 分组先展示建议再写入', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final c = await _open(tester, _mobile);
    final router = c.read(goRouterProvider)
      ..go(AppRoutes.comicCharactersPath(1));
    await _settle(tester, decoding: true);
    expect(find.text('乔纳森'), findsOneWidget);
    await _capture(tester, 'album');
    await c
        .read(aiApiSettingsStoreProvider)
        .save(AiApiConfig.fromInput('https://demo.invalid/v1', 'demo', ''));
    router.go(AppRoutes.aiOrganization);
    await _settle(tester);
    await tester.tap(find.text('生成预览'));
    await _settle(tester);
    expect(find.text('应用建议'), findsOneWidget);
    await _capture(tester, 'organize');
    await unmountImagePreviews(tester);
  }, variant: mac);

  testWidgets('同步中心显示演示设备，返回设置后书架保留本机数据', (tester) async {
    final c = await _open(tester, _mobile);
    final router = c.read(goRouterProvider);
    router.go(AppRoutes.sync);
    await _settle(tester);
    expect(find.text('2 台在线设备'), findsOneWidget);
    await _capture(tester, 'sync');
    await tester.tap(find.byKey(const ValueKey('sync-mobile-options')));
    await _settle(tester);
    await _capture(tester, 'sync-options');
    await tester.tap(find.byKey(const ValueKey('sync-mobile-options-close')));
    await _settle(tester);
    router.go(AppRoutes.readingSettings);
    await _settle(tester);
    await _capture(tester, 'settings');
    router.go(AppRoutes.library);
    await _settle(tester);
    expect(find.text('幻影之血'), findsWidgets);
    await unmountImagePreviews(tester);
  }, variant: mac);

  testWidgets('模拟下载器搜索并选取图片卷，首张就绪才显示边下边读', (tester) async {
    final c = await _open(tester, const Size(480, 844));
    c.read(goRouterProvider).go(AppRoutes.onlineBt);
    Future<void> pump() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 70));
      }
    }

    Future<void> tap(String label) async {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await pump();
    }

    await pump();
    final fields = find.byType(EditableText);
    await tester.enterText(fields.first, 'https://demo.invalid');
    await tester.enterText(fields.at(1), 'reader');
    await tester.enterText(fields.last, 'demo');
    await pump();
    await tap('连接下载器');
    await tap('搜索索引');
    await tester.enterText(fields, '幻影之血');
    await pump();
    await tap('搜索');
    await _capture(tester, 'bt-search');
    await tap('选卷');
    await tap('第 01 卷');
    await _capture(tester, 'bt-select');
    await tap('下载所选 1 卷 · 32.0 MB');
    expect(find.text('边下边读'), findsOneWidget);
    expect(find.text('导入并阅读'), findsNothing);
    await _capture(tester, 'bt-task');
    await unmountImagePreviews(tester);
  }, variant: mac);
}
