import 'dart:typed_data';

import 'package:flutter_starter/platform/vertical_ocr_layout.dart';
import 'package:flutter_test/flutter_test.dart';

class _Page {
  _Page(this.width, this.height)
    : rgba = Uint8List(width * height * 4)
        ..fillRange(0, width * height * 4, 255);

  final int width, height;
  final Uint8List rgba;

  void stroke(int x, int y, int w, int h) {
    for (var top = y; top < y + h; top++) {
      for (var left = x; left < x + w; left++) {
        final i = (top * width + left) * 4;
        rgba[i] = rgba[i + 1] = rgba[i + 2] = 0;
      }
    }
  }

  // Two separated radicals like 明, each with counters. Both belong to one
  // upright glyph even if they become separate connected components.
  void glyph(int x, int y) {
    for (final offset in [0, 10]) {
      stroke(x + offset, y + 1, 2, 16);
      stroke(x + offset + 5, y, 2, 18);
      for (final baseline in [1, 8, 15]) {
        stroke(x + offset, y + baseline, 7, 2);
      }
    }
  }

  void column(int x, int top, int count) {
    for (var i = 0; i < count; i++) {
      glyph(x, top + i * 22);
    }
  }

  List<List<List<VerticalOcrBox>>> detect() =>
      detectVerticalOcrColumns(rgba, width, height);
}

void main() {
  test('groups upright characters by balloon and reads adjacent columns RTL', () {
    final page = _Page(230, 310)
      ..column(97, 28, 4)
      ..column(65, 22, 5)
      ..column(130, 182, 4)
      ..column(100, 190, 3);
    // A frame and horizontal title must not be picked up as additional columns.
    page.stroke(3, 8, 222, 1);
    page.stroke(3, 8, 1, 297);
    for (var i = 0; i < 4; i++) {
      page.glyph(18 + i * 19, 148);
    }
    final groups = page.detect();
    expect(groups.map((group) => group.map((column) => column.length)), [
      [4, 5],
      [4, 3],
    ]);
    final first = groups.first.first;
    expect(first.map((box) => box.top), [28, 50, 72, 94]);
    expect(
      first.every(
        (box) => box.left == 97 && box.width == 17 && box.height == 18,
      ),
      isTrue,
    );
  });

  test(
    'only reflows a two-character pair beside a confirmed vertical column',
    () {
      final page = _Page(210, 160)..column(75, 25, 2);
      expect(page.detect(), isEmpty);
      page.column(106, 20, 5);
      expect(page.detect().single.map((c) => c.length), [5, 2]);
    },
  );

  test(
    'a tight bold balloon retains the two-character reply and paired punctuation',
    () {
      final page = _Page(90, 130);
      // Two thick columns separated by a one-pixel gutter. In the long
      // column adjacent type bodies touch at their edges across a few pixels.
      for (var i = 0; i < 4; i++) {
        final top = 12 + i * 19;
        page.glyph(23, top);
        if (i < 3) page.stroke(28, top + 17, 2, 3);
      }
      for (final x in [26, 32]) {
        page.stroke(x, 90, 3, 12);
        page.stroke(x, 105, 3, 3);
      }
      page.glyph(41, 12);
      page.glyph(41, 31);
      final group = page.detect().single;
      expect(group.map((c) => c.length), [2, 5]);
      expect(group.last.last.left, 26);
      expect(group.last.last.right, 35);
      expect(group.last.last.bottom, 108);
    },
  );

  test('closely spaced horizontal paragraphs and blank areas stay native', () {
    for (final rows in [2, 5]) {
      for (final count in [2, 5]) {
        final paragraph = _Page(160, 180);
        for (var row = 0; row < rows; row++) {
          for (var col = 0; col < count; col++) {
            paragraph.glyph(14 + col * 19, 11 + row * 24);
          }
        }
        expect(paragraph.detect(), isEmpty);
      }
    }
    expect(_Page(160, 180).detect(), isEmpty);
  });

  test(
    'tiny disconnected ink and an unbroken outline do not form a dialogue',
    () {
      final page = _Page(130, 190)
        ..stroke(10, 11, 100, 2)
        ..stroke(10, 11, 2, 161)
        ..stroke(109, 11, 2, 161)
        ..stroke(10, 172, 101, 2);
      for (var i = 0; i < 8; i++) {
        page.stroke(61, 26 + i * 16, 2, 2);
      }
      expect(page.detect(), isEmpty);
    },
  );
}
