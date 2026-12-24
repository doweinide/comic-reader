import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_starter/app/router/reader_navigation.dart';
import 'package:flutter_starter/app/router/reader_opening_motion.dart';
import 'package:flutter_starter/app/router/reader_route_page.dart';
import 'package:flutter_starter/app/router/reader_search_cover.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_opening_frame.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _coverColor = Color(0xFFE8512A);
const _readerColor = Color(0xFF3085F4);
const _coverSize = Size(96, 144);
const _coverKey = ValueKey('cover');
const _flightKey = ValueKey('reader-cover-opening');
const _pageKey = ValueKey('reader-page-detail');
const _readerPath = '/reader/1';

void main() {
  for (final viewport in [const Size(390, 844), const Size(1200, 800)]) {
    testWidgets('漫画随封面打开而放大，书脊在最左侧收尾（$viewport）', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.reset);
      final boundaryKey = GlobalKey();
      final router = _router(
        reader: const ColoredBox(
          color: _readerColor,
          child: Align(
            alignment: Alignment(.6, 0),
            child: SizedBox.square(
              dimension: 36,
              child: ColoredBox(key: _pageKey, color: Colors.green),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (_, child) =>
              RepaintBoundary(key: boundaryKey, child: child),
        ),
      );
      await tester.pumpAndSettle();
      final cover = find.byKey(_coverKey);
      final sourceLeft = tester.getTopLeft(cover).dx;
      final flight = find.byKey(_flightKey);
      final detail = find.byKey(_pageKey);
      await tester.tap(cover);
      await tester.pump();
      await tester.pump();
      expect(tester.getTopLeft(flight).dx, closeTo(sourceLeft, .01));
      await tester.pump(const Duration(milliseconds: 200));

      final flightRect = tester.getRect(flight);
      final plane = Alignment.centerLeft.inscribe(
        Size(
          (flightRect.height * _coverSize.aspectRatio).clamp(
            0,
            flightRect.width,
          ),
          flightRect.height,
        ),
        flightRect,
      );
      final transform = find
          .descendant(of: flight, matching: find.byType(Transform))
          .first;
      expect(tester.getSize(transform).height, closeTo(flightRect.height, .01));
      expect(plane.height, greaterThan(_coverSize.height));
      final midpointSize = tester.getRect(detail).width;
      expect(midpointSize, inExclusiveRange(0, 36));
      expect(tester.getSize(detail), const Size.square(36));
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      Future<ByteData> captureFrame() async => (await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        } finally {
          image.dispose();
        }
      }))!;
      Color pixel(ByteData frame, Offset position) {
        final index =
            (position.dy.round() * viewport.width.toInt() +
                position.dx.round()) *
            4;
        return Color.fromARGB(
          frame.getUint8(index + 3),
          frame.getUint8(index),
          frame.getUint8(index + 1),
          frame.getUint8(index + 2),
        );
      }

      final frame = await captureFrame();
      Color at(double horizontalFraction, {double verticalFraction = .5}) {
        return pixel(
          frame,
          Offset(
            plane.left + plane.width * horizontalFraction,
            plane.top + plane.height * verticalFraction,
          ),
        );
      }

      final nearSpine = at(.16);
      final revealedPage = at(.84);
      expect(nearSpine.r, greaterThan(nearSpine.b + .30));
      expect(revealedPage.b, greaterThan(revealedPage.r + .45));
      final revealedDetail = pixel(frame, tester.getCenter(detail));
      expect(revealedDetail.g, greaterThan(revealedDetail.b + .20));

      // The lifted edge projects higher than the spine at the same frame.
      final aboveSpine = at(.16, verticalFraction: -.09);
      final liftedEdge = at(.38, verticalFraction: -.09);
      expect(aboveSpine.r, lessThan(aboveSpine.b + .10));
      expect(liftedEdge.r, greaterThan(liftedEdge.b + .30));

      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.getTopLeft(flight).dx, closeTo(0, .01));
      expect(tester.getRect(detail).width, greaterThan(midpointSize));
      final endingFrame = await captureFrame();
      final spine = pixel(endingFrame, Offset(2, viewport.height / 2));
      final page = pixel(
        endingFrame,
        Offset(viewport.width / 2, viewport.height / 2),
      );
      expect(spine.r, greaterThan(page.r + .12));
      expect(spine.b, lessThan(page.b - .18));

      await tester.pumpAndSettle();
      expect(flight, findsNothing);
      expect(tester.getRect(detail).width, closeTo(36, .01));
      expect(router.state.uri.path, _readerPath);
      router.pop();
      await tester.pumpAndSettle();
      expect(flight, findsNothing);
      expect(router.state.uri.path, '/');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('从书架右侧开书时两边向外展开，右边缘不回缩', (tester) async {
    final router = _router(reader: const ColoredBox(color: _readerColor));
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final cover = find.byKey(_coverKey);
    var previous = tester.getRect(cover);
    await tester.tap(cover);
    await tester.pump();
    await tester.pump();
    for (var frame = 0; frame < 19; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
      final bounds = tester.getRect(find.byKey(_flightKey));
      final clip = find.ancestor(
        of: find.byType(ReaderOpeningFrame),
        matching: find.byType(ClipRRect),
      );
      final page = tester
          .widget<ClipRRect>(clip)
          .clipper!
          .getClip(tester.getSize(clip));
      expect(page.left, closeTo(bounds.left, .01));
      expect(page.right, closeTo(bounds.right, .01));
      expect(bounds.left, lessThanOrEqualTo(previous.left + .01));
      expect(bounds.right, greaterThanOrEqualTo(previous.right - .01));
      previous = bounds;
    }
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('首屏延迟时展开持续推进，打开途中就绪的漫画随画面放大', (tester) async {
    final available = ValueNotifier(false);
    addTearDown(available.dispose);
    final router = _router(
      reader: ValueListenableBuilder<bool>(
        valueListenable: available,
        builder: (context, available, _) {
          if (!available) return const ColoredBox(color: Colors.black);
          ReaderOpeningFrame.maybeOf(context)?.onReady();
          return const ColoredBox(key: _pageKey, color: _readerColor);
        },
      ),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final cover = find.byKey(_coverKey);
    await tester.tap(cover);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final flight = find.byKey(_flightKey);
    final firstWidth = tester.getRect(flight).width;
    await tester.pump(const Duration(milliseconds: 64));
    expect(tester.getRect(flight).width, greaterThan(firstWidth));

    available.value = true;
    await tester.pump();
    final page = find.byKey(_pageKey);
    final initialWidth = tester.getRect(page).width;
    expect(initialWidth, lessThan(tester.getSize(page).width));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 120));
    expect(flight, findsOneWidget);
    expect(tester.getRect(page).width, greaterThan(initialWidth));
    await tester.pumpAndSettle();
    expect(flight, findsNothing);
    expect(tester.getRect(page).width, tester.getSize(page).width);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('慢读盘时可以返回，转场按原时长进入加载态', (tester) async {
    final router = _router(reader: const Center(child: Text('加载中')));
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    final cover = find.byKey(_coverKey);
    final flight = find.byKey(_flightKey);
    await tester.tap(cover);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(flight, findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(flight, findsNothing);
    expect(router.state.uri.path, '/');

    await tester.tap(cover);
    await tester.pump();
    for (var i = 0; i < 29; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(flight, findsNothing);
    expect(find.text('加载中'), findsOneWidget);
    expect(router.state.uri.path, _readerPath);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('搜索转场使用已经显示的缩略图位图', (tester) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(_coverColor, ui.BlendMode.src);
    final picture = recorder.endRecording();
    final thumbnail = (await tester.runAsync(() => picture.toImage(4, 6)))!;
    picture.dispose();
    addTearDown(thumbnail.dispose);
    final router = _router(
      reader: const ColoredBox(color: _readerColor),
      searchThumbnail: thumbnail,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: ThemeData(platform: TargetPlatform.macOS),
        routerConfig: router,
      ),
    );
    final source = find.byKey(_coverKey);
    final sourceBounds = tester.getRect(source);
    await tester.tap(source);
    await tester.pump();
    await tester.pump();
    final flight = find.byKey(_flightKey);
    final artwork = tester.widget<RawImage>(
      find.descendant(of: flight, matching: find.byType(RawImage)),
    );
    expect(artwork.image!.isCloneOf(thumbnail), isTrue);
    expect(tester.getRect(flight), sourceBounds);
    await tester.pumpAndSettle();
    expect(flight, findsNothing);
    expect(artwork.image!.debugDisposed, isTrue);
    expect(thumbnail.debugDisposed, isFalse);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final returning = tester.widget<RawImage>(
      find.descendant(of: flight, matching: find.byType(RawImage)),
    );
    expect(returning.image!.isCloneOf(thumbnail), isTrue);
    final transform = tester.widget<Transform>(
      find.descendant(of: flight, matching: find.byType(Transform)).first,
    );
    expect(transform.transform.entry(0, 0), inExclusiveRange(0, 1));
    final width = tester.getSize(flight).width;
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      tester.getSize(flight).width,
      inExclusiveRange(sourceBounds.width, width),
    );
    await tester.pumpAndSettle();
    expect(returning.image!.debugDisposed, isTrue);
    expect(tester.getRect(source), sourceBounds);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Android 侧滑取消保留阅读器，提交后封面翻回原卡片', (tester) async {
    final router = _router(reader: const ColoredBox(color: _readerColor));
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(platform: TargetPlatform.android),
      ),
    );
    await tester.tap(find.byKey(_coverKey));
    await tester.pumpAndSettle();
    Future<void> gesture(String method) async {
      const channel = SystemChannels.backGesture;
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall(method, {
            'progress': 0.3,
            'swipeEdge': 0,
            'touchOffset': [10.0, 300.0],
          }),
        ),
        null,
      );
      await tester.pump();
    }

    await gesture('startBackGesture');
    await gesture('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(router.state.uri.path, _readerPath);
    await gesture('startBackGesture');
    await gesture('commitBackGesture');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final flight = find.byKey(_flightKey);
    final transform = tester.widget<Transform>(
      find.descendant(of: flight, matching: find.byType(Transform)).first,
    );
    expect(transform.transform.entry(0, 0), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/');
    expect(find.byKey(_coverKey), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (platform, reduced, plays) in [
    (TargetPlatform.android, false, true),
    (TargetPlatform.android, true, false),
    (TargetPlatform.iOS, false, false),
  ]) {
    testWidgets('系统窗口过渡关闭时的阅读展开（$platform，减少动态效果 $reduced）', (tester) async {
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(
            disableAnimations: true,
            reduceMotion: reduced,
          );
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final router = _router(reader: const ColoredBox(color: _readerColor));
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: ThemeData(platform: platform),
        ),
      );
      final source = find.byKey(_coverKey);
      expect(MediaQuery.disableAnimationsOf(tester.element(source)), isTrue);
      await tester.tap(source);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final flight = find.byKey(_flightKey);
      if (plays) {
        final width = tester.getSize(flight).width;
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getSize(flight).width, greaterThan(width));
      } else {
        expect(flight, findsNothing);
      }
      await tester.pumpAndSettle();
      expect(flight, findsNothing);
      expect(router.state.uri.path, _readerPath);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      if (plays) {
        final width = tester.getSize(flight).width;
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          tester.getSize(flight).width,
          inExclusiveRange(_coverSize.width, width),
        );
        final page = find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == _readerColor,
        );
        expect(
          tester.getRect(page).width,
          lessThan(tester.getSize(page).width),
        );
      } else {
        expect(flight, findsNothing);
      }
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/');
      expect(flight, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

GoRouter _router({required Widget reader, ui.Image? searchThumbnail}) {
  final coverTag = Object();
  final testerSource = GlobalKey();
  return GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => ColoredBox(
          color: Colors.black,
          child: Align(
            alignment: const Alignment(.62, .20),
            child: GestureDetector(
              key: _coverKey,
              onTap: () {
                if (searchThumbnail == null) {
                  openReaderFromCover(context, 1, coverTag: coverTag);
                } else {
                  openReaderFromSearch(
                    GoRouter.of(context),
                    1,
                    location: (chapterId: 1, page: 0),
                    cover: ReaderSearchCover.capture(
                      testerSource.currentContext,
                      Colors.black,
                    ),
                  );
                }
              },
              child: SizedBox.fromSize(
                size: _coverSize,
                child: searchThumbnail == null
                    ? Hero(
                        tag: coverTag,
                        child: const ColoredBox(color: _coverColor),
                      )
                    : RawImage(
                        key: testerSource,
                        image: searchThumbnail,
                        fit: BoxFit.fill,
                      ),
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: _readerPath,
        pageBuilder: (context, state) {
          final extra = state.extra;
          final opening = canPlayReaderOpening(context);
          return ReaderRoutePage(
            key: state.pageKey,
            name: null,
            arguments: null,
            restorationId: null,
            coverTag: opening && extra is ReaderCoverEntry
                ? extra.coverTag
                : null,
            searchCover: opening && extra is ReaderSearchEntry
                ? extra.cover
                : null,
            reader: reader,
          );
        },
      ),
    ],
  );
}
