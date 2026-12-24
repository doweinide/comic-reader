import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_bottom_bar.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_chrome.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';

import '../../helpers/forui_test_app.dart';

final Uint8List _portraitPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
);

class _ScrubController extends ReaderController {
  @override
  ReaderSession build() {
    super.build();
    return ReaderSession(
      chapters: const [
        Chapter(
          id: 1,
          comicId: 1,
          title: '第1章',
          path: '/chapter',
          sortKey: '1',
        ),
      ],
      chapterIndex: 0,
      pageIndex: 2,
      pages: List.generate(
        12,
        (index) => PageEntry(index: index, name: '$index.png'),
      ),
    );
  }

  // Keep actual preview throttling and commit behavior, without chapter IO.
  @override
  Future<void> preloadAround({int window = 3}) async {}
}

Finder get _sliderTrack => find.descendant(
  of: find.byType(AppSlider),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.slider == true,
  ),
);

Finder get _sliderThumb => find.descendant(
  of: find.byType(AppSlider),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is FocusableActionDetector &&
        (widget.mouseCursor == SystemMouseCursors.grab ||
            widget.mouseCursor == SystemMouseCursors.grabbing),
  ),
);

Finder get _previewImage => find.byType(Image);

Finder get _previewCard =>
    find.ancestor(of: _previewImage, matching: find.byType(ReaderGlass));

Future<void> _withReader(
  WidgetTester tester, {
  required Size size,
  double textScale = 1,
  required Future<void> Function(ProviderContainer) check,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  final container = ProviderContainer(
    overrides: [
      readerControllerProvider.overrideWith(_ScrubController.new),
      pageBytesProvider.overrideWith((ref, key) async => _portraitPng),
      pageDimensionsProvider.overrideWith((ref, key) async => const Size(4, 6)),
    ],
  );
  try {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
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
          home: const Scaffold(
            body: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: Colors.white)),
                ReaderBottomBar(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await check(container);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump();
    tester.view.reset();
  }
}

Future<TestGesture> _dragToMiddle(WidgetTester tester) async {
  final track = tester.getRect(_sliderTrack);
  final thumbCenter = tester.getCenter(_sliderThumb);
  final gesture = await tester.startGesture(
    thumbCenter,
    kind: PointerDeviceKind.mouse,
  );
  await gesture.moveTo(thumbCenter + const Offset(20, 0));
  await gesture.moveTo(track.center);
  await tester.pump(const Duration(milliseconds: 80));
  await _finishPreviewDecode(tester);
  return gesture;
}

Future<void> _finishPreviewDecode(WidgetTester tester) async {
  await tester.pump();
  if (_previewImage.evaluate().isNotEmpty) {
    // Finish the actual provider's PNG decode while the mouse is still held.
    await tester.runAsync(
      () => precacheImage(
        tester.widget<Image>(_previewImage).image,
        tester.element(_previewImage),
      ),
    );
    await tester.pump();
  }
}

void _expectPreviewInside(WidgetTester tester, Size viewport, int page) {
  expect(_previewImage, findsOneWidget);
  expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
  final image = tester.getRect(_previewImage);
  final card = tester.getRect(_previewCard);
  final caption = tester.getRect(find.text('第 ${page + 1} 页'));
  expect(card.left, greaterThanOrEqualTo(0));
  expect(card.right, lessThanOrEqualTo(viewport.width));
  expect(card.top, greaterThanOrEqualTo(0));
  expect(card.bottom, lessThan(tester.getRect(_sliderTrack).top));
  expect(caption.top, greaterThanOrEqualTo(image.bottom));
  expect(caption.bottom, lessThanOrEqualTo(card.bottom));
  expect(find.textContaining(RegExp(r'^\d+%$')), findsNothing);
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('桌面拖动显示大图和独立页码，首尾预览不越界', (tester) async {
    const viewport = Size(1440, 900);
    await _withReader(
      tester,
      size: viewport,
      check: (container) async {
        final gesture = await _dragToMiddle(tester);
        final session = container.read(readerControllerProvider);
        expect(session.pageIndex, 2);
        expect(session.isPreviewing, isTrue);
        _expectPreviewInside(tester, viewport, session.displayPageIndex);
        expect(tester.getSize(_previewCard).width, greaterThan(150));
        expect(tester.getSize(_previewImage).height, greaterThan(140));

        final track = tester.getRect(_sliderTrack);
        for (final fraction in [.25, .75]) {
          await gesture.moveTo(
            Offset(track.left + track.width * fraction, track.center.dy),
          );
          await tester.pump(const Duration(milliseconds: 40));
          await _finishPreviewDecode(tester);
          expect(
            tester.getCenter(_previewCard).dx,
            closeTo(tester.getCenter(_sliderThumb).dx, 1),
          );
        }
        for (final (position, page) in [
          (Offset(track.left + 1, track.center.dy), 0),
          (Offset(track.right - 1, track.center.dy), 11),
        ]) {
          await gesture.moveTo(position);
          await tester.pump(const Duration(milliseconds: 40));
          await _finishPreviewDecode(tester);
          _expectPreviewInside(tester, viewport, page);
          expect(container.read(readerControllerProvider).pageIndex, 2);
        }
        await gesture.up();
        await tester.pump();
        expect(container.read(readerControllerProvider).pageIndex, 11);
        expect(container.read(readerControllerProvider).isPreviewing, isFalse);
        expect(_previewImage, findsNothing);
      },
    );
  });

  testWidgets('低矮桌面和手机两倍文字的预览避开控制条且不溢出', (tester) async {
    for (final (viewport, showsPreview) in [
      (const Size(840, 300), true),
      (const Size(390, 360), true),
      (const Size(840, 200), false),
    ]) {
      await _withReader(
        tester,
        size: viewport,
        textScale: 2,
        check: (container) async {
          final gesture = await _dragToMiddle(tester);
          if (showsPreview) {
            _expectPreviewInside(
              tester,
              viewport,
              container.read(readerControllerProvider).displayPageIndex,
            );
            expect(tester.getSize(_previewImage).height, greaterThan(30));
          } else {
            expect(_previewImage, findsNothing);
            expect(
              find.byKey(const ValueKey('reader-page-counter')),
              findsOneWidget,
            );
            expect(find.textContaining(RegExp(r'^\d+%$')), findsNothing);
          }
          await gesture.up();
          await tester.pump();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  testWidgets('鼠标松手提交最后位置，即使预览节流尚未刷新', (tester) async {
    await _withReader(
      tester,
      size: const Size(1440, 900),
      check: (container) async {
        final gesture = await _dragToMiddle(tester);
        final previewPage = container
            .read(readerControllerProvider)
            .displayPageIndex;
        final track = tester.getRect(_sliderTrack);
        await gesture.moveTo(Offset(track.right - 1, track.center.dy));
        await tester.pump(const Duration(milliseconds: 1));
        final pending = container.read(readerControllerProvider);
        expect(pending.pageIndex, 2);
        expect(pending.displayPageIndex, previewPage);
        expect(find.text('第 12 页'), findsOneWidget);

        await gesture.up();
        await tester.pump();
        final committed = container.read(readerControllerProvider);
        expect(committed.pageIndex, 11);
        expect(committed.isPreviewing, isFalse);
        expect(_previewImage, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
