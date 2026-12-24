import '../services/library_directory_service.dart';
import '../../domain/directory_move.dart';

/// 目录转移 UseCase：把漫画移入总集 / 隐私文件夹
///
/// 编排 [LibraryDirectoryService] 的完整流程：
/// 确保目标根目录 → 物理移动 → 更新漫画 / 章节 / 文件引用索引。
class MoveDirectory {
  MoveDirectory(this._service);

  final LibraryDirectoryService _service;

  /// 把漫画移入目标文件夹
  ///
  /// [baseDir]：应用管理目录根；
  /// [folderName] / [rootName]：目标目录名与根目录显示名；
  /// [setPrivate]：移动后是否标记为隐私。
  Future<DirectoryMoveResult> call({
    required int comicId,
    required String baseDir,
    required String folderName,
    required String rootName,
    required bool setPrivate,
  }) {
    return _service.moveComicToFolder(
      comicId: comicId,
      baseDir: baseDir,
      folderName: folderName,
      rootName: rootName,
      setPrivate: setPrivate,
    );
  }
}
