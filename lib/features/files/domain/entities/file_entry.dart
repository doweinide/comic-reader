/// 文件条目类型
enum FileEntryType { file, directory, image, archive }

/// 平台无关的文件条目
class FileEntry {
  const FileEntry({
    required this.name,
    required this.path,
    required this.type,
    this.size = 0,
    this.modifiedAt,
  });

  final String name;

  /// 完整路径（Android 为 SAF Uri 字符串）
  final String path;

  final FileEntryType type;

  /// 文件大小（字节）
  final int size;

  final DateTime? modifiedAt;
}

/// 文件变化类型
enum FileChangeType { created, modified, deleted, moved }

/// 文件变化事件（Phase 2 增量扫描依据）
class FileChange {
  const FileChange({
    required this.type,
    required this.path,
    this.newPath,
  });

  final FileChangeType type;
  final String path;

  /// 仅 [FileChangeType.moved] 时有值
  final String? newPath;
}
