import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> _solidPng(int width, int height, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Future<Uint8List> _stripedLongPage() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
  final paint = Paint()
    ..color = Colors.black
    ..isAntiAlias = false;
  for (var x = 0; x < 768; x += 2) {
    canvas.drawRect(Rect.fromLTWH(x.toDouble(), 0, 1, 7680), paint);
  }
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(768, 7680);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Future<double> _adjacentContrast(ui.Image image) async {
  final bytes = (await image.toByteData())!;
  final row = image.height ~/ 2;
  var total = 0;
  for (var x = 1; x < image.width; x++) {
    total +=
        (bytes.getUint8((row * image.width + x) * 4) -
                bytes.getUint8((row * image.width + x - 1) * 4))
            .abs();
  }
  return total / (image.width - 1);
}

void main() {
  testWidgets('长图小选区保留原始细线，旧整页缩图路径实际丢失细节', (tester) async {
    final contrast = await tester.runAsync(() async {
      final bytes = await _stripedLongPage();
      final result = (await decodeImageRegion(
        pages: [bytes],
        axis: Axis.vertical,
        crop: const Rect.fromLTWH(.25, .4, .25, .025),
        targetPixels: const Size(192, 192),
      ))!;
      final old = await decodeRegionImage(bytes, maxDimension: 1536);
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        old.image,
        Rect.fromLTWH(
          old.image.width * .25,
          old.image.height * .4,
          old.image.width * .25,
          old.image.height * .025,
        ),
        const Rect.fromLTWH(0, 0, 192, 192),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final oldCrop = await picture.toImage(192, 192);
      try {
        expect(result.width, 192);
        expect(result.height, 192);
        return [
          await _adjacentContrast(result),
          await _adjacentContrast(oldCrop),
        ];
      } finally {
        result.dispose();
        oldCrop.dispose();
        picture.dispose();
        old.dispose();
      }
    });
    expect(contrast![0], greaterThan(230));
    expect(contrast[1], lessThan(70));
  });

  testWidgets('裁片按真实拼接比例保留双页接缝与页序', (tester) async {
    await tester.runAsync(() async {
      final red = await _solidPng(80, 40, Colors.red);
      final blue = await _solidPng(40, 80, Colors.blue);
      for (final axis in Axis.values) {
        final vertical = axis == Axis.vertical;
        final crop = vertical
            ? const Rect.fromLTWH(.25, .1, .5, .2)
            : const Rect.fromLTWH(.7, .25, .2, .5);
        final image = (await decodeImageRegion(
          pages: [red, blue],
          axis: axis,
          crop: crop,
          targetPixels: const Size(100, 100),
        ))!;
        try {
          final bytes = (await image.toByteData())!;
          int pixel(int x, int y) => bytes.getUint32((y * image.width + x) * 4);
          expect(
            vertical
                ? pixel(image.width ~/ 2, image.height ~/ 4)
                : pixel(image.width ~/ 4, image.height ~/ 2),
            0xf44336ff,
          );
          expect(
            vertical
                ? pixel(image.width ~/ 2, image.height * 3 ~/ 4)
                : pixel(image.width * 3 ~/ 4, image.height ~/ 2),
            0x2196f3ff,
          );
          // No transparent seam across the join.
          for (var y = 0; y < image.height; y++) {
            for (var x = 0; x < image.width; x++) {
              expect(bytes.getUint8((y * image.width + x) * 4 + 3), 255);
            }
          }
        } finally {
          image.dispose();
        }
      }
      final reverse = (await decodeImageRegion(
        pages: [blue, red],
        axis: Axis.horizontal,
        crop: const Rect.fromLTRB(0, 0, 1, 1),
        targetPixels: const Size(200, 80),
      ))!;
      try {
        final bytes = (await reverse.toByteData())!;
        expect(bytes.getUint32(0), 0x2196f3ff);
        expect(bytes.getUint32((reverse.width - 1) * 4), 0xf44336ff);
      } finally {
        reverse.dispose();
      }
    });
  });

  testWidgets('多页裁片保留中间页，按选区读取像素，逐页取消源读取', (tester) async {
    await tester.runAsync(() async {
      final colors = [
        Colors.white,
        const Color(0xffff0000),
        const Color(0xff00ff00),
        const Color(0xff0000ff),
        Colors.black,
      ];
      final pages = [
        for (final color in colors) await _solidPng(12, 12, color),
      ];
      for (final knownSizes in [false, true]) {
        final reads = <int>[];
        final source = ImageRegionPageSource(
          identity: 'comic',
          pageCount: pages.length,
          readPage: (i) async {
            reads.add(i);
            return pages[i];
          },
          readSize: knownSizes ? (_) async => const Size.square(12) : null,
        );
        final image = (await decodeImageRegion(
          source: source,
          axis: Axis.vertical,
          crop: const Rect.fromLTRB(0, .2, 1, .8),
          targetPixels: const Size(12, 36),
        ))!;
        try {
          expect(reads, knownSizes ? [1, 2, 3] : [0, 1, 2, 3, 4]);
          final pixels = (await image.toByteData())!;
          int pixel(int y) => pixels.getUint32(y * image.width * 4);
          expect(
            [pixel(4), pixel(16), pixel(28)],
            [0xff0000ff, 0x00ff00ff, 0x0000ffff],
          );
        } finally {
          image.dispose();
        }
        reads.clear();
        final canceled = await decodeImageRegion(
          source: source,
          axis: Axis.vertical,
          crop: const Rect.fromLTRB(0, 0, 1, 1),
          targetPixels: const Size(12, 60),
          isCancelled: () => reads.length == 2,
        );
        expect(canceled, isNull);
        expect(reads, [0, 1]);
      }
    });
  });

  testWidgets('长跨页及较大的编码文件仍分批释放，只重读未保留的页', (tester) async {
    await tester.runAsync(() async {
      final small = await _solidPng(12, 12, Colors.blue);
      // PNG readers ignore trailing data. This exercises the encoded-byte
      // limit without allocating a large decoded image in the test.
      final large = Uint8List(5 * 1024 * 1024)..setAll(0, small);
      for (final pages in [List.filled(18, small), List.filled(4, large)]) {
        final reads = <int>[];
        final image = (await decodeImageRegion(
          source: ImageRegionPageSource(
            identity: pages,
            pageCount: pages.length,
            readPage: (i) async {
              reads.add(i);
              return pages[i];
            },
          ),
          axis: Axis.vertical,
          crop: const Rect.fromLTRB(0, 0, 1, 1),
          targetPixels: Size(12, 12.0 * pages.length),
        ))!;
        try {
          expect(image.height, 12 * pages.length);
          expect(
            reads.take(pages.length),
            List.generate(pages.length, (i) => i),
          );
          expect(reads.length, greaterThan(pages.length));
          expect(reads.length, lessThan(pages.length * 2));
        } finally {
          image.dispose();
        }
      }
    });
  });

  testWidgets('双页第二页较高清时保留自身像素，不被第一页分辨率压低', (tester) async {
    await tester.runAsync(() async {
      final first = await _solidPng(40, 80, Colors.red);
      final second = await _solidPng(400, 800, Colors.blue);
      final crop = (await decodeImageRegion(
        pages: [first, second],
        axis: Axis.vertical,
        crop: const Rect.fromLTWH(0, .5, 1, .5),
        targetPixels: const Size(200, 400),
      ))!;
      try {
        expect(crop.width, 200);
        expect(crop.height, 400);
      } finally {
        crop.dispose();
      }
    });
  });

  testWidgets('缓存未命中的封面有界预读，慢页不阻塞其他封面解码', (tester) async {
    final cache = ImageRegionPreviewCache();
    final bytes = (await tester.runAsync(
      () => _solidPng(16, 16, Colors.green),
    ))!;
    final pending = Completer<Uint8List>();
    final reads = <int>[];
    try {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              for (var i = 0; i < 12; i++)
                SizedBox.square(
                  dimension: 16,
                  child: ImageRegionPreview.source(
                    key: ValueKey(i),
                    cache: cache,
                    source: ImageRegionPageSource(
                      identity: i,
                      pageCount: 1,
                      readPage: (_) async {
                        reads.add(i);
                        if (i == 1) return bytes;
                        return pending.future;
                      },
                    ),
                    axis: Axis.vertical,
                    crop: const Rect.fromLTRB(0, 0, 1, 1),
                  ),
                ),
            ],
          ),
        ),
      );
      final second = find.descendant(
        of: find.byKey(const ValueKey(1)),
        matching: find.byType(RawImage),
      );
      for (var i = 0; i < 60 && second.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(second, findsOneWidget);
      expect(reads.length, inInclusiveRange(2, 4));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(bytes);
      await tester.pump();
      cache.dispose();
    }
    expect(reads.length, lessThan(12));
  });

  testWidgets('排队中的预览按滚动后的可见区域先解码', (tester) async {
    await tester.runAsync(() async {
      final bytes = await _solidPng(16, 16, Colors.green);
      final started = <int>[];
      final release = Completer<void>();
      var visible = 1;
      Future<void> request(int id) async {
        final image = await decodeImageRegion(
          source: ImageRegionPageSource(
            identity: id,
            pageCount: 1,
            readPage: (_) async {
              started.add(id);
              if (id == 0) await release.future;
              return bytes;
            },
          ),
          crop: const Rect.fromLTWH(0, 0, 1, 1),
          axis: Axis.vertical,
          targetPixels: const Size.square(16),
          isVisible: () => visible == id,
        );
        expect(image, isNotNull);
        image!.dispose();
      }

      final requests = [for (var i = 0; i < 4; i++) request(i)];
      visible = 3;
      release.complete();
      await Future.wait(requests);
      expect(started, [0, 3, 1, 2]);
    });
  });

  testWidgets('切页中止保活旧页的解码队列，返回后补齐预览', (tester) async {
    final bytes = (await tester.runAsync(
      () => _solidPng(16, 16, Colors.green),
    ))!;
    final navigator = GlobalKey<NavigatorState>();
    final header = Completer<Size>();
    final headers = <int>[];
    final reads = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Row(
          children: [
            for (var i = 0; i < 3; i++)
              SizedBox.square(
                dimension: 16,
                child: ImageRegionPreview.source(
                  source: ImageRegionPageSource(
                    identity: i,
                    pageCount: 1,
                    readSize: (_) {
                      headers.add(i);
                      return header.future;
                    },
                    readPage: (_) async {
                      reads.add(i);
                      return bytes;
                    },
                  ),
                  axis: Axis.vertical,
                  crop: const Rect.fromLTRB(0, 0, 1, 1),
                ),
              ),
          ],
        ),
      ),
    );
    expect(headers, [0]);
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const SizedBox()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    header.complete(const Size.square(16));
    await tester.pump();
    expect(headers, [0]);
    expect(reads, isEmpty);

    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 100 && find.byType(RawImage).evaluate().length < 3;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.byType(RawImage), findsNWidgets(3));
    expect(reads, unorderedEquals([0, 1, 2]));
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const SizedBox()),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(reads, hasLength(3));
  });

  testWidgets('串行解码取消和失败后释放队列，输出不放大原图且受像素预算约束', (tester) async {
    await tester.runAsync(() async {
      final bytes = await _solidPng(2048, 4096, Colors.green);
      final invalid = decodeImageRegion(
        pages: [
          Uint8List.fromList([1, 2, 3]),
        ],
        axis: Axis.vertical,
        crop: const Rect.fromLTRB(0, 0, 1, 1),
        targetPixels: const Size(100, 100),
      );
      final failure = expectLater(invalid, throwsA(anything));
      var cancel = false;
      final canceled = decodeImageRegion(
        pages: [bytes],
        axis: Axis.vertical,
        crop: const Rect.fromLTRB(0, 0, 1, 1),
        targetPixels: const Size(100, 100),
        isCancelled: () => cancel,
      );
      cancel = true;
      final image = (await decodeImageRegion(
        pages: [bytes],
        axis: Axis.vertical,
        crop: const Rect.fromLTRB(0, 0, 1, 1),
        targetPixels: const Size(10000, 10000),
      ))!;
      await failure;
      expect(await canceled, isNull);
      try {
        expect(image.width * image.height, lessThanOrEqualTo(2 * 1024 * 1024));
        expect(image.height, lessThanOrEqualTo(4096));
      } finally {
        image.dispose();
      }
      final small = (await decodeImageRegion(
        pages: [bytes],
        axis: Axis.vertical,
        crop: const Rect.fromLTWH(0, 0, .01, .005),
        targetPixels: const Size(500, 500),
      ))!;
      try {
        expect(small.width, 20);
        expect(small.height, 20);
      } finally {
        small.dispose();
      }
    });
  });

  testWidgets('预览随DPR和显示尺寸升级，保留旧图并在离屏释放', (tester) async {
    final bytes = (await tester.runAsync(_stripedLongPage))!;
    Future<void> show(double width, double dpr) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(devicePixelRatio: dpr),
            child: Center(
              child: SizedBox.square(
                dimension: width,
                child: ImageRegionPreview(
                  pages: [bytes],
                  axis: Axis.vertical,
                  crop: const Rect.fromLTWH(0, 0, .5, .05),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Future<ui.Image> ready(int width) async {
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
        final raw = find.byType(RawImage);
        if (raw.evaluate().isNotEmpty) {
          final image = tester.widget<RawImage>(raw).image!;
          if (image.width >= width) return image;
        }
      }
      throw StateError('Preview did not reach $width pixels');
    }

    await show(100, 1);
    final first = await ready(100);
    await show(100, 2);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, same(first));
    final second = await ready(200);
    expect(second.width, greaterThan(first.width));
    expect(first.debugDisposed, isTrue);
    await show(160, 2);
    final third = await ready(320);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(third.debugDisposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('限制位图边长并保留原始页坐标', (tester) async {
    final image = (await tester.runAsync(() async {
      final bytes = await _solidPng(32, 96, Colors.red);
      return decodeRegionImage(bytes, maxDimension: 24);
    }))!;
    addTearDown(image.dispose);
    expect(image.originalSize, const Size(32, 96));
    expect(image.image.width, 8);
    expect(image.image.height, 24);
  });

  testWidgets('不同宽高比的两页竖拼和横拼均可绘制跨页选区', (tester) async {
    const red = Color(0xffff0000);
    const blue = Color(0xff0000ff);
    final images = (await tester.runAsync(() async {
      return [
        await decodeRegionImage(await _solidPng(8, 4, red)),
        await decodeRegionImage(await _solidPng(4, 8, blue)),
      ];
    }))!;
    addTearDown(() {
      for (final image in images) {
        image.dispose();
      }
    });
    expect(regionSourceSize(images, Axis.vertical), const Size(8, 20));
    expect(regionSourceSize(images, Axis.horizontal), const Size(10, 4));

    final boundary = GlobalKey();
    for (final axis in Axis.values) {
      final vertical = axis == Axis.vertical;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox.square(
                dimension: 96,
                child: ImageRegionCanvas(
                  images: images,
                  axis: axis,
                  crop: vertical
                      ? const Rect.fromLTWH(.25, .1, .5, .2)
                      : const Rect.fromLTWH(.7, .25, .2, .5),
                ),
              ),
            ),
          ),
        ),
      );

      final colors = await tester.runAsync(() async {
        final render = boundary.currentContext!.findRenderObject()!;
        final image = await (render as RenderRepaintBoundary).toImage();
        try {
          final data = (await image.toByteData())!;
          int pixel(int x, int y) => data.getUint32((y * image.width + x) * 4);
          return vertical
              ? [pixel(48, 24), pixel(48, 72)]
              : [pixel(24, 48), pixel(72, 48)];
        } finally {
          image.dispose();
        }
      });
      expect(colors, [0xff0000ff, 0x0000ffff]);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
