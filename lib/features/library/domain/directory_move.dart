/// 目录转移结果（domain 契约，presentation 不依赖 data）
class DirectoryMoveResult {
  const DirectoryMoveResult({
    required this.moved,
    required this.message,
    required this.rootId,
    this.targetPath,
  });

  /// 物理文件是否成功移动（false = 仅元数据标记，文件留在原处）
  final bool moved;

  /// 提示文案（转移成功 / 失败原因 / 部分失败）
  final String message;

  /// 目标根目录 id（总集文件夹 / 隐私文件夹）
  final int rootId;

  /// 转移后的漫画物理路径（未移动时为原路径）
  final String? targetPath;
}

/// 总集 / 隐私目录的固定命名（UI 过滤与转移共用）
class LibraryDirectoryNames {
  const LibraryDirectoryNames._();

  static const String totalFolderName = '总集';
  static const String privacyFolderName = '隐私';
  static const String totalRootName = '总集文件夹';
  static const String privacyRootName = '隐私文件夹';
}
