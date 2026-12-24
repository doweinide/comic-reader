import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/reader_navigation.dart';
import 'package:flutter_starter/app/router/reader_route_page.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/domain/entities/page_color_index.dart';
import 'package:flutter_starter/features/library/presentation/pages/page_search_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_search_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_browse_gallery.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_gallery.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/image_region_decodes.dart';
import '../../helpers/reader_bookmark_cover.dart';

void main() {
  testWidgets('按色搜索与全库浏览共用缩放及填满宽度选项，图片菜单均能打开书籍详情', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setBool(LibraryStorageKeys.pageColorIndexEnabled, false);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '蓝色海岸',
            sortKey: '01',
            sourcePath: '/book',
          ),
        );
    final chapter = PageColorChapter(
      id: 3,
      comicId: comicId,
      path: '/book/3',
      revision: 'one',
      pageCount: 1,
      comicTitle: '蓝色海岸',
      chapterTitle: '第一话',
    );
    const rgb = 0x1446e6;
    PageSearchRequest? searched;
    String? opened;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const PageSearchPage(initialRgb: rgb),
        ),
        GoRoute(
          path: AppRoutes.comicDetail,
          builder: (_, state) {
            opened = state.pathParameters['comicId'];
            return const Scaffold(body: Text('detail-mock'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          appDatabaseProvider.overrideWithValue(db),
          pageColorBrowseChaptersProvider.overrideWith((_) async => [chapter]),
          pageSearchHitsProvider.overrideWith((_, query) async {
            searched = query;
            return [chapter.browseHit(0)];
          }),
          bookmarkThumbBytesProvider.overrideWith(
            (_, _) async => readerBookmarkPagePng,
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: withForuiTheme,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(searched, (color: (rgb: rgb, accuracy: .6), offset: 0));
    expect(find.byTooltip('图片颜色 #1446E6'), findsOneWidget);
    final tile = find.byKey(const ValueKey(('page-color-hit', 3, 0)));
    final beforePinch = tester.getRect(tile);
    final pinchCenter = beforePinch.topCenter + const Offset(0, 36);
    final left = await tester.startGesture(pinchCenter - const Offset(50, 0));
    final right = await tester.startGesture(pinchCenter + const Offset(50, 0));
    await left.moveBy(const Offset(5, 0));
    await right.moveBy(const Offset(-5, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(tile).width, closeTo(beforePinch.width * .9, .01));
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(
      storage.getDouble(LibraryStorageKeys.pageColorThumbnailScale),
      closeTo(.9, .001),
    );
    final display = find.byKey(const ValueKey('page-color-display-options'));
    final fitWidth = find.byKey(const ValueKey('page-color-fit-width-toggle'));
    await tester.tap(display);
    await tester.pumpAndSettle();
    await tester.tap(fitWidth);
    await tester.pumpAndSettle();
    await tester.tap(display);
    await tester.pumpAndSettle();
    expect(tester.getSize(tile).width, closeTo(beforePinch.width, .01));

    Future<void> openDetails() async {
      final image = find.descendant(
        of: tile,
        matching: find.byType(ImageRegionPreview),
      );
      await tester.tapAt(
        tester.getCenter(image),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开书籍详情'));
      await tester.pumpAndSettle();
      expect(opened, comicId.toString());
      expect(find.text('detail-mock'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
    }

    await openDetails();
    await tester.tap(find.byTooltip('清除图片颜色'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('图片颜色 #1446E6'), findsNothing);
    expect(tester.getSize(tile).width, closeTo(beforePinch.width, .01));
    await openDetails();
    await unmountImagePreviews(tester);
  });

  testWidgets('默认浏览 8756 页，分组和四种布局可跳最后一页，点击色板和清除能切换结果', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(720, 680);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setBool(LibraryStorageKeys.pageColorIndexEnabled, false);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final chapters = [
      for (final (id, comic, pages) in [
        (1, 1, 2000),
        (2, 1, 3000),
        (3, 2, 3756),
      ])
        PageColorChapter(
          id: id,
          comicId: comic,
          path: '/$id',
          revision: 'v$id',
          pageCount: pages,
          comicTitle: '书 $comic',
          chapterTitle: '第 $id 话',
        ),
    ];
    final queries = <PageSearchRequest>[];
    final windows = <PageColorPaletteWindow>{};
    final reads = <(String, int, String?)>{};
    final catalogEvents = StreamController<int>.broadcast();
    addTearDown(catalogEvents.close);
    final pageTotal = StateProvider<int>((_) => 8756);
    Completer<List<PageColorChapter>>? nextCatalog;
    Object? opened;
    final palette = BookmarkImagePalette(const [
      BookmarkImageSwatch(rgb: 0x63a7db, fraction: 1),
    ]);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const PageSearchPage()),
        GoRoute(
          path: AppRoutes.reader,
          pageBuilder: (_, state) {
            final entry = state.extra as ReaderSearchEntry;
            opened = entry.location;
            return ReaderRoutePage(
              key: state.pageKey,
              name: state.name,
              arguments: null,
              restorationId: null,
              coverTag: null,
              searchCover: entry.cover,
              reader: const SizedBox.shrink(),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localStorageProvider.overrideWithValue(storage),
          pageColorCoverageProvider.overrideWith((ref) async {
            final count = ref.watch(pageTotal);
            return PageColorCoverage(
              totalPages: count,
              eligiblePages: count,
              indexedPages: count,
              failedPages: 0,
            );
          }),
          pageColorBrowseChaptersProvider.overrideWith(
            (_) async => nextCatalog?.future ?? Future.value(chapters),
          ),
          pageColorHitCurrentProvider.overrideWithValue((_) async => true),
          pageColorBrowsePalettesProvider.overrideWith((_, w) async {
            windows.add(w);
            return {
              for (var p = w.start; p < w.end; p++)
                (chapterId: w.chapterId, revision: w.revision, page: p):
                    palette,
            };
          }),
          pageColorCatalogEventsProvider.overrideWith(
            (_) => catalogEvents.stream,
          ),
          pageColorIndexEventsProvider.overrideWith(
            (_) => const Stream.empty(),
          ),
          pageSearchHitsProvider.overrideWith((_, query) async {
            queries.add(query);
            return [chapters.last.browseHit(32, swatches: palette.swatches)];
          }),
          bookmarkThumbBytesProvider.overrideWith((_, key) async {
            reads.add(key);
            return readerBookmarkPagePng;
          }),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: withForuiTheme,
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder tile(int ch, int page) =>
        find.byKey(ValueKey(('page-color-hit', ch, page)));
    expect(tile(1, 0), findsOneWidget);
    expect(queries, isEmpty);
    expect(reads.length, lessThan(45));
    final viewport = find.byType(CustomScrollView).first;
    final viewportRect = tester.getRect(viewport);
    final position = Scrollable.of(tester.element(tile(1, 0))).position;
    final firstCard = tester.widget<PageColorPageCard>(tile(1, 0));
    for (var offset = 1; offset <= 8; offset++) {
      position.jumpTo(offset.toDouble());
      await tester.pump();
      expect(tester.widget<PageColorPageCard>(tile(1, 0)), same(firstCard));
    }
    final beforeJump = reads.toSet();
    position.jumpTo(position.viewportDimension * 6);
    await tester.pump();
    final firstFrame = reads.difference(beforeJump);
    expect(firstFrame, isNotEmpty);
    for (final (_, page, _) in firstFrame) {
      final card = find.byKey(
        ValueKey(('page-color-hit', 1, page)),
        skipOffstage: false,
      );
      expect(tester.getRect(card).overlaps(viewportRect), isTrue);
    }
    await tester.pumpAndSettle();
    await drainImageRegionDecodes(tester);
    final cachedCards = find.byType(PageColorPageCard, skipOffstage: false);
    final decodedPages = <Rect>[];
    for (final element in cachedCards.evaluate()) {
      final card = element.widget as PageColorPageCard;
      final finder = find.byWidget(card, skipOffstage: false);
      final bitmap = find.descendant(
        of: finder,
        matching: find.byType(RawImage, skipOffstage: false),
        skipOffstage: false,
      );
      if (bitmap.evaluate().isEmpty) continue;
      expect(
        reads,
        contains((card.hit.path, card.hit.page, card.hit.revision)),
      );
      decodedPages.add(tester.getRect(finder));
    }
    expect(decodedPages.any((r) => r.bottom < viewportRect.top - 250), isTrue);
    expect(decodedPages.any((r) => r.top > viewportRect.bottom + 250), isTrue);
    position.jumpTo(0);
    await tester.pumpAndSettle();
    final originalWidth = tester.getSize(tile(1, 0)).width;
    await tester.tap(find.byTooltip('放大缩略图'));
    await tester.pumpAndSettle();
    expect(tester.getSize(tile(1, 0)).width, greaterThan(originalWidth));
    await tester.tap(find.byTooltip('缩小缩略图'));
    await tester.pumpAndSettle();
    expect(tester.getSize(tile(1, 0)).width, originalWidth);
    expect(queries, isEmpty);
    Future<void> chooseDisplayOption(String option) async {
      final display = find.byKey(const ValueKey('page-color-display-options'));
      await tester.tap(display);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('page-color-$option')));
      await tester.pumpAndSettle();
      await tester.tap(display);
      await tester.pumpAndSettle();
    }

    final firstSwatch = find.descendant(
      of: tile(1, 0),
      matching: find.byTooltip('#63A7DB (100.0%)'),
    );
    await chooseDisplayOption('layout-list');
    expect(
      find.descendant(of: tile(1, 0), matching: find.byType(AppContentRow)),
      findsOneWidget,
    );
    await tester.tap(firstSwatch);
    await tester.pumpAndSettle();
    expect(queries.last.color.rgb, 0x63a7db);
    expect(tile(3, 32), findsOneWidget);
    expect(tile(1, 0), findsNothing);
    expect(
      find.descendant(of: tile(3, 32), matching: find.byType(AppContentRow)),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('bookmark-image-color-clear')));
    await tester.pumpAndSettle();
    expect(tile(1, 0), findsOneWidget);
    await chooseDisplayOption('grouping-toggle');
    expect(find.text('5000 页'), findsOneWidget);
    final scroll = Scrollable.of(tester.element(tile(1, 0))).position;
    for (final mode in ['grid', 'full', 'list', 'masonry']) {
      await chooseDisplayOption('layout-$mode');
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(scroll.pixels, closeTo(scroll.maxScrollExtent, .01));
      expect(tile(3, 3755), findsOneWidget);
      expect(tile(1, 0), findsNothing);
      expect(find.byTooltip('放大缩略图').hitTestable(), findsOneWidget);
      if (mode == 'masonry') {
        await tester.ensureVisible(tile(3, 3755));
        await tester.tap(tile(3, 3755));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.byKey(const ValueKey('reader-cover-opening')),
          findsOneWidget,
        );
        await tester.pumpAndSettle();
        expect(opened, AppRoutes.readerLocation(chapterId: 3, page: 3755));
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(
          find.byKey(const ValueKey('reader-cover-opening')),
          findsOneWidget,
        );
        await tester.pumpAndSettle();
        expect(tile(3, 3755), findsOneWidget);

        // A larger measured page count extends the catalog without hiding
        // existing cards or resetting their scroll position while it loads.
        nextCatalog = Completer<List<PageColorChapter>>();
        final container = ProviderScope.containerOf(
          tester.element(tile(3, 3755)),
        );
        container.read(pageTotal.notifier).state++;
        await tester.pump();
        await tester.pump();
        expect(tile(3, 3755), findsOneWidget);
        nextCatalog.complete(chapters);
        await tester.pumpAndSettle();

        nextCatalog = Completer<List<PageColorChapter>>();
        catalogEvents.add(1);
        await tester.pump();
        await tester.pump();
        expect(tile(3, 3755), findsNothing);
        expect(scroll.pixels, greaterThan(100000));
        nextCatalog.complete(chapters.take(2).toList());
        await tester.pumpAndSettle();
        expect(tile(3, 3755), findsNothing);
        expect(tile(2, 2999), findsOneWidget);
      }
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
    }
    expect(reads, isNot(contains(('/2', 1400, 'v2'))));
    expect(reads.length, lessThan(100));
    expect(windows.length, lessThan(9));

    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpAndSettle();
    final narrowWidth = tester.getSize(tile(1, 0)).width;
    final display = find.byKey(const ValueKey('page-color-display-options'));
    final shrink = find.byTooltip('缩小缩略图');
    expect(shrink, findsNothing);
    await tester.tap(display);
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(shrink);
      await tester.pumpAndSettle();
    }
    await tester.tap(display);
    await tester.pumpAndSettle();
    expect(shrink, findsNothing);
    expect(tile(1, 0).hitTestable(), findsOneWidget);
    expect(tester.getSize(tile(1, 0)).width, lessThan(narrowWidth));
    expect(storage.getDouble(LibraryStorageKeys.pageColorThumbnailScale), .5);
    expect(tester.takeException(), isNull);
    await unmountImagePreviews(tester);
  });
}
