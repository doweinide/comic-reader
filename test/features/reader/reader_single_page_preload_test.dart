import 'dart:convert';
import 'dart:typed_data';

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
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';

import '../../helpers/forui_test_app.dart';

const _path = '/single-page-preload';
const _pageCount = 12;
typedef _Frame = (int, ReadingPagePart);

/// Isolate storage, retaining production page navigation and viewport callbacks.
class _PreloadController extends ReaderController {
  _PreloadController(this.config, {this.initialPart = ReadingPagePart.full});

  final ReaderConfig config;
  final ReadingPagePart initialPart;
  final viewportCommits = <int>[];
  bool _animateNext = false;

  @override
  ReaderSession build() {
    final layout = ReaderSpreadLayout.build(
      pageCount: _pageCount,
      doublePage: config.mode == ReaderMode.doublePage,
      coverAlone: config.coverAlone,
      splitWidePages: config.splitWidePages,
      widePages: config.splitWidePages ? {5} : {},
      direction: config.direction,
    );
    return ReaderSession(
      chapters: const [
        Chapter(id: 1, comicId: 1, title: '首次翻页', path: _path, sortKey: '1'),
      ],
      chapterIndex: 0,
      pages: [
        for (var page = 0; page < _pageCount; page++)
          PageEntry(index: page, name: '$page.png'),
      ],
      spreads: layout.spreads,
      spreadIndexByPage: layout.spreadIndexByPage,
      spreadParts: layout.spreadParts,
      widePages: config.splitWidePages ? {5} : {},
      pageIndex: 5,
      pagePart: initialPart,
      config: config,
      renderWindowStart: 0,
      renderWindowEnd: _pageCount - 1,
      favoritePages: const {(_path, 4), (_path, 6)},
    );
  }

  @override
  void setPage(int pageIndex, {bool animateScroll = false}) {
    _animateNext = animateScroll;
    state = state.copyWith(
      pageIndex: pageIndex,
      pagePart: ReadingPagePart.full,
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
    viewportCommits.add(pageIndex);
    setPage(pageIndex);
  }
}

Set<_Frame> _neighbors(ReaderSession session) => {
  for (
    var index = session.currentSpreadIndex - 1;
    index <= session.currentSpreadIndex + 1;
    index++
  )
    if (index >= 0 && index < session.spreads.length)
      for (final page in session.spreads[index])
        (page, session.partForSpread(index)),
};

Finder _frame(_Frame frame) => find.byWidgetPredicate(
  (widget) =>
      widget is PageImage &&
      widget.pageIndex == frame.$1 &&
      widget.pagePart == frame.$2,
  skipOffstage: false,
);

void _expectMountedNeighbors(WidgetTester tester, ReaderSession session) {
  // Sliver cache children are mounted and decoded but excluded from the
  // onstage traversal. Include them when checking preparation and retention.
  final mounted = tester
      .widgetList<PageImage>(find.byType(PageImage, skipOffstage: false))
      .map((page) => (page.pageIndex, page.pagePart));
  expect(
    mounted.toSet(),
    _neighbors(session),
    reason:
        'Retain only adjacent screens; release screens that moved farther '
        'away after a page turn',
  );
}

bool _decoded(Finder page) {
  final images = find
      .descendant(
        of: page,
        matching: find.byType(RawImage, skipOffstage: false),
        skipOffstage: false,
      )
      .evaluate()
      .map((element) => element.widget as RawImage);
  return images.isNotEmpty && images.every((image) => image.image != null);
}

Future<void> _settleImages(WidgetTester tester) async {
  await tester.pumpAndSettle();
  for (var attempt = 0; attempt < 30; attempt++) {
    final pages = find
        .byType(PageImage, skipOffstage: false)
        .evaluate()
        .toList();
    if (pages.isNotEmpty &&
        pages.every(
          (page) => _decoded(
            find.byElementPredicate(
              (element) => identical(page, element),
              skipOffstage: false,
            ),
          ),
        )) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  fail('Mounted page images did not finish decoding');
}

void _expectVisibleImages(WidgetTester tester) {
  final viewport = Offset.zero & const Size(800, 600);
  var visible = 0;
  for (final page in find.byType(PageImage).evaluate()) {
    final finder = find.byElementPredicate(
      (element) => identical(page, element),
    );
    final intersection = tester.getRect(finder).intersect(viewport);
    if (intersection.width <= 1 || intersection.height <= 1) continue;
    visible++;
    expect(
      _decoded(finder),
      isTrue,
      reason:
          'Each visible frame must already have a bitmap, including its '
          'first appearance during the page turn',
    );
  }
  expect(visible, greaterThan(0));
}

Future<(_PreloadController, ProviderContainer, Set<int>)> _pumpReader(
  WidgetTester tester,
  ReaderConfig config, {
  ReadingPagePart initialPart = ReadingPagePart.full,
}) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  PaintingBinding.instance.imageCache.clear();
  PaintingBinding.instance.imageCache.clearLiveImages();
  final portrait = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
  );
  final wide = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
  );
  // MemoryImage keys use byte identity. Independent buffers prevent one page's
  // bitmap from making another page appear predecoded in this fixture.
  final bytes = [
    for (var page = 0; page < _pageCount; page++)
      Uint8List.fromList(config.splitWidePages && page == 5 ? wide : portrait),
  ];
  final requestedPages = <int>{};
  final controller = _PreloadController(config, initialPart: initialPart);
  final container = ProviderContainer(
    overrides: [
      readerControllerProvider.overrideWith(() => controller),
      pageBytesProvider.overrideWith((ref, key) async {
        requestedPages.add(key.$2);
        return bytes[key.$2];
      }),
      pageDimensionsProvider.overrideWith(
        (ref, key) async => config.splitWidePages && key.$2 == 5
            ? const Size(4, 2)
            : const Size(4, 6),
      ),
    ],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    container.dispose();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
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
  await _settleImages(tester);
  final session = container.read(readerControllerProvider);
  final expected = _neighbors(session);
  _expectMountedNeighbors(tester, session);
  expect(requestedPages, expected.map((frame) => frame.$1).toSet());
  expect(requestedPages.length, lessThan(_pageCount));
  for (final frame in expected) {
    expect(_decoded(_frame(frame)), isTrue);
  }
  expect(session.pageIndex, 5);
  expect(session.pagePart, initialPart);
  expect(session.favoritePages, const {(_path, 4), (_path, 6)});
  expect(controller.viewportCommits, isEmpty);
  return (controller, container, requestedPages);
}

void main() {
  for (final direction in ReadingDirection.values) {
    for (final swipe in [false, true]) {
      testWidgets('single ${direction.name} prepares unseen neighbors before '
          '${swipe ? 'swiping backward' : 'tapping forward'}', (tester) async {
        final (_, container, _) = await _pumpReader(
          tester,
          ReaderConfig(direction: direction, pageTurnAnimMs: 160),
        );
        final rtl = direction == ReadingDirection.rtl;
        if (swipe) {
          final gesture = await tester.startGesture(const Offset(400, 300));
          for (var step = 0; step < 5; step++) {
            await gesture.moveBy(
              direction == ReadingDirection.vertical
                  ? const Offset(0, 90)
                  : Offset(rtl ? -110 : 110, 0),
            );
            await tester.pump(const Duration(milliseconds: 16));
            _expectVisibleImages(tester);
          }
          await gesture.up();
        } else {
          await tester.tapAt(Offset(rtl ? 50 : 750, 300));
          await tester.pump();
        }
        for (var frame = 0; frame < 32; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          _expectVisibleImages(tester);
        }
        expect(
          container.read(readerControllerProvider).pageIndex,
          swipe ? 4 : 6,
        );
        await _settleImages(tester);
        _expectMountedNeighbors(
          tester,
          container.read(readerControllerProvider),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final split in [false, true]) {
    testWidgets(
      '${split ? 'split half' : 'double page'} prepares adjacent screens '
      'without committing progress',
      (tester) async {
        final (controller, container, _) = await _pumpReader(
          tester,
          ReaderConfig(
            mode: split ? ReaderMode.single : ReaderMode.doublePage,
            direction: ReadingDirection.ltr,
            splitWidePages: split,
            fit: split ? PageFit.smart : PageFit.screen,
            pageTurnAnimMs: 160,
          ),
          initialPart: split ? ReadingPagePart.right : ReadingPagePart.full,
        );
        await controller.nextPage();
        await tester.pump();
        for (var frame = 0; frame < 16; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          _expectVisibleImages(tester);
        }
        expect(
          container.read(readerControllerProvider).pageIndex,
          split ? 6 : 7,
        );
        expect(
          container.read(readerControllerProvider).pagePart,
          ReadingPagePart.full,
        );
        expect(controller.viewportCommits, isEmpty);
        await _settleImages(tester);
        _expectMountedNeighbors(
          tester,
          container.read(readerControllerProvider),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
