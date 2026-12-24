import 'dart:convert';

class PathDisplayUtils {
  PathDisplayUtils._();

  static bool isSafPath(String path) => path.startsWith('content://');

  static String displayPath(String path) {
    if (!isSafPath(path)) return _safeDecode(path);

    final docId = _extractSafDocumentId(path);
    if (docId == null || docId.isEmpty) return _safeDecode(path);

    final decoded = _safeDecode(docId);
    final colon = decoded.indexOf(':');
    final relative = colon >= 0 ? decoded.substring(colon + 1) : decoded;
    final normalized = relative.replaceAll('\\', '/').trim();
    if (normalized.isEmpty) return decoded;
    return normalized.startsWith('/') ? normalized : '/$normalized';
  }

  static String defaultRootName(String path) {
    final display = displayPath(path);
    final segments = display
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .toList();
    return segments.isNotEmpty ? segments.last : '目录';
  }

  static String? _extractSafDocumentId(String path) {
    final documentMatch = RegExp(r'/document/([^/]+)').firstMatch(path);
    if (documentMatch != null) return documentMatch.group(1);

    final treeMatch = RegExp(r'/tree/([^/]+)').firstMatch(path);
    return treeMatch?.group(1);
  }

  static String _safeDecode(String value) {
    if (!value.contains('%')) return value;

    final buffer = StringBuffer();
    final bytes = <int>[];

    void flushBytes() {
      if (bytes.isEmpty) return;
      buffer.write(utf8.decode(bytes, allowMalformed: true));
      bytes.clear();
    }

    var index = 0;
    while (index < value.length) {
      if (value[index] == '%' && index + 2 < value.length) {
        final byte = int.tryParse(
          value.substring(index + 1, index + 3),
          radix: 16,
        );
        if (byte != null) {
          bytes.add(byte);
          index += 3;
          continue;
        }
      }

      flushBytes();
      buffer.write(value[index]);
      index++;
    }

    flushBytes();
    return buffer.toString();
  }
}
