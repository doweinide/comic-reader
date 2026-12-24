import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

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
import 'package:flutter_starter/features/library/presentation/providers/page_ocr_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/library/presentation/widgets/bookmark_image_color_picker.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_browse_gallery.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_gallery.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart' show UiLoading;
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/image_region_decodes.dart';
import '../../helpers/reader_bookmark_cover.dart';

PageColorHit _hit(int page, int rgb) => PageColorHit(
  comicId: 4,
  chapterId: 7,
  page: page,
  comicTitle: '夜航',
  chapterTitle: '第二话',
  path: '/test/night.cbz',
  revision: 'test-content',
  rgb: rgb,
  score: 1,
);

Future<void> _draw(WidgetTester tester) async {
  // Advance the color debounce and route/menu animations even when a query
  // deliberately stays pending and an indeterminate indicator is visible.
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  testWidgets('搜页从入场首帧持续显示加载，转场后才按当前筛选查询', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const rgb = 0x63a7db;
    final colorRequests = <PageSearchRequest>[];
    final firstMatches = Completer<List<PageColorHit>>();
    final catalog = Completer<List<PageColorChapter>>();
    final dialogueRows = Completer<List<PageOcrHit>>();
    final dialogueRequests = <String>[];
    var catalogReads = 0, coverageReads = 0, thumbnailReads = 0;
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: AppRoutes.pageSearch,
          pageBuilder: (_, state) => CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: const Duration(milliseconds: 420),
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
            child: PageSearchPage(
              initialRgb: state.uri.queryParameters.containsKey('rgb')
                  ? rgb
                  : null,
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          appDatabaseProvider.overrideWithValue(db),
          pageColorCatalogEventsProvider.overrideWith(
            (_) => const Stream<int>.empty(),
          ),
          pageColorIndexEventsProvider.overrideWith(
            (_) => const Stream<int>.empty(),
          ),
          pageColorCoverageProvider.overrideWith((_) async {
            coverageReads++;
            return const PageColorCoverage(
              totalPages: 1,
              indexedPages: 1,
              failedPages: 0,
              eligiblePages: 1,
            );
          }),
          pageColorBrowseChaptersProvider.overrideWith((_) async {
            catalogReads++;
            return catalog.future;
          }),
          pageOcrSearchProvider.overrideWith((_, request) {
            dialogueRequests.add(request.query);
            return Stream.fromFuture(dialogueRows.future);
          }),
          pageSearchHitsProvider.overrideWith((_, request) async {
            colorRequests.add(request);
            return firstMatches.future;
          }),
          bookmarkThumbBytesProvider.overrideWith((_, _) async {
            thumbnailReads++;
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
    final loading = find.byType(UiLoading);
    unawaited(router.push<void>(AppRoutes.pageSearch));
    await tester.pump();
    await tester.pump();
    final firstIndicator = tester.element(loading);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey('page-search-text-filter')),
      findsOneWidget,
    );
    expect(tester.element(loading), same(firstIndicator));
    final entry = tester.element(find.byType(PageSearchPage));
    final animation = ModalRoute.of(entry)!.animation!;
    expect(
      [catalogReads, coverageReads],
      [0, 0],
      reason:
          'route=${animation.value}/${animation.status}, reduced=${MediaQuery.disableAnimationsOf(entry)}',
    );
    router.pop();
    await tester.pumpAndSettle();
    expect(coverageReads, 0);
    expect(catalogReads, 0);

    unawaited(router.push<void>(AppRoutes.pageSearch));
    await tester.pump();
    await tester.pump();
    final catalogIndicator = tester.element(loading);
    await _draw(tester);
    expect(catalogReads, 1);
    expect(find.text('正在读取漫画页'), findsOneWidget);
    expect(tester.element(loading), same(catalogIndicator));
    catalog.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('暂无可浏览的漫画页'), findsOneWidget);
    expect(find.byType(UiLoading), findsNothing);
    router.pop();
    await tester.pumpAndSettle();

    unawaited(router.push<void>(AppRoutes.pageSearchPath(rgb: rgb)));
    await tester.pump();
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('page-search-text-filter')),
      '海边',
    );
    await tester.pump();
    final dialogueIndicator = tester.element(loading);
    expect(find.text('正在搜索台词'), findsOneWidget);
    expect(dialogueRequests, isEmpty);
    expect(colorRequests, isEmpty);
    await _draw(tester);
    expect(tester.element(loading), same(dialogueIndicator));
    expect(dialogueRequests, ['海边']);
    expect(colorRequests, isEmpty);
    dialogueRows.complete(const []);
    await _draw(tester);
    expect(find.text('已识别的页面中没有匹配的台词'), findsOneWidget);
    expect(loading, findsNothing);
    router.pop();
    await tester.pumpAndSettle();

    unawaited(router.push<void>(AppRoutes.pageSearchPath(rgb: rgb)));
    await tester.pump();
    await tester.pump();
    final colorIndicator = tester.element(loading);
    await tester.pump(const Duration(milliseconds: 100));
    expect(colorRequests, isEmpty);
    expect(thumbnailReads, 0);
    await _draw(tester);
    expect(find.text('正在按颜色查找漫画页'), findsOneWidget);
    expect(tester.element(loading), same(colorIndicator));
    expect(thumbnailReads, 0);
    firstMatches.complete([_hit(0, rgb)]);
    await tester.pumpAndSettle();
    expect(colorRequests.single.color.rgb, rgb);
    expect(thumbnailReads, greaterThan(0));
    final card = find.byKey(const ValueKey(('page-color-hit', 7, 0)));
    expect(loading, findsNothing);
    final loaded = tester.widget<PageColorPageCard>(card);
    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.widget<PageColorPageCard>(card), same(loaded));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await unmountImagePreviews(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('先前的取色请求晚返回时不会覆盖当前页，加载后续结果可跳到对应物理页', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(880, 660);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const sky = 0x63a7db;
    const red = 0xe14848;
    final stale = Completer<List<PageColorHit>>();
    final nextPage = Completer<List<PageColorHit>>();
    final catalog = StreamController<int>.broadcast();
    addTearDown(catalog.close);
    Completer<List<PageColorHit>>? afterCatalogChange;
    final offsets = <int>[];
    const amber = 0xe8a922;
    final amberQueries = <PageSearchRequest>[];
    var opens = 0;
    Object? location;
    String? path;
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const PageSearchPage()),
        GoRoute(
          path: AppRoutes.reader,
          pageBuilder: (_, state) {
            path = state.uri.path;
            final entry = state.extra as ReaderSearchEntry;
            location = entry.location;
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
          localStorageProvider.overrideWithValue(storage),
          appDatabaseProvider.overrideWithValue(db),
          pageColorCoverageProvider.overrideWith(
            (_) async => const PageColorCoverage(
              totalPages: 100,
              indexedPages: 100,
              failedPages: 0,
              eligiblePages: 100,
            ),
          ),
          pageColorCatalogEventsProvider.overrideWith((_) => catalog.stream),
          pageColorIndexEventsProvider.overrideWith(
            (_) => const Stream<int>.empty(),
          ),
          bookmarkThumbBytesProvider.overrideWith(
            (_, _) async => readerBookmarkPagePng,
          ),
          pageColorHitCurrentProvider.overrideWithValue((hit) async {
            opens++;
            return true;
          }),
          pageSearchHitsProvider.overrideWith((_, request) async {
            if (request.color.rgb == red) return stale.future;
            if (request.color.rgb == amber) {
              amberQueries.add(request);
              return [_hit(31, amber)];
            }
            if (request.color.rgb != sky) return [];
            offsets.add(request.offset);
            if (request.offset == 0) {
              if (afterCatalogChange case final pending?) return pending.future;
              return [for (var p = 0; p < 49; p++) _hit(p, sky)];
            }
            if (request.offset == 48) return nextPage.future;
            return [];
          }),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: withForuiTheme,
        ),
      ),
    );
    await _draw(tester);
    final trigger = find.byKey(const ValueKey('bookmark-image-color-filter'));
    await tester.tap(trigger);
    await _draw(tester);
    await tester.tap(find.byTooltip('红色'));
    await _draw(tester);
    await tester.tap(find.byTooltip('天蓝色'));
    await _draw(tester);
    Finder tile(int page) => find.byKey(ValueKey(('page-color-hit', 7, page)));
    expect(offsets, contains(0));
    expect(tile(0), findsOneWidget);
    stale.complete([_hit(99, red)]);
    await _draw(tester);
    expect(tile(0), findsOneWidget);
    expect(tile(99), findsNothing);

    final slider = tester.getRect(
      find.byWidgetPredicate(
        (widget) =>
            widget is AppSlider && (widget.label?.startsWith('准确度') ?? false),
      ),
    );
    await tester.tapAt(
      Offset(slider.left + slider.width * .25, slider.center.dy),
    );
    await _draw(tester);
    BookmarkImageColorFilter currentColor() => tester
        .widget<BookmarkImageColorPicker>(find.byType(BookmarkImageColorPicker))
        .value!;
    final accuracy = currentColor().accuracy;
    expect(accuracy, isNot(.6));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _draw(tester);
    // Jump inside the result gallery, not the color picker's scroll view.
    final scroll = Scrollable.of(tester.element(tile(0))).position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await _draw(tester);
    expect(find.text('加载更多'), findsNothing);
    expect(offsets, contains(48));
    expect(find.text('正在按颜色查找漫画页'), findsNothing);
    expect(find.bySemanticsLabel('正在加载更多漫画页'), findsOneWidget);
    expect(tile(47), findsOneWidget);
    nextPage.complete([_hit(48, sky), _hit(49, sky)]);
    await _draw(tester);
    scroll.jumpTo(scroll.maxScrollExtent);
    await _draw(tester);
    await tester.ensureVisible(tile(49));
    await tester.tap(tile(49));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('reader-cover-opening')), findsOneWidget);
    await _draw(tester);
    expect(opens, 1);
    expect(path, AppRoutes.readerPath(4));
    expect(location, AppRoutes.readerLocation(chapterId: 7, page: 49));
    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.byKey(const ValueKey('reader-cover-opening')), findsOneWidget);
    await _draw(tester);
    scroll.jumpTo(0);
    await _draw(tester);
    expect(tile(0), findsOneWidget);
    // A catalog event may hide a book. Remove the previous result while the
    // filtered replacement is still waiting on the database.
    afterCatalogChange = Completer<List<PageColorHit>>();
    catalog.add(1);
    await _draw(tester);
    expect(tile(0), findsNothing);
    afterCatalogChange.complete([
      _hit(
        82,
        sky,
      ).withSwatches(const [BookmarkImageSwatch(rgb: amber, fraction: .24)]),
    ]);
    await _draw(tester);
    expect(tile(82), findsOneWidget);
    expect(tile(0), findsNothing);
    final amberSwatch = find.byTooltip('#E8A922 (24.0%)');
    await tester.ensureVisible(amberSwatch);
    await tester.tap(amberSwatch);
    await _draw(tester);
    expect(currentColor(), (rgb: amber, accuracy: accuracy));
    expect(amberQueries, [
      (color: (rgb: amber, accuracy: accuracy), offset: 0),
    ]);
    expect(tile(31), findsOneWidget);
    expect(tile(82), findsNothing);
    expect(opens, 1);
    expect(tester.takeException(), isNull);
    await unmountImagePreviews(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('瀑布流按长宽比排版，整页保留长图，分组合并同一本漫画并记住布局', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(820, 1500);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final tall = img.encodePng(img.Image(width: 30, height: 300));
    final first = _hit(0, 0xff0000);
    final secondPage = _hit(1, 0x880000);
    const other = PageColorHit(
      comicId: 5,
      chapterId: 12,
      page: 6,
      comicTitle: '夜航',
      chapterTitle: '第三话',
      path: '/test/other.cbz',
      revision: 'other',
      rgb: 0xff0000,
      score: 1,
    );
    PageColorHit? opened;
    Future<void> show() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            bookmarkThumbBytesProvider.overrideWith(
              (_, key) async => key.$2 == 0 ? tall : readerBookmarkPagePng,
            ),
          ],
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: Column(
                children: [
                  const PageColorDisplayControls(),
                  Expanded(
                    child: CustomScrollView(
                      slivers: [
                        PageColorGallery(
                          hits: [first, other, secondPage],
                          onOpen: (hit, _) => opened = hit,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await _draw(tester);
    }

    final display = find.byKey(const ValueKey('page-color-display-options'));
    Future<void> tapControl(String key) async {
      final option = find.byKey(ValueKey('page-color-$key'));
      expect(option, findsNothing);
      await tester.tap(display);
      await _draw(tester);
      expect(find.text('布局方式'), findsOneWidget);
      await tester.tap(option);
      await _draw(tester);
      expect(option, findsOneWidget);
      await tester.tap(display);
      await _draw(tester);
      expect(option, findsNothing);
    }

    Finder tile(PageColorHit hit) =>
        find.byKey(ValueKey(('page-color-hit', hit.chapterId, hit.page)));
    Finder group(int id) =>
        find.byKey(ValueKey(('page-color-comic-group', id)));
    final preview = find.descendant(
      of: tile(first),
      matching: find.byType(ImageRegionPreview),
    );
    Alignment? coverAlignment() =>
        tester.widget<ImageRegionPreview>(preview).coverAlignment;
    final raw = find.descendant(of: preview, matching: find.byType(RawImage));
    await show();
    expect(
      tester.getSize(tile(first)).height,
      greaterThan(tester.getSize(tile(other)).height),
    );
    expect(coverAlignment(), Alignment.topCenter);
    await drainImageRegionDecodes(tester);
    expect(tester.widget<RawImage>(raw).image!.height, lessThan(300));
    expect(group(4), findsNothing);
    await tapControl('layout-grid');
    expect(
      tester.getSize(tile(first)).height,
      tester.getSize(tile(other)).height,
    );
    expect(coverAlignment(), Alignment.topCenter);
    final originalWidth = tester.getSize(tile(first)).width;
    final zoom = find.descendant(
      of: find.byKey(const ValueKey('page-color-thumbnail-size')),
      matching: find.byType(AppSlider),
    );
    final track = tester.getRect(zoom);
    final drag = await tester.startGesture(
      Offset(track.left + track.width / 3, track.center.dy),
    );
    await drag.moveBy(const Offset(22, 0));
    await tester.pump();
    await drag.moveBy(const Offset(21, 0));
    await _draw(tester);
    expect(tester.getSize(tile(first)).width, greaterThan(originalWidth));
    expect(
      storage.getDouble(LibraryStorageKeys.pageColorThumbnailScale),
      isNull,
    );
    await drag.up();
    await _draw(tester);
    final savedScale = storage.getDouble(
      LibraryStorageKeys.pageColorThumbnailScale,
    );
    expect(savedScale, greaterThan(1));
    await tapControl('layout-full');
    expect(coverAlignment(), isNull);
    await drainImageRegionDecodes(tester);
    final whole = tester.widget<RawImage>(raw).image!;
    expect(whole.width / whole.height, closeTo(.1, .005));
    await tapControl('grouping-toggle');
    expect(
      find.descendant(of: group(4), matching: find.text('2 页')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: group(5), matching: find.text('1 页')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(tile(secondPage)).dy,
      lessThan(tester.getTopLeft(group(5)).dy),
    );
    await tester.tap(tile(other));
    expect(opened, same(other));
    expect(
      storage.getString(LibraryStorageKeys.pageColorDisplay),
      'full/grouped',
    );
    expect(
      storage.getString(LibraryStorageKeys.bookmarkOverviewLayout),
      isNull,
    );

    await unmountImagePreviews(tester);
    await tester.pumpAndSettle();
    await show();
    expect(group(4), findsOneWidget);
    expect(coverAlignment(), isNull);
    expect(tester.widget<AppSlider>(zoom).value, savedScale);
    await tapControl('layout-masonry');
    expect(coverAlignment(), Alignment.topCenter);
    await tapControl('grouping-toggle');
    expect(group(4), findsNothing);
    expect(
      tester.getSize(tile(first)).height,
      greaterThan(tester.getSize(tile(other)).height),
    );
    expect(tester.takeException(), isNull);
    await unmountImagePreviews(tester);
    await tester.pumpAndSettle();
  });
}
