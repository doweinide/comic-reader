import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_color_tuning.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_color_preview.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/cropped_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_loading_placeholder.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_page_raster.dart';

import '../../helpers/forui_test_app.dart';

Future<Uint8List> _sourcePng({bool oddWidth = false}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint();
  final width = oddWidth ? 101 : 200;
  final height = oddWidth ? 40 : 100;
  if (oddWidth) {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 50, 40),
      paint..color = Colors.red,
    );
    canvas.drawRect(
      const Rect.fromLTWH(50, 0, 1, 40),
      paint..color = Colors.green,
    );
    canvas.drawRect(
      const Rect.fromLTWH(51, 0, 50, 40),
      paint..color = Colors.blue,
    );
  } else {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 100, 50),
      paint..color = Colors.red,
    );
    canvas.drawRect(
      const Rect.fromLTWH(100, 0, 100, 50),
      paint..color = Colors.blue,
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 50, 100, 50),
      paint..color = Colors.yellow,
    );
    canvas.drawRect(
      const Rect.fromLTWH(100, 50, 100, 50),
      paint..color = Colors.green,
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

class _ImageController extends ReaderController {
  @override
  ReaderSession build() => const ReaderSession(pageIndex: 0);
}

void main() {
  final boundaryKey = GlobalKey();
  late Uint8List quadrants;
  late Uint8List oddSource;

  setUpAll(() async {
    quadrants = await _sourcePng();
    oddSource = await _sourcePng(oddWidth: true);
  });

  Future<void> settleImages(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    await tester.runAsync(() async {
      for (final image in images) {
        await precacheImage(
          image.image,
          tester.element(find.byKey(boundaryKey)),
        );
      }
    });
    await tester.pumpAndSettle();
  }

  Future<void> pumpImage(
    WidgetTester tester, {
    required Widget child,
    required Size size,
    Uint8List? bytes,
    Size imageSize = const Size(200, 100),
    RectNorm? autoCrop,
    ProviderContainer? container,
  }) async {
    final effectiveContainer =
        container ??
        ProviderContainer(
          overrides: [
            readerControllerProvider.overrideWith(_ImageController.new),
            pageBytesProvider.overrideWith(
              (ref, key) async => bytes ?? quadrants,
            ),
            pageDimensionsProvider.overrideWith((ref, key) async => imageSize),
            autoCropRectProvider.overrideWith((ref, key) async => autoCrop),
          ],
        );
    if (container == null) addTearDown(effectiveContainer.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: effectiveContainer,
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: boundaryKey,
                child: SizedBox.fromSize(
                  size: size,
                  child: ColoredBox(color: Colors.black, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settleImages(tester);
  }

  Future<({int width, int height, Uint8List rgba})> pixels(
    WidgetTester tester,
  ) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(boundaryKey),
    );
    return (await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final result = (
        width: image.width,
        height: image.height,
        rgba: data!.buffer.asUint8List(),
      );
      image.dispose();
      return result;
    }))!;
  }

  void expectPixel(
    ({int width, int height, Uint8List rgba}) image,
    int x,
    int y,
    Color expected,
  ) {
    final offset = (y * image.width + x) * 4;
    final argb = expected.toARGB32();
    for (final (channel, wanted) in [
      ((argb >> 16) & 255),
      ((argb >> 8) & 255),
      (argb & 255),
    ].indexed) {
      expect(
        image.rgba[offset + channel],
        closeTo(wanted, 2),
        reason: 'pixel($x,$y), channel $channel',
      );
    }
    expect(image.rgba[offset + 3], 255);
  }

  PageImage page(
    ReadingPagePart part, {
    ReaderConfig config = const ReaderConfig(),
  }) => PageImage(
    chapterPath: '/split',
    pageIndex: 0,
    config: config,
    zoomed: false,
    pagePart: part,
  );

  testWidgets('左右半页真实渲染为不同原图区域', (tester) async {
    await pumpImage(
      tester,
      size: const Size(200, 100),
      child: Row(
        children: [
          Expanded(child: page(ReadingPagePart.left)),
          Expanded(child: page(ReadingPagePart.right)),
        ],
      ),
    );
    final image = await pixels(tester);
    expectPixel(image, 25, 25, Colors.red);
    expectPixel(image, 175, 25, Colors.blue);
    expectPixel(image, 25, 75, Colors.yellow);
    expectPixel(image, 175, 75, Colors.green);
  });

  testWidgets('调色复用整页和半页位图，原图对照可即时恢复', (tester) async {
    final container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(_ImageController.new),
        pageBytesProvider.overrideWith((ref, key) async => quadrants),
        pageDimensionsProvider.overrideWith(
          (ref, key) async => const Size(200, 100),
        ),
      ],
    );
    addTearDown(container.dispose);
    const config = ReaderConfig(
      colorTuning: ReaderColorTuning(mode: ReaderColorMode.grayscale, gamma: 2),
    );
    await pumpImage(
      tester,
      container: container,
      size: const Size(300, 100),
      child: Row(
        children: [
          Expanded(flex: 2, child: page(ReadingPagePart.full, config: config)),
          Expanded(child: page(ReadingPagePart.right, config: config)),
        ],
      ),
    );
    await tester.runAsync(
      () => container.read(readerColorProgramProvider.future),
    );
    await tester.pumpAndSettle();
    final (red, blue, green) = (Colors.red, Colors.blue, Colors.green);
    // The fixture has colored quadrants. Gamma 2 lifts the midtones.
    final adjusted = await pixels(tester);
    for (final (x, y, original) in [
      (25, 25, red),
      (225, 25, blue),
      (225, 75, green),
    ]) {
      final value =
          .2126 * original.r + .7152 * original.g + .0722 * original.b;
      final channel = (math.sqrt(value) * 255).round();
      expectPixel(
        adjusted,
        x,
        y,
        Color.fromARGB(255, channel, channel, channel),
      );
    }
    final preview = container.read(readerColorPreviewProvider.notifier);
    preview.state = (chapterPath: '/split', tuning: const ReaderColorTuning());
    await tester.pumpAndSettle();
    final comparison = await pixels(tester);
    expectPixel(comparison, 25, 25, red);
    expectPixel(comparison, 225, 25, blue);
    preview.state = null;
    await tester.pumpAndSettle();
    expect((await pixels(tester)).rgba, orderedEquals(adjusted.rgba));
  });

  testWidgets('奇数像素宽原图两半拼合不丢中线', (tester) async {
    await pumpImage(
      tester,
      bytes: oddSource,
      imageSize: const Size(101, 40),
      size: const Size(101, 40),
      child: Row(
        children: [
          Expanded(child: page(ReadingPagePart.left)),
          Expanded(child: page(ReadingPagePart.right)),
        ],
      ),
    );
    final image = await pixels(tester);
    for (var x = 0; x < image.width; x++) {
      expectPixel(
        image,
        x,
        20,
        x < 50
            ? Colors.red
            : x == 50
            ? Colors.green
            : Colors.blue,
      );
    }
  });

  testWidgets('全页非零left和top裁切正确平移到原图右下区域', (tester) async {
    await pumpImage(
      tester,
      size: const Size(100, 50),
      child: CroppedImage(
        bytes: quadrants,
        imageSize: const Size(200, 100),
        crop: const RectNorm(0.5, 0.5, 1, 1),
        fit: BoxFit.contain,
        quality: PageDecodeQuality.normal,
      ),
    );
    final image = await pixels(tester);
    expectPixel(image, 10, 10, Colors.green);
    expectPixel(image, 90, 40, Colors.green);
  });

  testWidgets('半页与手动边距取交集并保留上下内容', (tester) async {
    await pumpImage(
      tester,
      size: const Size(80, 50),
      child: page(
        ReadingPagePart.right,
        config: const ReaderConfig(
          margins: CropMargins(left: 0.1, top: 0.25, right: 0.1, bottom: 0.25),
        ),
      ),
    );
    final cropped = tester.widget<CroppedImage>(find.byType(CroppedImage));
    expect(cropped.crop.left, 0.5);
    expect(cropped.crop.top, 0.25);
    expect(cropped.crop.right, 0.9);
    final image = await pixels(tester);
    expectPixel(image, 40, 10, Colors.blue);
    expectPixel(image, 40, 40, Colors.green);
  });

  testWidgets('半页与自动裁边取交集，Smart Fit依据有效半页尺寸', (tester) async {
    await pumpImage(
      tester,
      autoCrop: const RectNorm(0.2, 0.1, 0.8, 0.9),
      size: const Size(60, 80),
      child: page(
        ReadingPagePart.right,
        config: const ReaderConfig(autoCrop: true, fit: PageFit.smart),
      ),
    );
    final cropped = tester.widget<CroppedImage>(find.byType(CroppedImage));
    expect(cropped.fit, BoxFit.fitWidth);
    expect(cropped.crop.left, 0.5);
    expect(cropped.crop.right, 0.8);
    final image = await pixels(tester);
    expectPixel(image, 30, 15, Colors.blue);
    expectPixel(image, 30, 65, Colors.green);
  });

  testWidgets('自动裁边与半区无交集明确显示空内容', (tester) async {
    await pumpImage(
      tester,
      autoCrop: const RectNorm(0, 0.1, 0.4, 0.9),
      size: const Size(100, 100),
      child: page(
        ReadingPagePart.right,
        config: const ReaderConfig(autoCrop: true),
      ),
    );
    expect(find.text('此半页无内容'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.byType(CroppedImage), findsNothing);
  });

  testWidgets('半页先按原图求交后旋转，不把旋转当作左右半区', (tester) async {
    await pumpImage(
      tester,
      size: const Size(100, 100),
      child: page(
        ReadingPagePart.right,
        config: const ReaderConfig(rotateQuarterTurns: 1),
      ),
    );
    final image = await pixels(tester);
    expectPixel(image, 25, 50, Colors.green);
    expectPixel(image, 75, 50, Colors.blue);
  });

  testWidgets('两半共享物理字节与尺寸，尺寸未就绪不显示整图', (tester) async {
    var byteReads = 0;
    var dimensionReads = 0;
    final ready = Completer<Size>();
    final container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(_ImageController.new),
        pageBytesProvider.overrideWith((ref, key) async {
          byteReads++;
          return quadrants;
        }),
        pageDimensionsProvider.overrideWith((ref, key) async {
          dimensionReads++;
          await ref.read(pageBytesProvider(key).future);
          return ready.future;
        }),
      ],
    );
    addTearDown(container.dispose);
    await pumpImage(
      tester,
      container: container,
      size: const Size(200, 100),
      child: Row(
        children: [
          Expanded(child: page(ReadingPagePart.left)),
          Expanded(child: page(ReadingPagePart.right)),
        ],
      ),
    );
    expect(find.byType(PageLoadingPlaceholder), findsNWidgets(2));
    expect(find.byType(Image), findsNothing);
    ready.complete(const Size(200, 100));
    await settleImages(tester);
    expect(byteReads, 1);
    expect(dimensionReads, 1);
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images, hasLength(2));
    expect(images[0].image, images[1].image);
    final provider = images.first.image as ResizeImage;
    expect(provider.width, 200, reason: '源图不能因半区宽度再次下采样');
    expect(provider.height, 100);
    final image = await pixels(tester);
    expectPixel(image, 25, 25, Colors.red);
    expectPixel(image, 175, 25, Colors.blue);
  });

  testWidgets('非对称裁边使左右Smart适配不同，仍共享同一解码流', (tester) async {
    const config = ReaderConfig(
      fit: PageFit.smart,
      margins: CropMargins(left: 0.25, top: 0.2, bottom: 0.2),
    );
    await pumpImage(
      tester,
      size: const Size(200, 100),
      child: Row(
        children: [
          Expanded(child: page(ReadingPagePart.left, config: config)),
          Expanded(child: page(ReadingPagePart.right, config: config)),
        ],
      ),
    );
    final crops = tester
        .widgetList<CroppedImage>(find.byType(CroppedImage))
        .toList();
    expect(crops[0].fit, BoxFit.fitWidth);
    expect(crops[1].fit, BoxFit.contain);
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images[0].image, images[1].image);
    final keys = <Object>[];
    for (final image in images) {
      keys.add(await image.image.obtainKey(const ImageConfiguration()));
    }
    expect(keys.toSet(), hasLength(1), reason: '显示fit不同不能产生第二个源图解码键');
    final streams = [
      for (final image in images)
        image.image.resolve(const ImageConfiguration()),
    ];
    expect(streams[0].completer, same(streams[1].completer));
    final image = await pixels(tester);
    expectPixel(image, 25, 25, Colors.red);
    expectPixel(image, 25, 75, Colors.yellow);
    expectPixel(image, 150, 30, Colors.blue);
    expectPixel(image, 150, 70, Colors.green);
  });
}
