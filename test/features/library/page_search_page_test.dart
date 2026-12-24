import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/router/reader_navigation.dart';
import 'package:flutter_starter/app/router/reader_route_page.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/domain/entities/page_color_index.dart';
import 'package:flutter_starter/features/library/presentation/pages/page_search_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_display.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_ocr_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_search_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/gallery_display_controls.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_browse_gallery.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_gallery.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/shared/providers/thumbnail_scale_provider.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart' show UiSearchField;

import '../../helpers/forui_test_app.dart';
import '../../helpers/overlay_semantics.dart';

class _Store extends Fake implements PageOcrStore {}

class _Reader extends Fake implements ReaderEngine {}

PageOcrIndexController _index(
  Future<void> Function() restore, {
  PageOcrStore? store,
}) => PageOcrIndexController(
  store: store ?? _Store(),
  reader: _Reader(),
  restore: restore,
  recognize: (_) async => throw UnimplementedError(),
  version: (_, _) async => throw UnimplementedError(),
  invalidate: (_) {},
);

Future<void> _show(
  WidgetTester tester,
  Widget app,
  List<Override> overrides,
) async {
  SharedPreferences.setMockInitialValues({});
  final storage = LocalStorage(await SharedPreferences.getInstance());
  await storage.setBool(LibraryStorageKeys.pageColorIndexEnabled, false);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        appDatabaseProvider.overrideWithValue(db),
        pageColorBrowseChaptersProvider.overrideWith((_) async => []),
        pageColorCoverageProvider.overrideWith(
          (_) async => const PageColorCoverage(
            totalPages: 90,
            eligiblePages: 90,
            indexedPages: 90,
            failedPages: 0,
          ),
        ),
        pageColorCatalogEventsProvider.overrideWith(
          (_) => const Stream.empty(),
        ),
        pageColorIndexEventsProvider.overrideWith((_) => const Stream.empty()),
        ...overrides,
      ],
      child: app,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('窄桌面内容区的大字深色工具栏保留筛选和索引，缩放及布局在显示设置里', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final width = ValueNotifier<double>(360);
    var restarts = 0;
    addTearDown(width.dispose);
    await _show(
      tester,
      MaterialApp(
        theme: ThemeData.dark().copyWith(platform: TargetPlatform.macOS),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: withForuiTheme(context, child),
        ),
        home: AppNavigationScope(
          layout: AppNavigationLayout.desktop,
          child: ValueListenableBuilder(
            valueListenable: width,
            builder: (_, width, child) => Center(
              child: SizedBox(width: width, child: child),
            ),
            child: const PageSearchPage(initialRgb: 0x63a7db),
          ),
        ),
      ),
      [
        pageSearchHitsProvider.overrideWith((_, _) async => []),
        pageOcrCoverageProvider.overrideWith(
          (_) => Stream.value(
            const PageOcrCoverage(indexedPages: 8730, totalPages: 8730),
          ),
        ),
        pageOcrIndexProvider.overrideWith(
          (ref) => _index(() async {
            restarts++;
          }, store: ref.watch(pageOcrStoreProvider)),
        ),
      ],
    );
    final color = find.byKey(const ValueKey('bookmark-image-color-filter'));
    final text = find.byKey(const ValueKey('page-search-text-filter'));
    final index = find.byKey(const ValueKey('page-search-index-menu'));
    final display = find.byKey(const ValueKey('page-color-display-options'));
    final zoom = find.byKey(const ValueKey('page-color-thumbnail-size'));
    expect(find.text('搜页'), findsOneWidget);
    expect(find.text('已显示 0 页'), findsOneWidget);
    expect(text, findsNothing);
    expect(tester.getCenter(display).dy, lessThan(tester.getTopLeft(color).dy));
    expect(
      tester.getCenter(index).dy,
      closeTo(tester.getCenter(display).dy, 2),
    );
    expect(zoom, findsNothing);
    await tester.tap(display);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PageSearchPage)),
    );
    await tester.tap(find.byTooltip('放大缩略图'));
    await tester.pumpAndSettle();
    expect(
      container.read(
        thumbnailScaleProvider(LibraryStorageKeys.pageColorThumbnailScale),
      ),
      1.25,
    );
    await tester.tap(find.byKey(const ValueKey('page-color-layout-grid')));
    await tester.pumpAndSettle();
    expect(
      container.read(pageColorDisplayProvider).layout,
      PageColorLayout.grid,
    );
    await tester.tap(display);
    await tester.pumpAndSettle();
    expect(zoom, findsNothing);
    width.value = 1120;
    await tester.pumpAndSettle();
    expect(zoom, findsOneWidget);
    expect(find.byTooltip('图片颜色 #63A7DB'), findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(color));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('图片颜色 #63A7DB'), findsOneWidget);
    expectOverlaySemanticsConnected(tester);
    await mouse.removePointer();
    await tester.pumpAndSettle();
    await tester.tap(index);
    await tester.pumpAndSettle();
    expect(find.text('已处理 8730 / 8730 页'), findsOneWidget);
    expectOverlaySemanticsConnected(tester);
    final restart = find.byTooltip('重新识别全部台词');
    await tester.tap(restart);
    await tester.pumpAndSettle();
    expect(find.text('重新识别全部台词？'), findsOneWidget);
    await tester.tap(find.text('开始重新识别'));
    await tester.pumpAndSettle();
    expect(restarts, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('手机搜页小屏大字下保持单行，显示设置内可管理索引', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final starts = <Completer<void>>[];
    await _show(
      tester,
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.8)),
          child: withForuiTheme(context, child),
        ),
        home: const PageSearchPage(),
      ),
      [
        pageOcrIndexProvider.overrideWith(
          (_) => _index(() {
            final ready = Completer<void>();
            starts.add(ready);
            return ready.future;
          }),
        ),
        pageOcrCoverageProvider.overrideWith(
          (_) => Stream.value(
            const PageOcrCoverage(indexedPages: 6, totalPages: 8),
          ),
        ),
      ],
    );
    expect(find.byTooltip('返回书架'), findsOneWidget);
    expect(find.text('0 页'), findsNothing);
    expect(find.text('搜页'), findsNothing);
    expect(find.byKey(const ValueKey('page-search-index-menu')), findsNothing);
    final search = find.byKey(const ValueKey('page-search-text-filter'));
    expect(tester.widget(search), isA<UiSearchField>());
    final input = tester.widget<TextField>(
      find.descendant(of: search, matching: find.byType(TextField)),
    );
    final border =
        WidgetStateProperty.resolveAs(
              input.decoration!.border!,
              const <WidgetState>{},
            )
            as ShapedInputBorder;
    expect(border.borderSide.style, BorderStyle.none);
    expect(input.decoration!.fillColor!.a, 0);
    final lens = find.descendant(
      of: search,
      matching: find.byIcon(AppIcons.search),
    );
    expect(
      tester.getRect(lens).left - tester.getRect(search).left,
      inInclusiveRange(6, 16),
    );
    final prompt = find.descendant(of: search, matching: find.text('搜索台词'));
    expect(prompt, findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('搜索台词')), findsWidgets);
    expect(
      tester.getRect(prompt).left - tester.getRect(lens).right,
      greaterThanOrEqualTo(6),
    );
    final color = find.byKey(const ValueKey('bookmark-image-color-filter'));
    final display = find.byKey(const ValueKey('page-color-display-options'));
    final zoom = find.byKey(const ValueKey('page-color-thumbnail-size'));
    expect(zoom, findsNothing);
    expect(tester.getCenter(color).dy, tester.getCenter(search).dy);
    expect(tester.getCenter(display).dy, tester.getCenter(search).dy);
    expect(input.style!.fontSize, 12);
    expect(tester.widget<Icon>(lens).size, 14);
    expect(
      tester.getSize(find.byType(GallerySearchToolbar)).height,
      closeTo(52, 2),
    );
    expect(tester.getSize(color), const Size.square(36));
    expect(tester.getSize(display), const Size.square(36));
    expect(tester.getRect(search).right, lessThan(tester.getRect(color).left));
    expect(tester.getRect(color).right, lessThan(tester.getRect(display).left));
    expect(starts, isEmpty);
    await tester.tap(display);
    await tester.pumpAndSettle();
    expect(zoom, findsOneWidget);
    expect(find.text('颜色索引'), findsOneWidget);
    final title = find.text('台词识别');
    final restart = find.byTooltip('重新识别全部台词');
    expect(title, findsOneWidget);
    await tester.ensureVisible(restart);
    expect(tester.getCenter(restart).dy, tester.getCenter(title).dy);
    expect(tester.getRect(restart).left, tester.getRect(title).right);
    await tester.tap(restart);
    await tester.pumpAndSettle();
    expect(find.text('重新识别全部台词？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(starts, isEmpty);
    await tester.ensureVisible(find.text('继续识别'));
    await tester.tap(find.text('继续识别'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('暂停识别'));
    starts.single.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续识别'));
    await tester.pumpAndSettle();
    starts.last.completeError(StateError('来源暂不可用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试识别'));
    await tester.pumpAndSettle();
    expect(starts, hasLength(3));
    await tester.tap(find.text('暂停识别'));
    starts.last.complete();
    await tester.pumpAndSettle();
    expect(display.hitTestable(), findsOneWidget);
    await tester.tap(display);
    await tester.pumpAndSettle();
    expect(search, findsOneWidget);
    expect(find.text('暂无可浏览的漫画页'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('手机搜页浏览、台词、颜色共用四种布局和当前选择，跳转原页后保持', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const hit = PageOcrHit(
      comicId: 7,
      chapterId: 18,
      page: 21,
      comicTitle: '雨后书店',
      chapterTitle: '城市漫游',
      snippet: '雨停了嗎？',
      revision: 'revision',
      path: '/chapter',
    );
    final validated = <PageOcrHit>[];
    final dialogueRows = Completer<List<PageOcrHit>>();
    final requests = <String>[];
    final colorRequests = <int>[];
    Object? openedLocation;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const PageSearchPage(initialRgb: 0x63a7db),
        ),
        GoRoute(
          path: AppRoutes.readerPath(hit.comicId),
          pageBuilder: (_, state) {
            final entry = state.extra as ReaderSearchEntry;
            openedLocation = entry.location;
            return ReaderRoutePage(
              key: state.pageKey,
              name: state.name,
              arguments: null,
              restorationId: null,
              coverTag: null,
              searchCover: entry.cover,
              reader: const Scaffold(body: Text('原页')),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await _show(
      tester,
      MaterialApp.router(routerConfig: router, builder: withForuiTheme),
      [
        pageOcrSearchProvider.overrideWith((_, request) {
          requests.add(request.query);
          return Stream.fromFuture(dialogueRows.future);
        }),
        pageOcrHitCurrentProvider.overrideWithValue((hit) async {
          validated.add(hit);
          return true;
        }),
        pageSearchHitsProvider.overrideWith((_, request) async {
          colorRequests.add(request.color.rgb);
          return [];
        }),
      ],
    );
    final search = find.byKey(const ValueKey('page-search-text-filter'));
    final color = find.byKey(const ValueKey('bookmark-image-color-filter'));
    final result = find.text('雨后书店 · 城市漫游 · 第 22 页');
    final container = ProviderScope.containerOf(tester.element(search));
    expect(colorRequests, [0x63a7db]);
    expect(find.byTooltip('图片颜色 #63A7DB'), findsOneWidget);

    await tester.enterText(search, '雨停了嗎');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(find.text('正在搜索台词'), findsOneWidget);
    dialogueRows.complete(const [hit]);
    await tester.pumpAndSettle();
    expect(requests, ['雨停了吗']);
    expect(find.byTooltip('按图片颜色筛选'), findsOneWidget);
    expect(result, findsOneWidget);
    final display = find.byKey(const ValueKey('page-color-display-options'));
    final card = find.byType(PageColorPageCard);
    void checkLayout(PageColorLayout layout) {
      expect(container.read(pageColorDisplayProvider).layout, layout);
      expect(tester.widget<PageColorPageCard>(card).display.layout, layout);
    }

    Future<void> showLayouts() async {
      await tester.tap(display);
      await tester.pumpAndSettle();
      for (final layout in PageColorLayout.values) {
        expect(
          find.byKey(ValueKey('page-color-layout-${layout.name}')),
          findsOneWidget,
        );
      }
    }

    Future<void> choose(PageColorLayout layout) async {
      await tester.tap(
        find.byKey(ValueKey('page-color-layout-${layout.name}')),
      );
      await tester.pumpAndSettle();
      await tester.tap(display);
      await tester.pumpAndSettle();
      checkLayout(layout);
    }

    checkLayout(PageColorLayout.masonry);
    await showLayouts();
    final limit = find.byKey(const ValueKey('page-color-limit-masonry-height'));
    await tester.ensureVisible(limit);
    await tester.tap(limit);
    await tester.pumpAndSettle();
    expect(
      tester.widget<PageColorPageCard>(card).display.limitMasonryHeight,
      isFalse,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('page-color-layout-list')),
    );
    await tester.pumpAndSettle();
    await choose(PageColorLayout.list);
    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pumpAndSettle();
    expect(
      container.read(pageColorDisplayProvider).layout,
      PageColorLayout.list,
    );
    await tester.enterText(search, '雨停了嗎');
    await tester.pumpAndSettle();
    checkLayout(PageColorLayout.list);
    final row = find.ancestor(of: result, matching: find.byType(AppContentRow));
    expect(row, findsOneWidget);
    double thumbnailWidth() => tester
        .getSize(find.byWidget(tester.widget<AppContentRow>(row).leading!))
        .width;
    final beforePinch = thumbnailWidth();
    final center = tester.getCenter(row);
    final left = await tester.startGesture(center - const Offset(40, 0));
    final right = await tester.startGesture(center + const Offset(40, 0));
    await left.moveBy(const Offset(-25, 0));
    await right.moveBy(const Offset(25, 0));
    await tester.pump();
    expect(thumbnailWidth(), greaterThan(beforePinch));
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    final storage = container.read(localStorageProvider);
    expect(
      storage.getDouble(LibraryStorageKeys.pageColorThumbnailScale),
      greaterThan(1),
    );
    for (final layout in [PageColorLayout.grid, PageColorLayout.full]) {
      await showLayouts();
      await choose(layout);
    }
    expect(storage.getString(LibraryStorageKeys.pageColorDisplay), 'full/flat');
    expect(storage.getString(LibraryStorageKeys.pageOcrView), isNull);
    container.invalidate(pageColorDisplayProvider);
    await tester.pumpAndSettle();
    checkLayout(PageColorLayout.full);
    await tester.tap(result);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('reader-cover-opening')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(validated, [hit]);
    expect(find.text('原页'), findsOneWidget);
    expect(
      openedLocation,
      AppRoutes.readerLocation(chapterId: hit.chapterId, page: hit.page),
    );
    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.byKey(const ValueKey('reader-cover-opening')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(result, findsOneWidget);

    await tester.tap(color);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('红色'));
    await tester.pumpAndSettle();
    expect(colorRequests, [0x63a7db, 0xe14848]);
    expect(find.text('搜索台词'), findsOneWidget);
    expect(result, findsNothing);
    expect(
      container.read(pageColorDisplayProvider).layout,
      PageColorLayout.full,
    );
    await showLayouts();
    await tester.tap(display);
    await tester.pumpAndSettle();
    await tester.tap(color);
    await tester.pumpAndSettle();

    await tester.enterText(search, '雨停了嗎');
    await tester.pumpAndSettle();
    checkLayout(PageColorLayout.full);
    await showLayouts();
    await choose(PageColorLayout.masonry);
    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pumpAndSettle();
    expect(result, findsNothing);
    expect(
      container.read(pageColorDisplayProvider).layout,
      PageColorLayout.masonry,
    );
    expect(
      container.read(pageColorDisplayProvider).limitMasonryHeight,
      isFalse,
    );
    expect(find.text('暂无可浏览的漫画页'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final layout in [PageColorLayout.list, PageColorLayout.masonry]) {
    testWidgets('手机台词${layout.label}在末行进入缓存范围时追加，换关键词重新查询第一页', (tester) async {
      tester.view.physicalSize = const Size(390, 235);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <({String query, int offset})>[];
      const firstQuery = '月光';
      final hitCount = pageOcrSearchPageSize * 2 + 2;
      await _show(
        tester,
        MaterialApp(builder: withForuiTheme, home: const PageSearchPage()),
        [
          pageOcrSearchProvider.overrideWith((_, request) {
            requests.add(request);
            final count = request.query == firstQuery ? hitCount : 1;
            return Stream.value([
              for (
                var page = request.offset;
                page < count && page <= request.offset + pageOcrSearchPageSize;
                page++
              )
                PageOcrHit(
                  comicId: 7,
                  chapterId: 18,
                  page: page,
                  comicTitle: '雨后书店',
                  chapterTitle: '城市漫游',
                  snippet: '${request.query}第${page + 1}处',
                  revision: 'revision',
                  path: '',
                ),
            ]);
          }),
        ],
      );
      final input = find.byKey(const ValueKey('page-search-text-filter'));
      final container = ProviderScope.containerOf(
        tester.element(input),
        listen: false,
      );
      await container
          .read(pageColorDisplayProvider.notifier)
          .update(layout: layout);
      await tester.enterText(input, firstQuery);
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).last)
          .position;
      if (layout == PageColorLayout.masonry) {
        // The first five taller gallery cards initially extend beyond the cache.
        expect(requests, [(query: firstQuery, offset: 0)]);
        position.jumpTo(
          position.maxScrollExtent - position.viewportDimension / 2,
        );
        await tester.pumpAndSettle();
      }
      expect(requests, [
        (query: firstQuery, offset: 0),
        (query: firstQuery, offset: pageOcrSearchPageSize),
      ]);
      final oldEnd = position.maxScrollExtent;
      position.jumpTo(oldEnd - position.viewportDimension / 2);
      await tester.pumpAndSettle();
      expect(position.pixels, lessThan(oldEnd));
      expect(requests.last, (
        query: firstQuery,
        offset: 2 * pageOcrSearchPageSize,
      ));
      expect(find.text('显示更多台词'), findsNothing);
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(requests.length, 3);
      expect(
        find.text('$firstQuery第$hitCount处', findRichText: true),
        findsOneWidget,
      );
      await tester.enterText(input, '日出');
      await tester.pumpAndSettle();
      expect(requests.last, (query: '日出', offset: 0));
      expect(position.pixels, 0);
      expect(find.text('日出第1处', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
