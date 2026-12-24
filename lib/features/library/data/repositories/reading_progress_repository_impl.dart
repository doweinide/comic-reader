import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/result/result.dart';
import '../../../../core/utils/logger.dart';
import '../../domain/entities/reading_progress.dart';
import '../../domain/repositories/reading_progress_repository.dart';
import '../datasources/library_local_data_source.dart';

/// [ReadingProgressRepository] Drift 实现
class ReadingProgressRepositoryImpl implements ReadingProgressRepository {
  ReadingProgressRepositoryImpl(this._local);

  final LibraryLocalDataSource _local;

  @override
  Future<Result<ReadingProgress?>> getProgress(int comicId) async {
    try {
      return Result.success(await _local.getProgress(comicId));
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('getProgress 失败', e, s);
      return Result.failure(UnknownFailure(message: e.toString(), stackTrace: s));
    }
  }

  @override
  Future<Result<void>> saveProgress(ReadingProgress progress) async {
    try {
      await _local.saveProgress(progress);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('saveProgress 失败', e, s);
      return Result.failure(UnknownFailure(message: e.toString(), stackTrace: s));
    }
  }

  @override
  Future<Result<void>> clearProgress(int comicId) async {
    try {
      await _local.clearProgress(comicId);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('clearProgress 失败', e, s);
      return Result.failure(UnknownFailure(message: e.toString(), stackTrace: s));
    }
  }
}
