/// 全局常量管理
///
/// 只保留真正跨业务的应用级常量。
/// 同步 / 漫画库 / 隐私等业务常量见各 feature。
class AppConstants {
  const AppConstants._();

  /// 应用名称
  static const String appName = 'Comic Reader';

  /// 默认每页数量
  static const int defaultPageSize = 20;

  /// 本地存储 Key 前缀
  static const String storagePrefix = 'comic_reader_';

  /// 数据库名称（drift_flutter 自动添加 .sqlite 扩展名）
  static const String databaseName = 'comic_reader';

  /// 数据库版本
  ///
  /// v1（Phase 1）：library_roots / comics / chapters / reading_progress / app_settings
  /// v2（Phase 2）：comics.sourcePath 锚点列 + file_references 表
  /// v3（Phase 3）：comics.lastReadAt + tags / comic_tags / collections / collection_comics
  /// v4（Phase 8）：devices 表（已配对设备持久化）
  /// v5（Phase 9/10）：sync_events / sync_cursors / sync_conflicts / transfer_tasks
  /// v6：comic_favorite_pages（阅读器长按喜欢页）
  /// v7：comics.isPrivate（隐私文件夹）+ 冲突表按实体去重
  /// v8：reading_progress 图内/视口比例锚点，保留历史像素偏移
  /// v9：reading_progress.pagePart（完整页/左半页/右半页）
  /// v10：本机角色分组、出场位置与逐页识别检查点。
  /// v11：本机漫画页颜色索引与连续检查点。
  /// v12：记录整页取色算法版本，按章节强摘要交换本地已有色板。
  /// v13：逐页 OCR 文字、识别检查点与全文索引。
  /// v14：OCR 原文和简体检索文本按页保存为 JSON，全文索引支持短词。
  /// v15：角色序号按漫画独立分配。
  /// v16：按章节缓存已识别台词的同步摘要。
  /// v17：公开书目、最近阅读、来源及章序索引。
  /// v18：按漫画、章节和状态定位传输任务。
  static const int databaseVersion = 18;
}

/// 全局本地存储 Key
///
/// 只保留主题 / 语言 / 窗口等应用级 Key。
/// 业务 Key 见各 feature（如 [SyncStorageKeys]、[LibraryStorageKeys]）。
class StorageKeys {
  const StorageKeys._();

  /// 主题模式：light / dark / system
  static const String themeMode = 'theme_mode';

  /// 语言代码
  static const String locale = 'locale';

  /// 桌面窗口几何信息（"left,top,width,height"）
  static const String windowGeometry = 'window_geometry';
}
