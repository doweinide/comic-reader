import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/result/result.dart';
import '../../../../core/utils/logger.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/repositories/chapter_repository.dart';
import '../datasources/library_local_data_source.dart';

/// [ChapterRepository] Drift 实现
///
/// 章节写入同时维护 file_references 索引（事务保证一致）。
class ChapterRepositoryImpl implements ChapterRepository {
  ChapterRepositoryImpl(this._local);

  final LibraryLocalDataSource _local;

  @override
  Future<Result<List<Chapter>>> getChapters(int comicId) async {
    try {
      return Result.success(await _local.getChapters(comicId));
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('getChapters 失败', e, s);
      return Result.failure(UnknownFailure(message: e.toString(), stackTrace: s));
    }
  }

  @override
  Stream<List<Chapter>> watchChapters(int comicId) =>
      _local.watchChapters(comicId);

  @override
  Future<Result<Chapter>> saveChapter(Chapter chapter) async {
    try {
      if (chapter.id == 0) {
        final inserted = await _local.insertChapters(chapter.comicId, [chapter]);
        return Result.success(inserted.first);
      } else {
        await _local.updateChapter(chapter);
        await _local.upsertFileReference(chapter.id, chapter);
        return Result.success(chapter);
      }
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('saveChapter 失败', e, s);
      return Result.failure(UnknownFailure(message: e.toString(), stackTrace: s));
    }
  }

  @override
  Future<Result<void>> syncChapters(int comicId, List<Chapter> chapters) async {
    try {
      final existing = await _local.getChapters(comicId);
      final existingByPath = {
        for (final chapter in existing) chapter.path: chapter,
      };

      for (final incoming in chapters) {
        final old = existingByPath.remove(incoming.path);
        if (old == null) {
          await _local.insertChapters(comicId, [incoming]);
        } else {
          final changed = old.title != incoming.title ||
              old.sortKey != incoming.sortKey ||
              old.pageCount != incoming.pageCount ||
              old.fileSize != incoming.fileSize ||
              old.fileModifiedAt != incoming.fileModifiedAt;
          if (changed) {
            await _local
                .updateChapter(Chapter(
              id: old.id,
              comicId: comicId,
              title: incoming.title,
              path: incoming.path,
              sortKey: incoming.sortKey,
              pageCount: incoming.pageCount,
              fileSize: incoming.fileSize,
              fileModifiedAt: incoming.fileModifiedAt,
            ));
            await _local.upsertFileReference(old.id, incoming);
          }
        }
      }

      // 文件系统中已消失的章节 → 删除索引（file_references 级联删除）
      for (final stale in existingByPath.values) {
        await _local.deleteChapterById(stale.id);
      }

      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('syncChapters 失败', e, s);
      return Result.failure(UnknownFailure(message: e.toString(), stackTrace: s));
    }
  }

  @override
  Future<Result<void>> deleteChapters(int comicId) async {
    try {
      await _local.deleteChaptersByComic(comicId);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('deleteChapters 失败', e, s);
      return Result.failure(UnknownFailure(message: e.toString(), stackTrace: s));
    }
  }
}
