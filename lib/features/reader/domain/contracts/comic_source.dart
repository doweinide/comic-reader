import 'dart:typed_data';

/// The source knows this page, but its backing file is still downloading.
final class PagePending implements Exception {
  const PagePending();
}

/// 页面条目（阅读器统一的页面描述）
class PageEntry {
  const PageEntry({
    required this.index,
    required this.name,
    String? sourceKey,
    this.size = 0,
    this.versioned = false,
    this.filePath,
  }) : sourceKey = sourceKey ?? name;

  /// 页码索引（从 0 开始）
  final int index;

  /// 文件名或压缩包 entry 名
  final String name;

  /// 章节内的来源标识，不随页序变化；压缩包保留完整 entry 路径。
  ///
  /// 未单独提供时使用 [name]，兼容目录来源和已有调用方。
  final String sourceKey;

  /// True only if sourceKey itself contains a provider's image content
  /// revision. File paths, temporary URLs and page numbers do not qualify.
  final bool versioned;

  /// 文件大小（字节）
  final int size;

  /// Exact physical document location for directory sources. SAF child URIs
  /// are opaque and must never be reconstructed from a parent and filename.
  final String? filePath;
}

/// 漫画数据源契约（Reader Engine 的统一数据入口）
///
/// 蓝图核心设计：
/// ```text
/// FolderSource ─┐
/// ZipSource    ─┤
/// CbzSource    ─┼─→ ComicSource → Page → ImageProvider
/// RemoteSource ─┘
/// ```
/// 任何来源都实现此接口，Reader 不关心文件的具体形态，
/// 这使得后续扩展新格式（CBR / 7Z / 远程）无需改动阅读器。
abstract class ComicSource {
  /// 获取指定章节的页面列表（已按阅读顺序自然排序）。调用方应只读，
  /// 数据源可以复用同一份索引快照。
  Future<List<PageEntry>> getPages(String chapterPath);

  /// 读取指定页的原始图片字节
  Future<Uint8List> readPage(String chapterPath, int pageIndex);

  /// 释放资源（关闭文件句柄 / 缓存）
  Future<void> dispose();
}

enum DocumentPreview {
  thumbnail(512),
  enlarged(1536);

  const DocumentPreview(this.maxEdge);
  final int maxEdge;
}

/// Document sources can measure pages without rasterizing them and render a
/// reduced image for UI previews. Original image consumers use [ComicSource.readPage].
abstract interface class DocumentPageSource implements ComicSource {
  Future<({int width, int height})?> pagePixelSize(String path, int index);
  Future<Uint8List> readPreview(
    String path,
    int index, {
    DocumentPreview size = DocumentPreview.thumbnail,
  });
}
