/// 扫描阶段
enum ScanPhase {
  /// 正在遍历文件系统
  walking,

  /// 正在写入索引
  indexing,

  /// 扫描完成
  completed,

  /// 扫描失败（如目录不可访问）
  failed,

  /// 用户取消
  canceled,
}

/// 扫描进度（Stream 推送）
class ScanProgress {
  const ScanProgress({
    required this.phase,
    required this.rootPath,
    this.comicsFound = 0,
    this.chaptersFound = 0,
    this.currentPath,
    this.result,
    this.error,
  });

  final ScanPhase phase;
  final String rootPath;
  final int comicsFound;
  final int chaptersFound;
  final String? currentPath;

  /// 完成时的结果统计（仅 [ScanPhase.completed] 有值）
  final ScanResult? result;

  final String? error;

  ScanProgress copyWith({
    ScanPhase? phase,
    int? comicsFound,
    int? chaptersFound,
    String? currentPath,
    ScanResult? result,
    String? error,
  }) => ScanProgress(
    phase: phase ?? this.phase,
    rootPath: rootPath,
    comicsFound: comicsFound ?? this.comicsFound,
    chaptersFound: chaptersFound ?? this.chaptersFound,
    currentPath: currentPath ?? this.currentPath,
    result: result ?? this.result,
    error: error ?? this.error,
  );
}

/// 扫描结果统计（完成时推送）
class ScanResult {
  const ScanResult({
    required this.comicsScanned,
    required this.chaptersScanned,
    required this.comicsAdded,
    required this.comicsUpdated,
    required this.comicsRemoved,
    required this.chaptersAdded,
    required this.chaptersUpdated,
    required this.chaptersRemoved,
    required this.elapsed,
    this.comicsMissing = 0,
    this.chaptersMissing = 0,
  });

  /// 文件系统中发现的漫画 / 章节数
  final int comicsScanned;
  final int chaptersScanned;

  final int comicsAdded;
  final int comicsUpdated;
  final int comicsRemoved;
  final int chaptersAdded;
  final int chaptersUpdated;
  final int chaptersRemoved;
  final int comicsMissing;
  final int chaptersMissing;
  final Duration elapsed;

  @override
  String toString() =>
      'ScanResult(发现 $comicsScanned 本 / $chaptersScanned 章，'
      '+$comicsAdded ~$comicsUpdated -$comicsRemoved 本，'
      '+$chaptersAdded ~$chaptersUpdated -$chaptersRemoved 章，'
      '缺失 $comicsMissing 本 / $chaptersMissing 章，保留索引)';
}

/// 扫描器产出的漫画模型（内存中间态，未持久化）
class ScannedComic {
  const ScannedComic({
    required this.title,
    required this.sourcePath,
    required this.chapters,
    this.coverPath,
  });

  final String title;
  final String sourcePath;
  final String? coverPath;
  final List<ScannedChapter> chapters;
}

/// 扫描器产出的章节模型
class ScannedChapter {
  const ScannedChapter({
    required this.title,
    required this.path,
    required this.sortKey,
    this.pageCount = 0,
    this.fileSize = 0,
    this.modifiedAt,
  });

  final String title;
  final String path;
  final String sortKey;
  final int pageCount;
  final int fileSize;
  final DateTime? modifiedAt;
}
