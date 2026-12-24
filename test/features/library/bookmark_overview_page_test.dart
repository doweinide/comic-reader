import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/router/reader_navigation.dart';
import 'package:flutter_starter/app/router/reader_route_page.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/shells/shell_canvas.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/presentation/bookmark_overview_filter.dart';
import 'package:flutter_starter/features/library/presentation/pages/bookmark_overview_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/desktop_collection_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_cover_export_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_image_color_index.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_palette_cache_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/bookmark_image_color_picker.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_bookmarks.dart';
import 'package:flutter_starter/features/library/presentation/widgets/gallery_image_card.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';

import '../../helpers/image_region_decodes.dart';
import '../../helpers/forui_test_app.dart';
import '../../helpers/overlay_semantics.dart';
import '../../helpers/reader_bookmark_cover.dart';

BookmarkOverviewEntry _entry(
  int id,
  String title, {
  int? comicId,
  int page = 0,
  String? category,
  String? note,
  Uint8List? snapshot,
}) => BookmarkOverviewEntry(
  bookmark: Bookmark(
    id: id,
    comicId: comicId ?? id,
    chapterId: id,
    page: page,
    category: category,
    note: note,
    snapshot: snapshot ?? readerBookmarkPagePng,
  ),
  comicTitle: title,
  chapter: Chapter(
    id: id,
    comicId: comicId ?? id,
    title: '第一话',
    path: '/chapter/$id',
    sortKey: '1',
  ),
);

Finder _filterButton(String field) =>
    find.byKey(ValueKey('bookmark-filter-$field'));

Future<void> _select(WidgetTester tester, String field, String option) async {
  await tester.tap(_filterButton(field));
  await tester.pumpAndSettle();
  final item = find.descendant(
    of: find.byType(FItem),
    matching: find.text(option),
  );
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  test('书签筛选复用同一快照，排名、标签和公开列表变化时更新结果', () {
    final first = _entry(1, 'HELLO', category: '推荐');
    final second = _entry(2, '第二本', note: 'Hello');
    final other = _entry(3, '第三本', category: '推荐');
    final items = [first, second, other];
    const all = (active: false, value: null);
    final filter = BookmarkOverviewFilter();
    final result = filter.select(items, tag: all, keyword: 'hello');
    expect(result, [first, second]);
    expect(filter.select(items, tag: all, keyword: 'hello'), same(result));
    final ranked = [second, other, first];
    final hits = filter.select(
      items,
      tag: all,
      keyword: 'hello',
      ranked: ranked,
    );
    expect(hits, [second, first]);
    expect(
      filter.select(items, tag: all, keyword: 'hello', ranked: ranked),
      same(hits),
    );
    expect(
      filter.select(items, tag: all, keyword: 'hello', ranked: [first, second]),
      [first, second],
    );
    expect(
      filter.select(items, tag: (active: true, value: null), keyword: 'hello'),
      [second],
    );
    expect(filter.select(items, tag: all, keyword: '推荐'), [first, other]);
    expect(filter.select([other], tag: all, keyword: '推荐'), [other]);
    expect(filter.select(items, tag: all, keyword: ''), same(items));
  });

  late LocalStorage storage;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
  });

  testWidgets('书签悬停放大预览可关闭并在两种布局间保留偏好', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 720);
    addTearDown(tester.view.reset);
    final entry = _entry(
      1,
      '普通比例书签',
      snapshot: img.encodePng(img.Image(width: 40, height: 56)),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkOverviewProvider.overrideWith((_) => Stream.value([entry])),
          bookmarkImageColorIndexProvider.overrideWith(
            (_) => BookmarkImageColorIndex((_, _, _) async => null),
          ),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: const BookmarkOverviewPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final controls = find.byKey(const ValueKey('bookmark-display-options'));
    final toggle = find.byKey(const ValueKey('bookmark-show-hover-preview'));
    final popup = find.byKey(const ValueKey('bookmark-hover-preview'));
    final tile = find.byKey(ValueKey(entry.bookmark.identity));
    final thumbnail = find
        .descendant(of: tile, matching: find.byType(Image))
        .first;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    const outside = Offset(-1, -1);
    await mouse.addPointer(location: outside);

    Future<void> hoverCover() async {
      await mouse.moveTo(outside);
      await tester.pump();
      await mouse.moveTo(tester.getCenter(thumbnail));
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> choose(Finder option) async {
      await tester.tap(controls);
      await tester.pumpAndSettle();
      await tester.tap(option);
      await tester.pumpAndSettle();
      await tester.tap(controls);
      await tester.pumpAndSettle();
    }

    await hoverCover();
    expect(popup, findsOneWidget);
    await choose(toggle);
    expect(popup, findsNothing);
    expect(
      storage.getBool(LibraryStorageKeys.bookmarkOverviewShowHoverPreview),
      isFalse,
    );
    await hoverCover();
    expect(popup, findsNothing);
    await choose(find.byKey(const ValueKey('bookmark-layout-grid')));
    expect(find.byType(BookmarkGrid), findsOneWidget);
    await hoverCover();
    expect(popup, findsNothing);
    await choose(toggle);
    await hoverCover();
    expect(popup, findsOneWidget);
    expect(thumbnail, findsOneWidget);
    await mouse.removePointer();
    await unmountImagePreviews(tester);
  });

  testWidgets('手机书签工具栏单行排列，搜索可叠加标签和颜色条件', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const BookmarkOverviewPage(rememberFilters: true),
        ),
        GoRoute(path: '/other', builder: (_, _) => const Scaffold()),
      ],
    );
    addTearDown(router.dispose);
    final bookmarks = StreamController<List<BookmarkOverviewEntry>>.broadcast();
    addTearDown(bookmarks.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkPaletteCacheProvider.overrideWithValue(null),
          bookmarkOverviewProvider.overrideWith((_) => bookmarks.stream),
          bookmarkImageSampleLoaderProvider.overrideWithValue(
            (entry, _, _) async => Uint8List.fromList(
              entry.bookmark.id == 2 ? [255, 70, 0, 255] : [99, 167, 219, 255],
            ),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return withForuiTheme(
              context,
              MediaQuery(
                data: media.copyWith(
                  textScaler: TextScaler.linear(
                    media.size.width <= 320 ? 1.8 : 1.2,
                  ),
                ),
                child: child!,
              ),
            );
          },
        ),
      ),
    );
    bookmarks.add(const []);
    await tester.pumpAndSettle();
    expect(find.text('还没有书签'), findsOneWidget);
    expect(find.text('搜索书签'), findsOneWidget);
    expect(find.text('书签'), findsNothing);
    expect(find.text('0 条书签'), findsNothing);
    expect(find.text('书签总览'), findsNothing);

    final items = [
      _entry(1, '海边', category: '对白', note: 'Sunset'),
      _entry(2, '山间', category: '对白', note: 'Sunset'),
      _entry(3, '午后', note: 'Sunset'),
      _entry(4, '清晨'),
    ];
    bookmarks.add(items);
    await tester.pumpAndSettle();
    expect(find.text('4 条书签'), findsNothing);
    final tile = find.byKey(ValueKey(items.first.bookmark.identity));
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
      storage.getDouble(LibraryStorageKeys.bookmarkOverviewThumbnailScale),
      closeTo(.9, .001),
    );

    final search = find.byKey(const ValueKey('bookmark-search'));
    expect(tester.widget(search), isA<UiSearchField>());
    final filter = find.byKey(const ValueKey('bookmark-image-color-filter'));
    final tag = _filterButton('标签');
    final display = find.byKey(const ValueKey('bookmark-display-options'));
    void expectToolbarInOneRow() {
      final input = tester.widget<TextField>(
        find.descendant(of: search, matching: find.byType(TextField)),
      );
      expect(input.style!.fontSize, 12);
      expect(tester.getSize(search).height, closeTo(36, 2));
      var right = tester.getRect(search).right;
      for (final button in [filter, tag, display]) {
        expect(tester.getSize(button), const Size.square(36));
        expect(tester.getCenter(button).dy, tester.getCenter(search).dy);
        expect(tester.getRect(button).left, greaterThan(right));
        right = tester.getRect(button).right;
        expect(button.hitTestable(), findsOneWidget);
      }
    }

    expectToolbarInOneRow();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(tag));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(find.text('标签', findRichText: true), findsOneWidget);
    expectOverlaySemanticsConnected(tester);
    tester.semantics.tap(find.semantics.byPredicate((n) => n.tooltip == '标签'));
    await tester.pumpAndSettle();
    expect(find.text('全部标签'), findsOneWidget);
    expectOverlaySemanticsConnected(tester);
    await mouse.removePointer();
    await tester.tap(find.text('全部标签'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('缩小缩略图'), findsNothing);
    await tester.tap(display);
    await tester.pumpAndSettle();
    expect(find.byTooltip('缩小缩略图').hitTestable(), findsOneWidget);
    await tester.tap(display);
    await tester.pumpAndSettle();

    await tester.enterText(search, ' SUNSET ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('午后'), findsOneWidget);
    expect(find.text('清晨'), findsNothing);

    await _select(tester, '标签', '对白');
    expect(find.text('海边'), findsOneWidget);
    expect(find.text('山间'), findsOneWidget);
    expect(find.text('午后'), findsNothing);

    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('天蓝色'));
    await tester.pumpAndSettle();
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.text('海边'), findsOneWidget);
    expect(find.text('山间'), findsNothing);

    router.go('/other');
    await tester.pumpAndSettle();
    router.go('/');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(bookmarks.hasListener, isTrue);
    bookmarks.add(items);
    await tester.pumpAndSettle();
    expect(find.text(' SUNSET '), findsOneWidget);
    expect(find.text('海边'), findsOneWidget);
    expect(find.text('山间'), findsNothing);
    expect(find.text('午后'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('bookmark-image-color-clear')));
    await tester.pumpAndSettle();
    expect(find.text('山间'), findsOneWidget);
    await _select(tester, '标签', '无标签');
    expect(find.text('午后'), findsOneWidget);
    expect(find.text('海边'), findsNothing);
    expect(find.text('清晨'), findsNothing);
    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.text('清晨'), findsOneWidget);

    tester.view.physicalSize = const Size(320, 820);
    await tester.pumpAndSettle();
    expectToolbarInOneRow();
    expect(search.hitTestable(), findsOneWidget);
    expect(
      find.descendant(of: search, matching: find.text('搜索书签')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('搜索书签')), findsWidgets);
    bookmarks.add([
      _entry(1, '海边', category: '对白'),
      _entry(2, '山间', category: '对白'),
      _entry(3, '午后', category: '风景'),
      _entry(4, '清晨', category: '风景'),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('没有符合条件的书签'), findsOneWidget);

    await _select(tester, '标签', '全部标签');
    expect(find.text('没有符合条件的书签'), findsNothing);
    expect(find.text('4 条书签'), findsNothing);
    expect(find.text('标签'), findsNothing);
    expect(tester.takeException(), isNull);

    await unmountImagePreviews(tester);
  });

  testWidgets('手机书签在加载时保留工具栏并区分返回入口', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('上一级')),
        ),
        GoRoute(
          path: '/bookmarks',
          builder: (_, _) => const BookmarkOverviewPage(),
        ),
      ],
    );
    addTearDown(router.dispose);
    final stream = StreamController<List<BookmarkOverviewEntry>>.broadcast();
    addTearDown(stream.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkPaletteCacheProvider.overrideWithValue(null),
          bookmarkOverviewProvider.overrideWith((_) => stream.stream),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => withForuiTheme(
            context,
            AppNavigationScope(
              layout: AppNavigationLayout.mobile,
              child: child!,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(router.push<void>('/bookmarks'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('正在读取书签'), findsOneWidget);
    expect(find.text('搜索书签'), findsOneWidget);
    final back = find.byTooltip('Back');
    final search = find.byKey(const ValueKey('bookmark-search'));
    expect(tester.getCenter(back).dy, tester.getCenter(search).dy);
    stream.addError(StateError('读取失败'));
    await tester.pumpAndSettle();
    expect(find.text('书签加载失败'), findsOneWidget);
    expect(find.byType(UiLoading), findsNothing);
    expect(search, findsOneWidget);
    stream.add(const []);
    await tester.pumpAndSettle();
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('上一级'), findsOneWidget);
    unawaited(router.push<void>('/bookmarks', extra: AppRouteOrigin.mobileTab));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('搜索书签'), findsOneWidget);
    expect(back, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('手机书签从入场首帧持续显示加载，快速返回不查询书签或启动取色', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 780);
    addTearDown(tester.view.reset);
    final entries = List.generate(180, (i) => _entry(i + 1, '书 $i'));
    final firstResult = Completer<List<BookmarkOverviewEntry>>();
    var subscriptions = 0;
    final sampled = <int>{};
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: '/bookmarks',
          pageBuilder: (_, state) => CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: const Duration(milliseconds: 500),
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
            child: const BookmarkOverviewPage(),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkPaletteCacheProvider.overrideWithValue(null),
          bookmarkOverviewProvider.overrideWith((_) {
            subscriptions++;
            return Stream.fromFuture(firstResult.future);
          }),
          bookmarkImageSampleLoaderProvider.overrideWithValue((
            entry,
            _,
            _,
          ) async {
            sampled.add(entry.bookmark.id);
            return null;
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
    Future<Element> startEntry() async {
      unawaited(router.push<void>('/bookmarks'));
      await tester.pump();
      await tester.pump();
      final indicator = tester.element(loading);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey('bookmark-display-options')),
        findsOneWidget,
      );
      expect(tester.element(loading), same(indicator));
      expect(find.text('正在读取书签'), findsOneWidget);
      final context = tester.element(find.byType(BookmarkOverviewPage));
      final entrance = ModalRoute.of(context)!.animation!;
      expect(
        entrance.status,
        AnimationStatus.forward,
        reason:
            'value=${entrance.value}, reduced=${MediaQuery.disableAnimationsOf(context)}',
      );
      expect(find.byType(BookmarkMasonry), findsNothing);
      expect(subscriptions, 0);
      expect(sampled, isEmpty);
      return indicator;
    }

    await startEntry();
    router.pop();
    await tester.pumpAndSettle();
    expect(subscriptions, 0);
    final indicator = await startEntry();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(subscriptions, 1);
    expect(tester.element(loading), same(indicator));
    expect(sampled, isEmpty);
    firstResult.complete(entries);
    // Include mounted cache rows even though they are outside the paint range.
    final cards = find.byType(GalleryImageCard, skipOffstage: false);
    for (var i = 0; i < 8 && cards.evaluate().isEmpty; i++) {
      await tester.pump();
    }
    final firstCount = cards.evaluate().length;
    expect(firstCount, greaterThan(0));
    expect(loading, findsNothing);
    final scroll = find.byKey(const PageStorageKey('bookmark-overview-scroll'));
    final viewport = tester.getRect(scroll);
    for (final card in cards.evaluate()) {
      expect(
        tester
            .getRect(find.byWidget(card.widget, skipOffstage: false))
            .overlaps(viewport),
        isTrue,
      );
    }
    final firstSlivers = tester.widget<CustomScrollView>(scroll).slivers;
    await tester.pump();
    expect(cards.evaluate().length, greaterThan(firstCount));
    expect(tester.widget<CustomScrollView>(scroll).slivers, same(firstSlivers));
    await tester.pumpAndSettle();
    expect(subscriptions, 1);
    expect(find.byType(BookmarkMasonry), findsOneWidget);
    expect(sampled, isNotEmpty);
    expect(sampled.length, lessThan(entries.length));
    await unmountImagePreviews(tester);
  });

  testWidgets('桌面收藏切换页面书签后保留标签和颜色条件', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1120, 820);
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: AppRoutes.bookmarks,
      routes: [
        GoRoute(
          path: AppRoutes.bookmarks,
          builder: (_, _) =>
              const DesktopCollectionPage(bookmarksSelected: true),
        ),
        GoRoute(
          path: AppRoutes.collections,
          builder: (_, _) => const Scaffold(),
        ),
      ],
    );
    addTearDown(router.dispose);
    final bookmarks = [
      _entry(1, '海边', category: '对白'),
      _entry(2, '山间', category: '对白'),
      _entry(3, '云朵', category: '风景'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkPaletteCacheProvider.overrideWithValue(null),
          bookmarkOverviewProvider.overrideWith((_) => Stream.value(bookmarks)),
          bookmarkImageSampleLoaderProvider.overrideWithValue((
            entry,
            _,
            _,
          ) async {
            return Uint8List.fromList(
              entry.bookmark.id == 2 ? [255, 70, 0, 255] : [99, 167, 219, 255],
            );
          }),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: withForuiTheme,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('返回书架'), findsNothing);
    await _select(tester, '标签', '对白');
    await tester.tap(find.byKey(const ValueKey('bookmark-image-color-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('天蓝色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('页面书签'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3 条书签'), findsOneWidget);

    router.go(AppRoutes.collections);
    await tester.pumpAndSettle();
    expect(find.byType(BookmarkOverviewPage), findsNothing);
    router.go(AppRoutes.bookmarks);
    await tester.pumpAndSettle();
    expect(find.text('1 / 3 条书签'), findsOneWidget);
    expect(find.text('海边'), findsOneWidget);
    expect(find.text('山间'), findsNothing);
    expect(find.text('云朵'), findsNothing);
    await unmountImagePreviews(tester);
  });

  testWidgets('图片取色按相似度排序，支持叠加标签与清除筛选', (tester) async {
    final items = [
      _entry(1, '暖色封面', category: '室内'),
      _entry(2, '远山', category: '风景'),
      _entry(3, '天空', category: '风景'),
    ];
    final calls = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkPaletteCacheProvider.overrideWithValue(null),
          bookmarkOverviewProvider.overrideWith((_) => Stream.value(items)),
          bookmarkImageSampleLoaderProvider.overrideWithValue((
            entry,
            _,
            _,
          ) async {
            calls.add(entry.bookmark.id);
            final rgb = switch (entry.bookmark.id) {
              1 => [255, 70, 0],
              2 => [110, 155, 198],
              _ => [99, 167, 219],
            };
            return Uint8List.fromList([...rgb, 255]);
          }),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: const BookmarkOverviewPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('bookmark-image-color-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('天蓝色'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3 条书签'), findsOneWidget);
    expect(find.text('暖色封面'), findsNothing);
    expect(
      tester
          .widget<BookmarkMasonry>(find.byType(BookmarkMasonry))
          .items
          .map((item) => item.comicTitle),
      ['天空', '远山'],
    );
    // Clicking a preset updates results while the picker stays open.
    expect(
      find.byKey(const ValueKey('bookmark-image-color-hex')),
      findsOneWidget,
    );
    await tester.tap(find.text('书签总览'));
    await tester.pumpAndSettle();
    await _select(tester, '标签', '室内');
    expect(find.text('没有符合条件的书签'), findsOneWidget);
    await tester.tap(find.text('清除筛选'));
    await tester.pumpAndSettle();
    expect(find.text('3 条书签'), findsOneWidget);
    expect(
      tester
          .widget<BookmarkImageColorPicker>(
            find.byType(BookmarkImageColorPicker),
          )
          .value,
      isNull,
    );
    expect(calls, unorderedEquals([1, 2, 3]));
    await unmountImagePreviews(tester);
  });

  testWidgets('书签退页和回滚复用列表及选区位图，来源变化后读取新图', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 780);
    addTearDown(tester.view.reset);
    await storage.setString(LibraryStorageKeys.bookmarkOverviewLayout, 'grid');
    final results = StreamController<List<BookmarkOverviewEntry>>();
    addTearDown(results.close);
    var subscriptions = 0;
    final original = 'sha256-file:${'a' * 64}';
    final updated = 'sha256-file:${'b' * 64}';
    const chapter = Chapter(
      id: 1,
      comicId: 1,
      path: '/book',
      title: '章节',
      sortKey: '1',
    );
    BookmarkOverviewEntry cover(String revision) => BookmarkOverviewEntry(
      chapter: chapter,
      comicTitle: '选区书签',
      sourceRevision: revision,
      bookmark: const Bookmark(
        id: 1,
        comicId: 1,
        chapterId: 1,
        page: 0,
        coverCrop: BookmarkCoverCrop(left: .2, top: 0, width: .8, height: 1),
      ),
    );
    final further = List.generate(45, (i) => _entry(i + 2, '后续书签'));
    final reads = <String?>[];
    final router = GoRouter(
      initialLocation: '/bookmarks',
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: '/bookmarks',
          pageBuilder: (_, state) => CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: const Duration(milliseconds: 500),
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
            child: const BookmarkOverviewPage(),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkOverviewProvider.overrideWith((_) {
            subscriptions++;
            return results.stream;
          }),
          bookmarkImageColorIndexProvider.overrideWith(
            (_) => BookmarkImageColorIndex((_, _, _) async => null),
          ),
          bookmarkThumbBytesProvider.overrideWith((_, key) async {
            reads.add(key.$3);
            return readerBookmarkPagePng;
          }),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: withForuiTheme,
        ),
      ),
    );
    final loading = find.text('正在读取书签');
    final thumbnail = find.descendant(
      of: find.byType(ImageRegionPreview),
      matching: find.byType(RawImage),
    );
    Future<void> waitForCover() async {
      await drainImageRegionDecodes(tester);
      expect(thumbnail, findsOneWidget);
    }

    try {
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(subscriptions, 1);
      expect(loading, findsOneWidget);
      results.add([cover(original), ...further]);
      await tester.pumpAndSettle();
      await waitForCover();
      expect(reads, [original]);

      final scroll = find.byKey(
        const PageStorageKey('bookmark-overview-scroll'),
      );
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(of: scroll, matching: find.byType(Scrollable))
                .first,
          )
          .position;
      position.jumpTo(tester.getSize(scroll).height * 4);
      await tester.pumpAndSettle();
      expect(find.byType(ImageRegionPreview), findsNothing);
      position.jumpTo(0);
      await tester.pumpAndSettle();
      await waitForCover();
      expect(reads, [original]);

      router.go('/');
      await tester.pumpAndSettle();
      unawaited(router.push<void>('/bookmarks'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(loading, findsNothing);
      expect(find.byType(UiLoading), findsOneWidget);
      expect(find.byType(GalleryImageCard, skipOffstage: false), findsNothing);
      await tester.pumpAndSettle();
      await waitForCover();
      expect(subscriptions, 1);
      expect(reads, [original]);

      router.pop();
      await tester.pumpAndSettle();
      results.add([cover(updated), ...further]);
      await tester.pump();
      router.go('/bookmarks');
      await tester.pumpAndSettle();
      await waitForCover();
      expect(subscriptions, 1);
      expect(reads, [original, updated]);
    } finally {
      await unmountImagePreviews(tester);
    }
  });

  for (final layout in ['grid', 'masonry']) {
    testWidgets('一千本漫画的分组书签只挂载附近卡片，快速滚动结束后补图（$layout）', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 760);
      addTearDown(tester.view.reset);
      await storage.setBool(LibraryStorageKeys.bookmarkOverviewGrouped, true);
      await storage.setString(
        LibraryStorageKeys.bookmarkOverviewLayout,
        layout,
      );
      final entries = List.generate(1000, (i) => _entry(i, '书 $i'));
      final items = BookmarkOverviewList.fromMerged({
        for (final entry in entries) entry.bookmark.identity: entry,
      }, (a, b) => a.bookmark.id.compareTo(b.bookmark.id));
      final sampled = <int>{};
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            bookmarkPaletteCacheProvider.overrideWithValue(null),
            bookmarkOverviewProvider.overrideWith((_) => Stream.value(items)),
            bookmarkImageSampleLoaderProvider.overrideWithValue((
              entry,
              _,
              _,
            ) async {
              sampled.add(entry.bookmark.id);
              return null;
            }),
          ],
          child: MaterialApp(
            builder: withForuiTheme,
            home: const BookmarkOverviewPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cards = find.byType(GalleryImageCard, skipOffstage: false);
      final scroll = tester
          .widget<CustomScrollView>(
            find.byKey(const PageStorageKey('bookmark-overview-scroll')),
          )
          .controller!;
      expect(cards.evaluate().length, inInclusiveRange(1, 10));
      expect(sampled, contains(0));
      final first = tester.widget(cards.first);
      scroll.jumpTo(3);
      await tester.pump();
      expect(tester.widget(cards.first), same(first));

      // A high-velocity animation passes through several screens. Newly
      // mounted rows must not request their palettes until it slows down.
      await tester.pumpAndSettle();
      sampled.clear();
      final moving = scroll.animateTo(
        12000,
        duration: const Duration(milliseconds: 300),
        curve: Curves.linear,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 50));
      expect(sampled, isEmpty);
      expect(cards, findsNothing);
      await tester.pumpAndSettle();
      await moving;
      expect(cards, findsWidgets);
      expect(sampled, isNotEmpty);
      expect(sampled, everyElement(greaterThan(20)));
      sampled.clear();
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, .01));
      expect(
        find.byKey(ValueKey(items.last.bookmark.identity)),
        findsOneWidget,
      );
      expect(cards.evaluate().length, lessThan(12));
      expect(sampled, contains(999));
      expect(sampled.length, lessThan(20));
      await unmountImagePreviews(tester);
    });
  }

  testWidgets('书签向前后各预读一屏，进入视口复用已加载的原页', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.reset);
    await storage.setString(LibraryStorageKeys.bookmarkOverviewLayout, 'grid');
    const chapter = Chapter(
      id: 1,
      comicId: 1,
      path: '/book',
      title: '章节',
      sortKey: '1',
    );
    final items = [
      for (var i = 0; i < 100; i++)
        BookmarkOverviewEntry(
          chapter: chapter,
          comicTitle: '预览',
          sourceRevision: 'edition',
          bookmark: Bookmark(
            id: i + 1,
            comicId: 1,
            chapterId: chapter.id,
            page: i,
          ),
        ),
    ];
    final reads = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkPaletteCacheProvider.overrideWithValue(null),
          bookmarkOverviewProvider.overrideWith((_) => Stream.value(items)),
          bookmarkImageSampleLoaderProvider.overrideWithValue(
            (_, _, _) async => null,
          ),
          bookmarkThumbBytesProvider.overrideWith((_, key) async {
            expect(key.$3, 'edition');
            reads.add(key.$2);
            return readerBookmarkPagePng;
          }),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: const BookmarkOverviewPage(),
        ),
      ),
    );
    try {
      await tester.pumpAndSettle();
      final scroll = find.byKey(
        const PageStorageKey('bookmark-overview-scroll'),
      );
      final viewport = tester.getRect(scroll);
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(of: scroll, matching: find.byType(Scrollable))
                .first,
          )
          .position;
      // Jump clear of both the current viewport and its cache. Rows within
      // either adjacent screen should have images before we reverse direction.
      reads.clear();
      position.jumpTo(viewport.height * 4);
      await tester.pump();
      await tester.pump();
      expect(reads, isNotEmpty);
      for (final page in reads) {
        final card = find.byKey(
          ValueKey(items[page].bookmark.identity),
          skipOffstage: false,
        );
        expect(
          tester.getRect(card).overlaps(viewport),
          isTrue,
          reason: '第 $page 页抢先预读',
        );
      }
      await tester.pumpAndSettle();
      final nearby = [
        for (final item in items)
          if (find
              .byKey(ValueKey(item.bookmark.identity), skipOffstage: false)
              .evaluate()
              .isNotEmpty)
            (
              page: item.bookmark.page,
              center: tester
                  .getCenter(
                    find.byKey(
                      ValueKey(item.bookmark.identity),
                      skipOffstage: false,
                    ),
                  )
                  .dy,
            ),
      ];
      for (final direction in [-1, 1]) {
        final row = nearby.firstWhere(
          (row) => direction < 0
              ? row.center < viewport.top - 250 &&
                    row.center > viewport.top - viewport.height
              : row.center > viewport.bottom + 250 &&
                    row.center < viewport.bottom + viewport.height,
        );
        expect(reads, contains(row.page));
        final count = reads.where((page) => page == row.page).length;
        final original = position.pixels;
        position.jumpTo(original + row.center - viewport.center.dy);
        await tester.pumpAndSettle();
        expect(reads.where((page) => page == row.page), hasLength(count));
        position.jumpTo(original);
        await tester.pumpAndSettle();
      }
      expect(reads.toSet().length, lessThan(items.length));
    } finally {
      await unmountImagePreviews(tester);
    }
  });

  testWidgets('同页两个选区各有色板，点击色块只保留对应分镜', (tester) async {
    const chapter = Chapter(
      id: 7,
      comicId: 1,
      title: '第七章',
      path: '/7',
      sortKey: '7',
    );
    BookmarkOverviewEntry entry(double left, String note) =>
        BookmarkOverviewEntry(
          chapter: chapter,
          comicTitle: '不同时刻',
          bookmark: Bookmark(
            id: 9,
            comicId: 1,
            chapterId: chapter.id,
            page: 8,
            entryId: Bookmark.newEntryId(),
            note: note,
            coverCrop: BookmarkCoverCrop(
              left: left,
              top: 0,
              width: .5,
              height: 1,
            ),
          ),
        );
    final sunrise = entry(0, '日出');
    final midnight = entry(.5, '深夜');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkPaletteCacheProvider.overrideWithValue(null),
          bookmarkOverviewProvider.overrideWith(
            (_) => Stream.value([sunrise, midnight]),
          ),
          bookmarkThumbBytesProvider.overrideWith(
            (_, _) async => readerBookmarkPagePng,
          ),
          bookmarkImageSampleLoaderProvider.overrideWithValue(
            (entry, _, _) async => Uint8List.fromList(
              entry.bookmark.coverCrop!.left == 0
                  ? [255, 16, 0, 255]
                  : [0, 102, 255, 255],
            ),
          ),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: const BookmarkOverviewPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final dayTile = find.byKey(ValueKey(sunrise.bookmark.identity));
    final nightTile = find.byKey(ValueKey(midnight.bookmark.identity));
    expect(
      find.descendant(
        of: dayTile,
        matching: find.byTooltip('#FF1000 (100.0%)'),
      ),
      findsOneWidget,
    );
    final blue = find.descendant(
      of: nightTile,
      matching: find.byTooltip('#0066FF (100.0%)'),
    );
    expect(blue, findsOneWidget);
    await tester.tap(blue);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2 条书签'), findsOneWidget);
    expect(dayTile, findsNothing);
    expect(nightTile, findsOneWidget);
    await tester.tap(find.text('清除筛选'));
    await tester.pumpAndSettle();
    expect(dayTile, findsOneWidget);
    expect(nightTile, findsOneWidget);
    await unmountImagePreviews(tester);
  });

  testWidgets('总览卡片布局与按书分组可组合，同名书独立且筛选和原页跳转保留', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 1600);
    addTearDown(tester.view.reset);
    final items = [
      _entry(1, '同名漫画', comicId: 10, page: 6, category: '对白'),
      _entry(2, '同名漫画', comicId: 10, category: '风景'),
      _entry(3, '同名漫画', comicId: 11, category: '对白'),
      _entry(4, '其他漫画', comicId: 12),
    ];
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            id: const Value(10),
            title: '同名漫画',
            sourcePath: '/book/10',
            sortKey: '10',
          ),
        );
    Object? capturedExtra;
    String? openedComic;
    String? capturedPath;
    final savedCover = Completer<(String, Uint8List)>();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const ShellPageSurface(child: BookmarkOverviewPage()),
        ),
        GoRoute(
          path: AppRoutes.comicDetail,
          builder: (_, state) {
            openedComic = state.pathParameters['comicId'];
            return const Scaffold(body: Text('detail-mock'));
          },
        ),
        GoRoute(
          path: AppRoutes.reader,
          pageBuilder: (_, state) {
            capturedExtra = state.extra;
            capturedPath = state.uri.path;
            return ReaderRoutePage(
              key: state.pageKey,
              name: state.name,
              arguments: null,
              restorationId: null,
              coverTag: (state.extra as ReaderCoverEntry).coverTag,
              reader: const Scaffold(body: Text('reader-mock')),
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
          bookmarkPaletteCacheProvider.overrideWithValue(null),
          bookmarkOverviewProvider.overrideWith((_) => Stream.value(items)),
          bookmarkCoverExporterProvider.overrideWith(
            (ref) =>
                BookmarkCoverExporter(ref.watch(comicRepositoryProvider), ({
                  required dialogTitle,
                  required name,
                  required extension,
                  required bytes,
                }) async {
                  savedCover.complete((name, bytes));
                  return '/output/$name';
                }),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return withForuiTheme(
              context,
              MediaQuery(
                data: media.copyWith(
                  textScaler: TextScaler.linear(
                    media.size.width <= 320 ? 1.8 : 1,
                  ),
                ),
                child: child!,
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final display = find.byKey(const ValueKey('bookmark-display-options'));
    final grid = find.byKey(const ValueKey('bookmark-layout-grid'));
    final masonry = find.byKey(const ValueKey('bookmark-layout-masonry'));
    final grouping = find.byKey(const ValueKey('bookmark-grouping-toggle'));
    Finder group(int comicId) =>
        find.byKey(ValueKey(('bookmark-comic-group', comicId)));

    Future<void> chooseDisplayOption(Finder option) async {
      await tester.tap(display);
      await tester.pumpAndSettle();
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(find.text('布局方式'), findsOneWidget);
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(option, findsNothing);
    }

    expect(find.byType(BookmarkMasonry), findsOneWidget);
    expect(find.byType(BookmarkGrid), findsNothing);
    expect(grid, findsNothing);
    expect(grouping, findsNothing);
    await tester.tap(display);
    await tester.pumpAndSettle();
    expect(grid, findsOneWidget);
    expect(grouping, findsOneWidget);
    expect(find.byKey(const ValueKey('bookmark-layout-list')), findsNothing);
    await tester.tap(display);
    await tester.pumpAndSettle();
    final firstTile = find.byKey(ValueKey(items.first.bookmark.identity));
    Future<void> openMenu(Finder target) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.descendant(of: firstTile, matching: target)),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kPressTimeout * 2);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
      expect(find.text('导出书签封面'), findsOneWidget);
    }

    Future<void> openDetails(Finder target) async {
      await openMenu(target);
      await tester.tap(find.text('打开书籍详情'));
      await tester.pumpAndSettle();
      expect(openedComic, '10');
      expect(find.text('detail-mock'), findsOneWidget);
      expect(capturedPath, isNull);
      router.pop();
      await tester.pumpAndSettle();
    }

    await openDetails(find.byType(Image));
    final defaultWidth = tester.getSize(firstTile).width;
    await tester.tap(find.byTooltip('放大缩略图'));
    await tester.pumpAndSettle();
    final enlargedWidth = tester.getSize(firstTile).width;
    expect(enlargedWidth, greaterThan(defaultWidth));
    expect(
      storage.getDouble(LibraryStorageKeys.bookmarkOverviewThumbnailScale),
      greaterThan(1),
    );

    await chooseDisplayOption(grid);
    expect(find.byType(BookmarkGrid), findsOneWidget);
    expect(find.byType(BookmarkMasonry), findsNothing);
    expect(tester.getSize(firstTile).width, enlargedWidth);
    await tester.tap(find.byTooltip('缩小缩略图'));
    await tester.pumpAndSettle();
    expect(tester.getSize(firstTile).width, defaultWidth);

    final fitWidth = find.byKey(const ValueKey('bookmark-fit-width-toggle'));
    await chooseDisplayOption(fitWidth);
    final fittedWidth = tester.getSize(firstTile).width;
    expect(fittedWidth, isNot(defaultWidth));
    await chooseDisplayOption(grouping);
    for (final item in items) {
      expect(
        tester.getSize(find.byKey(ValueKey(item.bookmark.identity))).width,
        closeTo(fittedWidth, .01),
      );
    }
    await chooseDisplayOption(fitWidth);
    expect(group(10), findsOneWidget);
    expect(group(11), findsOneWidget);
    expect(group(12), findsOneWidget);
    expect(
      find.descendant(of: group(10), matching: find.text('2 条书签')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: group(11), matching: find.text('1 条书签')),
      findsOneWidget,
    );
    expect(
      tester.widget<GroupedBookmarks>(find.byType(GroupedBookmarks)).grid,
      isTrue,
    );

    await _select(tester, '标签', '对白');
    expect(find.text('2 / 4 条书签'), findsOneWidget);
    expect(group(10), findsOneWidget);
    expect(group(11), findsOneWidget);
    expect(group(12), findsNothing);
    expect(
      find.descendant(of: group(10), matching: find.text('1 条书签')),
      findsOneWidget,
    );

    for (final size in [
      const Size(1200, 1000),
      const Size(360, 820),
      const Size(320, 820),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      if (size.width == 360) {
        await tester.tap(display);
        await tester.pumpAndSettle();
        final shrink = find.byTooltip('缩小缩略图');
        for (var i = 0; i < 2; i++) {
          await tester.tap(shrink);
          await tester.pumpAndSettle();
        }
        expect(
          storage.getDouble(LibraryStorageKeys.bookmarkOverviewThumbnailScale),
          .5,
        );
        expect(tester.getSize(firstTile).width, lessThan(defaultWidth));
        await tester.tap(display);
        await tester.pumpAndSettle();
      }
      for (final button in [masonry, grid]) {
        await chooseDisplayOption(button);
        expect(
          find.text('2 / 4 条书签'),
          size.width > appCompactNavigationWidth
              ? findsOneWidget
              : findsNothing,
        );
        expect(group(12), findsNothing);
        expect(tester.takeException(), isNull);
      }
    }

    tester.view.physicalSize = const Size(1200, 1000);
    await tester.pumpAndSettle();
    await chooseDisplayOption(grouping);
    expect(group(10), findsNothing);
    expect(find.byType(BookmarkGrid), findsOneWidget);
    expect(find.text('2 / 4 条书签'), findsOneWidget);
    await openDetails(find.text('第一话 · P7'));
    final tile = find.ancestor(
      of: find.text('第一话 · P7'),
      matching: find.byType(GalleryImageCard),
    );
    expect(
      find.descendant(of: tile, matching: find.byTooltip('打开阅读器')),
      findsNothing,
    );
    await tester.tap(find.descendant(of: tile, matching: find.byType(Hero)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.byKey(const ValueKey('reader-cover-opening')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(capturedPath, AppRoutes.readerPath(10));
    expect(
      (capturedExtra as ReaderCoverEntry).bookmark,
      same(items.first.bookmark),
    );
    expect(tester.takeException(), isNull);

    router.pop();
    await tester.pumpAndSettle();
    await openMenu(find.text('第一话 · P7'));
    await tester.tap(find.text('导出书签封面'));
    for (var attempt = 0; attempt < 60 && !savedCover.isCompleted; attempt++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    expect(savedCover.isCompleted, isTrue);
    final (name, bytes) = await savedCover.future;
    expect(name, '同名漫画-书签-P7-1.png');
    final exported = img.decodePng(bytes)!;
    final snapshot = img.decodePng(items.first.bookmark.snapshot!)!;
    expect(
      (exported.width, exported.height),
      (snapshot.width, snapshot.height),
    );
    await tester.pumpAndSettle();
    expect(find.text('已导出书签封面'), findsOneWidget);

    await unmountImagePreviews(tester);
  });
}
