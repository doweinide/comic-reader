import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_starter/shared/widgets/image_region_decoder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const _side = 1536;
const _full = Rect.fromLTRB(0, 0, 1, 1);

Future<Uint8List> _pattern(String pattern, {int side = _side}) async {
  final bytes = Uint8List(side * side * 4);
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final black = switch (pattern) {
        'checker' => (x + y).isEven,
        'dots' => x % 6 < 2 && y % 6 < 2,
        'diagonal' => (x + y) % 14 < 7,
        _ => x < side ~/ 2,
      };
      final offset = (y * side + x) * 4;
      final value = black ? 0 : 255;
      bytes[offset] = bytes[offset + 1] = bytes[offset + 2] = value;
      bytes[offset + 3] = pattern == 'alpha' && !black ? 0 : 255;
    }
  }
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    bytes,
    side,
    side,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  final image = await completer.future;
  try {
    final encoded = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return encoded.buffer.asUint8List(
      encoded.offsetInBytes,
      encoded.lengthInBytes,
    );
  } finally {
    image.dispose();
  }
}

Future<(double, double)> _toneStats(ui.Image image) async {
  final bytes = (await image.toByteData())!;
  var sum = 0.0;
  var sumSquares = 0.0;
  var count = 0;
  // Ignore the outside border: the repeating texture has no surrounding pixels.
  for (var y = 8; y < image.height - 8; y++) {
    for (var x = 8; x < image.width - 8; x++) {
      final value = bytes.getUint8((y * image.width + x) * 4);
      sum += value;
      sumSquares += value * value;
      count++;
    }
  }
  final mean = sum / count;
  return (mean, math.sqrt(math.max(0, sumSquares / count - mean * mean)));
}

void main() {
  testWidgets('大选区非整数缩小抑制黑白网点混叠，保持原灰阶密度', (tester) async {
    await tester.runAsync(() async {
      for (final pattern in ['checker', 'dots', 'diagonal']) {
        final png = await _pattern(pattern);
        for (final target in [163, 197]) {
          final filtered = (await decodeImageRegion(
            pages: [png],
            axis: Axis.vertical,
            crop: _full,
            targetPixels: Size.square(target.toDouble()),
          ))!;
          final codec = await ui.instantiateImageCodec(
            png,
            targetWidth: target,
            targetHeight: target,
          );
          final old = (await codec.getNextFrame()).image;
          codec.dispose();
          try {
            final (mean, deviation) = await _toneStats(filtered);
            final (_, oldDeviation) = await _toneStats(old);
            expect(mean, closeTo(pattern == 'dots' ? 255 * 8 / 9 : 127.5, 2));
            // The 14px diagonal period is still partly resolvable after an
            // approximately 8x reduction; flattening it completely would blur
            // legitimate strokes. Dense 1px checks should become uniform gray.
            final maximumDeviation = switch (pattern) {
              'checker' => 2,
              'dots' => 16,
              _ => 35,
            };
            expect(deviation, lessThan(maximumDeviation));
            expect(
              deviation,
              lessThan(oldDeviation * .35),
              reason:
                  '$pattern at $target pixels must not inherit codec aliasing',
            );
          } finally {
            filtered.dispose();
            old.dispose();
          }
        }
      }
    });
  });

  testWidgets('JPEG 小卡片按裁片像素解码，原尺寸细节与网点灰阶均保留', (tester) async {
    await tester.runAsync(() async {
      final png = await _pattern('checker');
      final jpeg = img.encodeJpg(img.decodePng(png)!, quality: 98);
      final previous = ui.Image.onCreate;
      final widths = <int>[];
      ui.Image.onCreate = (image) {
        previous?.call(image);
        widths.add(image.width);
      };
      try {
        final card = (await decodeImageRegion(
          pages: [jpeg],
          axis: Axis.vertical,
          crop: _full,
          targetPixels: const Size.square(192),
        ))!;
        try {
          expect(card.width, 192);
          expect(widths.reduce(math.max), lessThan(_side));
          final (mean, deviation) = await _toneStats(card);
          expect(mean, closeTo(127.5, 2));
          expect(deviation, lessThan(2));
        } finally {
          card.dispose();
        }
        final detail = (await decodeImageRegion(
          pages: [jpeg],
          axis: Axis.vertical,
          crop: const Rect.fromLTWH(.25, .25, .125, .125),
          targetPixels: const Size.square(192),
        ))!;
        try {
          final (_, deviation) = await _toneStats(detail);
          expect(detail.width, 192);
          expect(deviation, greaterThan(100));
        } finally {
          detail.dispose();
        }
      } finally {
        ui.Image.onCreate = previous;
      }
    });
  });

  testWidgets('抗混叠保留粗轮廓与透明度，不添加白底或大片模糊', (tester) async {
    await tester.runAsync(() async {
      for (final pattern in ['edge', 'alpha']) {
        final png = await _pattern(pattern);
        for (final target in [163, 197]) {
          final result = (await decodeImageRegion(
            pages: [png],
            axis: Axis.vertical,
            crop: _full,
            targetPixels: Size.square(target.toDouble()),
          ))!;
          try {
            final bytes = (await result.toByteData())!;
            final row = result.height ~/ 2;
            final channel = pattern == 'alpha' ? 3 : 0;
            int at(int x) =>
                bytes.getUint8((row * result.width + x) * 4 + channel);
            expect(at(4), pattern == 'alpha' ? 255 : 0);
            expect(at(result.width - 5), pattern == 'alpha' ? 0 : 255);
            final transitions = [
              for (var x = 0; x < result.width; x++)
                if (at(x) > 8 && at(x) < 247) x,
            ];
            expect(transitions.length, lessThanOrEqualTo(3));
          } finally {
            result.dispose();
          }
        }
      }
    });
  });

  testWidgets('浮点选区和双页接缝缩小时网点不变成块状条纹', (tester) async {
    await tester.runAsync(() async {
      for (final side in [_side - 1, _side, _side + 1, _side + 5]) {
        final png = await _pattern('checker', side: side);
        for (final axis in Axis.values) {
          final result = (await decodeImageRegion(
            pages: [png, png],
            axis: axis,
            crop: const Rect.fromLTWH(.13, .17, .71, .69),
            targetPixels: const Size(197, 163),
          ))!;
          try {
            final (mean, deviation) = await _toneStats(result);
            expect(mean, closeTo(127.5, 2));
            // Dense 1px checks must stay uniform, including odd source sizes and
            // fractional crops. Filtering after cropping creates broad gray bands.
            expect(deviation, lessThan(2));
            final bytes = (await result.toByteData())!;
            for (var i = 3; i < bytes.lengthInBytes; i += 4) {
              expect(bytes.getUint8(i), 255);
            }
          } finally {
            result.dispose();
          }
        }
      }
    });
  });

  testWidgets('缩小中途取消释放原图及中间层，下一预览仍可完成', (tester) async {
    await tester.runAsync(() async {
      final png = await _pattern('checker');
      final previous = ui.Image.onCreate;
      final created = <ui.Image>[];
      var cancel = false;
      ui.Image.onCreate = (image) {
        previous?.call(image);
        created.add(image);
        if (image.width < _side && image.width > 197) cancel = true;
      };
      try {
        final result = await decodeImageRegion(
          pages: [png],
          axis: Axis.vertical,
          crop: _full,
          targetPixels: const Size(197, 197),
          isCancelled: () => cancel,
        );
        expect(
          cancel,
          isTrue,
          reason: 'Cancel after an intermediate level exists',
        );
        expect(result, isNull);
        expect(created.every((image) => image.debugDisposed), isTrue);
      } finally {
        ui.Image.onCreate = previous;
      }
      final next = (await decodeImageRegion(
        pages: [png],
        axis: Axis.vertical,
        crop: _full,
        targetPixels: const Size(197, 197),
      ))!;
      expect(next.width, 197);
      next.dispose();
    });
  });
}
