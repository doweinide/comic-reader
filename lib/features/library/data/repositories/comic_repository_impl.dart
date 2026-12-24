import 'dart:io';

import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/result/result.dart';
import '../../../../core/utils/logger.dart';
import '../../domain/entities/comic.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/entities/comic_list_item.dart';
import '../../domain/repositories/comic_repository.dart';
import '../datasources/library_local_data_source.dart';

/// [ComicRepository] Drift 实现
class ComicRepositoryImpl implements ComicRepository {
  ComicRepositoryImpl(this._local, {this.syncIncomingRoot});

  final String? syncIncomingRoot;

  final LibraryLocalDataSource _local;

  @override
  Stream<int> watchPublicCount() => _local.watchPublicCount();

  @override
  Stream<List<ComicListItem>> watchPublicSearch(
    String query, {
    int recentLimit = 4,
    int? resultLimit,
  }) => _local.watchPublicSearch(query, recentLimit, resultLimit: resultLimit);

  @override
  Stream<List<ComicListItem>> watchComicList({
    String? search,
    ComicFilter filter = ComicFilter.all,
    ComicSort sort = ComicSort.title,
    bool descending = false,
    bool excludePrivate = true,
  }) => _local.watchComicList(
    search: search,
    filter: filter,
    sort: sort,
    descending: descending,
    excludePrivate: excludePrivate,
  );

  @override
  Stream<Map<int, int>> watchPublicCountsByRoot() =>
      _local.watchPublicCountsByRoot();

  @override
  Stream<List<ComicListItem>> watchPublicComicsByRoot(int rootId) =>
      _local.watchPublicComicsByRoot(rootId);

  @override
  Stream<List<ComicListItem>> watchPrivateComics() =>
      _local.watchPrivateComics();

  @override
  Stream<List<ComicListItem>> watchHistory({
    int limit = 100,
    bool excludePrivate = true,
  }) => _local.watchHistory(limit: limit, excludePrivate: excludePrivate);

  @override
  Stream<Comic?> watchComic(int id) => _local.watchComic(id);

  @override
  Future<Result<void>> clearHistory() async {
    try {
      await _local.clearAllHistory();
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('clearHistory 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<List<Comic>>> getComics({
    String? search,
    ComicSort sort = ComicSort.title,
  }) async {
    try {
      final comics = await _local.getComics(search: search);
      return Result.success(_sorted(comics, sort));
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('getComics 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Stream<List<Comic>> watchComics({String? search}) =>
      _local.watchComics(search: search);

  @override
  Future<Result<List<Comic>>> getComicsByRoot(int libraryRootId) async {
    try {
      return Result.success(await _local.getComicsByRoot(libraryRootId));
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('getComicsByRoot 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<Comic?>> getComic(int id) async {
    try {
      return Result.success(await _local.getComic(id));
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('getComic 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<Comic>> saveComic(Comic comic) async {
    try {
      // 约定：id == 0 表示插入，否则更新
      if (comic.id == 0) {
        return Result.success(await _local.insertComic(comic));
      }
      await _local.updateComic(comic);
      return Result.success(comic);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('saveComic 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> deleteComic(int id) async {
    try {
      final comic = await _local.getComic(id);
      await _local.deleteComic(id);
      // 同步缓存目录（app 托管）→ 连物理文件一起删，避免重扫回捞
      if (comic != null &&
          isSyncCachePath(comic.sourcePath, syncIncomingRoot)) {
        await deleteSyncCachePath(comic.sourcePath);
      }
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('deleteComic 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  /// 路径是否位于局域网同步接收目录（app 托管缓存）
  static bool isSyncCachePath(String path, String? managedRoot) {
    if (managedRoot == null || managedRoot.isEmpty) return false;
    final normalized = Uri.file(path).normalizePath();
    final root = Uri.directory(managedRoot).normalizePath();
    // A sync book owns exactly one direct child of the configured inbox.
    return normalized.resolve('.') == root &&
        normalized != root &&
        normalized.pathSegments.last.isNotEmpty;
  }

  /// 删除同步缓存物理路径（文件或目录；失败仅记日志）
  static Future<void> deleteSyncCachePath(String path) async {
    try {
      final dir = Directory(path);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
        return;
      }
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (e, s) {
      AppLogger.w('删除同步缓存物理文件失败：$path', e, s);
    }
  }

  @override
  Future<Result<void>> setFavorite(int id, bool favorite) async {
    try {
      await _local.setFavorite(id, favorite);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('setFavorite 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> setComicPrivate(int id, bool isPrivate) async {
    try {
      await _local.setComicPrivate(id, isPrivate);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('setComicPrivate 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<Set<(int, int)>>> getFavoritePages(int comicId) async {
    try {
      return Result.success(await _local.getFavoritePages(comicId));
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('getFavoritePages 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Stream<Set<(int, int)>> watchFavoritePages(int comicId) =>
      _local.watchFavoritePages(comicId);

  @override
  Future<Result<bool>> toggleFavoritePage(
    int comicId,
    int chapterId,
    int page,
  ) async {
    try {
      return Result.success(
        await _local.toggleFavoritePage(comicId, chapterId, page),
      );
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('toggleFavoritePage 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> setFavoritePage(
    int comicId,
    int chapterId,
    int page,
    bool favorite, {
    Bookmark? bookmark,
  }) async {
    try {
      await _local.setFavoritePage(
        comicId,
        chapterId,
        page,
        favorite,
        bookmark: bookmark,
      );
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('setFavoritePage 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  List<Comic> _sorted(List<Comic> comics, ComicSort sort) {
    switch (sort) {
      case ComicSort.title:
        comics.sort((a, b) => a.sortKey.compareTo(b.sortKey));
      case ComicSort.recentlyAdded:
        comics.sort(
          (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
            a.createdAt ?? DateTime(0),
          ),
        );
      case ComicSort.lastRead:
      case ComicSort.recentlyUpdated:
        comics.sort(
          (a, b) => (b.updatedAt ?? DateTime(0)).compareTo(
            a.updatedAt ?? DateTime(0),
          ),
        );
    }
    return comics;
  }
}
