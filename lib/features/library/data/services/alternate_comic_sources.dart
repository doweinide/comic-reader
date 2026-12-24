import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../local/keys/library_storage_keys.dart';
import 'comic_hash_service.dart';

typedef AlternateSourceRebound =
    Future<void> Function(
      String fromPath,
      String toPath,
      Map<String, String> chapterKeys,
    );

const _alternatePrefix = 'library_alternate_source_';
String _prefix(int comicId) => '$_alternatePrefix${comicId}_';
String _sourceDigest(String source) =>
    sha256.convert(utf8.encode(source)).toString();

/// One setting per physical copy. Keep local paths out of sync events and
/// backups. Chapter IDs stay stable across a change of the active source.
Future<void> saveAlternateComicSource(
  AppDatabase db,
  int comicId, {
  required int rootId,
  required String sourcePath,
  required String? coverPath,
  required Map<int, String> chapterPaths,
  Map<int, String> chapterSortKeys = const {},
}) async {
  final key = '${_prefix(comicId)}${_sourceDigest(sourcePath)}';
  await db.appSettingDao.set(
    key,
    jsonEncode({
      'rootId': rootId,
      'source': sourcePath,
      'cover': coverPath,
      'sortKeys': {
        for (final key in chapterSortKeys.entries) '${key.key}': key.value,
      },
      'chapters': {
        for (final entry in chapterPaths.entries) '${entry.key}': entry.value,
      },
    }),
  );
}

Future<void> transferAlternateComicSources(
  AppDatabase db, {
  required int from,
  required int to,
  required String activePath,
  required Map<int, int> chapterIds,
}) async {
  for (final row in await _alternates(db, from)) {
    final record = jsonDecode(row.value) as Map<String, dynamic>;
    final source = record['source'] as String;
    final paths = record['chapters'] as Map<String, dynamic>;
    final keys = record['sortKeys'] as Map<String, dynamic>? ?? const {};
    if (source != activePath &&
        chapterIds.keys.every((id) => paths['$id'] is String)) {
      await saveAlternateComicSource(
        db,
        to,
        sourcePath: source,
        rootId: record['rootId'] as int,
        coverPath: record['cover'] as String?,
        chapterSortKeys: {
          for (final pair in chapterIds.entries)
            if (keys['${pair.key}'] case final String key) pair.value: key,
        },
        chapterPaths: {
          for (final pair in chapterIds.entries)
            pair.value: paths['${pair.key}'] as String,
        },
      );
    }
    await db.appSettingDao.remove(row.key);
  }
}

Future<List<AppSettingRow>> _alternates(AppDatabase db, int comicId) {
  final prefix = _prefix(comicId);
  return (db.select(db.appSettings)..where(
        (s) =>
            s.key.isBiggerOrEqualValue(prefix) &
            s.key.isSmallerThanValue('${prefix}g'),
      ))
      .get();
}

Future<List<AppSettingRow>> _allAlternates(AppDatabase db) =>
    (db.select(db.appSettings)..where(
          (s) =>
              s.key.isBiggerOrEqualValue(_alternatePrefix) &
              s.key.isSmallerThanValue('$_alternatePrefix:'),
        ))
        .get();

/// Keep the copy's path-derived key and all of its physical references in sync.
Future<void> relocateAlternateComicSources(
  AppDatabase db,
  String Function(String) relocate,
) async {
  for (final row in await _allAlternates(db)) {
    final divider = row.key.indexOf('_', _alternatePrefix.length);
    if (divider == -1) continue;
    try {
      final record = jsonDecode(row.value);
      if (record is! Map<String, dynamic> ||
          record['source'] is! String ||
          record['chapters'] is! Map<String, dynamic>) {
        continue;
      }
      final originalSource = record['source'] as String;
      final source = relocate(originalSource);
      record['source'] = source;
      if (record['cover'] case final String cover) {
        record['cover'] = relocate(cover);
      }
      final chapters = record['chapters'] as Map<String, dynamic>;
      chapters.updateAll((_, path) => path is String ? relocate(path) : path);
      final value = jsonEncode(record);
      if (value == row.value) continue;
      final key =
          '${row.key.substring(0, divider + 1)}${_sourceDigest(source)}';
      if (key != row.key) await db.appSettingDao.remove(row.key);
      await db.appSettingDao.set(key, value);
    } on FormatException {
      // A malformed optional copy record cannot block access to the library.
    }
  }
}

/// Switch to an independently readable authorized copy before removing the
/// old comic index. A changed edition or an inaccessible root cannot take over
/// someone else's bookmarks merely because it used to contain matching files.
Future<bool> promoteAlternateComicSource(
  AppDatabase db,
  FileSystemService fs,
  int comicId, {
  required FutureOr<bool> Function(String path) excluded,
  AlternateSourceRebound? onRebound,
}) async {
  final alternates = await _alternates(db, comicId);
  if (alternates.isEmpty) return false;
  final hashes = ComicHashService(db, fileSystem: fs);
  final chapters = (await hashes.readChapterIndex(comicId: comicId))[comicId];
  if (chapters == null ||
      chapters.isEmpty ||
      chapters.any((c) => c.fingerprint == null)) {
    return false;
  }
  for (final alternate in alternates) {
    final record = jsonDecode(alternate.value) as Map<String, dynamic>;
    final rootId = record['rootId'] as int;
    final source = record['source'] as String;
    final paths = record['chapters'] as Map<String, dynamic>;
    final keys = record['sortKeys'] as Map<String, dynamic>? ?? const {};
    if (await excluded(source) || chapters.length != paths.length) continue;
    final root = await db.libraryRootDao.getById(rootId);
    if (root == null || !root.enabled || await excluded(root.path)) continue;
    final stamps = <String, (int, DateTime?)>{};
    for (final entry in chapters) {
      final path = paths['${entry.chapter.id}'];
      if (path is! String || await excluded(path)) break;
      final before = await fs.stat(path);
      if (before == null ||
          await hashes.fingerprintPath(path) != entry.fingerprint) {
        break;
      }
      stamps[path] = (before.size, before.modifiedAt);
    }
    if (stamps.length != chapters.length) continue;
    final promoted = await db.transaction(() async {
      final book = await db.comicDao.getById(comicId);
      final currentRoot = await db.libraryRootDao.getById(rootId);
      if (book == null ||
          currentRoot == null ||
          !currentRoot.enabled ||
          currentRoot.path != root.path ||
          await db.appSettingDao.get(alternate.key) != alternate.value) {
        return false;
      }
      var affected = await excluded(book.sourcePath);
      for (final entry in chapters) {
        if (affected) break;
        affected = await excluded(entry.chapter.path);
      }
      if (!affected) return false;
      final logicalRoot = book.libraryRootId == null
          ? null
          : await db.libraryRootDao.getById(book.libraryRootId!);
      final destinationRoot =
          book.isPrivate &&
              logicalRoot != null &&
              !await excluded(logicalRoot.path)
          ? logicalRoot.id
          : rootId;
      final current = (await hashes.readChapterIndex(
        comicId: comicId,
      ))[comicId];
      if (current == null || current.length != chapters.length) return false;
      for (var i = 0; i < chapters.length; i++) {
        if (current[i].chapter.id != chapters[i].chapter.id ||
            current[i].chapter.path != chapters[i].chapter.path ||
            current[i].fingerprint != chapters[i].fingerprint) {
          return false;
        }
      }
      for (final checked in stamps.entries) {
        final after = await fs.stat(checked.key);
        if (after == null || (after.size, after.modifiedAt) != checked.value) {
          return false;
        }
      }
      final occupying =
          await (db.select(db.comics)..where(
                (b) => b.sourcePath.equals(source) & b.id.equals(comicId).not(),
              ))
              .get();
      if (occupying.isNotEmpty) return false;
      await (db.update(db.comics)..where((b) => b.id.equals(comicId))).write(
        ComicsCompanion(
          sourcePath: Value(source),
          coverPath: Value(record['cover'] as String?),
          libraryRootId: Value(destinationRoot),
        ),
      );
      for (final entry in chapters) {
        final id = entry.chapter.id;
        final path = paths['$id'] as String;
        await (db.update(db.chapters)..where((c) => c.id.equals(id))).write(
          ChaptersCompanion(
            path: Value(path),
            sortKey: Value(keys['$id'] as String? ?? entry.chapter.sortKey),
            fileModifiedAt: Value(stamps[path]!.$2),
          ),
        );
        await (db.update(db.fileReferences)..where(
              (r) => r.chapterId.equals(id) & r.path.equals(entry.chapter.path),
            ))
            .write(
              FileReferencesCompanion(
                path: Value(path),
                modifiedAt: Value(stamps[path]!.$2),
              ),
            );
        await hashes.saveFingerprint(id, path, entry.fingerprint!);
        await db.appSettingDao.remove(
          '${LibraryStorageKeys.missingChapterSourcePrefix}$id',
        );
      }
      await db.appSettingDao.remove(
        '${LibraryStorageKeys.missingComicSourcePrefix}$comicId',
      );
      await db.appSettingDao.remove(
        LibraryStorageKeys.coverContentIdentity(comicId),
      );
      await db.appSettingDao.remove(alternate.key);
      if (!book.isPrivate) {
        await onRebound?.call(book.sourcePath, source, {
          for (final entry in chapters)
            entry.chapter.sortKey:
                keys['${entry.chapter.id}'] as String? ?? entry.chapter.sortKey,
        });
      }
      return true;
    });
    if (promoted) return true;
  }
  return false;
}

/// Clean both aliases owned by a removed book and copies under a removed
/// authorization. Dropping these local locations never deletes files.
Future<void> forgetAlternateComicSources(
  AppDatabase db, {
  Set<int> removedRootIds = const {},
  Set<int> removedComicIds = const {},
}) async {
  if (removedRootIds.isEmpty && removedComicIds.isEmpty) return;
  for (final row in await _allAlternates(db)) {
    final comicId = int.tryParse(
      row.key.substring(_alternatePrefix.length).split('_').first,
    );
    if (removedComicIds.contains(comicId) ||
        (removedRootIds.isNotEmpty &&
            removedRootIds.contains(
              (jsonDecode(row.value) as Map<String, dynamic>)['rootId'],
            ))) {
      await db.appSettingDao.remove(row.key);
    }
  }
}
