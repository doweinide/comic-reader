import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_spread_layout.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/reader/presentation/views/single_page_view.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/favorite_page_overlay.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/reader_bookmark_cover.dart';

const _path = '/split-view';

/// 只隔离原有IO入口，半页定位与视口回写使用生产控制器方法。
class _SplitViewController extends ReaderController {
  _SplitViewController({
    required this.initialConfig,
    required this.initialPage,
    required this.initialPart,
    required this.initialWidePages,
  });

  final ReaderConfig initialConfig;
  final int initialPage;
  final ReadingPagePart initialPart;
  final Set<int> initialWidePages;
  final viewportPages = <int>[];
  final savedPositions = <(int, ReadingPagePart)>[];
  final favoritePagesWritten = <(int, bool)>[];
  Bookmark? savedBookmark;
  bool _animateNext = false;

  @override
  ReaderSession build() {
    super.build();
    final layout = ReaderSpreadLayout.build(
      pageCount: 4,
      doublePage: initialConfig.mode == ReaderMode.doublePage,
      splitWidePages: initialConfig.splitWidePages,
      direction: initialConfig.direction,
      widePages: initialWidePages,
    );
    return ReaderSession(
      chapters: const [
        Chapter(id: 1, comicId: 1, title: '横图拆分', path: _path, sortKey: '1'),
      ],
      chapterIndex: 0,
      pages: [
        for (var page = 0; page < 4; page++)
          PageEntry(index: page, name: '$page.png'),
      ],
      spreads: layout.spreads,
      spreadIndexByPage: layout.spreadIndexByPage,
      spreadParts: layout.spreadParts,
      widePages: initialWidePages,
      pageIndex: initialPage,
      pagePart: initialPart,
      renderWindowStart: 0,
      renderWindowEnd: 3,
      config: initialConfig,
    );
  }

  @override
  void setPage(int pageIndex, {bool animateScroll = false}) {
    _animateNext = animateScroll;
    state = state.copyWith(
      pageIndex: pageIndex,
      pagePart: ReadingPagePart.full,
      positionRevision: state.positionRevision + 1,
      clearPreview: true,
    );
  }

  @override
  bool consumeAnimateProgrammaticScroll() {
    final animate = _animateNext;
    _animateNext = false;
    return animate;
  }

  @override
  void syncViewportPage(int pageIndex) {
    viewportPages.add(pageIndex);
    if (state.isPreviewing) {
      state = state.copyWith(previewPageIndex: pageIndex);
    } else {
      setPage(pageIndex);
    }
  }

  void _replan() {
    final layout = ReaderSpreadLayout.build(
      pageCount: state.pages.length,
      doublePage: state.usesDoublePage,
      splitWidePages: state.usesSplitPages,
      direction: state.config.direction,
      widePages: state.widePages,
      pairingStarts: state.pairingStartPages,
    );
    state = state.copyWith(
      spreads: layout.spreads,
      spreadIndexByPage: layout.spreadIndexByPage,
      spreadParts: layout.spreadParts,
    );
  }

  @override
  Future<void> updateConfig(ReaderConfig config, {ConfigScope? scope}) async {
    state = state.copyWith(config: config);
    _replan();
  }

  void learnWidePage(int page, Size dimensions) {
    if (dimensions.width <= dimensions.height) return;
    state = state.copyWith(widePages: {...state.widePages, page});
    _replan();
  }

  @override
  Future<List<Bookmark>> bookmarksAt(
    int comicId,
    int chapterId,
    int page,
  ) async => [?savedBookmark];

  @override
  Future<void> setFavoritePageAt({
    required int comicId,
    required int chapterId,
    required int pageIndex,
    required bool favorite,
    Bookmark? restoreBookmark,
  }) async {
    favoritePagesWritten.add((pageIndex, favorite));
    savedBookmark = favorite ? restoreBookmark : null;
    final favorites = {...state.favoritePages};
    final key = (_path, pageIndex);
    favorite ? favorites.add(key) : favorites.remove(key);
    state = state.copyWith(favoritePages: favorites);
  }

  @override
  Future<void> onExit() async {
    savedPositions.add((state.pageIndex, state.pagePart));
  }
}

void main() {
  final widePng = base64Decode(
    // 4×2 PNG：左红右蓝，用于确保测试使用真正能解码的横图。
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
  );
  final portraitPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
  );

  Finder pageFinder(int page, ReadingPagePart part) => find.byWidgetPredicate(
    (widget) =>
        widget is PageImage &&
        widget.pageIndex == page &&
        widget.pagePart == part,
  );

  Future<void> settleImages(WidgetTester tester) async {
    await tester.pumpAndSettle();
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

  void expectFrame(WidgetTester tester, int page, ReadingPagePart part) {
    final viewport =
        Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
    final visible = <(int, ReadingPagePart)>[];
    for (final element in find.byType(PageImage).evaluate()) {
      final finder = find.byElementPredicate(
        (candidate) => candidate == element,
      );
      final intersection = tester.getRect(finder).intersect(viewport);
      if (intersection.width > 1 && intersection.height > 1) {
        final image = element.widget as PageImage;
        visible.add((image.pageIndex, image.pagePart));
      }
    }
    expect(visible, [(page, part)]);
    final finder = pageFinder(page, part);
    expect(tester.getSize(finder).width, viewport.width);
    final images = tester.widgetList<RawImage>(
      find.descendant(of: finder, matching: find.byType(RawImage)),
    );
    expect(
      images.any((image) => image.image != null),
      isTrue,
      reason: '目标物理页和半区必须实际解码并显示',
    );
  }

  Future<(_SplitViewController, ProviderContainer)> pumpReader(
    WidgetTester tester, {
    ReadingDirection direction = ReadingDirection.ltr,
    ReaderMode mode = ReaderMode.single,
    int initialPage = 1,
    ReadingPagePart initialPart = ReadingPagePart.full,
    Set<int> knownWidePages = const {1},
    Set<int> sourceWidePages = const {1},
    int animationMs = 0,
    Completer<Size>? pendingDimensions,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _SplitViewController(
      initialConfig: ReaderConfig(
        mode: mode,
        direction: direction,
        splitWidePages: true,
        pageTurnAnimMs: animationMs,
      ),
      initialPage: initialPage,
      initialPart: initialPart,
      initialWidePages: knownWidePages,
    );
    final container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(() => controller),
        pageBytesProvider.overrideWith(
          (ref, key) async =>
              sourceWidePages.contains(key.$2) ? widePng : portraitPng,
        ),
        pageDimensionsProvider.overrideWith((ref, key) async {
          if (key.$2 == 1 && pendingDimensions != null) {
            return pendingDimensions.future;
          }
          return sourceWidePages.contains(key.$2)
              ? const Size(4, 2)
              : const Size(4, 6);
        }),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 150));
      container.dispose();
    });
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
    testWidgets(
      '鼠标按${direction.name}同物理页依次拖动两半并记录第二半',
      (tester) async {
        final (controller, container) = await pumpReader(
          tester,
          direction: direction,
        );
        final rtl = direction == ReadingDirection.rtl;
        final first = rtl ? ReadingPagePart.right : ReadingPagePart.left;
        final second = rtl ? ReadingPagePart.left : ReadingPagePart.right;
        expectFrame(tester, 1, first);
        await tester.dragFrom(
          Offset(rtl ? 100 : 700, 300),
          Offset(rtl ? 600 : -600, 0),
          kind: PointerDeviceKind.mouse,
        );
        await settleImages(tester);
        expectFrame(tester, 1, second);
        expect(container.read(readerControllerProvider).pageIndex, 1);
        expect(container.read(readerControllerProvider).pagePart, second);
        await controller.onExit();
        expect(controller.savedPositions, [(1, second)]);
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant({TargetPlatform.macOS}),
    );
  }

  testWidgets('前后翻页经过同页两个半区，返回时落在前页最后半区', (tester) async {
    final (controller, container) = await pumpReader(tester);
    expectFrame(tester, 1, ReadingPagePart.left);
    await controller.nextPage();
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.right);
    await controller.previousPage();
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.left);
    await controller.nextPage();
    await controller.nextPage();
    await settleImages(tester);
    expectFrame(tester, 2, ReadingPagePart.full);
    await controller.previousPage();
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.right);
    expect(
      container.read(readerControllerProvider).pagePart,
      ReadingPagePart.right,
    );
    await controller.onExit();
    expect(controller.savedPositions, [(1, ReadingPagePart.right)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('自动布局变宽合并整图，再变窄仍回原来的右半', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      mode: ReaderMode.adaptive,
      initialPart: ReadingPagePart.right,
    );
    expectFrame(tester, 1, ReadingPagePart.right);
    tester.view.physicalSize = const Size(1000, 600);
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.full);
    expect(
      container.read(readerControllerProvider).pagePart,
      ReadingPagePart.right,
    );
    tester.view.physicalSize = const Size(700, 800);
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.right);
    expect(container.read(readerControllerProvider).pageIndex, 1);
    await controller.onExit();
    expect(controller.savedPositions, [(1, ReadingPagePart.right)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换阅读方向只改变半页顺序，保留具体左右部位', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      initialPart: ReadingPagePart.right,
    );
    expectFrame(tester, 1, ReadingPagePart.right);
    await controller.updateConfig(
      container
          .read(readerControllerProvider)
          .config
          .copyWith(direction: ReadingDirection.rtl),
    );
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.right);
    await controller.nextPage();
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.left);
    await controller.updateConfig(
      container
          .read(readerControllerProvider)
          .config
          .copyWith(direction: ReadingDirection.ltr),
    );
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.left);
    expect(container.read(readerControllerProvider).pageIndex, 1);
    expect(
      container.read(readerControllerProvider).pagePart,
      ReadingPagePart.left,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('异步横图识别及前方新增半帧后仍展示原物理页的指定半区', (tester) async {
    final dimensions = Completer<Size>();
    final (controller, container) = await pumpReader(
      tester,
      initialPart: ReadingPagePart.right,
      knownWidePages: {},
      sourceWidePages: {0, 1},
      pendingDimensions: dimensions,
    );
    expectFrame(tester, 1, ReadingPagePart.full);
    unawaited(
      container
          .read(pageDimensionsProvider((_path, 1)).future)
          .then((size) => controller.learnWidePage(1, size)),
    );
    dimensions.complete(const Size(4, 2));
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.right);
    controller.learnWidePage(0, const Size(4, 2));
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.right);
    expect(container.read(readerControllerProvider).pageIndex, 1);
    expect(
      container.read(readerControllerProvider).pagePart,
      ReadingPagePart.right,
    );
    expect(controller.viewportPages, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('两半共享原物理页收藏，右键菜单与角标不会分裂成两个记录', (tester) async {
    final (controller, container) = await pumpReader(tester);
    expectFrame(tester, 1, ReadingPagePart.left);
    await tester.tapAt(
      tester.getCenter(pageFinder(1, ReadingPagePart.left)),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('添加第 2 页书签'), findsOneWidget);
    await tester.tap(find.text('添加第 2 页书签'));
    await confirmReaderBookmarkCover(tester);
    expect(controller.favoritePagesWritten, [(1, true)]);
    expect(controller.savedBookmark?.pagePart, ReadingPagePart.left);
    expect(controller.savedBookmark?.coverCrop, isNotNull);
    await controller.nextPage();
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.right);
    expect(
      find.descendant(
        of: pageFinder(1, ReadingPagePart.right),
        matching: find.byType(FavoritePageOverlay),
      ),
      findsOneWidget,
    );
    await tester.tapAt(
      tester.getCenter(pageFinder(1, ReadingPagePart.right)),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('移除第 2 页书签'), findsOneWidget);
    await tester.tap(find.text('移除第 2 页书签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    expect(controller.favoritePagesWritten, [(1, true), (1, false)]);
    expect(container.read(readerControllerProvider).favoritePages, isEmpty);
    await controller.previousPage();
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.left);
    expect(
      find.descendant(
        of: pageFinder(1, ReadingPagePart.left),
        matching: find.byType(FavoritePageOverlay),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('程序动画被打断后回写实际落到的同页右半', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      initialPage: 0,
      animationMs: 1200,
    );
    expectFrame(tester, 0, ReadingPagePart.full);
    controller.setPagePart(3, ReadingPagePart.full, animateScroll: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final pageController = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    expect(pageController.position.isScrollingNotifier.value, isTrue);
    (pageController.position as ScrollPositionWithSingleContext).goIdle();
    pageController.jumpToPage(2);
    await settleImages(tester);
    expectFrame(tester, 1, ReadingPagePart.right);
    expect(container.read(readerControllerProvider).pageIndex, 1);
    expect(
      container.read(readerControllerProvider).pagePart,
      ReadingPagePart.right,
    );
    await controller.onExit();
    expect(controller.savedPositions, [(1, ReadingPagePart.right)]);
    expect(tester.takeException(), isNull);
  });
}
