/// 漫画逻辑实体
///
/// 核心原则：**Comic ≠ File**（ADR）
/// Comic 是逻辑实体，通过 Chapter → FileReference 间接关联物理文件，
/// 同一本漫画在不同设备上可以对应不同的物理文件路径。
class Comic {
  const Comic({
    required this.id,
    required this.title,
    required this.sortKey,
    required this.sourcePath,
    this.author,
    this.coverPath,
    this.libraryRootId,
    this.favorite = false,
    this.isPrivate = false,
    this.lastReadAt,
    this.createdAt,
    this.updatedAt,
  });

  final int id;

  /// 显示标题
  final String title;

  /// 导入名称中的 HTML 转义符只在显示时还原。
  String get displayTitle => displayName(title);

  static String displayName(String title) => title.replaceAll('&amp;', '&');

  /// 自然排序键（扫描时生成，用于正确排序 Chapter 2 < Chapter 10）
  final String sortKey;

  /// 物理锚点：漫画文件夹 / 压缩包路径（增量扫描以此匹配既有漫画）
  final String sourcePath;

  /// 作者（Phase 3 元数据管理补充）
  final String? author;

  /// 封面图片路径（扫描时取首章节首图；缩略图 Phase 6 生成）
  final String? coverPath;

  /// 所属漫画库根目录
  final int? libraryRootId;

  /// 是否收藏
  final bool favorite;

  /// 是否属于隐私文件夹（仅密码验证通过后可见）
  final bool isPrivate;

  /// 最近阅读时间（保存进度时同步更新；null = 未读）
  final DateTime? lastReadAt;

  final DateTime? createdAt;
  final DateTime? updatedAt;
}
