import '../../../../core/error/failures.dart';
import '../../../../core/result/result.dart';
import '../../../sync/metadata/domain/sync_event_sink.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/repositories/bookmark_repository.dart';
import '../local/bookmark_local_store.dart';

class BookmarkRepositoryImpl implements BookmarkRepository {
  BookmarkRepositoryImpl(this.store, [this.events]);
  final BookmarkLocalStore store;
  final SyncEventSink? events;

  @override
  Stream<List<BookmarkOverviewEntry>> watchPublicOverview() =>
      store.watchPublicOverview();

  @override
  Stream<List<Bookmark>> watchByComic(int comicId) =>
      store.watchUnifiedByComic(comicId);

  @override
  Stream<int> watchCountByComic(int comicId) =>
      store.watchCountByComic(comicId);

  @override
  Future<Result<List<Bookmark>>> getByComic(
    int comicId, {
    bool includeLegacyFavorites = true,
  }) async {
    try {
      return Result.success(
        await (includeLegacyFavorites
            ? store.getUnifiedByComic(comicId)
            : store.getByComic(comicId)),
      );
    } catch (error) {
      return Result.failure(UnknownFailure(message: '读取书签失败：$error'));
    }
  }

  @override
  Future<List<BookmarkIdentity>> getStoredIdentities() =>
      store.getStoredIdentities();

  @override
  Future<Result<Bookmark?>> getAt(
    int comicId,
    int chapterId,
    int page, {
    String? entryId,
    bool includeLegacyFavorites = true,
  }) async {
    try {
      return Result.success(
        await store.getAt(
          comicId,
          chapterId,
          page,
          entryId: entryId,
          includeLegacyFavorites: includeLegacyFavorites,
        ),
      );
    } catch (error) {
      return Result.failure(UnknownFailure(message: '读取书签失败：$error'));
    }
  }

  @override
  Future<Result<List<Bookmark>>> getAllAt(
    int comicId,
    int chapterId,
    int page,
  ) async {
    try {
      return Result.success(await store.getAllAt(comicId, chapterId, page));
    } catch (error) {
      return Result.failure(UnknownFailure(message: '读取书签失败：$error'));
    }
  }

  @override
  Future<Result<Bookmark>> save(
    Bookmark bookmark, {
    bool emitEvent = true,
  }) async {
    try {
      final saved = await store.db.transaction(() async {
        final saved = await store.save(bookmark);
        if (emitEvent) {
          await events?.recordBookmark(bookmark: saved, deleted: false);
        }
        return saved;
      });
      return Result.success(saved);
    } catch (error) {
      return Result.failure(UnknownFailure(message: '保存书签失败：$error'));
    }
  }

  @override
  Future<Result<void>> remove(
    int comicId,
    int chapterId,
    int page, {
    String? entryId,
    bool emitEvent = true,
  }) async {
    try {
      await store.db.transaction(() async {
        final bookmark = emitEvent
            ? await store.getAt(comicId, chapterId, page, entryId: entryId)
            : null;
        await store.remove(comicId, chapterId, page, entryId: entryId);
        if (emitEvent && entryId == null) {
          // A legacy favorite and the page-level annotation represent the same mark.
          await store.db.comicFavoritePageDao.removePage(
            comicId: comicId,
            chapterId: chapterId,
            page: page,
          );
          await events?.recordFavoritePage(
            comicId: comicId,
            chapterId: chapterId,
            page: page,
            favorite: false,
          );
        }
        if (emitEvent) {
          // Keep deletion idempotent even if the local row is already absent.
          final deleted =
              bookmark ??
              Bookmark(
                id: 0,
                comicId: comicId,
                chapterId: chapterId,
                page: page,
                entryId: entryId,
              );
          await events?.recordBookmark(bookmark: deleted, deleted: true);
        }
      });
      return Result.success(null);
    } catch (error) {
      return Result.failure(UnknownFailure(message: '删除书签失败：$error'));
    }
  }
}
