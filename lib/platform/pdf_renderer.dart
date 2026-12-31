import 'package:flutter/services.dart';

/// Native renderers receive local paths only. No document handles cross the
/// channel or survive replacement of the file at that path.
abstract final class PdfRenderer {
  static const _channel = MethodChannel('comic_reader/pdf');

  static Future<int> pageCount(String path, {bool verify = false}) async {
    final count = await _invoke<int>('pageCount', {
      'path': path,
      'verify': verify,
    });
    if (count <= 0 || count > 100000) {
      throw const FormatException('PDF 页数无效或超过限制');
    }
    return count;
  }

  static Future<({int width, int height})> pageSize(
    String path,
    int index,
  ) async {
    final size = await _invoke<List<Object?>>('pageSize', {
      'path': path,
      'index': index,
      'maxEdge': 2560,
    });
    if (size case [
      int width,
      int height,
    ] when width > 0 && height > 0 && width <= 2560 && height <= 2560) {
      return (width: width, height: height);
    }
    throw const FormatException('PDF 页面尺寸无效');
  }

  static Future<Uint8List> render(
    String path,
    int index, {
    int maxEdge = 2560,
    bool preview = false,
  }) async {
    final bytes = await _invoke<Uint8List>('render', {
      'path': path,
      'index': index,
      'maxEdge': maxEdge,
      if (preview) 'preview': true,
    });
    if (bytes.isEmpty) throw const FormatException('PDF 页面渲染失败');
    return bytes;
  }

  static Future<T> _invoke<T>(String method, Map<String, Object> args) async {
    try {
      final value = await _channel.invokeMethod<T>(method, args);
      if (value != null) return value;
    } on MissingPluginException {
      throw const FormatException('当前平台无法读取 PDF，请更新或重新构建应用');
    } on PlatformException catch (error) {
      if (error.code == 'locked') throw const FormatException('暂不支持需要密码的 PDF');
    }
    throw FormatException(
      method == 'render' ? 'PDF 页面渲染失败' : '无法打开 PDF，请检查文件是否损坏或加密',
    );
  }
}
