import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_spread_layout.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/reader/presentation/views/single_page_view.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/favorite_page_overlay.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';

import '../../helpers/forui_test_app.dart';

const _chapterPath = '/spread';

/// 保留真实版式与视口上报，只隔离数据库保存及预取。
class _SpreadViewController extends ReaderController {
  _SpreadViewController({
    required this.config,
    required this.initialPage,
    this.initialWidePages = const {},
    this.favorites = const {},
  });

  final ReaderConfig config;
  final int initialPage;
  final Set<int> initialWidePages;
  final Set<(String, int)> favorites;
  final viewportCommits = <int>[];
  final exitAnchors = <int>[];
  bool _animateNext = false;

  @override
  ReaderSession build() {
    final layout = ReaderSpreadLayout.build(
      pageCount: 7,
      doublePage: config.mode == ReaderMode.doublePage,
      coverAlone: config.coverAlone,
      widePages: initialWidePages,
    );
    return ReaderSession(
      chapters: const [
        Chapter(
          id: 1,
          comicId: 1,
          title: '双页回归',
          path: _chapterPath,
          sortKey: '1',
        ),
      ],
      chapterIndex: 0,
      pages: [
        for (var page = 0; page < 7; page++)
          PageEntry(index: page, name: '$page.png'),
      ],
      spreads: layout.spreads,
      spreadIndexByPage: layout.spreadIndexByPage,
      widePages: initialWidePages,
      pageIndex: initialPage,
      renderWindowStart: 0,
      renderWindowEnd: 6,
      config: config,
      favoritePages: favorites,
    );
  }

  @override
  void setPage(int pageIndex, {bool animateScroll = false}) {
    _animateNext = animateScroll;
    state = state.copyWith(pageIndex: pageIndex, clearPreview: true);
  }

  @override
  bool consumeAnimateProgrammaticScroll() {
    final animate = _animateNext;
    _animateNext = false;
    return animate;
  }

  @override
  void syncViewportPage(int pageIndex) {
    viewportCommits.add(pageIndex);
    setPage(pageIndex);
  }

  /// 模拟尺寸解析完成后发布新分组，保持原物理阅读锚点。
  void acceptDimensions(int page, Size size) {
    if (size.width <= size.height) return;
    final widePages = {...state.widePages, page};
    final layout = ReaderSpreadLayout.build(
      pageCount: state.pages.length,
      doublePage: state.usesDoublePage,
      coverAlone: state.config.coverAlone,
      widePages: widePages,
    );
    state = state.copyWith(
      widePages: widePages,
      spreads: layout.spreads,
      spreadIndexByPage: layout.spreadIndexByPage,
    );
  }

  @override
  Future<void> onExit() async {
    exitAnchors.add(state.pageIndex);
  }
}

void main() {
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
  );

  Finder pageFinder(int page) => find.byWidgetPredicate(
    (widget) => widget is PageImage && widget.pageIndex == page,
  );

  List<int> visiblePages(WidgetTester tester) {
    final viewport =
        Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
    final pages = <(int, double)>[];
    for (final element in find.byType(PageImage).evaluate()) {
      final finder = find.byElementPredicate(
        (candidate) => candidate == element,
      );
      final rect = tester.getRect(finder);
      final intersection = rect.intersect(viewport);
      if (intersection.width < 1 || intersection.height < 1) continue;
      pages.add(((element.widget as PageImage).pageIndex, rect.center.dx));
    }
    pages.sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final page in pages) page.$1];
  }

  void expectImagePainted(WidgetTester tester, int page) {
    final images = tester.widgetList<RawImage>(
      find.descendant(of: pageFinder(page), matching: find.byType(RawImage)),
    );
    expect(
      images.any((image) => image.image != null),
      isTrue,
      reason: '物理页 $page 应实际解码并展示图片',
    );
  }

  Future<void> settleImages(WidgetTester tester) async {
    await tester.pumpAndSettle();
    // 图片编解码在引擎中异步完成，不能只等 Flutter 已排队的帧。
    for (var attempt = 0; attempt < 20; attempt++) {
      final images = tester
          .widgetList<RawImage>(find.byType(RawImage))
          .toList();
      if (images.isNotEmpty && images.every((image) => image.image != null)) {
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  Future<(_SpreadViewController, ProviderContainer)> pumpReader(
    WidgetTester tester, {
    ReaderMode mode = ReaderMode.doublePage,
    ReadingDirection direction = ReadingDirection.ltr,
    int initialPage = 2,
    int pageTurnAnimMs = 0,
    Size size = const Size(1000, 600),
    Set<int> widePages = const {},
    Set<(String, int)> favorites = const {},
    Completer<Size>? pendingDimensions,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _SpreadViewController(
      config: ReaderConfig(
        mode: mode,
        direction: direction,
        pageTurnAnimMs: pageTurnAnimMs,
      ),
      initialPage: initialPage,
      initialWidePages: widePages,
      favorites: favorites,
    );
    final container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(() => controller),
        pageBytesProvider.overrideWith((ref, key) async => png),
        pageDimensionsProvider.overrideWith((ref, key) async {
          if (key.$2 == 1 && pendingDimensions != null) {
            return pendingDimensions.future;
          }
          return widePages.contains(key.$2)
              ? const Size(1200, 800)
              : const Size(800, 1200);
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(body: ReaderContent()),
        ),
      ),
    );
    await settleImages(tester);
    expect(find.byType(SinglePageView), findsOneWidget);
    expect(tester.takeException(), isNull);
    return (controller, container);
  }

  for (final direction in [ReadingDirection.ltr, ReadingDirection.rtl]) {
    testWidgets('双页实际图像按 ${direction.name} 排列，组内第二页仍是保存锚点', (tester) async {
      final (controller, container) = await pumpReader(
        tester,
        direction: direction,
      );
      expect(
        visiblePages(tester),
        direction == ReadingDirection.rtl ? [2, 1] : [1, 2],
      );
      expect(tester.getSize(pageFinder(1)).width, 500);
      expect(tester.getSize(pageFinder(2)).width, 500);
      expectImagePainted(tester, 1);
      expectImagePainted(tester, 2);
      expect(controller.viewportCommits, isEmpty);
      await controller.onExit();
      expect(controller.exitAnchors, [2]);
      expect(container.read(readerControllerProvider).pageIndex, 2);
    });
  }

  testWidgets('自动双页使用实际宽高和840阈值，宽窄重排保留组内第二页', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      mode: ReaderMode.adaptive,
      size: const Size(839, 500),
    );
    expect(visiblePages(tester), [2]);
    expectImagePainted(tester, 2);

    for (final entry in [
      (const Size(840, 500), [1, 2]),
      (const Size(1000, 1100), [2]),
      (const Size(1100, 600), [1, 2]),
      (const Size(600, 800), [2]),
    ]) {
      tester.view.physicalSize = entry.$1;
      await settleImages(tester);
      expect(visiblePages(tester), entry.$2);
      expectImagePainted(tester, 2);
      expect(container.read(readerControllerProvider).pageIndex, 2);
      await controller.onExit();
      expect(tester.takeException(), isNull);
    }
    expect(controller.exitAnchors, everyElement(2));
    expect(
      controller.viewportCommits,
      isEmpty,
      reason: '版式切换不能产生虚假的用户翻页或把第二页改为组首',
    );
  });

  testWidgets('已知横图实际独占整屏，后续竖图仍正常成对显示', (tester) async {
    final (controller, _) = await pumpReader(tester, widePages: {2});
    expect(visiblePages(tester), [2]);
    expect(tester.getSize(pageFinder(2)).width, 1000);
    expectImagePainted(tester, 2);

    controller.setPage(3);
    await settleImages(tester);
    expect(visiblePages(tester), [3, 4]);
    expectImagePainted(tester, 3);
    expectImagePainted(tester, 4);
    await controller.onExit();
    expect(controller.exitAnchors, [3]);
    expect(controller.viewportCommits, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('异步横图重分组后仍展示原物理锚页，不沿用旧屏幕下标', (tester) async {
    final dimensions = Completer<Size>();
    final (controller, container) = await pumpReader(
      tester,
      initialPage: 4,
      pendingDimensions: dimensions,
    );
    expect(visiblePages(tester), [3, 4]);
    unawaited(
      container
          .read(pageDimensionsProvider((_chapterPath, 1)).future)
          .then((size) => controller.acceptDimensions(1, size)),
    );
    dimensions.complete(const Size(1200, 800));
    await settleImages(tester);

    expect(visiblePages(tester), [4, 5], reason: '旧组号现在对应别页，应重新映射原物理第5页');
    expectImagePainted(tester, 4);
    expectImagePainted(tester, 5);
    expect(container.read(readerControllerProvider).pageIndex, 4);
    expect(controller.viewportCommits, isEmpty);
    await controller.onExit();
    expect(controller.exitAnchors, [4]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同屏两张已喜欢页均绘制角标，翻屏后不残留到其他页', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      favorites: {(_chapterPath, 1), (_chapterPath, 2)},
    );
    expect(visiblePages(tester), [1, 2]);
    for (final page in [1, 2]) {
      expect(
        find.descendant(
          of: pageFinder(page),
          matching: find.byType(FavoritePageOverlay),
        ),
        findsOneWidget,
      );
      expect(
        container.read(pageRenderHintProvider((_chapterPath, page))).isPrimary,
        isTrue,
      );
      expectImagePainted(tester, page);
    }

    controller.setPage(3);
    await settleImages(tester);
    expect(visiblePages(tester), [3, 4]);
    for (final page in [3, 4]) {
      expect(
        find.descendant(
          of: pageFinder(page),
          matching: find.byType(FavoritePageOverlay),
        ),
        findsNothing,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('程序翻屏完成后保留目标组内第二页的物理锚点', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      initialPage: 1,
      pageTurnAnimMs: 1200,
    );
    controller.setPage(6, animateScroll: true);
    await settleImages(tester);

    expect(visiblePages(tester), [5, 6]);
    expectImagePainted(tester, 5);
    expectImagePainted(tester, 6);
    expect(container.read(readerControllerProvider).pageIndex, 6);
    expect(
      controller.viewportCommits,
      isEmpty,
      reason: '程序到达正确分组时，视口回调不能将目标第二页改成组首',
    );
    await controller.onExit();
    expect(controller.exitAnchors, [6]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('程序翻屏被用户打断时保存实际落屏，不能保留未到达的目标页', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      initialPage: 1,
      pageTurnAnimMs: 1200,
    );
    controller.setPage(6, animateScroll: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final pageController = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    expect(pageController.position.isScrollingNotifier.value, isTrue);

    // 用户输入终止程序动画，并在中间的第3屏落定。
    (pageController.position as ScrollPositionWithSingleContext).goIdle();
    pageController.jumpToPage(2);
    await settleImages(tester);

    expect(visiblePages(tester), [3, 4]);
    expectImagePainted(tester, 3);
    expectImagePainted(tester, 4);
    expect(container.read(readerControllerProvider).pageIndex, 3);
    expect(controller.viewportCommits, [3]);
    await controller.onExit();
    expect(controller.exitAnchors, [3]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '桌面鼠标拖动按整屏双页翻页，保存目标组物理首页',
    (tester) async {
      final (controller, container) = await pumpReader(tester, initialPage: 1);
      expect(visiblePages(tester), [1, 2]);
      await tester.dragFrom(
        const Offset(850, 300),
        const Offset(-700, 0),
        kind: PointerDeviceKind.mouse,
      );
      await settleImages(tester);
      expect(visiblePages(tester), [3, 4]);
      expectImagePainted(tester, 3);
      expectImagePainted(tester, 4);
      expect(controller.viewportCommits, [3]);
      expect(container.read(readerControllerProvider).pageIndex, 3);
      await controller.onExit();
      expect(controller.exitAnchors, [3]);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );
}
