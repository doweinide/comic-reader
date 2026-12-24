import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/result/result.dart';
import '../../../../core/utils/logger.dart';
import '../../domain/entities/comic_collection.dart';
import '../../domain/entities/comic_list_item.dart';
import '../../domain/repositories/collection_repository.dart';
import '../datasources/library_local_data_source.dart';

/// [CollectionRepository] Drift 实现
class CollectionRepositoryImpl implements CollectionRepository {
  CollectionRepositoryImpl(this._local);

  final LibraryLocalDataSource _local;

  @override
  Stream<List<CollectionWithCount>> watchCollections({
    bool excludePrivate = false,
    Map<int, List<int>> memberOrders = const {},
  }) => _local.watchCollections(
    excludePrivate: excludePrivate,
    memberOrders: memberOrders,
  );

  @override
  Stream<Map<int, Set<int>>> watchMemberships() =>
      _local.watchCollectionMemberships();

  @override
  Future<Result<ComicCollection>> createCollection(String name) async {
    try {
      final trimmed = name.trim();
      if (trimmed.isEmpty) {
        return Result.failure(CacheFailure(message: '集合名不能为空'));
      }
      if (await _local.hasCollectionWithName(trimmed)) {
        return Result.failure(CacheFailure(message: '集合「$trimmed」已存在'));
      }
      return Result.success(await _local.insertCollection(trimmed));
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('createCollection 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> renameCollection(int id, String name) async {
    try {
      final trimmed = name.trim();
      if (trimmed.isEmpty) {
        return Result.failure(CacheFailure(message: '收藏夹名称不能为空'));
      }
      await _local.renameCollection(id, trimmed);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('renameCollection 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> deleteCollection(int id) async {
    try {
      await _local.deleteCollection(id);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('deleteCollection 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Stream<List<ComicListItem>> watchComicsInCollection(int collectionId) =>
      _local.watchComicsInCollection(collectionId);

  @override
  Future<Result<void>> addComic(int collectionId, int comicId) async {
    try {
      await _local.addComicToCollection(collectionId, comicId);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('addComic 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> removeComic(int collectionId, int comicId) async {
    try {
      await _local.removeComicFromCollection(collectionId, comicId);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('removeComic 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> moveComic({
    required int comicId,
    int? fromCollectionId,
    int? toCollectionId,
  }) async {
    try {
      await _local.moveComicBetweenCollections(
        comicId: comicId,
        fromCollectionId: fromCollectionId,
        toCollectionId: toCollectionId,
      );
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('moveComic 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }
}
