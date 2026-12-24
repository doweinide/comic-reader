import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:drift/drift.dart' show Variable;

import '../../../../core/database/app_database.dart';
import '../../../files/data/services/archive_import_service_impl.dart';
import '../../../files/domain/contracts/archive_import_service.dart';
import '../../domain/entities/comic.dart';
import 'managed_library_location.dart';

/// An opt-in cleanup after the verified copy and its chapter are committed.
class ImportedArchiveSourceRemoval {
  ImportedArchiveSourceRemoval({
    required AppDatabase database,
    required Directory libraryDirectory,
    required Directory builtInDirectory,
    required this.isCustomLibrary,
  }) : _db = database,
       _library = libraryDirectory,
       _builtIn = builtInDirectory;

  final AppDatabase _db;
  final Directory _library;
  final Directory _builtIn;
  final bool isCustomLibrary;

  Future<void> call(
    String path,
    Comic comic,
    ImportedArchive archive,
    Uint8List? accessBookmark,
  ) async {
    final accessing =
        accessBookmark?.isNotEmpty == true &&
        await DesktopDrop.instance.startAccessingSecurityScopedResource(
          bookmark: accessBookmark!,
        );
    try {
      if (await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.file ||
          await isWithinManagedLibrary(path, _builtIn)) {
        throw const FormatException('原素材不是可独立删除的本地文件');
      }
      final original = File(await File(path).resolveSymbolicLinks());
      final before = await original.stat();
      final expected = archive.contentHash;
      final libraryPath = await _library.resolveSymbolicLinks();
      final entries = await _db.chapterDao.getByComic(comic.id);
      if (expected == null || entries.length != 1) {
        throw const FormatException('无法确认独立的漫画副本');
      }
      final copy = File(entries.single.path);
      if (await FileSystemEntity.type(copy.path, followLinks: false) !=
              FileSystemEntityType.file ||
          !managedPathContains(
            await copy.resolveSymbolicLinks(),
            libraryPath,
          ) ||
          (await sha256.bind(copy.openRead()).first).toString() != expected) {
        throw const FormatException('书库中的漫画副本无法校验');
      }
      await validateComicArchive(copy.path, verifyContents: true);

      // A custom library may import a file still used by the built-in shelf.
      if (isCustomLibrary && await _usedByBuiltIn(path, original.path)) {
        throw const FormatException('默认书库仍在使用此原素材');
      }
      if ((await sha256.bind(original.openRead()).first).toString() !=
          expected) {
        throw const FormatException('导入后原素材内容发生变化');
      }
      await _db.transaction(() async {
        final after = await original.stat();
        if (after.type != FileSystemEntityType.file ||
            after.size != before.size ||
            after.modified != before.modified ||
            await FileSystemEntity.type(original.path, followLinks: false) !=
                FileSystemEntityType.file ||
            (await _db.chapterDao.getByComic(comic.id)).singleOrNull?.path !=
                copy.path ||
            await _hasReference(_db, path, original.path)) {
          throw const FormatException('原素材正在使用或已变化');
        }
        await original.delete();
      });
    } finally {
      if (accessing) {
        await DesktopDrop.instance.stopAccessingSecurityScopedResource(
          bookmark: accessBookmark,
        );
      }
    }
  }

  Future<bool> _usedByBuiltIn(String path, String canonical) async {
    final db = AppDatabase();
    try {
      return await _hasReference(db, path, canonical);
    } finally {
      await db.close();
    }
  }

  static Future<bool> _hasReference(
    AppDatabase db,
    String path,
    String canonical,
  ) async =>
      (await db
          .customSelect(
            '''
SELECT 1 FROM (
  SELECT source_path AS path FROM comics
  UNION ALL SELECT path FROM chapters
  UNION ALL SELECT path FROM file_references
) WHERE path IN (?, ?) LIMIT 1
''',
            variables: [
              Variable.withString(path),
              Variable.withString(canonical),
            ],
          )
          .getSingleOrNull()) !=
      null;
}
