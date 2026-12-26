enum AppRouteOrigin { mobileTab, quickRead }

/// 路由路径与名称集中管理
///
/// 新增路由时在此定义路径常量和名称常量，
/// 然后在 [goRouterProvider] 中注册 GoRoute。
class AppRoutes {
  const AppRoutes._();

  // ---------------- 主 Tab（Shell Branch）----------------

  /// 漫画库
  static const String library = '/library';
  static const String libraryName = 'library';

  /// 文件浏览
  static const String files = '/files';
  static const String filesName = 'files';

  /// 阅读足迹兼容入口，跳转到书架分区。
  static const String history = '/history';
  static const String historyName = 'history';

  static const String profile = '/me';
  static const String folders = '/me/folders';

  /// 设置
  static const String settings = '/settings';
  static const String settingsName = 'settings';

  static const String appearance = '/settings/appearance';
  static const String appearanceName = 'appearanceSettings';

  static const String readingSettings = '/settings/reading';
  static const String readingSettingsName = 'readingSettings';

  static const String shortcuts = '/settings/shortcuts';
  static const String shortcutsName = 'shortcutsSettings';

  static const String backups = '/settings/backups';
  static const String backupsName = 'backups';

  static const String storageUsage = '/settings/storage';
  static const String storageUsageName = 'storageUsage';

  static const String aiOrganization = '/settings/ai-organization';
  static const String aiOrganizationName = 'aiOrganization';

  // ---------------- 内容与管理页面 ----------------

  /// 合集 / 收藏 / 标签
  static const String collections = '/collections';
  static const String collectionsName = 'collections';

  /// 书架内的收藏列表
  static const String favorites = '$collections/favorites';
  static const String favoritesName = 'favorites';

  /// 跨漫画书签总览
  static const String bookmarks = '$collections/bookmarks';
  static const String bookmarksName = 'bookmarks';

  static const online = '/online';
  static const onlineBt = '/online/bt';
  static const onlineBtRead = '/online/bt/read';
  static const onlineSources = '/online/sources';
  static const onlineTitle = '/online/title';
  static const onlineReader = '/online/read/:site/:onlineId';

  static String onlineReaderPath(
    String site,
    int comicId,
    int? chapterId, {
    bool offline = false,
  }) => Uri(
    path: '/online/read/$site/$comicId',
    queryParameters: {
      if (chapterId != null) 'chapter': '$chapterId',
      if (offline) 'offline': '1',
    },
  ).toString();

  static const String librarySearch = '/library/search';
  static const String librarySearchName = 'librarySearch';

  static const String pageSearch = '/library/pages';
  static const String pageSearchName = 'pageSearch';

  static const String pageColors = '/library/page-colors';
  static const String pageColorsName = 'pageColors';

  static const String pageText = '/library/page-text';
  static const String pageTextName = 'pageText';

  /// 标签下的漫画：/collections/tag/:tagId
  static const String tagComics = '$collections/tag/:tagId';
  static const String tagComicsName = 'tagComics';

  /// 集合内漫画：/collections/collection/:collectionId
  static const String collectionComics =
      '$collections/collection/:collectionId';
  static const String collectionComicsName = 'collectionComics';

  /// 同步设备管理
  static const String devices = '/devices';
  static const String devicesName = 'devices';

  /// 局域网同步
  static const String sync = '/sync';
  static const String syncName = 'sync';

  /// 目录内容：/files/root/:rootId（文件页点击目录进入）
  static const String directoryContent = '/files/root/:rootId';
  static const String directoryContentName = 'filesRoot';

  /// 隐私文件夹：/files/privacy（密码验证后进入）
  static const String privacyFolder = '/files/privacy';
  static const String privacyFolderName = 'filesPrivacy';

  /// 漫画详情：/comic/:comicId
  static const String comicDetail = '/comic/:comicId';
  static const String comicDetailName = 'comicDetail';

  static const String comicCharacters = '/comic/:comicId/characters';
  static const String comicCharactersName = 'comicCharacters';

  /// 阅读器（全屏）：/reader/:comicId
  static const String reader = '/reader/:comicId';
  static const String readerName = 'reader';
  static const String readerSearchName = 'readerSearch';

  // ---------------- 跳转辅助 ----------------

  static String librarySection(String section) => switch (section) {
    'all' => library,
    'collections' => collections,
    _ => '$library?section=${Uri.encodeComponent(section)}',
  };

  static String librarySearchPath(String query, {String? readerId}) => Uri(
    path: readerId == null ? librarySearch : '/reader/$readerId/search',
    queryParameters: query.isEmpty ? null : {'q': query},
  ).toString();

  static String pageSearchPath({int? rgb}) {
    final parameters = {
      if (rgb != null && rgb >= 0 && rgb <= 0xffffff)
        'rgb': rgb.toRadixString(16).padLeft(6, '0'),
    };
    return Uri(
      path: pageSearch,
      queryParameters: parameters.isEmpty ? null : parameters,
    ).toString();
  }

  /// 构造漫画详情路径
  static String comicDetailPath(int comicId) => '/comic/$comicId';

  static String comicCharactersPath(int comicId) =>
      '/comic/$comicId/characters';

  /// 构造阅读器路径
  static String readerPath(int comicId) => '/reader/$comicId';

  /// 构造阅读器定位跳转 extra（详情页喜欢页缩略图点击）
  static ({int chapterId, int page}) readerLocation({
    required int chapterId,
    required int page,
  }) => (chapterId: chapterId, page: page);

  /// 收藏列表路径
  static String get favoritesPath => favorites;

  /// 标签漫画列表路径
  static String tagPath(int tagId, String tagName) =>
      '$collections/tag/$tagId?title=${Uri.encodeComponent('标签 · $tagName')}';

  /// 集合漫画列表路径
  static String collectionPath(int collectionId, [String? name]) => Uri(
    path: '$collections/collection/$collectionId',
    queryParameters: name == null ? null : {'title': name},
  ).toString();
}
