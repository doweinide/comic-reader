import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_palette_cache_provider.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_spread_layout.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/reader_image_utils.dart';
import 'package:flutter_starter/features/reader/presentation/reader_viewport_position.dart';
import 'package:flutter_starter/features/reader/presentation/views/continuous_scroll.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_opening_frame.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_page_raster.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/cropped_image.dart';

import '../../helpers/forui_test_app.dart';

const _path = '/scroll-restore';

/// 使用真实位置采样/草稿/程序跳转，只隔离书库数据与预取负载。
class _RestoreViewController extends ReaderController {
  _RestoreViewController({
    required this.initialPageFraction,
    required this.initialViewportFraction,
    required this.mode,
  });

  final double initialPageFraction;
  final double initialViewportFraction;
  final ReaderMode mode;
  final exitPositions = <ReaderViewportPosition?>[];

  @override
  ReaderSession build() {
    // 保留生产控制器的定时器清理，进度没有 Comic 实体，不访问数据库。
    super.build();
    final layout = ReaderSpreadLayout.build(pageCount: 3, doublePage: false);
    return ReaderSession(
      chapters: const [
        Chapter(id: 1, comicId: 1, title: '长图续读', path: _path, sortKey: '1'),
      ],
      chapterIndex: 0,
      pages: [
        for (var index = 0; index < 3; index++)
          PageEntry(index: index, name: '$index.png'),
      ],
      spreads: layout.spreads,
      spreadIndexByPage: layout.spreadIndexByPage,
      pageIndex: 1,
      pageFraction: initialPageFraction,
      viewportFraction: initialViewportFraction,
      renderWindowStart: 0,
      renderWindowEnd: 2,
      config: ReaderConfig(
        mode: mode,
        direction: ReadingDirection.ltr,
        fit: PageFit.width,
        pageTurnAnimMs: 0,
      ),
    );
  }

  @override
  void warmScrollAhead(
    int center, {
    required bool backward,
    bool light = true,
  }) {}

  @override
  void warmViewportAhead(int center, {required bool backward}) {}

  @override
  Future<void> preloadAround({int window = 3}) async {}

  void enableBookmarkNavigation() {
    state = state.copyWith(
      comic: const Comic(id: 1, title: '书签', sortKey: '1', sourcePath: _path),
    );
  }

  void replaceChapter(int chapterId, int pageIndex, double pageFraction) {
    state = state.copyWith(
      chapters: [
        Chapter(
          id: chapterId,
          comicId: 1,
          title: '第$chapterId章',
          path: '/scroll-restore-$chapterId',
          sortKey: '$chapterId',
        ),
      ],
      chapterIndex: 0,
      pageIndex: pageIndex,
      pageFraction: pageFraction,
      viewportFraction: 0,
      positionRevision: state.positionRevision + 1,
      clearPreview: true,
    );
  }

  @override
  Future<void> onExit() async {
    exitPositions.add(currentViewportPosition);
  }
}

void main() {
  final longPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAoCAYAAADZn1szAAAAFklEQVR4nGPQLd7yHxkzjAqMCgw+AQAr23Pw3g45TAAAAABJRU5ErkJggg==',
  );
  final shortPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGPQLd7yHxkzkC4AANsoJTFFwfqKAAAAAElFTkSuQmCC',
  );

  Finder pageFinder(int index) => find.byWidgetPredicate(
    (widget) => widget is PageImage && widget.pageIndex == index,
  );

  ItemPosition itemPosition(WidgetTester tester, int index) {
    final list = tester.widget<ScrollablePositionedList>(
      find.byType(ScrollablePositionedList),
    );
    return list.itemPositionsNotifier!.itemPositions.value.firstWhere(
      (position) => position.index == index,
    );
  }

  void expectAnchorPainted(
    WidgetTester tester,
    ReaderViewportPosition position, {
    double tolerance = 2,
  }) {
    final finder = pageFinder(position.pageIndex);
    expect(finder, findsOneWidget);
    final rect = tester.getRect(finder);
    final viewportHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(
      rect.top + position.pageFraction * rect.height,
      closeTo(position.viewportFraction * viewportHeight, tolerance),
      reason: '保存的页内内容点应真实绘制在对应视口位置',
    );
    final images = tester.widgetList<RawImage>(
      find.descendant(of: finder, matching: find.byType(RawImage)),
    );
    expect(
      images.any((image) => image.image != null),
      isTrue,
      reason: '续读验证必须使用实际完成解码的图片',
    );
  }

  Future<void> settleImages(WidgetTester tester) async {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 3),
    );
    for (var attempt = 0; attempt < 20; attempt++) {
      final images = tester
          .widgetList<RawImage>(find.byType(RawImage))
          .toList();
      if (images.isNotEmpty && images.every((image) => image.image != null)) {
        await tester.pump();
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  Future<(_RestoreViewController, ProviderContainer)> pumpReader(
    WidgetTester tester, {
    double pageFraction = 0.55,
    double viewportFraction = 0,
    Size size = const Size(600, 800),
    int shortPageCount = 0,
    ReaderMode mode = ReaderMode.continuous,
    ValueNotifier<bool>? opening,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _RestoreViewController(
      initialPageFraction: pageFraction,
      initialViewportFraction: viewportFraction,
      mode: mode,
    );
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        readerControllerProvider.overrideWith(() => controller),
        pageBytesProvider.overrideWith(
          (ref, key) async => key.$2 < shortPageCount ? shortPng : longPng,
        ),
        pageDimensionsProvider.overrideWith(
          (ref, key) async =>
              key.$2 < shortPageCount ? const Size(4, 4) : const Size(4, 40),
        ),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 150));
      container.dispose();
    });
    // 与生产章节加载一致：恢复目标的真实尺寸在首屏展示前已经可用。
    await Future.wait([
      for (var page = 0; page < 3; page++)
        container.read(pageDimensionsProvider((_path, page)).future),
    ]);
    const body = Scaffold(body: ReaderContent());
    var pending = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: opening == null
              ? body
              : ValueListenableBuilder<bool>(
                  valueListenable: opening,
                  builder: (_, inFlight, child) => ReaderOpeningFrame(
                    inFlight: inFlight,
                    isPending: () => pending,
                    onReady: () => pending = false,
                    child: child!,
                  ),
                  child: body,
                ),
        ),
      ),
    );
    if (opening == null) {
      await settleImages(tester);
    } else {
      // Wait for the previews actually requested by the list without
      // advancing past the cover animation or waiting for cached rows.
      await tester.pump();
      await tester.pump();
      final rasters = tester
          .widgetList<ReaderPageRaster>(find.byType(ReaderPageRaster))
          .toList();
      for (final raster in rasters) {
        await tester.runAsync(() => precacheReaderImage(raster.image));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
    }
    if (mode == ReaderMode.continuous) {
      expect(find.byType(ContinuousScroll), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    return (controller, container);
  }

  testWidgets('封面展开途中已绘制上一页尾部、当前页和下一页开头，落位时不闪空', (tester) async {
    final opening = ValueNotifier(true);
    addTearDown(opening.dispose);
    await pumpReader(
      tester,
      opening: opening,
      pageFraction: 0,
      viewportFraction: .25,
      size: const Size(400, 800),
      shortPageCount: 2,
    );
    void expectFirstScreen() {
      expectAnchorPainted(tester, (
        pageIndex: 0,
        pageFraction: .5,
        viewportFraction: 0.0,
      ));
      expectAnchorPainted(tester, (
        pageIndex: 1,
        pageFraction: 0.0,
        viewportFraction: .25,
      ));
      expectAnchorPainted(tester, (
        pageIndex: 2,
        pageFraction: 0.0,
        viewportFraction: .75,
      ));
    }

    expectFirstScreen();
    opening.value = false;
    await tester.pump();
    expectFirstScreen();
  });

  testWidgets('封面展开时长图占满视口，屏外行只参与布局', (tester) async {
    final opening = ValueNotifier(true);
    addTearDown(opening.dispose);
    await pumpReader(tester, opening: opening, pageFraction: .02);
    expectAnchorPainted(tester, (
      pageIndex: 1,
      pageFraction: .02,
      viewportFraction: 0.0,
    ));
    final cached = find.byWidgetPredicate(
      (widget) => widget is PageImage && widget.pageIndex == 0,
      skipOffstage: false,
    );
    expect(cached, findsOneWidget);
    expect(
      find.descendant(
        of: cached,
        matching: find.byType(RawImage, skipOffstage: false),
        skipOffstage: false,
      ),
      findsNothing,
    );
  });

  testWidgets('阅读器内跳同页书签及末页底部书签时，选区顶部贴齐视口', (tester) async {
    final (controller, container) = await pumpReader(tester);
    controller.enableBookmarkNavigation();

    for (final (page, top) in [(1, .2), (1, .35), (2, .98)]) {
      await controller.navigateToBookmark(
        Bookmark(
          id: page,
          comicId: 1,
          chapterId: 1,
          page: page,
          pageFraction: .55,
          viewportFraction: .25,
          coverCrop: BookmarkCoverCrop(
            left: .1,
            top: top,
            width: .8,
            height: .02,
          ),
        ),
      );
      await settleImages(tester);
      expectAnchorPainted(tester, (
        pageIndex: page,
        pageFraction: top,
        viewportFraction: 0,
      ));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('章末余下多张短页不足一屏时，书签选区顶部仍贴齐视口', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      size: const Size(320, 800),
      shortPageCount: 3,
      pageFraction: 0,
    );
    controller.enableBookmarkNavigation();
    await controller.navigateToBookmark(
      const Bookmark(
        id: 1,
        comicId: 1,
        chapterId: 1,
        page: 1,
        coverCrop: BookmarkCoverCrop(left: .1, top: .8, width: .8, height: .2),
      ),
    );
    await settleImages(tester);
    await tester.pump(const Duration(milliseconds: 250));
    await settleImages(tester);
    expectAnchorPainted(tester, (
      pageIndex: 1,
      pageFraction: .8,
      viewportFraction: 0,
    ));
    expect(container.read(readerControllerProvider).pageIndex, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('分页模式从选区顶部显示，随后翻页恢复整页显示', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      mode: ReaderMode.single,
    );
    controller.enableBookmarkNavigation();
    await controller.navigateToBookmark(
      const Bookmark(
        id: 1,
        comicId: 1,
        chapterId: 1,
        page: 1,
        coverCrop: BookmarkCoverCrop(left: .1, top: .6, width: .8, height: .2),
      ),
    );
    await settleImages(tester);
    final cropped = find.descendant(
      of: pageFinder(1),
      matching: find.byType(CroppedImage),
    );
    expect(tester.widget<CroppedImage>(cropped).crop.top, .6);
    expect(
      tester
          .getTopLeft(
            find.descendant(of: cropped, matching: find.byType(FittedBox)),
          )
          .dy,
      closeTo(0, 1),
    );

    controller.setPage(2);
    await settleImages(tester);
    expect(find.byType(CroppedImage), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('长图中段首次恢复真实负alignment，原内容点位于视口顶部', (tester) async {
    final (controller, _) = await pumpReader(tester);
    expect(itemPosition(tester, 1).itemLeadingEdge, lessThan(-1));
    expectAnchorPainted(tester, (
      pageIndex: 1,
      pageFraction: 0.55,
      viewportFraction: 0.0,
    ));
    final sampled = controller.currentViewportPosition!;
    expect(sampled.pageIndex, 1);
    expect(sampled.pageFraction, closeTo(0.55, 0.001));
    await controller.onExit();
    expect(controller.exitPositions.last!.pageFraction, closeTo(0.55, 0.001));
  });

  testWidgets('同一长图内滚动立即更新退出草稿，不依赖跨物理页', (tester) async {
    final (controller, container) = await pumpReader(tester, pageFraction: 0.4);
    final before = controller.currentViewportPosition!;
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    scrollable.position.jumpTo(scrollable.position.pixels + 300);
    // 不推进72ms防抖，仅推进布局和位置监听，退出必须取最新草稿。
    await tester.pump();
    await tester.pump();
    final after = controller.currentViewportPosition!;
    expect(after.pageIndex, before.pageIndex);
    expect(after.pageFraction, greaterThan(before.pageFraction + 0.04));
    expect(container.read(readerControllerProvider).pageIndex, 1);
    expectAnchorPainted(tester, after);
    await controller.onExit();
    expect(controller.exitPositions.last, after);
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽高变化后长图保留同一页内内容比例，不回到图片开头', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      pageFraction: 0.45,
    );
    final anchor = controller.currentViewportPosition!;
    for (final size in [
      const Size(900, 500),
      const Size(450, 1000),
      const Size(600, 800),
    ]) {
      tester.view.physicalSize = size;
      await settleImages(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expectAnchorPainted(tester, anchor);
      expect(itemPosition(tester, 1).itemLeadingEdge, lessThan(0));
      expect(container.read(readerControllerProvider).pageIndex, 1);
      expect(
        controller.currentViewportPosition!.pageFraction,
        closeTo(anchor.pageFraction, 0.001),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('短页从视口下方开始时保留交界位置及上一页尾部', (tester) async {
    final (controller, _) = await pumpReader(
      tester,
      pageFraction: 0,
      viewportFraction: 0.4,
      shortPageCount: 2,
    );
    const anchor = (pageIndex: 1, pageFraction: 0.0, viewportFraction: 0.4);
    expect(itemPosition(tester, 1).itemLeadingEdge, closeTo(0.4, 0.002));
    expect(itemPosition(tester, 0).itemTrailingEdge, greaterThan(0));
    expectAnchorPainted(tester, anchor);

    tester.view.physicalSize = const Size(400, 800);
    await settleImages(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expectAnchorPainted(tester, anchor);
    expect(
      controller.currentViewportPosition!.viewportFraction,
      closeTo(0.4, 0.002),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('跳转到当前物理页也按新revision回页首', (tester) async {
    final (controller, container) = await pumpReader(tester, pageFraction: 0.5);
    final revision = container.read(readerControllerProvider).positionRevision;
    expect(itemPosition(tester, 1).itemLeadingEdge, lessThan(0));
    controller.setPage(1);
    await settleImages(tester);

    expect(
      container.read(readerControllerProvider).positionRevision,
      greaterThan(revision),
    );
    expect(itemPosition(tester, 1).itemLeadingEdge, closeTo(0, 0.002));
    expectAnchorPainted(tester, (
      pageIndex: 1,
      pageFraction: 0.0,
      viewportFraction: 0.0,
    ));
    await controller.onExit();
    expect(controller.exitPositions.last!.pageFraction, closeTo(0, 0.001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览其他页不会把视觉位置写入原长图退出锚点', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      pageFraction: 0.45,
    );
    final committed = controller.currentViewportPosition!;
    controller.previewPage(2);
    await settleImages(tester);

    expect(container.read(readerControllerProvider).isPreviewing, isTrue);
    expect(itemPosition(tester, 2).itemLeadingEdge, closeTo(0, 0.002));
    expectAnchorPainted(tester, (
      pageIndex: 2,
      pageFraction: 0.0,
      viewportFraction: 0.0,
    ));
    expect(controller.currentViewportPosition, committed);
    await controller.onExit();
    expect(controller.exitPositions.last, committed);
    expect(container.read(readerControllerProvider).pageIndex, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('清空页面缓存后尺寸重新加载，长图仍保留原图内位置', (tester) async {
    final (controller, container) = await pumpReader(tester, pageFraction: 0.6);
    final anchor = controller.currentViewportPosition!;
    await tester.runAsync(() async {
      final paletteCache = container.read(bookmarkPaletteCacheProvider)!;
      await paletteCache.writeMany({'f' * 64: BookmarkImagePalette([])});
      expect(await paletteCache.file.exists(), isTrue);
      await controller.clearPageCache();
      expect(await paletteCache.file.exists(), isFalse);
    });
    await settleImages(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(itemPosition(tester, 1).itemLeadingEdge, lessThan(0));
    expectAnchorPainted(tester, anchor);
    expect(
      controller.currentViewportPosition!.pageFraction,
      closeTo(anchor.pageFraction, 0.001),
    );
    await controller.onExit();
    expect(
      controller.exitPositions.last!.pageFraction,
      closeTo(anchor.pageFraction, 0.001),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('同一pump前快速换章，仅最终章节按新页内锚点展示', (tester) async {
    final (controller, container) = await pumpReader(tester, pageFraction: 0.4);
    controller.replaceChapter(2, 1, 0.3);
    controller.replaceChapter(3, 2, 0.65);
    await settleImages(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    final session = container.read(readerControllerProvider);
    expect(session.currentChapter!.id, 3);
    expect(session.pageIndex, 2);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is PageImage && widget.chapterPath != '/scroll-restore-3',
      ),
      findsNothing,
    );
    expectAnchorPainted(tester, (
      pageIndex: 2,
      pageFraction: 0.65,
      viewportFraction: 0.0,
    ));
    expect(
      controller.currentViewportPosition!.pageFraction,
      closeTo(0.65, 0.001),
    );
    expect(tester.takeException(), isNull);
  });
}
