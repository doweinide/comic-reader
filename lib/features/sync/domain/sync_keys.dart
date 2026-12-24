/// 跨设备实体标识推导（Phase 9）
///
/// 本地自增 id 无法跨设备对齐，同步实体使用稳定的逻辑键：
/// - 漫画：sourcePath 基名（大小写 / 首尾空白归一化）
/// - 标签 / 集合：名称（归一化）
class SyncKeys {
  const SyncKeys._();

  /// 漫画跨设备标识
  static String comicSyncKey(String sourcePath) {
    // Android SAF 路径是文档 Uri，路径段经 URL 编码
    // （primary%3AComics%2FNaruto）。不解码的话基名是编码垃圾，
    // 同一本漫画在 Android 与桌面端的 syncKey 对不上，去重失效。
    final normalized = _decode(sourcePath).replaceAll('\\', '/');
    final segments = normalized
        .split('/')
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final base = segments.isEmpty ? normalized : segments.last;
    return base.trim().toLowerCase();
  }

  static String _decode(String path) {
    if (!path.contains('%')) return path;
    try {
      return Uri.decodeComponent(path);
    } catch (_) {
      // 非法 % 序列（如目录名本身含 %）保持原样
      return path;
    }
  }

  /// 标签 / 集合名称归一化
  static String normalizeName(String name) => name.trim().toLowerCase();

  /// Shared, URI-escaped identity prefix for indexed book/chapter replay.
  static String pageAnnotationPrefix(String comicKey, {String? chapterKey}) =>
      '${Uri(queryParameters: {'comic': comicKey, 'chapter': ?chapterKey}).query}&';

  /// 页级实体以 URI 查询编码，避免文件名或章节名含分隔符时身份碰撞。
  static String pageAnnotationId(
    String comicKey,
    String chapterKey,
    int page, {
    String? entryId,
  }) {
    final prefix = pageAnnotationPrefix(comicKey, chapterKey: chapterKey);
    final slot = Uri(queryParameters: {'page': '$page', 'entry': ?entryId});
    return '$prefix${slot.query}';
  }

  /// 漫画-标签关联实体 ID
  static String comicTagId(String comicSyncKey, String tagName) =>
      '$comicSyncKey\x1F${normalizeName(tagName)}';

  /// 集合-漫画关联实体 ID
  static String collectionComicId(String collectionName, String comicSyncKey) =>
      '${normalizeName(collectionName)}\x1F$comicSyncKey';
}
