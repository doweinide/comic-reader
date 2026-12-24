import '../../../../../core/database/public_chapter_query.dart';
import '../../../domain/entities/bookmark.dart';

/// 漫画库相关本地存储 Key
class LibraryStorageKeys {
  const LibraryStorageKeys._();

  static const managedLibraryDisplayName = 'managed_library_display_name';
  static const aiApiConfig = 'library_ai_api_config_v1';

  static const titleTagsPrefix = 'library_classified_title_v1_';

  static const bookmarkPrefix = 'library_bookmark_v1_';
  static String bookmark(
    int comicId,
    int chapterId,
    int page, {
    String? entryId,
  }) {
    final location = '$bookmarkPrefix${comicId}_${chapterId}_$page';
    return entryId == null ? location : '${location}_$entryId';
  }

  static ({int comicId, int chapterId, int page, String? entryId})?
  parseBookmark(String key) {
    if (!key.startsWith(bookmarkPrefix)) return null;
    final parts = key.substring(bookmarkPrefix.length).split('_');
    if (parts.length != 3 && parts.length != 4) return null;
    final comic = int.tryParse(parts[0]);
    final chapter = int.tryParse(parts[1]);
    final page = int.tryParse(parts[2]);
    final id = parts.length == 4 ? parts[3] : null;
    if (comic == null ||
        chapter == null ||
        page == null ||
        page < 0 ||
        (id != null && !Bookmark.isValidEntryId(id)) ||
        key != bookmark(comic, chapter, page, entryId: id)) {
      return null;
    }
    return (comicId: comic, chapterId: chapter, page: page, entryId: id);
  }

  /// 漫画库搜索历史（StringList，最近优先）
  static const String searchHistory = 'search_history';
  static const searchBookView = 'search_book_view';
  static const searchBookThumbnailScale = 'search_book_thumbnail_scale';

  /// 书架、收藏夹总览和收藏漫画各自保存本机展示偏好。
  static const String libraryViewMode = 'library_view_mode';
  static const String collectionOverviewView = 'collection_overview_view';
  static const String collectionComicsView = 'collection_comics_view';
  static const libraryThumbnailScale = 'library_thumbnail_scale';
  static const collectionOverviewThumbnailScale =
      'collection_overview_thumbnail_scale';
  static const collectionComicsThumbnailScale =
      'collection_comics_thumbnail_scale';
  static const tagComicsView = 'tag_comics_view';
  static const tagComicsThumbnailScale = 'tag_comics_thumbnail_scale';
  static const historyView = 'history_view';
  static const historyThumbnailScale = 'history_thumbnail_scale';
  static const directoryComicsView = 'directory_comics_view';
  static const directoryComicsThumbnailScale =
      'directory_comics_thumbnail_scale';
  static const privateDirectoryComicsView = 'private_directory_comics_view';
  static const privateDirectoryComicsThumbnailScale =
      'private_directory_comics_thumbnail_scale';

  /// 书架默认按集合分组；仅本机显示偏好。
  static const String libraryGrouped = 'library_grouped';
  static const String libraryManualOrder = 'library_manual_order';

  /// 书签总览展示偏好独立于书架，仅存本机。
  static const String bookmarkOverviewLayout = 'bookmark_overview_layout';
  static const String bookmarkOverviewGrouped = 'bookmark_overview_grouped';
  static const String bookmarkOverviewShowHoverPreview =
      'bookmark_overview_show_hover_preview';
  static const String bookmarkOverviewThumbnailScale =
      'bookmark_overview_thumbnail_scale';
  static const String detailBookmarkLayout = 'detail_bookmark_layout';
  static const String detailBookmarkThumbnailScale =
      'detail_bookmark_thumbnail_scale';
  static const String pageColorDisplay = 'page_color_display';
  static const String pageColorThumbnailScale = 'page_color_thumbnail_scale';
  static const String pageColorLimitMasonryHeight =
      'page_color_limit_masonry_height';
  static const String pageColorShowHoverPreview =
      'page_color_show_hover_preview';
  static const String pageColorIndexEnabled = 'page_color_index_enabled';
  static const String pageOcrIndexEnabled = 'page_ocr_index_enabled';
  static const String pageOcrView = 'page_ocr_view';

  /// 详情页章节列所占比例，仅保存在本机。
  static const String detailChapterFraction = 'detail_chapter_fraction';

  /// 每个书架分组的手动顺序（本机漫画 ID 列表）。
  static const String shelfOrderPrefix = 'library_shelf_order_v1_';
  static String shelfOrder(String scope) => '$shelfOrderPrefix$scope';

  static const chapterContentIdentityPrefix = 'library_content_sha256_chapter_';
  static String chapterContentIdentity(int chapterId) =>
      '$chapterContentIdentityPrefix$chapterId';
  static const missingComicSourcePrefix =
      PublicChapterQuery.missingComicSourcePrefix;
  static const missingChapterSourcePrefix =
      PublicChapterQuery.missingChapterSourcePrefix;
  static const coverContentIdentityPrefix = 'library_cover_content_';
  static String coverContentIdentity(int comicId) =>
      '$coverContentIdentityPrefix$comicId';
}
