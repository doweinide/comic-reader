import 'dart:io';

import 'package:flutter/services.dart';

import 'vertical_ocr_text.dart';
import 'vertical_page_ocr.dart';
import 'windows_page_ocr.dart';

class PlatformPageOcr {
  static const _channel = MethodChannel('comic_reader/page_ocr');

  static Future<String> recognize(Uint8List bytes) async {
    final lines = await _recognizeLines(bytes);
    return recognizeVerticalPageText(bytes, lines, _recognizeLines);
  }

  static Future<List<OcrPageLine>> _recognizeLines(Uint8List bytes) async {
    final Object? result = Platform.isWindows
        ? await recognizeWindowsPageLines(bytes)
        : await _channel.invokeMethod<Object>('recognize', {
            'bytes': bytes,
            'withBounds': true,
          });
    if (result is String) return [OcrPageLine(result, null)];
    if (result is! List) {
      throw PlatformException(code: 'OCR_PAGE', message: '识别未返回文字行');
    }
    return [
      for (final line in result)
        if (line case {'text': final String text} when text.isNotEmpty)
          OcrPageLine(text, _bounds(line)),
    ];
  }

  static Rect? _bounds(Object? line) {
    if (line case {'x': num x, 'y': num y, 'w': num w, 'h': num h}) {
      final box = Rect.fromLTWH(
        x.toDouble(),
        y.toDouble(),
        w.toDouble(),
        h.toDouble(),
      ).intersect(const Rect.fromLTWH(0, 0, 1, 1));
      if (box.isFinite && !box.isEmpty) return box;
    }
    return null;
  }
}
