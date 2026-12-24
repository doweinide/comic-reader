import 'dart:io';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/logger.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../../domain/directory_move.dart';

enum _PhysicalMove { none, renamed, copied }

/// 漫画目录转移服务：总集文件夹 / 隐私文件夹
///
/// 把漫画的物理单元（文件夹 / 压缩包）移动到应用管理的目录
/// （总集 / 隐私），并同步更新漫画、章节、文件引用索引。
///
/// 移动策略：优先 rename（同卷瞬时），失败回退拷贝 + 删除；
/// 物理移动失败（如 SAF 路径无法用 dart:io 操作）时回退为
/// 仅更新元数据（隐私标记 / 根目录归属），内容仍可正常阅读。
class LibraryDirectoryService {
  LibraryDirectoryService(this._db, {this.onPrivacyChanged});

  final AppDatabase _db;
  final Future<void> Function(int comicId, bool isPrivate)? onPrivacyChanged;

  /// 兼容旧引用；新代码请用 [LibraryDirectoryNames]
  static const String totalFolderName = LibraryDirectoryNames.totalFolderName;
  static const String privacyFolderName =
      LibraryDirectoryNames.privacyFolderName;
  static const String totalRootName = LibraryDirectoryNames.totalRootName;
  static const String privacyRootName = LibraryDirectoryNames.privacyRootName;

  /// Project a paired device's placement inside its event transaction. Keep
  /// local files and their paths readable even if that transaction rolls back.
  Future<bool> applyRemotePrivacy(ComicRow comic, bool hidden) async {
    var rootId = comic.libraryRootId;
    if (!hidden && rootId != null) {
      final root = await _db.libraryRootDao.getById(rootId);
      if (root != null &&
          root.name == privacyRootName &&
          _basename(_rootMatchPath(root.path)) == privacyFolderName) {
        if (_rootMatchPath(File(comic.sourcePath).parent.path) ==
            _rootMatchPath(root.path)) {
          final (totalId, _) = await _ensureRoot(
            baseDir: Directory(root.path).parent.path,
            folderName: totalFolderName,
            rootName: totalRootName,
            allowUnavailableDirectory: true,
          );
          rootId = totalId;
        } else {
          // A prior metadata-only move may still read the original SAF tree,
          // sync directory or import. Restore its deepest registered root.
          final source = _rootMatchPath(comic.sourcePath);
          final roots = await _db.libraryRootDao.getAll();
          var longest = -1;
          rootId = null;
          for (final candidate in roots) {
            if (candidate.id == root.id) continue;
            final path = _rootMatchPath(candidate.path);
            if (path.length > longest &&
                (path == source || source.startsWith('$path/'))) {
              longest = path.length;
              rootId = candidate.id;
            }
          }
        }
      }
    }
    if (comic.isPrivate == hidden && comic.libraryRootId == rootId) {
      return false;
    }
    await (_db.update(
      _db.comics,
    )..where((row) => row.id.equals(comic.id))).write(
      ComicsCompanion(isPrivate: Value(hidden), libraryRootId: Value(rootId)),
    );
    return true;
  }

  static String _rootMatchPath(String path) {
    final uri = Uri.tryParse(path);
    if (uri?.scheme != 'content') {
      final value = path.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
      return Platform.isWindows ? value.toLowerCase() : value;
    }
    final parts = uri!.pathSegments;
    for (final kind in ['document', 'tree']) {
      final index = parts.lastIndexOf(kind);
      if (index >= 0 && index + 1 < parts.length) {
        // Android child document IDs encode slashes inside one URI segment.
        return 'content://${uri.authority}/${parts[index + 1].replaceFirst(':', ':/')}';
      }
    }
    return path;
  }

  /// 确保目标文件夹存在并登记为漫画库根目录，返回 (根目录 id, 文件夹)
  Future<(int, Directory)> _ensureRoot({
    required String baseDir,
    required String folderName,
    required String rootName,
    bool allowUnavailableDirectory = false,
  }) async {
    final folder = Directory('$baseDir/$folderName');
    try {
      await folder.create(recursive: true);
    } on FileSystemException {
      if (!allowUnavailableDirectory) rethrow;
    }
    final roots = await _db.libraryRootDao.getAll();
    final existing = roots.where((r) => r.path == folder.path).firstOrNull;
    final rootId =
        existing?.id ??
        await _db.libraryRootDao.insert(
          LibraryRootsCompanion.insert(path: folder.path, name: rootName),
        );
    return (rootId, folder);
  }

  /// 把漫画移入目标文件夹。
  ///
  /// [baseDir]：应用管理目录根（同步存储基目录）；
  /// [folderName] / [rootName]：总集 / 隐私的目标目录名与根目录显示名；
  /// [setPrivate]：移动后是否标记为隐私（隐私文件夹专用）。
  Future<DirectoryMoveResult> moveComicToFolder({
    required int comicId,
    required String baseDir,
    required String folderName,
    required String rootName,
    required bool setPrivate,
  }) async {
    var move = _PhysicalMove.none;
    String? source, target;
    late DirectoryMoveResult result;
    try {
      result = await _db.transaction(() async {
        final comic = await _db.comicDao.getById(comicId);
        if (comic == null) {
          return const DirectoryMoveResult(
            moved: false,
            message: '漫画不存在（可能已被移除）',
            rootId: -1,
          );
        }
        final (rootId, folder) = await _ensureRoot(
          baseDir: baseDir,
          folderName: folderName,
          rootName: rootName,
        );
        final from = comic.sourcePath;
        final to = '${folder.path}/${_basename(from)}';
        source = from;
        target = to;
        if (comic.isPrivate != setPrivate) {
          // The outbox identifies content using the current chapter paths.
          await onPrivacyChanged?.call(comicId, setPrivate);
        }
        final occupied =
            await (_db.select(_db.comics)
                  ..where(
                    (row) =>
                        row.sourcePath.equals(to) &
                        row.id.equals(comicId).not(),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (from.isNotEmpty && from != to && occupied == null) {
          move = await _movePhysical(from, to);
        }
        final moved = from == to || move != _PhysicalMove.none;
        final effectivePath = moved ? to : from;
        await (_db.update(
          _db.comics,
        )..where((row) => row.id.equals(comicId))).write(
          ComicsCompanion(
            sourcePath: Value(effectivePath),
            libraryRootId: Value(rootId),
            isPrivate: Value(setPrivate),
            coverPath: Value(
              comic.coverPath == null
                  ? null
                  : _replacePrefix(comic.coverPath!, from, effectivePath),
            ),
            updatedAt: Value(DateTime.now()),
          ),
        );
        if (move != _PhysicalMove.none) {
          await _relocateChapters(comicId, from, to);
        }
        return DirectoryMoveResult(
          moved: moved,
          rootId: rootId,
          targetPath: effectivePath,
          message: moved ? '已移动到「$rootName」' : '已归入「$rootName」，文件保留在原位置',
        );
      });
    } catch (error, stack) {
      AppLogger.w('漫画目录变更未保存', error, stack);
      try {
        if (move == _PhysicalMove.renamed) {
          if (await _exists(source!)) {
            throw FileSystemException('原位置已被占用', source);
          }
          await _rename(target!, source!);
        } else if (move == _PhysicalMove.copied) {
          await _deleteRecursive(target!);
        }
      } on FileSystemException catch (error, stack) {
        AppLogger.w('索引未提交，移动后的文件仍保留在 $target', error, stack);
        return DirectoryMoveResult(
          moved: false,
          rootId: -1,
          targetPath: target,
          message: '归档未保存，文件保留在 $target',
        );
      }
      return DirectoryMoveResult(
        moved: false,
        rootId: -1,
        targetPath: source,
        message: '归档未保存，请重试',
      );
    }
    if (move == _PhysicalMove.copied) {
      // The original remains readable until both the copy and the DB commit.
      try {
        await _deleteRecursive(source!);
      } on FileSystemException catch (error, stack) {
        AppLogger.w('新副本已登记，原位置未清理：$source', error, stack);
        return DirectoryMoveResult(
          moved: true,
          targetPath: result.targetPath,
          rootId: result.rootId,
          message: '已归入「$rootName」，原位置仍有副本',
        );
      }
    }
    return result;
  }

  Future<void> _relocateChapters(int comicId, String from, String to) async {
    final chapters = await _db.chapterDao.getByComic(comicId);
    for (final chapter in chapters) {
      final path = _replacePrefix(chapter.path, from, to);
      if (path != chapter.path) {
        await (_db.update(_db.chapters)
              ..where((row) => row.id.equals(chapter.id)))
            .write(ChaptersCompanion(path: Value(path)));
        // Keep only a matching path-bound revision. Invalidated file reference
        // hashes remain invalid and are never regenerated from the old setting.
        await _db.customUpdate(
          "UPDATE app_settings SET value = json_set(value, '\$.path', ?) "
          "WHERE key = ? AND CASE WHEN json_valid(value) THEN json_extract(value, '\$.path') END = ?",
          variables: [
            Variable.withString(path),
            Variable.withString(
              LibraryStorageKeys.chapterContentIdentity(chapter.id),
            ),
            Variable.withString(chapter.path),
          ],
          updates: {_db.appSettings},
        );
      }
      for (final ref in await _db.fileReferenceDao.getByChapter(chapter.id)) {
        final path = _replacePrefix(ref.path, from, to);
        if (path != ref.path) {
          await (_db.update(_db.fileReferences)
                ..where((row) => row.id.equals(ref.id)))
              .write(FileReferencesCompanion(path: Value(path)));
        }
      }
    }
  }

  static Future<bool> _exists(String path) async =>
      await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.notFound;

  Future<_PhysicalMove> _movePhysical(String source, String target) async {
    final kind = await FileSystemEntity.type(source, followLinks: false);
    if ((kind != FileSystemEntityType.file &&
            kind != FileSystemEntityType.directory) ||
        await _exists(target) ||
        target.startsWith('$source${Platform.pathSeparator}')) {
      return _PhysicalMove.none;
    }
    try {
      await _rename(source, target);
      return _PhysicalMove.renamed;
    } on FileSystemException {
      // Across volumes rename is unavailable. Build a complete temporary copy
      // before publishing into the managed folder; never merge directories.
    }
    Directory? stage;
    try {
      stage = await File(target).parent.createTemp('.move-');
      final copy = '${stage.path}/content';
      await _copyRecursive(source, copy);
      if (await _exists(target)) return _PhysicalMove.none;
      await _rename(copy, target);
      return _PhysicalMove.copied;
    } on FileSystemException catch (error, stack) {
      AppLogger.w('物理移动失败，文件保留在原位置：$source', error, stack);
      return _PhysicalMove.none;
    } finally {
      try {
        await stage?.delete(recursive: true);
      } on FileSystemException catch (error, stack) {
        AppLogger.w('目录转移临时文件清理失败', error, stack);
      }
    }
  }

  static Future<void> _rename(String source, String target) async {
    final stat = FileSystemEntity.typeSync(source);
    if (stat == FileSystemEntityType.directory) {
      await Directory(source).rename(target);
    } else {
      await File(source).rename(target);
    }
  }

  static Future<void> _copyRecursive(String source, String target) async {
    final stat = FileSystemEntity.typeSync(source);
    if (stat != FileSystemEntityType.directory) {
      await File(source).copy(target);
      return;
    }
    final targetDir = Directory(target);
    await targetDir.create(recursive: true);
    await for (final entity in Directory(source).list(followLinks: false)) {
      final name = _basename(entity.path);
      final dest = '${targetDir.path}/$name';
      if (entity is Directory) {
        await _copyRecursive(entity.path, dest);
      } else if (entity is Link) {
        await Link(dest).create(await entity.target());
      } else {
        await File(entity.path).copy(dest);
      }
    }
  }

  static Future<void> _deleteRecursive(String source) async {
    final stat = FileSystemEntity.typeSync(source);
    if (stat == FileSystemEntityType.directory) {
      await Directory(source).delete(recursive: true);
    } else {
      await File(source).delete();
    }
  }

  /// 路径前缀替换（漫画目录移动后，章节 / 引用路径随之更新）
  static String _replacePrefix(
    String path,
    String fromPrefix,
    String toPrefix,
  ) {
    if (path.isEmpty) return path;
    if (path == fromPrefix) return toPrefix;
    if (path.startsWith('$fromPrefix/') || path.startsWith('$fromPrefix\\')) {
      return '$toPrefix${path.substring(fromPrefix.length)}';
    }
    return path;
  }

  /// 取路径末段（兼容 / 与 \）
  static String _basename(String path) {
    final slash = path.lastIndexOf('/');
    final backslash = path.lastIndexOf('\\');
    final last = slash > backslash ? slash : backslash;
    return last < 0 ? path : path.substring(last + 1);
  }
}
