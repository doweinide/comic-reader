import 'dart:ui';

import 'package:flutter_starter/platform/vertical_ocr_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  VerticalOcrReading column(String text, double x, double y) =>
      VerticalOcrReading(text, [
        for (var i = 0; i < text.runes.length; i++)
          Rect.fromLTWH(x, y + .045 * i, .05, .04),
      ]);

  test(
    'replaces interleaved rows, single glyphs and duplicate native lines',
    () {
      final right = column('今天天晴', .6, .2);
      final left = column('出門去吧', .52, .2);
      final originals = [
        const OcrPageLine('早晨', Rect.fromLTWH(.08, .06, .12, .04)),
        for (var i = 0; i < 4; i++)
          OcrPageLine('错行', right.glyphs[i].expandToInclude(left.glyphs[i])),
        OcrPageLine('晴', right.glyphs.last),
        OcrPageLine('晴', right.glyphs.last),
        const OcrPageLine('明天再见', Rect.fromLTWH(.22, .71, .28, .04)),
      ];
      expect(
        mergeVerticalOcrText(originals, [
          [right, left],
        ]),
        '早晨\n今天天晴\n出門去吧\n明天再见',
      );
    },
  );

  test(
    'retains nearby horizontal text and native words outside repaired ink',
    () {
      final right = column('等我啊', .6, .2);
      final originals = [
        const OcrPageLine('另一句', Rect.fromLTWH(.43, .2, .22, .045)),
        const OcrPageLine('旧识别', Rect.fromLTWH(.6, .2, .05, .13)),
        const OcrPageLine('后记', null),
      ];
      expect(
        mergeVerticalOcrText(originals, [
          [right],
        ]),
        '另一句\n等我啊\n后记',
      );
    },
  );

  test('replaces a native fragment ending halfway through the next glyph', () {
    Rect box(int x, int y, int w, int h) =>
        Rect.fromLTWH(x / 104, y / 178, w / 104, h / 178);
    final right = VerticalOcrReading('原谅', [
      box(55, 29, 20, 20),
      box(55, 49, 21, 21),
    ]);
    final left = VerticalOcrReading('你个头啊!!', [
      box(30, 28, 20, 21),
      box(30, 49, 21, 21),
      box(31, 70, 19, 21),
      box(31, 92, 20, 20),
      box(31, 115, 12, 16),
    ]);
    expect(
      mergeVerticalOcrText(
        [
          OcrPageLine('旁白', box(2, 25, 35, 14)),
          OcrPageLine('素', box(30, 28, 21, 31)),
          OcrPageLine('3', box(55, 29, 21, 41)),
          OcrPageLine('n', box(31, 115, 12, 16)),
        ],
        [
          [right, left],
        ],
      ),
      '旁白\n原谅\n你个头啊!!',
    );
  });

  test('keeps unconfirmed words between two repaired columns', () {
    final right = column('先去哪', .6, .2);
    final left = column('到车站', .44, .2);
    final originals = [
      const OcrPageLine('到乙先', Rect.fromLTWH(.44, .2, .21, .04)),
      OcrPageLine('旧', left.glyphs.last),
    ];
    expect(
      mergeVerticalOcrText(originals, [
        [right, left],
      ]),
      '到乙先\n先去哪\n到车站',
    );
  });

  test('removes a native row that split two adjacent glyphs into four', () {
    Rect box(int x, int y, int w, int h) =>
        Rect.fromLTWH(x / 720, y / 820, w / 720, h / 820);
    final right = VerticalOcrReading('去看星', [
      box(204, 537, 40, 40),
      box(204, 593, 40, 40),
      box(204, 649, 40, 40),
    ]);
    final left = VerticalOcrReading('站等我', [
      box(137, 560, 40, 40),
      box(137, 616, 40, 40),
      box(137, 672, 40, 40),
    ]);
    expect(
      mergeVerticalOcrText(
        [OcrPageLine('手啬又星', box(137, 649, 107, 63))],
        [
          [right, left],
        ],
      ),
      '去看星\n站等我',
    );
  });

  test(
    'retains a complete native column when the supplemental pass loses a glyph',
    () {
      final full = column('今天下雪了', .6, .2);
      final short = VerticalOcrReading('今天下雪', full.glyphs);
      final left = column('快点回家', .5, .2);
      final fullBounds = full.glyphs.first.expandToInclude(full.glyphs.last);
      expect(
        mergeVerticalOcrText(
          [OcrPageLine('今天下雪了', fullBounds)],
          [
            [short, left],
          ],
        ),
        '今天下雪了\n快点回家',
      );
    },
  );

  test(
    'adds missed bubbles in reading order and retains repeated dialogue',
    () {
      final first = column('等等', .65, .3);
      final second = column('等等', .55, .3);
      final last = column('等等', .4, .7);
      final originals = [
        const OcrPageLine('等等', Rect.fromLTWH(.1, .05, .16, .06)),
        const OcrPageLine('旁白', Rect.fromLTWH(.15, .55, .08, .06)),
      ];
      expect(
        mergeVerticalOcrText(originals, [
          [first, second],
          [last],
        ]),
        '等等\n等等\n等等\n旁白\n等等',
      );
      expect(
        mergeVerticalOcrText([], [
          [first, second],
        ]),
        '等等\n等等',
      );
      expect(mergeVerticalOcrText(originals, []), '等等\n旁白');
    },
  );
}
