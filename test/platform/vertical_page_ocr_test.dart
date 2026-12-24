import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_starter/platform/page_ocr.dart';
import 'package:flutter_starter/platform/vertical_ocr_text.dart';
import 'package:flutter_starter/platform/vertical_page_ocr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final page = File('test/fixtures/vertical_dialogue.png').readAsBytesSync();

  test(
    'the page bridge joins two vertical columns and retains a horizontal caption',
    () async {
      const channel = MethodChannel('comic_reader/page_ocr');
      final messenger = binding.defaultBinaryMessenger;
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'recognize');
        final args = call.arguments as Map;
        expect(args['withBounds'], isTrue);
        final bytes = args['bytes'] as Uint8List;
        if (++calls == 1) {
          expect(bytes, orderedEquals(page));
          return [
            {'text': '第三话 雨后初晴', 'x': .06, 'y': .04, 'w': .50, 'h': .06},
            {'text': '在明', 'x': .48, 'y': .27, 'w': .15, 'h': .05},
          ];
        }
        final sheet = img.decodePng(bytes)!;
        expect(sheet.width, greaterThan(sheet.height));
        // Return the second row first, as engines may enumerate blocks in any order.
        return [
          {'text': '在車站等我', 'x': .05, 'y': .60, 'w': .70, 'h': .30},
          {'text': '明天去看星星', 'x': .05, 'y': .10, 'w': .85, 'h': .30},
        ];
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      expect(await PlatformPageOcr.recognize(page), '第三话 雨后初晴\n明天去看星星\n在車站等我');
      expect(calls, 2);
    },
    skip: Platform.isWindows,
  ); // Windows calls the installed engine directly.

  test('无坐标的旧桥接逐列补识并保留已有文字和同页横排', () async {
    const channel = MethodChannel('comic_reader/page_ocr');
    final messenger = binding.defaultBinaryMessenger;
    for (final existing in ['横排标题', '', '明天去看星星在車站等我']) {
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (++calls == 1) return existing;
        final bytes = (call.arguments as Map)['bytes'] as Uint8List;
        final row = img.decodePng(bytes)!;
        expect(row.width, greaterThan(row.height));
        return calls == 2 ? '明天去看星星' : '在車站等我';
      });
      try {
        final text = await PlatformPageOcr.recognize(page);
        final parts = [
          if (existing.isNotEmpty) existing,
          if (!existing.contains('明天')) ...['明天去看星星', '在車站等我'],
        ];
        expect(text, parts.join('\n'));
        expect(calls, 3);
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
      }
    }
  }, skip: Platform.isWindows);

  test('有坐标的引擎漏掉短列时只重读同一气泡的漏行', () async {
    final crop = File(
      'test/fixtures/compact_vertical_dialogue.png',
    ).readAsBytesSync();
    var calls = 0;
    final text = await recognizeVerticalPageText(crop, [], (bytes) async {
      if (++calls == 1) {
        return const [OcrPageLine('你个头啊!!', Rect.fromLTWH(.05, .59, .90, .38))];
      }
      final row = img.decodePng(bytes)!;
      expect(
        row.width,
        lessThan(2 * row.height),
      ); // Two characters, not the long row.
      return const [
        OcrPageLine('谅', Rect.fromLTWH(.50, .15, .35, .70)),
        OcrPageLine('原', Rect.fromLTWH(.10, .15, .30, .70)),
      ];
    });
    expect(text, '原谅\n你个头啊!!');
    expect(calls, 2);
  });

  test('整张合成图无识别时只重试有限数量的候选行', () async {
    final original = img.decodePng(
      File('test/fixtures/compact_vertical_dialogue.png').readAsBytesSync(),
    )!;
    final full = img.fill(
      img.Image(width: original.width, height: original.height * 6),
      color: img.ColorRgb8(255, 255, 255),
    );
    for (var group = 0; group < 6; group++) {
      img.compositeImage(full, original, dstY: original.height * group);
    }
    var calls = 0;
    final text = await recognizeVerticalPageText(img.encodePng(full), [], (
      bytes,
    ) async {
      calls++;
      return [];
    });
    expect(text, isEmpty);
    expect(calls, 7); // Combined pass plus a maximum of six isolated rows.
  });

  test('紧排短列和长列在裁片与整页都能组成一句台词', () async {
    // An original typeset sample: 原谅 in the right column, 你个头啊!! on the left.
    final crop = File(
      'test/fixtures/compact_vertical_dialogue.png',
    ).readAsBytesSync();
    final fullPage = img.fill(
      img.Image(width: 1600, height: 2400),
      color: img.ColorRgb8(255, 255, 255),
    );
    img.compositeImage(fullPage, img.decodePng(crop)!, dstX: 936, dstY: 941);
    for (final bytes in [crop, img.encodePng(fullPage)]) {
      final text = await recognizeVerticalPageText(bytes, [], (sheet) async {
        return [
          const OcrPageLine('你个头啊 1', Rect.fromLTWH(.05, .60, .85, .30)),
          const OcrPageLine('原谅', Rect.fromLTWH(.05, .10, .30, .30)),
        ];
      });
      expect(text, '原谅\n你个头啊!!');
    }
  });

  test(
    'a failed second pass stays retryable and a rejected reading keeps the original',
    () async {
      final originals = [
        const OcrPageLine('旧台词', Rect.fromLTWH(.5, .3, .1, .3)),
      ];
      final error = PlatformException(code: 'OCR_PAGE');
      await expectLater(
        recognizeVerticalPageText(page, originals, (_) async => throw error),
        throwsA(same(error)),
      );
      expect(
        await recognizeVerticalPageText(
          page,
          originals,
          (_) async => [const OcrPageLine('x', Rect.fromLTWH(.1, .1, .2, .2))],
        ),
        '旧台词',
      );
    },
  );
}
