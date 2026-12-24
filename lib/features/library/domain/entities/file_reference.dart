/// 物理文件引用
///
/// 记录章节对应的物理文件信息（路径、大小、Hash），
/// 用于：
/// - Phase 2 文件变化检测（新增 / 删除 / 修改 / 移动）
/// - Phase 10 同步 Manifest 比对
/// - Phase 11 重复检测
class FileReference {
  const FileReference({
    required this.id,
    required this.chapterId,
    required this.path,
    this.fileSize = 0,
    this.fileHash,
    this.modifiedAt,
  });

  final int id;

  /// 关联章节
  final int chapterId;

  /// 物理文件路径
  final String path;

  /// 文件大小（字节）
  final int fileSize;

  /// 文件内容 Hash（惰性计算，Phase 6 缓存）
  final String? fileHash;

  final DateTime? modifiedAt;
}
