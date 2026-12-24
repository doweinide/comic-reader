import 'package:flutter/services.dart';
import 'package:flutter_starter/platform/windows_page_ocr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const page = '1\t1\t0\t0\t0\t0\t0\t0\t400\t200\t-1\t';

  test('TSV words keep their line, language, bounds and engine order', () {
    final tsv = [
      page,
      '4\t1\t1\t1\t1\t0\t200\t20\t80\t16\t-1\t',
      '5\t1\t1\t1\t1\t1\t200\t20\t40\t16\t98.2\t我們',
      '5\t1\t1\t1\t1\t2\t240\t20\t4\t16\t97.0\t,',
      '5\t1\t1\t1\t1\t3\t244\t20\t36\t16\t94.0\t走吧',
      '4\t1\t2\t1\t1\t0\t20\t80\t160\t20\t-1\t',
      '5\t1\t2\t1\t1\t1\t20\t80\t70\t20\t96\tSee',
      '5\t1\t2\t1\t1\t2\t100\t80\t80\t20\t97\tyou',
    ].join('\r\n');
    expect(parseTesseractPageLines(tsv), [
      {'text': '我們,走吧', 'x': 0.5, 'y': 0.1, 'w': 0.2, 'h': 0.08},
      {'text': 'See you', 'x': 0.05, 'y': 0.4, 'w': 0.4, 'h': 0.1},
    ]);
  });

  test('distinguishes a blank OCR page from unavailable TSV geometry', () {
    expect(parseTesseractPageLines(page), isEmpty);
    final pageError = throwsA(
      isA<PlatformException>().having((e) => e.code, 'code', 'OCR_PAGE'),
    );
    expect(() => parseTesseractPageLines('plain text'), pageError);
    expect(
      () => parseTesseractPageLines(
        '$page\n4\t1\t1\t1\t1\t0\t400\t20\t10\t16\t-1\t',
      ),
      pageError,
    );
  });
}
