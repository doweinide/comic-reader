import '../../../../core/result/result.dart';
import '../entities/bookmark.dart';

/// 书签按条目编辑与删除；物理页用于定位和列举。
abstract class BookmarkRepository {
  Stream<List<BookmarkOverviewEntry>> watchPublicOverview();
  Stream<int> watchCountByComic(int comicId);
  Stream<List<Bookmark>> watchByComic(int comicId);

  /// Persisted annotations only, without loading notes or local snapshot bytes.
  Future<List<BookmarkIdentity>> getStoredIdentities();
  Future<Result<List<Bookmark>>> getByComic(
    int comicId, {
    bool includeLegacyFavorites = true,
  });
  Future<Result<Bookmark?>> getAt(
    int comicId,
    int chapterId,
    int page, {
    String? entryId,
    bool includeLegacyFavorites = true,
  });
  Future<Result<List<Bookmark>>> getAllAt(int comicId, int chapterId, int page);
  Future<Result<Bookmark>> save(Bookmark bookmark, {bool emitEvent = true});
  Future<Result<void>> remove(
    int comicId,
    int chapterId,
    int page, {
    String? entryId,
    bool emitEvent = true,
  });
}
