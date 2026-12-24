import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/zoomable_image.dart';

class _Controller extends ReaderController {
  @override
  ReaderSession build() => const ReaderSession(pageIndex: 0);
}

void main() {
  late Uint8List bytes;
  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(4000, 3000);
    bytes = (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
  });

  testWidgets('初次挂载已放大的页面立即应用倍率', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ZoomableImage(zoomed: true, child: SizedBox.expand()),
      ),
    );
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    expect(viewer.transformationController!.value.getMaxScaleOnAxis(), 2.5);
    await tester.pumpWidget(
      const MaterialApp(
        home: ZoomableImage(
          zoomed: true,
          shortcutZoomScale: 4,
          child: SizedBox.expand(),
        ),
      ),
    );
    expect(viewer.transformationController!.value.getMaxScaleOnAxis(), 4);
    await tester.pumpWidget(
      const MaterialApp(
        home: ZoomableImage(
          zoomed: false,
          shortcutZoomScale: 4,
          child: SizedBox.expand(),
        ),
      ),
    );
    expect(viewer.transformationController!.value.getMaxScaleOnAxis(), 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('安卓未放大时单指原生滚动，停稳后仍能连续拖动', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final scroll = ScrollController();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: ListView(
            controller: scroll,
            children: List.generate(
              8,
              (_) => const SizedBox(
                height: 600,
                child: ZoomableImage(
                  zoomed: false,
                  child: ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 3; i++) {
        final before = scroll.offset;
        await tester.drag(find.byType(ListView), const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(scroll.offset, greaterThan(before + 100));
      }
      await tester.pumpWidget(const SizedBox());
    } finally {
      scroll.dispose();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('同档缩放和平移不重复构建图片，还原保留节点', (tester) async {
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ZoomableImage.builder(
          zoomed: false,
          builder: (_, _) {
            builds++;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    final element = tester.element(find.byType(SizedBox).last);
    final controller = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    controller.value = Matrix4.identity()..scaleByDouble(1.5, 1.5, 1, 1);
    await tester.pump();
    final before = builds;
    controller.value = Matrix4.identity()
      ..scaleByDouble(1.8, 1.8, 1, 1)
      ..setEntry(0, 3, -20);
    await tester.pump();
    expect(builds, before);
    controller.value = Matrix4.identity();
    await tester.pump();
    expect(tester.element(find.byType(SizedBox).last), same(element));
    await tester.pumpWidget(const SizedBox());
  });

  for (final desktop in [true, false]) {
    testWidgets('单页${desktop ? '滚轮' : '捏合'}放大提高解码分辨率，还原恢复普通预算', (tester) async {
      debugDefaultTargetPlatformOverride = desktop
          ? TargetPlatform.macOS
          : TargetPlatform.android;
      try {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final container = ProviderContainer(
          overrides: [
            readerControllerProvider.overrideWith(_Controller.new),
            pageBytesProvider.overrideWith((ref, key) async => bytes),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Center(
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: PageImage(
                    chapterPath: '/zoom',
                    pageIndex: 0,
                    config: ReaderConfig(fit: PageFit.screen),
                    zoomed: false,
                    layoutSize: Size(400, 300),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        ImageProvider provider() =>
            tester.widget<Image>(find.byType(Image)).image;
        final normal = provider() as ResizeImage;
        await tester.runAsync(
          () => precacheImage(normal, tester.element(find.byType(Image))),
        );
        await tester.pump();
        final imageElement = tester.element(find.byType(Image));
        expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
        final position = tester.getCenter(find.byType(ZoomableImage));
        Future<void> pinch(double from, double to) async {
          final first = await tester.startGesture(
            position - Offset(from, 0),
            pointer: 1,
          );
          final second = await tester.startGesture(
            position + Offset(from, 0),
            pointer: 2,
          );
          await first.moveTo(position - Offset(to, 0));
          await second.moveTo(position + Offset(to, 0));
          await first.up();
          await second.up();
        }

        if (desktop) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: position,
              kind: PointerDeviceKind.mouse,
              scrollDelta: const Offset(0, -250),
            ),
          );
        } else {
          await pinch(40, 140);
        }
        await tester.pump();
        final viewer = tester.widget<InteractiveViewer>(
          find.byType(InteractiveViewer),
        );
        final scale = viewer.transformationController!.value
            .getMaxScaleOnAxis();
        expect(scale, greaterThan(3));
        // 解码升级首帧必须保留同一 Image 和旧位图，不能先露出黑底。
        expect(tester.element(find.byType(Image)), same(imageElement));
        expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
        final zoomed = provider() as ResizeImage;
        expect(zoomed.width, greaterThan(normal.width!));
        expect(zoomed.width, greaterThanOrEqualTo((400 * scale).ceil()));
        await tester.runAsync(
          () => precacheImage(zoomed, tester.element(find.byType(Image))),
        );
        await tester.pump();
        final decoded = tester.widget<RawImage>(find.byType(RawImage)).image!;
        expect(decoded.width, greaterThanOrEqualTo((400 * scale).ceil()));
        if (desktop) {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: position,
              kind: PointerDeviceKind.mouse,
              scrollDelta: const Offset(0, 1000),
            ),
          );
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        } else {
          await pinch(140, 40);
        }
        await tester.pump();
        expect((provider() as ResizeImage).width, normal.width);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
