import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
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
import '../../helpers/reader_bookmark_cover.dart';

const _chapterPath = '/pairing-view';

class _PairingViewController extends ReaderController {
  _PairingViewController({
    required this.config,
    required this.initialPage,
    required this.initialStarts,
    required this.initialWidePages,
  });

  final ReaderConfig config;
  final int initialPage;
  final Set<int> initialStarts;
  final Set<int> initialWidePages;
  final viewportCommits = <int>[];
  final savedPages = <int>[];
  final favoriteWrites =
      <(int comicId, int chapterId, int page, bool favorite)>[];

  @override
  ReaderSession build() {
    final layout = ReaderSpreadLayout.build(
      pageCount: 9,
      doublePage: config.mode == ReaderMode.doublePage,
      coverAlone: config.coverAlone,
      widePages: initialWidePages,
      pairingStarts: initialStarts,
    );
    return ReaderSession(
      chapters: const [
        Chapter(
          id: 1,
          comicId: 1,
          title: '配对校正',
          path: _chapterPath,
          sortKey: '1',
        ),
      ],
      chapterIndex: 0,
      pages: [
        for (var index = 0; index < 9; index++)
          PageEntry(index: index, name: '$index.png'),
      ],
      spreads: layout.spreads,
      spreadIndexByPage: layout.spreadIndexByPage,
      widePages: initialWidePages,
      pairingStartPages: initialStarts,
      pairingCorrectionCount: initialStarts.length,
      pageIndex: initialPage,
      renderWindowStart: 0,
      renderWindowEnd: 8,
      config: config,
    );
  }

  void setBoundary(int page, {bool enabled = true}) {
    final starts = {...state.pairingStartPages};
    enabled ? starts.add(page) : starts.remove(page);
    final layout = ReaderSpreadLayout.build(
      pageCount: state.pages.length,
      doublePage: state.usesDoublePage,
      coverAlone: state.config.coverAlone,
      widePages: state.widePages,
      pairingStarts: starts,
    );
    state = state.copyWith(
      pairingStartPages: starts,
      pairingCorrectionCount: starts.length,
      spreads: layout.spreads,
      spreadIndexByPage: layout.spreadIndexByPage,
    );
  }

  @override
  void setPage(int pageIndex, {bool animateScroll = false}) {
    state = state.copyWith(pageIndex: pageIndex, clearPreview: true);
  }

  @override
  void syncViewportPage(int pageIndex) {
    viewportCommits.add(pageIndex);
    setPage(pageIndex);
  }

  @override
  Future<List<Bookmark>> bookmarksAt(
    int comicId,
    int chapterId,
    int page,
  ) async => const [];

  @override
  Future<void> setFavoritePageAt({
    required int comicId,
    required int chapterId,
    required int pageIndex,
    required bool favorite,
    Bookmark? restoreBookmark,
  }) async {
    favoriteWrites.add((comicId, chapterId, pageIndex, favorite));
    final pages = {...state.favoritePages};
    final key = (_chapterPath, pageIndex);
    favorite ? pages.add(key) : pages.remove(key);
    state = state.copyWith(favoritePages: pages);
  }

  @override
  Future<void> onExit() async {
    savedPages.add(state.pageIndex);
  }
}

void main() {
  final portraitPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
  );
  final widePng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAYAAAC09K7GAAAAEklEQVR4nGOI6tn3HxkzEBQAABpwH6VnuxEtAAAAAElFTkSuQmCC',
  );

  Finder pageFinder(int index) => find.byWidgetPredicate(
    (widget) => widget is PageImage && widget.pageIndex == index,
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

  void expectVisiblePages(WidgetTester tester, List<int> expected) {
    final viewport =
        Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
    final visible = <(int page, double x)>[];
    for (final element in find.byType(PageImage).evaluate()) {
      final finder = find.byElementPredicate(
        (candidate) => candidate == element,
      );
      final rect = tester.getRect(finder);
      final intersection = rect.intersect(viewport);
      if (intersection.width < 1 || intersection.height < 1) continue;
      visible.add(((element.widget as PageImage).pageIndex, rect.center.dx));
    }
    visible.sort((a, b) => a.$2.compareTo(b.$2));
    expect([for (final page in visible) page.$1], expected);
    for (final page in expected) {
      final images = tester.widgetList<RawImage>(
        find.descendant(of: pageFinder(page), matching: find.byType(RawImage)),
      );
      expect(
        images.any((image) => image.image != null),
        isTrue,
        reason: '实际展示的物理页 $page 必须完成图片解码',
      );
      expect(
        tester.getSize(pageFinder(page)).width,
        closeTo(viewport.width / expected.length, 0.01),
      );
    }
  }

  Future<(_PairingViewController, ProviderContainer)> pumpReader(
    WidgetTester tester, {
    ReaderMode mode = ReaderMode.doublePage,
    ReadingDirection direction = ReadingDirection.ltr,
    int initialPage = 2,
    Set<int> starts = const {},
    Set<int> widePages = const {},
    Size size = const Size(1000, 600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = _PairingViewController(
      config: ReaderConfig(mode: mode, direction: direction, pageTurnAnimMs: 0),
      initialPage: initialPage,
      initialStarts: starts,
      initialWidePages: widePages,
    );
    final container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(() => controller),
        pageBytesProvider.overrideWith(
          (ref, key) async =>
              widePages.contains(key.$2) ? widePng : portraitPng,
        ),
        pageDimensionsProvider.overrideWith(
          (ref, key) async =>
              widePages.contains(key.$2) ? const Size(4, 3) : const Size(4, 6),
        ),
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

  testWidgets('组内第二页重配后展示新双页，前封面和被截断前页仍能正确阅读', (tester) async {
    final (controller, container) = await pumpReader(tester);
    expectVisiblePages(tester, [1, 2]);
    controller.setBoundary(2);
    await settleImages(tester);
    expectVisiblePages(tester, [2, 3]);
    expect(container.read(readerControllerProvider).pageIndex, 2);

    controller.setPage(0);
    await settleImages(tester);
    expectVisiblePages(tester, [0]);
    controller.setPage(1);
    await settleImages(tester);
    expectVisiblePages(tester, [1]);
    controller.setPage(2);
    await settleImages(tester);
    expectVisiblePages(tester, [2, 3]);
    await controller.onExit();
    expect(controller.savedPages, [2]);
    expect(controller.viewportCommits, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('RTL重配只改变视觉组，当前物理页保持右侧且保存原页码', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      direction: ReadingDirection.rtl,
    );
    expectVisiblePages(tester, [2, 1]);
    controller.setBoundary(2);
    await settleImages(tester);
    expectVisiblePages(tester, [3, 2]);
    expect(tester.getRect(pageFinder(2)).center.dx, greaterThan(500));
    expect(container.read(readerControllerProvider).pageIndex, 2);
    await controller.onExit();
    expect(controller.savedPages, [2]);
    expect(controller.viewportCommits, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('清除锚点恢复原配对时仍保存组内第二页，不写成屏幕组号', (tester) async {
    final (controller, container) = await pumpReader(tester, starts: {2});
    expectVisiblePages(tester, [2, 3]);
    controller.setBoundary(2, enabled: false);
    await settleImages(tester);
    expectVisiblePages(tester, [1, 2]);
    expect(container.read(readerControllerProvider).pageIndex, 2);
    await controller.onExit();
    expect(controller.savedPages, [2]);
    expect(controller.viewportCommits, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('多边界横图与自动单双页共同重排，宽窄切换不会遗失校正', (tester) async {
    final (controller, container) = await pumpReader(
      tester,
      mode: ReaderMode.adaptive,
      initialPage: 3,
      starts: {2, 6},
      widePages: {5},
      size: const Size(600, 800),
    );
    expectVisiblePages(tester, [3]);
    tester.view.physicalSize = const Size(1000, 600);
    await settleImages(tester);
    expectVisiblePages(tester, [2, 3]);
    controller.setBoundary(7);
    await settleImages(tester);
    expectVisiblePages(tester, [2, 3]);
    expect(container.read(readerControllerProvider).pageIndex, 3);

    for (final page in [4, 5, 6]) {
      controller.setPage(page);
      await settleImages(tester);
      expectVisiblePages(tester, [page]);
    }
    controller.setPage(7);
    await settleImages(tester);
    expectVisiblePages(tester, [7, 8]);
    tester.view.physicalSize = const Size(600, 800);
    await settleImages(tester);
    expectVisiblePages(tester, [7]);
    tester.view.physicalSize = const Size(1000, 600);
    await settleImages(tester);
    expectVisiblePages(tester, [7, 8]);
    controller.setBoundary(7, enabled: false);
    await settleImages(tester);
    expectVisiblePages(tester, [6, 7]);
    expect(container.read(readerControllerProvider).pairingStartPages, {2, 6});
    await controller.onExit();
    expect(controller.savedPages, [7]);
    expect(controller.viewportCommits, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('重配后右键收藏第二张仍命中该物理页，并绘制对应角标', (tester) async {
    final (controller, container) = await pumpReader(tester);
    controller.setBoundary(2);
    await settleImages(tester);
    expectVisiblePages(tester, [2, 3]);
    await tester.tapAt(
      tester.getCenter(pageFinder(3)),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('添加第 4 页书签'), findsOneWidget);
    await tester.tap(find.text('添加第 4 页书签'));
    await confirmReaderBookmarkCover(tester);
    expect(controller.favoriteWrites, [(1, 1, 3, true)]);
    expect(
      container.read(readerControllerProvider).favoritePages,
      contains((_chapterPath, 3)),
    );
    expect(
      find.descendant(
        of: pageFinder(3),
        matching: find.byType(FavoritePageOverlay),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: pageFinder(2),
        matching: find.byType(FavoritePageOverlay),
      ),
      findsNothing,
    );
    expectVisiblePages(tester, [2, 3]);
    expect(tester.takeException(), isNull);
  });
}
