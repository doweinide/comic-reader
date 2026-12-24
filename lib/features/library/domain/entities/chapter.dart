/// 章节实体
///
/// 章节对应一个物理单元：图片文件夹、CBZ 或 ZIP 压缩包。
/// 阅读器通过 [path] + ComicSource 读取页面。
class Chapter {
  const Chapter({
    required this.id,
    required this.comicId,
    required this.title,
    required this.path,
    required this.sortKey,
    this.pageCount = 0,
    this.fileSize = 0,
    this.fileModifiedAt,
  });

  final int id;

  /// 所属漫画
  final int comicId;

  /// 显示标题
  final String title;

  /// 导入名称中的 HTML 转义符只在显示时还原。
  String get displayTitle => title.replaceAll('&amp;', '&');

  /// 物理路径（文件夹或压缩包）
  final String path;

  /// 自然排序键（数字感知，保证 Vol.2 < Vol.10）
  final String sortKey;

  /// 页数（Phase 2 扫描后更新）
  final int pageCount;

  /// 文件大小（字节）
  final int fileSize;

  /// 物理文件修改时间（增量扫描依据）
  final DateTime? fileModifiedAt;
}
