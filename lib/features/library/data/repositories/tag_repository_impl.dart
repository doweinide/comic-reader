import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/result/result.dart';
import '../../../../core/utils/logger.dart';
import '../../domain/entities/comic_list_item.dart';
import '../../domain/entities/tag.dart';
import '../../domain/repositories/tag_repository.dart';
import '../datasources/library_local_data_source.dart';

/// [TagRepository] Drift 实现
class TagRepositoryImpl implements TagRepository {
  TagRepositoryImpl(this._local);

  final LibraryLocalDataSource _local;

  @override
  Stream<List<TagWithCount>> watchTags() => _local.watchTags();

  @override
  Stream<List<ComicListItem>> watchComicsByTag(int tagId) =>
      _local.watchComicsByTag(tagId);

  @override
  Future<Result<Tag>> createTag(String name) async {
    try {
      final trimmed = name.trim();
      if (trimmed.isEmpty) {
        return Result.failure(CacheFailure(message: '标签名不能为空'));
      }
      if (await _local.hasTagWithName(trimmed)) {
        return Result.failure(CacheFailure(message: '标签「$trimmed」已存在'));
      }
      return Result.success(await _local.insertTag(trimmed));
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('createTag 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> deleteTag(int id) async {
    try {
      await _local.deleteTag(id);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('deleteTag 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Stream<List<Tag>> watchComicTags(int comicId) =>
      _local.watchComicTags(comicId);

  @override
  Future<Result<List<Tag>>> getComicTags(int comicId) async {
    try {
      return Result.success(await _local.getComicTags(comicId));
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('getComicTags 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> setComicTags(int comicId, List<int> tagIds) async {
    try {
      await _local.setComicTags(comicId, tagIds);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('setComicTags 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }
}
