import 'package:drift/drift.dart' show Variable;

import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/public_chapter_query.dart';
import '../../domain/sync_keys.dart';
import 'sync_comic_index.dart';

typedef SyncArchiveIdentity = ({
  int comicId,
  int chapterId,
  int size,
  String comicKey,
  String chapterKey,
  String path,
  String digest,
});

/// Alternative identity for a public book that consists of one ZIP/CBZ.
class SyncArchiveIdentities {
  SyncArchiveIdentities._();

  final byComicKey = <String, SyncArchiveIdentity>{};
  final byDigest = <String, SyncArchiveIdentity>{};
  final allComicKeys = <String>{};

  static final _fileRevision = RegExp(r'^sha256-file:([a-f0-9]{64})$');

  /// Local writes already know the comic ID. Read its indexed proof without
  /// scanning the library or reopening the archive.
  static Future<String?> digestForComic(
    AppDatabase db,
    int comicId, {
    int? chapterId,
  }) async {
    final row = await db
        .customSelect(
          '''
      SELECT id, path, revision FROM (${PublicChapterQuery.sql}) AS c
      WHERE comic_id=? AND NOT EXISTS (
        SELECT 1 FROM chapters other WHERE other.comic_id=c.comic_id AND other.id!=c.id
      )
      ''',
          variables: [Variable.withInt(comicId)],
        )
        .getSingleOrNull();
    if (row == null ||
        (chapterId != null && row.read<int>('id') != chapterId) ||
        !ComicFileRules.isArchivePath(
          SyncKeys.comicSyncKey(row.read<String>('path')),
        )) {
      return null;
    }
    final revision = row.readNullable<String>('revision');
    return revision == null
        ? null
        : _fileRevision.firstMatch(revision)?.group(1);
  }

  static Future<SyncArchiveIdentities> load(
    AppDatabase db, {
    String? digest,
    String? originalKey,
  }) => db.transaction(() async {
    final index = SyncArchiveIdentities._();
    final keyById = <int, String>{};
    final ambiguous = <String>{};
    // 单条入站事件只查询摘要候选及原键的同名项，包含私有和重复来源。
    // 整库清单仍需所有键，以排除同名的其他版本。
    if (digest != null && originalKey != null) {
      await SyncComicIndex.prepare(db);
      final candidates = await db
          .customSelect(
            '''
        SELECT comic_id, sync_key FROM temp.sync_comic_keys
        WHERE sync_key IN (
          SELECT ? UNION ALL
          SELECT k.sync_key FROM file_references r
          JOIN chapters c ON c.id=r.chapter_id
          JOIN temp.sync_comic_keys k ON k.comic_id=c.comic_id
          WHERE r.file_hash=?
        )''',
            variables: [
              Variable.withString(originalKey),
              Variable.withString('sha256-file:$digest'),
            ],
          )
          .get();
      for (final row in candidates) {
        final key = row.read<String>('sync_key');
        keyById[row.read<int>('comic_id')] = key;
        if (!index.allComicKeys.add(key)) ambiguous.add(key);
      }
    } else {
      final comics = db.selectOnly(db.comics)
        ..addColumns([db.comics.id, db.comics.sourcePath]);
      for (final row in await comics.get()) {
        final key = SyncKeys.comicSyncKey(row.read(db.comics.sourcePath)!);
        keyById[row.read(db.comics.id)!] = key;
        if (!index.allComicKeys.add(key)) ambiguous.add(key);
      }
    }
    final filter = digest == null
        ? ''
        : 'AND c.id IN (SELECT chapter_id FROM file_references WHERE file_hash=?)';
    final rows = await db
        .customSelect(
          '''
      SELECT id, comic_id, path, sort_key, revision, file_size
      FROM (${PublicChapterQuery.sql}) AS c
      WHERE revision LIKE 'sha256-file:%' AND NOT EXISTS (
        SELECT 1 FROM chapters other WHERE other.comic_id=c.comic_id AND other.id!=c.id
      ) $filter
    ''',
          variables: [
            if (digest != null) Variable.withString('sha256-file:$digest'),
          ],
        )
        .get();
    final duplicates = <String>{};
    for (final row in rows) {
      final path = row.read<String>('path');
      final name = SyncKeys.comicSyncKey(path);
      if (!ComicFileRules.isArchivePath(name)) continue;
      final digest = _fileRevision
          .firstMatch(row.read<String>('revision'))
          ?.group(1);
      if (digest == null) continue;
      final comicId = row.read<int>('comic_id');
      final key = keyById[comicId];
      if (key == null) continue;
      final identity = (
        comicId: comicId,
        chapterId: row.read<int>('id'),
        size: row.read<int>('file_size'),
        comicKey: key,
        chapterKey: row.read<String>('sort_key'),
        path: path,
        digest: digest,
      );
      if (index.byDigest.containsKey(digest) || ambiguous.contains(key)) {
        duplicates.add(digest);
      }
      index.byDigest[digest] = identity;
    }
    for (final digest in duplicates) {
      index.byDigest.remove(digest);
    }
    for (final identity in index.byDigest.values) {
      index.byComicKey[identity.comicKey] = identity;
    }
    return index;
  });
}
