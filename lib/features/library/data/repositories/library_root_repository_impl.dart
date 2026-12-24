import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/result/result.dart';
import '../../../files/domain/utils/path_display_utils.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../../core/utils/logger.dart';
import '../../../../platform/security_scoped_access.dart';
import '../../domain/entities/library_root.dart';
import '../../domain/repositories/library_root_repository.dart';
import '../datasources/library_local_data_source.dart';
import '../services/alternate_comic_sources.dart';
import 'comic_repository_impl.dart';

/// [LibraryRootRepository] Drift 实现
class LibraryRootRepositoryImpl implements LibraryRootRepository {
  LibraryRootRepositoryImpl(
    this._local, {
    this.syncIncomingRoot,
    this.files,
    this.onRebound,
  });

  final FileSystemService? files;
  final AlternateSourceRebound? onRebound;

  final String? syncIncomingRoot;

  final LibraryLocalDataSource _local;

  @override
  Future<Result<List<LibraryRoot>>> getRoots() async {
    try {
      return Result.success(await _local.getRoots());
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('getRoots 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Stream<List<LibraryRoot>> watchRoots() => _local.watchRoots();

  @override
  Future<Result<LibraryRoot>> addRoot(String path, {String? name}) async {
    try {
      if (await _local.hasRootWithPath(path)) {
        return Result.failure(CacheFailure(message: '该目录已添加：$path'));
      }
      final rootName = (name?.isNotEmpty ?? false)
          ? name!
          : defaultRootName(path);
      final root = await _local.insertRoot(path, rootName);
      // macOS：趁 file_picker 授权窗口持久化沙盒访问权（bookmark）
      final saved = await SecurityScopedAccess.saveBookmark(path);
      if (!saved) {
        AppLogger.w('沙盒授权持久化失败（非 macOS 可忽略）：$path');
      }
      return Result.success(root);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('addRoot 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> updateRoot(LibraryRoot root) async {
    try {
      await _local.updateRoot(root);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('updateRoot 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> removeRoot(int id, {bool deleteIndex = true}) async {
    try {
      final root = await _local.getRoot(id);
      await _local.deleteRoot(
        id,
        deleteIndex: deleteIndex,
        files: files,
        onRebound: onRebound,
      );
      if (root != null) {
        await SecurityScopedAccess.removeBookmark(root.path);
        // 同步漫画（app 托管缓存）：删索引时连物理目录一起清，
        // 否则重扫 / 再次同步会把残留文件整批回捞。
        if (deleteIndex && root.path == syncIncomingRoot) {
          await ComicRepositoryImpl.deleteSyncCachePath(root.path);
        }
      }
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('removeRoot 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  @override
  Future<Result<void>> markScanned(int id) async {
    try {
      await _local.markScanned(id);
      return Result.success(null);
    } on AppException catch (e) {
      return Result.failure(e.toFailure());
    } catch (e, s) {
      AppLogger.e('markScanned 失败', e, s);
      return Result.failure(
        UnknownFailure(message: e.toString(), stackTrace: s),
      );
    }
  }

  /// 根目录默认显示名
  ///
  /// - SAF（content://）：取 tree docId 冒号后的段（`primary%3AComics` → `Comics`）
  /// - 普通路径：最后一段
  static String defaultRootName(String path) {
    return PathDisplayUtils.defaultRootName(path);
  }
}
