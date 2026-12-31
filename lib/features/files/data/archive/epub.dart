part of 'comic_archive.dart';

// The central directory may understate the actual size of an XML document.
// Stop inflating as soon as the bounded output buffer would overflow.
Uint8List _readEpubXml(ZipFile file, int size) {
  final raw = file.getRawContent();
  if (file.compressionMethod == CompressionType.none) return raw;
  if (file.compressionMethod != CompressionType.deflate) {
    throw const FormatException('EPUB 目录压缩方式不受支持');
  }
  final sink = _EpubXmlSink(size);
  final decoder = ZLibCodec(raw: true).decoder.startChunkedConversion(sink);
  for (var i = 0; i < raw.length; i += 4096) {
    decoder.add(Uint8List.sublistView(raw, i, (i + 4096).clamp(0, raw.length)));
  }
  decoder.close();
  return sink.bytes;
}

class _EpubXmlSink implements Sink<List<int>> {
  _EpubXmlSink(int size) : bytes = Uint8List(size);
  final Uint8List bytes;
  int _offset = 0;

  @override
  void add(List<int> chunk) {
    if (chunk.length > bytes.length - _offset) {
      throw const FormatException('EPUB 目录数据超出声明长度');
    }
    bytes.setRange(_offset, _offset + chunk.length, chunk);
    _offset += chunk.length;
  }

  @override
  void close() {
    if (_offset != bytes.length) throw const FormatException('EPUB 目录数据不完整');
  }
}

/// Resolve publication-relative URLs inside the ZIP only. No network, file
/// access, scripting or HTML execution is involved in reading a comic EPUB.
String _epubPath(String document, String reference) {
  final uri = Uri.tryParse(reference.trim());
  if (uri == null ||
      uri.hasScheme ||
      uri.hasAuthority ||
      uri.path.isEmpty ||
      uri.path.startsWith('/') ||
      reference.contains('\\')) {
    throw const FormatException('EPUB 含外部或无效的资源路径');
  }
  final parts = document.split('/')..removeLast();
  for (final part in uri.pathSegments) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isEmpty) throw const FormatException('EPUB 资源路径越界');
      parts.removeLast();
    } else {
      if (part.contains('/') || !isSafeComicArchiveName(part)) {
        throw const FormatException('EPUB 资源路径无效');
      }
      parts.add(part);
    }
  }
  return parts.join('/');
}

List<ComicArchiveEntry> _epubPages(
  String path,
  List<ComicArchiveEntry> entries,
) {
  final files = {for (final entry in entries) entry.name: entry};
  if (files.length != entries.length) throw const FormatException('EPUB 含重名条目');
  var budget = 64 * 1024 * 1024;
  XmlElement document(String name) {
    final entry = files[name];
    if (entry == null ||
        entry.size <= 0 ||
        entry.size > 4 * 1024 * 1024 ||
        entry.size > budget ||
        entry.compressedSize! > 8 * 1024 * 1024) {
      throw const FormatException('EPUB 目录或页面文件缺失或过大');
    }
    budget -= entry.size;
    final text = utf8.decode(_readZipEntry(path, entry, epubXml: true));
    if (RegExp(
      r'<!\s*ENTITY\b|<!DOCTYPE[^>]*\[',
      caseSensitive: false,
    ).hasMatch(text)) {
      throw const FormatException('EPUB 不支持自定义 XML 实体');
    }
    try {
      return XmlDocument.parse(text).rootElement;
    } on XmlException {
      throw const FormatException('EPUB 目录或页面 XML 无效');
    }
  }

  if (files.containsKey('META-INF/encryption.xml')) {
    final encrypted = document('META-INF/encryption.xml');
    for (final node in encrypted.descendantElements.where(
      (e) => e.localName == 'CipherReference',
    )) {
      final ref = node.getAttribute('URI') ?? '';
      if (!RegExp(r'\.(otf|ttf|woff2?)$', caseSensitive: false).hasMatch(ref)) {
        throw const FormatException('暂不支持加密的 EPUB 漫画');
      }
    }
  }
  final root = document('META-INF/container.xml');
  final opf = _epubPath(
    '',
    root.descendantElements
            .where((e) => e.localName == 'rootfile')
            .firstOrNull
            ?.getAttribute('full-path') ??
        '',
  );
  final package = document(opf);
  final spine = package.childElements
      .where((e) => e.localName == 'spine')
      .firstOrNull;
  final manifest = package.childElements
      .where((e) => e.localName == 'manifest')
      .firstOrNull;
  if (spine == null || manifest == null) {
    throw const FormatException('EPUB 缺少阅读顺序或资源目录');
  }
  final items = <String, XmlElement>{};
  for (final item in manifest.childElements.where(
    (e) => e.localName == 'item',
  )) {
    final id = item.getAttribute('id');
    if (id == null || items.containsKey(id)) {
      throw const FormatException('EPUB 资源标识无效');
    }
    items[id] = item;
  }
  final pages = <ComicArchiveEntry>[];
  void addPage(String name) {
    final page = files[name];
    if (page == null ||
        !page.isPage ||
        page.size <= 0 ||
        page.size > _maxPageBytes) {
      throw const FormatException('EPUB 引用的漫画图片缺失、过大或格式不受支持');
    }
    if (pages.length >= 100000) throw const FormatException('EPUB 页数过多');
    pages.add(page);
  }

  for (final ref in spine.childElements.where(
    (e) => e.localName == 'itemref',
  )) {
    if (ref.getAttribute('linear') == 'no') continue;
    final item = items[ref.getAttribute('idref')];
    if (item == null) throw const FormatException('EPUB 阅读顺序引用了未知资源');
    final name = _epubPath(opf, item.getAttribute('href') ?? '');
    if (ComicFileRules.isImageName(name)) {
      addPage(name);
      continue;
    }
    final page = document(name);
    for (final node in page.descendantElements) {
      final src = switch (node.localName.toLowerCase()) {
        'img' => node.getAttribute('src'),
        'image' =>
          node.attributes
              .where((a) => a.localName == 'href')
              .firstOrNull
              ?.value,
        _ => null,
      };
      if (src != null) addPage(_epubPath(name, src));
    }
  }
  if (pages.isEmpty) throw const FormatException('此 EPUB 正文没有可阅读的漫画图片');
  return pages;
}
