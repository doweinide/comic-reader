/// 漫画库根目录
///
/// 用户添加的本地漫画目录（支持多根目录），
/// Phase 2 文件扫描器以此为入口递归建立索引。
class LibraryRoot {
  const LibraryRoot({
    required this.id,
    required this.path,
    required this.name,
    this.enabled = true,
    this.createdAt,
    this.lastScanAt,
  });

  final int id;

  /// 目录绝对路径（Android 为 SAF Uri）
  final String path;

  /// 显示名称
  final String name;

  /// 是否启用（禁用后不参与扫描与展示）
  final bool enabled;

  final DateTime? createdAt;

  /// 上次扫描完成时间
  final DateTime? lastScanAt;
}
