import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/router/reader_navigation.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/repositories/bookmark_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/pages/comic_detail_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_bookmarks.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_detail_columns.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_detail_heading.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';

import '../../helpers/image_region_decodes.dart';
import '../../helpers/forui_test_app.dart';
import '../../helpers/reader_bookmark_cover.dart';

/// Real storage projection and detail-page navigation for saved bookmarks.
void main() {
  late AppDatabase db;
  late BookmarkRepositoryImpl bookmarkRepo;
  late Comic comic;
  late Chapter chapter;
  late _Source source;
  Object? capturedExtra;
  String? capturedPath;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final local = LibraryLocalDataSource(db);
    final comicRepo = ComicRepositoryImpl(local);
    final chapterRepo = ChapterRepositoryImpl(local);
    bookmarkRepo = BookmarkRepositoryImpl(BookmarkLocalStore(db));
    source = _Source();
    comic = (await comicRepo.saveComic(
      const Comic(
        id: 0,
        title: '书签测试漫画',
        sortKey: '书签测试漫画',
        sourcePath: '/root/bookmarks',
      ),
    )).dataOrNull!;
    chapter = (await chapterRepo.saveChapter(
      Chapter(
        id: 0,
        comicId: comic.id,
        title: '第1话',
        path: '/root/bookmarks/chapter1',
        sortKey: 'c1',
        pageCount: 100,
      ),
    )).dataOrNull!;
  });

  tearDown(() async => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.pump();
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    bool resetPreferences = true,
    bool desktopShell = false,
  }) async {
    if (resetPreferences) SharedPreferences.setMockInitialValues({});
    capturedExtra = null;
    capturedPath = null;
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) {
            final detail = ComicDetailPage(comicId: comic.id);
            return desktopShell
                ? AppNavigationScope(
                    layout: AppNavigationLayout.desktop,
                    child: detail,
                  )
                : detail;
          },
        ),
        GoRoute(
          path: '/reader/:comicId',
          builder: (context, state) {
            capturedPath = state.uri.path;
            final extra = state.extra;
            capturedExtra = extra is ReaderCoverEntry ? extra.bookmark : extra;
            return const Scaffold(body: Text('reader-mock'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          bookmarkRepositoryProvider.overrideWithValue(bookmarkRepo),
          readerEngineProvider.overrideWithValue(_Engine(source)),
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
        ],
        child: MaterialApp.router(
          builder: withForuiTheme,
          routerConfig: router,
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> teardownPage(WidgetTester tester) async {
    await unmountImagePreviews(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> pumpMasonry(WidgetTester tester, {double textScale = 1}) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bookmarkRepositoryProvider.overrideWithValue(bookmarkRepo),
          readerEngineProvider.overrideWithValue(_Engine(source)),
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => withForuiTheme(
            context,
            MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: LayoutBuilder(
              builder: (context, constraints) => CustomScrollView(
                slivers: [
                  ComicBookmarksSliver(
                    comicId: comic.id,
                    chapters: [chapter],
                    viewportWidth: constraints.maxWidth,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> addCover(int page, double aspect, {String? note}) async {
    await bookmarkRepo.save(
      Bookmark(
        id: page + 100,
        comicId: comic.id,
        chapterId: chapter.id,
        page: page,
        note: note,
        updatedAt: DateTime(2026, 1, 1).subtract(Duration(minutes: page)),
        coverCrop: BookmarkCoverCrop(
          left: 0,
          top: 0,
          width: 1,
          height: 1,
          aspectRatio: aspect,
        ),
      ),
    );
  }

  Future<void> showBookmarks(WidgetTester tester) async {
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
  }

  Future<void> addLegacy(int page) => db.comicFavoritePageDao.addPage(
    comicId: comic.id,
    chapterId: chapter.id,
    page: page,
  );

  Finder iconButton(IconData icon) => find.byWidgetPredicate(
    (widget) =>
        widget is UiIconButton &&
        widget.icon is Icon &&
        (widget.icon as Icon).icon == icon,
  );

  final cropViewport = find.byKey(
    const ValueKey('image-region-picker-viewport'),
  );
  final saveBookmark = find.text('保存书签');

  Future<void> resizeCover(WidgetTester tester) async {
    expect(cropViewport, findsOneWidget);
    // 直接拖到目标点，避免在边缘停留时触发跨页扩选。
    final bounds = tester.getRect(cropViewport);
    await tester.dragFrom(
      bounds.topLeft,
      Offset(bounds.width * .2, bounds.height * .25),
    );
    await tester.pump();
    await tester.dragFrom(
      bounds.bottomRight,
      Offset(-bounds.width * .25, -bounds.height * .15),
    );
    await tester.pump();
  }

  Finder bookmarkHeading(int count) => find.byWidgetPredicate(
    (widget) =>
        widget is ComicDetailHeading &&
        widget.label == '书签' &&
        widget.count == count,
  );

  testWidgets('详情主标题仅收起已标为标签的两端内容，目录保留完整书名', (tester) async {
    const original = '[作者] 夏日【上】 [译本]';
    await db.customStatement('UPDATE comics SET title=? WHERE id=?', [
      original,
      comic.id,
    ]);
    await db.customStatement('UPDATE chapters SET title=? WHERE id=?', [
      original,
      chapter.id,
    ]);
    await db.customStatement(
      "INSERT INTO tags(name) VALUES ('作者'),('上'),('译本')",
    );
    await db.customStatement(
      'INSERT INTO comic_tags(comic_id,tag_id) SELECT ?,id FROM tags',
      [comic.id],
    );
    try {
      await pumpPage(tester, desktopShell: true);
      expect(find.text('夏日【上】'), findsOneWidget);
      expect(find.byTooltip(original), findsOneWidget);
      expect(find.text(original), findsOneWidget);
      expect(find.textContaining('# 作者'), findsOneWidget);
      expect(find.textContaining('# 译本'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('章节名称')).dx,
        closeTo(tester.getTopLeft(find.text(original)).dx, 1),
      );
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text('复制书名'), findsOneWidget);
      expect(find.text('管理标签'), findsOneWidget);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('桌面壳内省略重复页头，单章显示页码和本章进度', (tester) async {
    await LibraryLocalDataSource(db).saveProgress(
      ReadingProgress(comicId: comic.id, chapterId: chapter.id, page: 57),
    );
    try {
      await pumpPage(tester, desktopShell: true);
      expect(find.byType(AppPageHeader), findsNothing);
      expect(find.text('已读至  58 / 100 页'), findsOneWidget);
      expect(find.text('继续阅读'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .58,
      );
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('详情封面对齐页头和目录，窄窗口把操作移到封面下方', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.reset);
    try {
      await pumpPage(tester);
      final cover = find.byType(ComicCover).first;
      final actions = find.text('角色相册');
      final left = tester.getTopLeft(cover).dx;
      expect(tester.getTopLeft(find.text('漫画详情')).dx, closeTo(left, 1));
      expect(tester.getTopLeft(find.text('章节目录')).dx, closeTo(left, 1));
      expect(
        find.byKey(const ValueKey("comic-detail-split-handle")),
        findsNothing,
      );
      expect(
        tester.getRect(find.byType(AppContentRow)).right,
        closeTo(1200 - left, 1),
      );
      expect(find.text('升序'), findsNothing);
      expect(find.text(comic.sourcePath), findsNothing);
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看文件路径'));
      await tester.pumpAndSettle();
      expect(find.text(comic.sourcePath), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(actions).dx,
        greaterThan(tester.getTopRight(cover).dx),
      );

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(actions).dy,
        greaterThan(tester.getBottomLeft(cover).dy),
      );
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('章节名称'), findsNothing);
      expect(
        tester.getCenter(find.byTooltip('更多操作')).dy,
        closeTo(tester.getCenter(find.byTooltip('角色相册')).dy, 1),
      );
      tester.view.physicalSize = const Size(320, 700);
      await tester.pumpAndSettle();
      expect(find.byTooltip('搜本书台词'), findsOneWidget);
      expect(find.byTooltip('角色相册'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('单章手机详情按行预览，展开后点击缩略图直达物理页', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await db.customStatement('UPDATE chapters SET title=? WHERE id=?', [
      comic.title,
      chapter.id,
    ]);
    await LibraryLocalDataSource(db).saveProgress(
      ReadingProgress(comicId: comic.id, chapterId: chapter.id, page: 26),
    );
    try {
      await pumpPage(tester);
      expect(find.text(comic.title), findsOneWidget);
      expect(find.text('章节目录'), findsNothing);
      expect(find.text('已读至  27 / 100 页'), findsOneWidget);
      expect(find.text('从头阅读'), findsOneWidget);
      expect(find.text('第 8 页'), findsOneWidget);
      expect(find.text('第 9 页'), findsNothing);
      expect(
        source.readPages.toSet(),
        unorderedEquals(List.generate(8, (i) => i)),
      );
      await tester.tap(find.text('展开全部'));
      await tester.pumpAndSettle();
      expect(find.text('第 9 页'), findsOneWidget);
      expect(source.readPages, isNot(contains(99)));
      await tester.tap(find.text('收起'));
      await tester.pumpAndSettle();
      expect(find.text('第 9 页'), findsNothing);
      await tester.tap(find.text('第 3 页'));
      await tester.pumpAndSettle();
      expect(capturedPath, '/reader/${comic.id}');
      final entry = capturedExtra;
      expect(entry is ReaderSearchEntry ? entry.location : entry, (
        chapterId: chapter.id,
        page: 2,
      ));
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('手机详情有书签时只预览一行，私密书保留目录且不展示背景和预览', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await addCover(6, 1);
    try {
      await pumpPage(tester);
      expect(find.text('第 4 页'), findsOneWidget);
      expect(find.text('第 5 页'), findsNothing);
      expect(bookmarkHeading(1), findsOneWidget);
      expect(find.byType(ComicCoverBackdrop), findsOneWidget);
      await LibraryLocalDataSource(db).setComicPrivate(comic.id, true);
      await settle(tester);
      expect(find.byType(ComicCoverBackdrop), findsNothing);
      expect(find.text('页面预览'), findsNothing);
      expect(find.text('章节目录'), findsOneWidget);
      expect(find.byTooltip('搜本书台词'), findsNothing);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('窄屏大字长书名时工具仍在同一行，收藏和更多操作可用', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 900);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await db.customStatement('UPDATE comics SET title=? WHERE id=?', [
      '夜航日记与最后一班列车的夏日冒险' * 5,
      comic.id,
    ]);
    try {
      await pumpPage(tester);
      final y = tester.getCenter(find.byTooltip('收藏')).dy;
      for (final label in ['搜本书台词', '角色相册', '更多操作']) {
        expect(tester.getCenter(find.byTooltip(label)).dy, closeTo(y, 1));
      }
      expect(tester.getTopLeft(find.text('开始阅读')).dy, greaterThan(y));
      await tester.tap(find.byTooltip('收藏'));
      await settle(tester);
      expect(find.byTooltip('已收藏'), findsOneWidget);
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text('管理标签'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('详情只搜本书台词、保留原文高亮，滚动追加后定位原页并返回详情', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await db.customStatement(
      "INSERT INTO comics(id,title,sort_key,source_path) VALUES(99,'另一本','Z','/other')",
    );
    await db.customStatement(
      "INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count) VALUES(99,99,'外传','/other/c.cbz','Z',1)",
    );
    await db.customStatement(
      "INSERT INTO file_references(chapter_id,path) VALUES(99,'/other/c.cbz')",
    );
    final store = PageOcrStore(db);
    for (final id in [chapter.id, 99]) {
      await db.customStatement(
        'UPDATE file_references SET file_hash=? WHERE chapter_id=?',
        ['sha256-file:${'a' * 64}', id],
      );
      final edition = (await store.pendingChaptersAfter(id - 1)).first;
      final count = id == chapter.id ? 6 : 1;
      await store.beginChapter(edition, count);
      for (var i = 0; i < count; i++) {
        await store.savePage(
          edition,
          i,
          id == chapter.id ? '第${i + 1}句臺詞' : '另一本的臺詞',
        );
      }
    }
    // The next OCR release has begun refreshing this book. Its old documents
    // are still searchable before a single page has completed the new pass.
    final oldVersion = PageOcrStore.algorithm - 1;
    await db.customStatement(
      'UPDATE page_ocr_chapters SET algorithm=? WHERE chapter_id=?',
      [oldVersion, chapter.id],
    );
    await db.customStatement(
      "UPDATE page_ocr_pages SET document=json_set(document,'\$.algorithm',?) WHERE chapter_id=?",
      [oldVersion, chapter.id],
    );
    final edition = (await store.pendingChaptersAfter(0)).single;
    await store.beginChapter(edition, 6);
    try {
      await pumpPage(tester);
      await tester.tap(find.text('搜台词'));
      await tester.pumpAndSettle();
      expect(find.text('本版已处理 0 / 6 页'), findsOneWidget);
      final input = find.byKey(const ValueKey('comic-dialogue-search-field'));
      await tester.enterText(input, '星空');
      await tester.pumpAndSettle();
      expect(find.text('本书已识别的页面中没有匹配的台词'), findsOneWidget);
      await tester.enterText(input, '台词');
      await tester.pumpAndSettle();
      final row = find.widgetWithText(AppContentRow, '第1句臺詞');
      double thumbnailWidth() => tester
          .getSize(find.byWidget(tester.widget<AppContentRow>(row).leading!))
          .width;
      final beforeZoom = thumbnailWidth();
      final platform = Theme.of(tester.element(input)).platform;
      final modifier = platform == TargetPlatform.macOS
          ? LogicalKeyboardKey.altLeft
          : LogicalKeyboardKey.controlLeft;
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      expect(thumbnailWidth(), lessThan(beforeZoom));
      final subtitle = tester.widget<Text>(find.text('第1句臺詞'));
      final snippet = subtitle.textSpan! as TextSpan;
      final matched = snippet.children!.whereType<TextSpan>().singleWhere(
        (span) => span.text == '臺詞',
      );
      expect(matched.style!.backgroundColor, isNotNull);
      final display = find.byKey(const ValueKey('page-ocr-display-options'));
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('page-ocr-layout-list')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('page-ocr-layout-masonry')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('page-ocr-layout-grid')));
      await tester.pumpAndSettle();
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(find.text('显示更多台词'), findsNothing);
      final position = Scrollable.of(
        tester.element(find.text('第1句臺詞')),
      ).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('另一本的臺詞'), findsNothing);
      final last = find.text('第1话 · 第 6 页');
      await tester.ensureVisible(last);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(capturedPath, '/reader/${comic.id}');
      expect((capturedExtra as ReaderSearchEntry).location, (
        chapterId: chapter.id,
        page: 5,
      ));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('搜台词'), findsOneWidget);
      expect(input, findsNothing);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('未识别的书显示识别状态，私有书隐藏搜索入口', (tester) async {
    try {
      await pumpPage(tester);
      await tester.tap(find.text('搜本书台词'));
      await tester.pumpAndSettle();
      expect(find.text('本书尚无文字识别记录'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('comic-dialogue-search-field')),
        '晴天',
      );
      await tester.pumpAndSettle();
      expect(find.text('本书尚无文字识别记录'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      await LibraryLocalDataSource(db).setComicPrivate(comic.id, true);
      await settle(tester);
      expect(find.text('搜本书台词'), findsNothing);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('章节倒序保留章节号和阅读进度，点击跳到对应章节', (tester) async {
    final local = LibraryLocalDataSource(db);
    final second = (await ChapterRepositoryImpl(local).saveChapter(
      Chapter(
        id: 0,
        comicId: comic.id,
        title: '第2话',
        path: '/root/bookmarks/chapter2',
        sortKey: 'c2',
        pageCount: 12,
      ),
    )).dataOrNull!;
    await local.saveProgress(
      ReadingProgress(comicId: comic.id, chapterId: second.id, page: 5),
    );
    try {
      await pumpPage(tester);
      Finder row(String title) => find.ancestor(
        of: find.text(title),
        matching: find.byType(AppContentRow),
      );
      expect(find.text('第 2 章  ·  6 / 12 页'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .5,
      );
      final current = row(second.title);
      expect(tester.widget<AppContentRow>(current).ordinal, 2);
      expect(tester.widget<AppContentRow>(current).selected, isTrue);
      expect(
        find.descendant(of: current, matching: find.text('12 页')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: current, matching: find.text('读到第 6 页')),
        findsOneWidget,
      );
      await tester.tap(find.text('升序'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(current).dy,
        lessThan(tester.getTopLeft(row(chapter.title)).dy),
      );
      expect(tester.widget<AppContentRow>(current).ordinal, 2);
      await tester.tap(current);
      await tester.pumpAndSettle();
      expect(capturedExtra, (chapterId: second.id, page: 0));
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('详情书签的显示设置切换布局并实时放大，重开后保留', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.reset);
    await addCover(0, 1);
    await addCover(1, .6);
    final options = find.byKey(
      const ValueKey('comic-detail-bookmarks-display-options'),
    );
    final gridOption = find.byKey(
      const ValueKey('comic-detail-bookmarks-layout-grid'),
    );
    final first = find.byKey(
      ValueKey<BookmarkIdentity>((comic.id, chapter.id, 0, null)),
    );
    try {
      await pumpPage(tester);
      await tester.ensureVisible(options);
      expect(find.byType(BookmarkMasonry), findsOneWidget);
      await tester.tap(options);
      await tester.pumpAndSettle();
      await tester.tap(gridOption);
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkGrid), findsOneWidget);

      final before = tester.getSize(first).width;
      await tester.tap(find.byTooltip('放大缩略图'));
      await tester.pumpAndSettle();
      expect(tester.getSize(first).width, greaterThan(before));
      final stored = LocalStorage(await SharedPreferences.getInstance());
      expect(stored.getString(LibraryStorageKeys.detailBookmarkLayout), 'grid');
      expect(
        stored.getDouble(LibraryStorageKeys.detailBookmarkThumbnailScale),
        1.25,
      );
      expect(
        stored.getString(LibraryStorageKeys.bookmarkOverviewLayout),
        isNull,
      );

      await teardownPage(tester);
      await pumpPage(tester, resetPreferences: false);
      final grid = tester.widget<BookmarkGrid>(find.byType(BookmarkGrid));
      expect(grid.thumbnailScale, 1.25);
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('详情缩小书签后可让瀑布流和网格填满宽度，末行沿用列宽', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 900);
    addTearDown(tester.view.reset);
    for (var page = 0; page < 6; page++) {
      await addCover(page, 1);
    }
    final options = find.byKey(
      const ValueKey('comic-detail-bookmarks-display-options'),
    );
    final toggle = find.byKey(
      const ValueKey('comic-detail-bookmarks-fit-width-toggle'),
    );
    Rect card(int page) => tester.getRect(
      find.byKey(
        ValueKey<BookmarkIdentity>((comic.id, chapter.id, page, null)),
      ),
    );
    void expectFilled() {
      expect(card(4).top, closeTo(card(0).top, .01));
      expect(card(4).right, closeTo(tester.getRect(options).right, .01));
      expect(card(1).left - card(0).right, closeTo(12, .01));
      expect(card(5).left, closeTo(card(0).left, .01));
      expect(card(5).width, closeTo(card(0).width, .01));
    }

    try {
      await pumpPage(tester);
      await tester.ensureVisible(options);
      await tester.tap(options);
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('缩小缩略图'));
        await tester.pumpAndSettle();
      }
      final fixedWidth = card(0).width;
      expect(tester.getRect(options).right - card(4).right, greaterThan(20));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expectFilled();

      await tester.tap(
        find.byKey(const ValueKey('comic-detail-bookmarks-layout-grid')),
      );
      await tester.pumpAndSettle();
      expectFilled();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(card(0).width, closeTo(fixedWidth, .01));

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await teardownPage(tester);
      tester.view.physicalSize = const Size(620, 900);
      await pumpPage(tester, resetPreferences: false);
      expectFilled();
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('桌面章节与书签可拖动调整比例，缩放和重开后保持', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.reset);
    await addCover(0, 1);
    final handle = find.byKey(const ValueKey('comic-detail-split-handle'));
    final regions = find.descendant(
      of: handle,
      matching: find.byWidgetPredicate((widget) => widget is FResizableRegion),
    );
    double splitX() => tester.getRect(regions.first).right;
    double splitFraction() =>
        tester.getSize(regions.first).width / tester.getSize(handle).width;
    void expectAligned() {
      expect(
        tester.getCenter(find.text('章节目录')).dy,
        tester.getCenter(find.text('书签')).dy,
      );
      if (find.text('章节名称').evaluate().isEmpty) {
        final first = find.byKey(
          ValueKey<BookmarkIdentity>((comic.id, chapter.id, 0, null)),
        );
        expect(
          tester.getTopLeft(find.byType(AppContentRow).first).dy,
          closeTo(tester.getTopLeft(first).dy, .01),
        );
      }
      expect(
        tester.getTopLeft(find.text('书签')).dx,
        closeTo(splitX() + 10, 1.2),
      );
      final columns = tester.renderObject<RenderSliver>(
        find
            .descendant(
              of: find.byType(ComicDetailColumns),
              matching: find.byType(BookmarkColumnGroup),
            )
            .first,
      );
      final visibleBounds = MatrixUtils.transformRect(
        columns.getTransformTo(null),
        columns.paintBounds,
      );
      expect(tester.getCenter(handle).dy, closeTo(visibleBounds.center.dy, .1));
    }

    try {
      await pumpPage(tester);
      expect(handle, findsOneWidget);
      expectAligned();
      final initial = splitFraction();
      final header = find.byType(AppPageHeader);
      final initialHeader = tester.widget<AppPageHeader>(header);
      await tester.dragFrom(
        Offset(splitX(), tester.getCenter(handle).dy),
        const Offset(-160, 0),
      );
      await tester.pump();
      expect(splitFraction(), lessThan(initial - .1));
      expect(tester.widget<AppPageHeader>(header), same(initialHeader));
      expectAligned();
      final changed = splitFraction();
      await tester.pump(const Duration(milliseconds: 400));

      final separator = find.descendant(
        of: handle,
        matching: find.byType(FResizable),
      );
      final separatorState = tester.state(separator);
      for (final size in [
        const Size(1190, 840),
        const Size(1201, 880),
        const Size(900, 900),
        const Size(950, 870),
      ]) {
        tester.view.physicalSize = size;
        await tester.pump(const Duration(milliseconds: 12));
        expect(tester.state(separator), same(separatorState));
        expect(splitFraction(), closeTo(changed, .002));
        expectAligned();
      }
      tester.view.physicalSize = const Size(500, 900);
      await tester.pumpAndSettle();
      expect(handle, findsNothing);
      tester.view.physicalSize = const Size(1200, 900);
      await tester.pumpAndSettle();
      expect(splitFraction(), closeTo(changed, .002));
      expectAligned();

      await teardownPage(tester);
      await pumpPage(tester, resetPreferences: false);
      expect(splitFraction(), closeTo(changed, .002));
      expectAligned();
      final detector = find.descendant(
        of: handle,
        matching: find.byType(FocusableActionDetector),
      );
      final gesture = find
          .descendant(of: detector, matching: find.byType(GestureDetector))
          .last;
      Focus.of(tester.element(gesture)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(splitFraction(), greaterThan(changed));
      expectAligned();
      final keyboardFraction = splitFraction();
      // 不等待防抖计时，立即卸载再进入，也要保留最后一次调整。
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPage(tester, resetPreferences: false);
      expect(splitFraction(), closeTo(keyboardFraction, .002));
      expectAligned();
      await tester.dragFrom(
        Offset(splitX(), tester.getCenter(handle).dy),
        const Offset(-2000, 0),
      );
      await tester.pump();
      expect(splitFraction(), closeTo(.28, .002));
      expectAligned();
      await tester.dragFrom(
        Offset(splitX(), tester.getCenter(handle).dy),
        const Offset(2000, 0),
      );
      await tester.pump();
      expect(splitFraction(), closeTo(.72, .002));
      expectAligned();
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('长书签列表滚动后分隔柄仍居中且不遮挡两栏操作', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.reset);
    await ChapterRepositoryImpl(LibraryLocalDataSource(db)).saveChapter(
      Chapter(
        id: 0,
        comicId: comic.id,
        title: '第2话',
        path: '/root/bookmarks/chapter2',
        sortKey: 'c2',
      ),
    );
    for (var page = 0; page < 12; page++) {
      await addCover(page, 1);
    }
    try {
      await pumpPage(tester);
      final handle = find.byKey(const ValueKey('comic-detail-split-handle'));
      final regions = find.descendant(
        of: handle,
        matching: find.byWidgetPredicate(
          (widget) => widget is FResizableRegion,
        ),
      );
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent / 2);
      await tester.pumpAndSettle();
      final viewport = tester.getRect(find.byType(CustomScrollView).first);
      expect(tester.getCenter(handle).dy, closeTo(viewport.center.dy, .1));
      final previousWidth = tester.getSize(regions.first).width;
      await tester.dragFrom(
        Offset(
          tester.getRect(regions.first).right,
          tester.getCenter(handle).dy,
        ),
        const Offset(-100, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(regions.first).width, lessThan(previousWidth - 60));

      scrollable.position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('升序'));
      await tester.pumpAndSettle();
      expect(find.text('降序'), findsOneWidget);
      await tester.tap(find.text('第1话 · P1'));
      await tester.pumpAndSettle();
      expect(capturedPath, '/reader/${comic.id}');
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('无标记时不显示书签区块', (tester) async {
    try {
      await pumpPage(tester);
      expect(find.text('书签'), findsNothing);
      expect(find.textContaining('喜欢的页面'), findsNothing);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('旧喜欢页显示在单一书签列表，点击保留章页定位', (tester) async {
    await addLegacy(0);
    await addLegacy(5);
    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      expect(bookmarkHeading(2), findsOneWidget);
      expect(find.textContaining('喜欢的页面'), findsNothing);
      expect(find.textContaining('笔记书签'), findsNothing);
      expect(find.text('第1话 · P1'), findsOneWidget);
      expect(find.text('第1话 · P6'), findsOneWidget);
      final images = find.byType(Image);
      expect(images, findsNWidgets(2));
      final preview = tester.getSize(images.first);
      expect(preview.width, greaterThanOrEqualTo(144));
      expect(preview.width, preview.height);
      expect(find.text('点击回到此处'), findsNothing);
      expect(find.text('未添加笔记'), findsNothing);
      await tester.tap(images.first);
      await settle(tester);
      expect(find.text('reader-mock'), findsOneWidget);
      expect(capturedPath, '/reader/${comic.id}');
      expect(capturedExtra, isA<Bookmark>());
      final location = capturedExtra as Bookmark;
      expect(location.chapterId, chapter.id);
      expect(location.page, 0);
      expect(location.pagePart, ReadingPagePart.full);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('同页旧标记与完整书签只显示一条，跳转保留笔记快照和精确位置', (tester) async {
    await addLegacy(0);
    await addLegacy(5);
    final snapshot = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
    );
    await bookmarkRepo.save(
      Bookmark(
        id: 101,
        comicId: comic.id,
        chapterId: chapter.id,
        page: 0,
        note: '保留这一幕',
        pagePart: ReadingPagePart.right,
        pageFraction: .65,
        viewportFraction: .25,
        snapshot: snapshot,
      ),
    );
    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      expect(bookmarkHeading(2), findsOneWidget);
      expect(find.text('第1话 · P1'), findsOneWidget);
      expect(find.text('保留这一幕'), findsOneWidget);
      expect(find.byType(Image), findsNWidgets(2));
      expect(
        source.readPages,
        isNot(contains(0)),
        reason: 'A saved snapshot must not trigger a second source-page read',
      );
      expect(source.readPages, contains(5));
      expect(find.textContaining('喜欢的页面'), findsNothing);
      await tester.tap(find.text('第1话 · P1'));
      await settle(tester);
      final location = capturedExtra as Bookmark;
      expect(location.note, '保留这一幕');
      expect(location.snapshot, snapshot);
      expect(location.pagePart, ReadingPagePart.right);
      expect(location.pageFraction, .65);
      expect(location.viewportFraction, .25);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('漫画详情中编辑和删除同页书签只影响选中的分镜', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Bookmark mark(String entryId, double left, String note) => Bookmark(
      id: 105,
      entryId: entryId,
      comicId: comic.id,
      chapterId: chapter.id,
      page: 5,
      note: note,
      coverCrop: BookmarkCoverCrop(left: left, top: 0, width: .5, height: 1),
    );
    final left = mark(Bookmark.newEntryId(), 0, '左边的分镜');
    final right = mark(Bookmark.newEntryId(), .5, '右边的分镜');
    await bookmarkRepo.save(left);
    await bookmarkRepo.save(right);
    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      Finder tile(Bookmark bookmark) => find.byKey(ValueKey(bookmark.identity));
      expect(bookmarkHeading(2), findsOneWidget);
      expect(tile(left), findsOneWidget);
      expect(tile(right), findsOneWidget);

      await tester.tap(
        find.descendant(of: tile(right), matching: iconButton(AppIcons.edit)),
      );
      await settle(tester);
      await tester.tap(
        find.byKey(const ValueKey('image-region-editor-details-tab')),
      );
      await settle(tester);
      final field = find.descendant(
        of: find.byKey(const ValueKey('bookmark-note')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(field, '门口的分镜');
      await tester.tap(saveBookmark);
      await settle(tester);
      expect(
        find.descendant(of: tile(right), matching: find.text('门口的分镜')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile(left), matching: find.text('左边的分镜')),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: tile(left), matching: iconButton(AppIcons.trash)),
      );
      await settle(tester);
      await tester.tap(find.text('删除'));
      await settle(tester);
      expect(tile(left), findsNothing);
      expect(tile(right), findsOneWidget);
      expect(bookmarkHeading(1), findsOneWidget);
      final remaining = (await bookmarkRepo.getByComic(
        comic.id,
      )).dataOrNull!.single;
      expect(remaining.identity, right.identity);
      expect(remaining.note, '门口的分镜');
      expect(remaining.coverCrop?.left, .5);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('旧标记可在统一列表补笔记，删除确认同时移除书签和旧标记', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await addLegacy(5);
    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      final image = find.byType(Image);
      expect(image, findsOneWidget);
      final preview = tester.getSize(image);
      expect(preview.width, greaterThanOrEqualTo(200));
      expect(preview.width, preview.height);
      expect(find.text('点击回到此处'), findsNothing);
      expect(find.text('未添加笔记'), findsNothing);
      await tester.tap(iconButton(AppIcons.edit));
      await settle(tester);
      expect(find.text('编辑书签'), findsOneWidget);
      expect(cropViewport, findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('image-region-editor-details-tab')),
      );
      await settle(tester);
      Finder field(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(EditableText),
      );
      await tester.enterText(field('bookmark-note'), '现在有笔记了');
      await tester.enterText(field('bookmark-category'), '喜欢的分镜');
      expect(find.byKey(const ValueKey('bookmark-color')), findsNothing);
      await tester.tap(saveBookmark);
      // Wait for the save and the route's reverse animation before inspecting
      // the note. The outgoing editor also contains the same text.
      for (
        var i = 0;
        i < 10 && field('bookmark-note').evaluate().isNotEmpty;
        i++
      ) {
        await settle(tester);
      }
      expect(field('bookmark-note'), findsNothing);
      expect(bookmarkHeading(1), findsOneWidget);
      expect(find.text('现在有笔记了'), findsOneWidget);
      expect(find.text('喜欢的分镜'), findsOneWidget);
      final saved = (await bookmarkRepo.getByComic(
        comic.id,
      )).dataOrNull!.single;
      expect(saved.category, '喜欢的分镜');
      expect(saved.color, isNull);
      expect(tester.getSize(image), preview);
      await tester.tap(iconButton(AppIcons.trash));
      await settle(tester);
      await tester.tap(find.text('取消'));
      await settle(tester);
      expect(find.text('现在有笔记了'), findsOneWidget);
      await tester.tap(iconButton(AppIcons.trash));
      await settle(tester);
      await tester.tap(find.text('删除'));
      await settle(tester);
      expect(find.text('书签'), findsNothing);
      expect((await bookmarkRepo.getByComic(comic.id)).dataOrNull, isEmpty);
      expect(await db.comicFavoritePageDao.getByComic(comic.id), isEmpty);
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('拖动书签封面四角可调整范围，重置后保留原注释、快照和阅读位置', (tester) async {
    final snapshot = Uint8List.fromList(source._png);
    await bookmarkRepo.save(
      Bookmark(
        id: 101,
        comicId: comic.id,
        chapterId: chapter.id,
        page: 5,
        note: '这一幕',
        color: BookmarkColor.purple,
        pagePart: ReadingPagePart.right,
        pageFraction: .65,
        viewportFraction: .25,
        snapshot: snapshot,
      ),
    );
    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      expect(source.readPages, isEmpty);
      await tester.tap(iconButton(AppIcons.edit));
      await settle(tester);
      await resizeCover(tester);
      expect(find.text('恢复默认封面'), findsOneWidget);
      expect(
        (await bookmarkRepo.getByComic(comic.id)).dataOrNull!.single.coverCrop,
        isNull,
      );
      await tester.tap(saveBookmark);
      await settle(tester);

      final saved = (await bookmarkRepo.getByComic(
        comic.id,
      )).dataOrNull!.single;
      final crop = saved.coverCrop!;
      expect(crop.left, closeTo(.2, .06));
      expect(crop.top, closeTo(.25, .06));
      expect(crop.width, closeTo(.55, .06));
      expect(crop.height, closeTo(.6, .06));
      expect(crop.aspectRatio, closeTo(1.83, .3));
      expect(source.readPages, contains(5));
      // The snapshot fallback may still be mounted inside the source preview
      // while its asynchronous image decode completes.
      final preview = tester.widget<ImageRegionPreview>(
        find.byType(ImageRegionPreview).first,
      );
      expect(
        preview.crop,
        Rect.fromLTWH(crop.left, crop.top, crop.width, crop.height),
      );

      await tester.tap(iconButton(AppIcons.edit));
      await settle(tester);
      await tester.tap(find.text('恢复默认封面'));
      await tester.pump();
      await tester.tap(saveBookmark);
      await settle(tester);

      final reset = (await bookmarkRepo.getByComic(
        comic.id,
      )).dataOrNull!.single;
      expect(reset.coverCrop, isNull);
      expect(reset.note, '这一幕');
      expect(reset.color, BookmarkColor.purple);
      expect(reset.snapshot, snapshot);
      expect(reset.page, 5);
      expect(reset.pagePart, ReadingPagePart.right);
      expect(reset.pageFraction, .65);
      expect(reset.viewportFraction, .25);
      expect(find.byType(ImageRegionPreview), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('详情编辑可跨双页框选，预览等宽并保持原跳转页', (tester) async {
    await bookmarkRepo.save(
      Bookmark(
        id: 101,
        comicId: comic.id,
        chapterId: chapter.id,
        page: 5,
        pagePart: ReadingPagePart.right,
        pageFraction: .65,
        viewportFraction: .25,
      ),
    );
    await bookmarkRepo.save(
      Bookmark(
        id: 102,
        comicId: comic.id,
        chapterId: chapter.id,
        page: 8,
        coverCrop: const BookmarkCoverCrop(
          left: .25,
          top: 0,
          width: .5,
          height: 1,
        ),
      ),
    );
    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      final tile = find.byKey(
        ValueKey<BookmarkIdentity>((comic.id, chapter.id, 5, null)),
      );
      final edit = find.descendant(
        of: tile,
        matching: iconButton(AppIcons.edit),
      );
      await tester.tap(edit);
      await settle(tester);
      expect(cropViewport, findsOneWidget);
      await selectBookmarkCoverSource(tester, 'next-horizontal');
      await settle(tester);
      await resizeCover(tester);
      await tester.tap(saveBookmark);
      await settle(tester);

      final bookmarks = (await bookmarkRepo.getByComic(comic.id)).dataOrNull!;
      final saved = bookmarks.singleWhere((bookmark) => bookmark.page == 5);
      final crop = saved.coverCrop!;
      expect(
        crop.firstPage,
        6,
        reason: 'Default RTL places the next page left',
      );
      expect(crop.secondPage, 5);
      expect(crop.layout, BookmarkCoverLayout.horizontal);
      expect(crop.left, lessThan(.5));
      expect(crop.left + crop.width, greaterThan(.5));
      expect(source.readPages, containsAll([5, 6, 8]));

      final joined = find.byWidgetPredicate(
        (widget) => widget is ImageRegionPreview && widget.pages.length == 2,
      );
      final single = find.byWidgetPredicate(
        (widget) => widget is ImageRegionPreview && widget.pages.length == 1,
      );
      final wide = tester.getSize(joined);
      final square = tester.getSize(single);
      expect(wide.width, square.width);
      expect(wide.width / wide.height, closeTo(crop.aspectRatio!, .01));
      expect(square.width, square.height);
      expect(wide.height, lessThan(square.height));
      expect(edit.hitTestable(), findsOneWidget);

      // Switching away from a saved pair and back must preserve its original
      // crop, page order and jump anchor when saving without another drag.
      await tester.tap(edit);
      await settle(tester);
      await selectBookmarkCoverSource(tester, 'single');
      await settle(tester);
      await selectBookmarkCoverSource(tester, 'next-horizontal');
      await settle(tester);
      await tester.tap(saveBookmark);
      await settle(tester);
      final reopened = (await bookmarkRepo.getByComic(comic.id)).dataOrNull!;
      expect(reopened.singleWhere((b) => b.page == 5).coverCrop, crop);

      await tester.tap(joined);
      await settle(tester);
      final location = capturedExtra as Bookmark;
      expect(location.page, 5);
      expect(location.pagePart, ReadingPagePart.right);
      expect(location.pageFraction, .65);
      expect(location.viewportFraction, .25);
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('读不到原页时用本地快照显示和编辑裁剪封面', (tester) async {
    source.unavailable.add(5);
    await bookmarkRepo.save(
      Bookmark(
        id: 101,
        comicId: comic.id,
        chapterId: chapter.id,
        page: 5,
        snapshot: Uint8List.fromList(source._png),
        coverCrop: const BookmarkCoverCrop(
          left: .5,
          top: 0,
          width: .5,
          height: 1,
        ),
      ),
    );
    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      await settle(tester);
      expect(source.readPages, contains(5));
      final preview = tester.widget<ImageRegionPreview>(
        find.byType(ImageRegionPreview),
      );
      expect(preview.crop, const Rect.fromLTWH(.5, 0, .5, 1));
      await tester.tap(iconButton(AppIcons.edit));
      await settle(tester);
      expect(cropViewport, findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('切到损坏邻页后保存最近一次手选范围，同时可以更新注释', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    source.unavailable.add(6);
    await bookmarkRepo.save(
      Bookmark(
        id: 101,
        comicId: comic.id,
        chapterId: chapter.id,
        page: 5,
        note: '原注释',
      ),
    );
    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      await tester.tap(iconButton(AppIcons.edit));
      await settle(tester);
      await resizeCover(tester);
      await selectBookmarkCoverSource(tester, 'next-horizontal');
      await settle(tester);
      expect(source.readPages, contains(6));
      expect(cropViewport, findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('image-region-editor-details-tab')),
      );
      await settle(tester);
      final note = find.descendant(
        of: find.byKey(const ValueKey('bookmark-note')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(note, '邻页不可用，保留单页裁剪');
      await tester.tap(saveBookmark);
      await settle(tester);
      final saved = (await bookmarkRepo.getByComic(
        comic.id,
      )).dataOrNull!.single;
      expect(saved.note, '邻页不可用，保留单页裁剪');
      expect(saved.page, 5);
      final crop = saved.coverCrop!;
      expect(crop.secondPage, isNull);
      expect(crop.left, closeTo(.2, .06));
      expect(crop.top, closeTo(.25, .06));
      expect(crop.width, closeTo(.55, .06));
      expect(crop.height, closeTo(.6, .06));
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('封面无法预览时可编辑书签信息，取消不落库', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    source.unavailable.add(5);
    const cover = BookmarkCoverCrop(left: .25, top: 0, width: .5, height: 1);
    await bookmarkRepo.save(
      Bookmark(
        id: 101,
        comicId: comic.id,
        chapterId: chapter.id,
        page: 5,
        coverCrop: cover,
      ),
    );
    final tag = find.descendant(
      of: find.byKey(const ValueKey('bookmark-category')),
      matching: find.byType(EditableText),
    );
    Future<void> editTag(String value) async {
      await tester.tap(iconButton(AppIcons.edit));
      await settle(tester);
      expect(cropViewport, findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('image-region-editor-details-tab')),
      );
      await settle(tester);
      await tester.enterText(tag, value);
    }

    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      await editTag('取消的标签');
      await tester.tap(find.text('取消'));
      await settle(tester);
      expect(
        (await bookmarkRepo.getByComic(comic.id)).dataOrNull!.single.category,
        isNull,
      );

      await editTag('补录的标签');
      await tester.tap(saveBookmark);
      await settle(tester);
      final saved = (await bookmarkRepo.getByComic(
        comic.id,
      )).dataOrNull!.single;
      expect(saved.category, '补录的标签');
      expect(saved.coverCrop, cover);
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('大量书签只读取已挂载条目的缩略图', (tester) async {
    for (var page = 0; page < 80; page++) {
      await addLegacy(page);
    }
    try {
      await pumpPage(tester);
      await showBookmarks(tester);
      await settle(tester);
      expect(source.readPages, isNotEmpty);
      expect(
        source.readPages.toSet().length,
        lessThan(40),
        reason:
            'Opening or jumping through the bookmark list must not read '
            'every source page',
      );
      final last = (await bookmarkRepo.getByComic(comic.id)).dataOrNull!.last;
      expect(
        source.readPages,
        contains(last.page),
        reason:
            'The destination row must still load its thumbnail after jumping',
      );
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('书签瀑布流将下一张接在短列下方，不等待相邻长图', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await addCover(0, .32);
    await addCover(1, 1);
    await addCover(2, 1);
    await addCover(3, .6);
    try {
      await pumpMasonry(tester);
      Rect tile(int page) => tester.getRect(
        find.byKey(
          ValueKey<BookmarkIdentity>((comic.id, chapter.id, page, null)),
        ),
      );
      final tall = tile(0);
      final short = tile(1);
      final following = tile(2);
      expect(tall.width, closeTo(short.width, .01));
      expect(short.top, closeTo(tall.top, .01));
      expect(following.left, closeTo(short.left, .01));
      expect(following.top, closeTo(short.bottom + 12, .01));
      expect(following.top, lessThan(tall.bottom));
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('瀑布流注释和大字使用自然高度，缩窗重新分列不重叠', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await addCover(0, .4);
    await addCover(1, 1, note: '较长的书签注释，需要显示两行，下一张紧接文字下方。');
    await addCover(2, .7, note: '另一条注释');
    await addCover(3, 1);
    try {
      for (final size in [
        const Size(390, 844),
        const Size(800, 844),
        const Size(320, 844),
      ]) {
        await tester.binding.setSurfaceSize(size);
        await pumpMasonry(tester, textScale: 2);
        final bounds = [
          for (var page = 0; page < 4; page++)
            tester.getRect(
              find.byKey(
                ValueKey<BookmarkIdentity>((comic.id, chapter.id, page, null)),
              ),
            ),
        ];
        for (var first = 0; first < bounds.length; first++) {
          expect(bounds[first].width, lessThanOrEqualTo(224));
          expect(bounds[first].right, lessThanOrEqualTo(size.width));
          for (var second = first + 1; second < bounds.length; second++) {
            expect(bounds[first].overlaps(bounds[second]), isFalse);
          }
        }
        if (size.width < 800) {
          expect(bounds[2].left, closeTo(bounds[1].left, .01));
          expect(bounds[2].top, closeTo(bounds[1].bottom + 12, .01));
        }
        expect(tester.takeException(), isNull);
      }
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('书签瀑布流滚动复用列构建器，缩窗重新分列', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (var page = 0; page < 20; page++) {
      await addCover(page, page.isEven ? .6 : 1.5);
    }
    List<SliverChildDelegate> columnDelegates() => tester
        .widgetList<SliverList>(
          find.descendant(
            of: find.byType(BookmarkColumnGroup),
            matching: find.byType(SliverList),
          ),
        )
        .map((column) => column.delegate)
        .toList();
    try {
      await pumpMasonry(tester);
      final before = columnDelegates();
      expect(before, hasLength(2));

      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(160);
      await tester.pump();
      expect(position.pixels, 160);
      expect(columnDelegates(), orderedEquals(before));

      await tester.binding.setSurfaceSize(const Size(260, 844));
      await tester.pump();
      expect(columnDelegates(), hasLength(1));
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('长瀑布流跳转后只加载各列附近图片并卸载旧卡片', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (var page = 0; page < 80; page++) {
      await addCover(page, page.isEven ? .6 : 1.5);
    }
    try {
      await pumpMasonry(tester);
      expect(
        find.byKey(ValueKey<BookmarkIdentity>((comic.id, chapter.id, 0, null))),
        findsOneWidget,
      );
      expect(source.readPages.toSet().length, lessThan(30));
      source.readPages.clear();
      await showBookmarks(tester);
      await settle(tester);
      expect(
        find.byKey(ValueKey<BookmarkIdentity>((comic.id, chapter.id, 0, null))),
        findsNothing,
      );
      expect(source.readPages.toSet().length, lessThan(30));
      expect(source.readPages, contains(79));
      expect(find.byType(ImageRegionPreview).evaluate().length, lessThan(30));
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });
}

class _Engine implements ReaderEngine {
  const _Engine(this.source);
  final ComicSource source;

  @override
  ComicSource sourceFor(String chapterPath) => source;
}

class _Source implements ComicSource {
  final readPages = <int>[];
  final unavailable = <int>{};
  final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
  );

  @override
  Future<void> dispose() async {}

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => const [];

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    readPages.add(pageIndex);
    if (unavailable.contains(pageIndex)) throw StateError('Missing page');
    return Uint8List.fromList(_png);
  }
}
