import 'dart:typed_data';

import 'package:flutter_starter/platform/vertical_ocr_layout.dart';
import 'package:flutter_starter/platform/vertical_ocr_punctuation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool classify(List<String> scan) {
    final w = scan.first.length, h = scan.length;
    // Include a margin to exercise the source stride and nonzero crop origin.
    final stride = w + 4;
    final pixels = Uint8List(stride * (h + 4) * 4)
      ..fillRange(0, stride * (h + 4) * 4, 255);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final value = 255 - int.parse(scan[y][x]) * 255 ~/ 9;
        final i = ((y + 2) * stride + x + 2) * 4;
        pixels.fillRange(i, i + 3, value);
      }
    }
    return hasPairedExclamationMarks(
      pixels,
      stride,
      h + 4,
      VerticalOcrBox(2, 2, 2 + w, 2 + h),
    );
  }

  test('separates two printed dots from their antialiased stems', () {
    // 8 × 10 crop of rasterized 21px semibold type after page downsampling.
    expect(
      classify([
        '18810783',
        '18810682',
        '18800682',
        '08700581',
        '07700581',
        '07700580',
        '07700570',
        '16500461',
        '38820795',
        '04400351',
      ]),
      isTrue,
    );
  });

  test('requires a separate bottom dot on both stems', () {
    const stems = '099000990';
    const dots = '099000990';
    const gap = '000000000';
    expect(
      classify([for (var i = 0; i < 8; i++) stems, gap, dots, dots]),
      isTrue,
    );
    // Lowercase ii has two dots above the stems.
    expect(
      classify([dots, dots, gap, for (var i = 0; i < 8; i++) stems]),
      isFalse,
    );
    // Serif 11 and plain bars are continuous with the feet.
    expect(
      classify(['999009990', for (var i = 0; i < 8; i++) stems, '999909999']),
      isFalse,
    );
    expect(classify([for (var i = 0; i < 10; i++) stems]), isFalse);
    // Two boxed components of a CJK character have closed outlines.
    expect(
      classify([
        '999909999',
        for (var i = 0; i < 8; i++) '900909009',
        '999909999',
      ]),
      isFalse,
    );
    // One candidate component has no detached dot.
    expect(
      classify([for (var i = 0; i < 8; i++) stems, '099000000', dots, dots]),
      isFalse,
    );
  });

  test(
    'only repairs a missing or confusable suffix after a complete phrase',
    () {
      for (final suffix in ['', '1', '！', ' l', ' I', ' 1!', '11', '!!']) {
        expect(restorePairedExclamationMarks('等我一下$suffix', 5), '等我一下!!');
      }
      expect(restorePairedExclamationMarks('等我一下！！', 5), '等我一下！！');
      expect(restorePairedExclamationMarks('等我一下？', 5), '等我一下？');
      expect(restorePairedExclamationMarks('等我 1!', 5), '等我 1!');
      expect(restorePairedExclamationMarks('第11', 3), '第11');
      expect(restorePairedExclamationMarks('Time1', 5), 'Time1');
    },
  );
}
