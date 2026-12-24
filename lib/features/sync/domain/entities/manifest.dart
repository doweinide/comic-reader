/// 漫画文件同步清单（Phase 10）
///
/// 设备间文件同步的比对单元：
/// 漫画 → 章节 → 文件三级结构，文件携带 size / mtime / 可选 hash。
class FileManifestEntry {
  const FileManifestEntry({
    required this.name,
    required this.size,
    required this.modifiedAtMs,
    this.hash,
    this.ref,
    this.supportsArchiveSample = false,
    this.indexedArchiveDigest,
  });

  /// 章节目录内的文件名（图片）或压缩包文件名
  final String name;

  /// 字节数
  final int size;

  /// 修改时间（毫秒 epoch）
  final int modifiedAtMs;

  final bool supportsArchiveSample;

  /// Previously indexed single-archive edition, used only to select candidates.
  final String? indexedArchiveDigest;

  /// 完整传输校验用的 SHA-256。
  final String? hash;

  /// 服务端文件引用（base64url("chapterId\0fileName")，
  /// 下载 / Hash 校验用；本地清单为 null）
  final String? ref;

  static final _sha256 = RegExp(r'^[0-9a-fA-F]{64}$');

  static String requireSha256(String hash) {
    if (!_sha256.hasMatch(hash)) {
      throw StateError('远端未提供有效的 SHA-256 内容摘要');
    }
    return hash.toLowerCase();
  }
}

class ChapterManifestEntry {
  const ChapterManifestEntry({
    required this.sortKey,
    required this.title,
    required this.isDirectory,
    required this.files,
  });

  /// 章节排序键（跨设备稳定，本地目录名）
  final String sortKey;

  final String title;

  /// true = 文件夹章节（files = 图片列表）；false = 压缩包章节
  final bool isDirectory;

  final List<FileManifestEntry> files;
}

class ComicManifest {
  const ComicManifest({
    required this.syncKey,
    required this.title,
    required this.chapters,
  });

  /// 漫画跨设备标识（sourcePath 基名）
  final String syncKey;

  final String title;

  final List<ChapterManifestEntry> chapters;
}

/// 远端漫画库条目（/sync/library 列表项）
class RemoteComicEntry {
  const RemoteComicEntry({
    required this.syncKey,
    required this.title,
    required this.chapterCount,
    required this.totalBytes,
    this.private = false,
    this.ambiguous = false,
    this.archiveDigest,
  });

  final String syncKey;
  final String title;
  final int chapterCount;
  final int totalBytes;

  /// 是否隐私漫画（默认拉取列表不含隐私项，需密码 + scope=privacy）
  final bool private;

  /// 对端存在多个同名公开来源，当前身份不足以分辨应合并哪一本。
  final bool ambiguous;

  /// Unique public single-archive edition, when the local index has a strong hash.
  final String? archiveDigest;
}
