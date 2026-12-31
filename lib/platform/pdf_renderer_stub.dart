import 'dart:typed_data';

/// Keep the archive benchmark runnable in the standalone Dart VM.
abstract final class PdfRenderer {
  static Future<int> pageCount(String path) =>
      throw UnsupportedError('PDF 需要原生平台支持');
  static Future<({int width, int height})> pageSize(String path, int index) =>
      throw UnsupportedError('PDF 需要原生平台支持');
  static Future<Uint8List> render(
    String path,
    int index, {
    int maxEdge = 2560,
    bool preview = false,
  }) => throw UnsupportedError('PDF 需要原生平台支持');
}
