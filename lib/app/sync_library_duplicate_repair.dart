import 'dart:math' show min;

import 'package:drift/drift.dart' show Variable;

import '../features/files/domain/utils/comic_file_rules.dart';
import '../core/database/app_database.dart';
import '../features/files/domain/contracts/file_system_service.dart';
import '../features/files/domain/entities/file_entry.dart';
import '../features/library/data/services/alternate_comic_sources.dart';
import '../features/library/data/services/comic_hash_service.dart';
import '../features/library/data/services/synced_comic_duplicate_repair.dart';
import '../features/library/domain/contracts/library_index_identity.dart';
import '../features/sync/data/local/keys/sync_storage_keys.dart';
import '../features/sync/domain/sync_keys.dart';
import '../features/sync/metadata/data/sync_event_local_data_source.dart';

typedef _Book = ({
  ComicRow comic,
  List<IndexedChapter> chapters,
  bool imported,
  bool incoming,
});

/// Keep all physical copies. The cached ordered chapter revisions identify
/// potential duplicates. Read both sources before combining local user data.
Future<int> repairSyncLibrary({
  required AppDatabase db,
  required FileSystemService fs,
  required String importsDirectory,
  required String incomingDirectory,
  required Future<void> Function(String comicKey) restoreAnnotations,
  int? registeredComicId,
}) async {
  Future<void> rebind(
    ComicRow copy,
    ComicRow keep,
    Map<String, String> chapters,
  ) async {
    final from = SyncKeys.comicSyncKey(copy.sourcePath);
    final to = SyncKeys.comicSyncKey(keep.sourcePath);
    if (from != to || chapters.entries.any((e) => e.key != e.value)) {
      await SyncEventLocalDataSource(db).rebindComicEvents(from, to, chapters);
    }
    // Events received while this key named two rows were saved for replay.
    await restoreAnnotations(to);
  }

  var repaired = registeredComicId == null
      ? await repairSyncedComicDuplicates(
          db,
          incomingDirectory,
          comicKey: SyncKeys.comicSyncKey,
          chapterOriginKey: SyncStorageKeys.chapterOrigin,
          pendingPrivacyKey: SyncStorageKeys.privacyPending,
          onMerged: rebind,
        )
      : 0;
  final hashes = ComicHashService(db, fileSystem: fs);
  String normalized(String path) => path.replaceAll('\\', '/');
  final importsRoot = normalized(importsDirectory);
  final incomingRoot = normalized(incomingDirectory);
  final List<int> candidateIds;
  if (registeredComicId != null) {
    final comic = await db.comicDao.getById(registeredComicId);
    if (comic == null || comic.isPrivate) return 0;
    final chapters = await db.chapterDao.getByComic(comic.id);
    if (chapters.isEmpty) return 0;
    final first = chapters.first;
    final fingerprint = await hashes.savedFingerprint(first.id, first.path);
    if (fingerprint == null) return 0;
    final matches = await db
        .customSelect(
          '''
SELECT DISTINCT c.comic_id FROM file_references r JOIN chapters c ON c.id=r.chapter_id
WHERE r.path=c.path AND r.file_hash=?''',
          variables: [Variable.withString(fingerprint)],
        )
        .get();
    candidateIds = [for (final row in matches) row.read<int>('comic_id')];
  } else {
    // The (file_hash, chapter_id) index covers this first pass. A normal
    // startup with no repeated chapters never loads the full book catalog,
    // per-chapter settings, or any comic file contents.
    final matches = await db.customSelect('''
WITH repeated AS (
  SELECT file_hash FROM file_references
  WHERE file_hash >= 'sha256-' AND file_hash < 'sha256.'
  GROUP BY file_hash HAVING MIN(chapter_id) <> MAX(chapter_id)
)
SELECT DISTINCT c.comic_id FROM repeated
JOIN file_references r ON r.file_hash=repeated.file_hash
JOIN chapters c ON c.id=r.chapter_id AND r.path=c.path
''').get();
    candidateIds = [for (final row in matches) row.read<int>('comic_id')];
  }
  if (candidateIds.length < 2) return repaired;
  final comics = await db.comicDao.getAll();
  final index = <int, List<IndexedChapter>>{};
  for (var offset = 0; offset < candidateIds.length; offset += 400) {
    final batch = candidateIds.sublist(
      offset,
      min(offset + 400, candidateIds.length),
    );
    index.addAll(await hashes.readChapterIndex(comicIds: batch));
  }
  final candidates = <String, List<_Book>>{};
  for (final comic in comics) {
    final chapters = index[comic.id];
    if (comic.isPrivate ||
        chapters == null ||
        chapters.isEmpty ||
        chapters.any((entry) => entry.fingerprint == null) ||
        chapters.map((entry) => entry.chapter.sortKey).toSet().length !=
            chapters.length) {
      continue;
    }
    final source = normalized(comic.sourcePath);
    final incoming = source.startsWith('$incomingRoot/');
    final imported = source.startsWith('$importsRoot/');
    final first = chapters.first;
    if (incoming || imported) {
      if (chapters.length != 1 ||
          !first.fingerprint!.startsWith('sha256-file:')) {
        continue;
      }
      final name = SyncKeys.comicSyncKey(first.chapter.path);
      if (!ComicFileRules.isArchivePath(name)) continue;
      final digest = first.fingerprint!.substring('sha256-file:'.length);
      if (imported &&
          (source !=
                  '$importsRoot/$digest/$digest.${ComicFileRules.managedArchiveExtension(name)}' ||
              comic.sourcePath != first.chapter.path)) {
        continue;
      }
      if (incoming &&
          (source.substring(incomingRoot.length + 1).contains('/') ||
              !normalized(first.chapter.path).startsWith('$source/'))) {
        continue;
      }
    }
    final signature = chapters.map((entry) => entry.fingerprint!).join('|');
    candidates.putIfAbsent(signature, () => []).add((
      comic: comic,
      chapters: chapters,
      imported: imported,
      incoming: incoming,
    ));
  }
  for (final books in candidates.values) {
    if (books.length < 2) continue;
    books.sort((a, b) => a.comic.id.compareTo(b.comic.id));
    final originals = books.where((b) => !b.incoming && !b.imported);
    final imports = books.where((b) => b.imported);
    final namedReceipts = books.where(
      (b) =>
          b.incoming &&
          SyncKeys.comicSyncKey(b.comic.sourcePath) !=
              "${b.chapters.single.fingerprint!.substring('sha256-file:'.length)}.${ComicFileRules.managedArchiveExtension(b.chapters.single.chapter.path)}",
    );
    final keep =
        originals.firstOrNull ??
        imports.firstOrNull ??
        namedReceipts.singleOrNull;
    if (keep == null) continue;
    final keys = books
        .map((b) => SyncKeys.comicSyncKey(b.comic.sourcePath))
        .toSet();
    final ids = books.map((b) => b.comic.id).toSet();
    bool ambiguous(ComicRow comic) =>
        keys.contains(SyncKeys.comicSyncKey(comic.sourcePath)) &&
        (!ids.contains(comic.id) || comic.isPrivate);
    if (comics.any(ambiguous)) continue;

    final checked = <String, FileEntry>{};
    Future<bool> liveContentsMatch(_Book book) async {
      for (final entry in book.chapters) {
        final stat = await fs.stat(entry.chapter.path);
        if (stat == null ||
            await hashes.fingerprintPath(entry.chapter.path) !=
                entry.fingerprint) {
          return false;
        }
        checked[entry.chapter.path] = stat;
      }
      return true;
    }

    final copies = books
        .where(
          (copy) =>
              copy.comic.id != keep.comic.id &&
              (copy.incoming ||
                  copy.imported ||
                  keep.comic.libraryRootId == null ||
                  copy.comic.libraryRootId != keep.comic.libraryRootId),
        )
        .toList();
    if (copies.isEmpty || !await liveContentsMatch(keep)) continue;
    for (final copy in copies) {
      if (!await liveContentsMatch(copy)) continue;
      final merged = await db.transaction(() async {
        if ((await db.comicDao.getAll()).any(ambiguous)) return false;
        for (final book in [copy, keep]) {
          final key = SyncKeys.comicSyncKey(book.comic.sourcePath);
          if (book.incoming) {
            final remaining = await db
                .customSelect(
                  'SELECT 1 FROM transfer_tasks WHERE comic_sync_key=? AND chapter_sort_key!=? LIMIT 1',
                  variables: [
                    Variable.withString(key),
                    Variable.withString(book.chapters.single.chapter.sortKey),
                  ],
                )
                .getSingleOrNull();
            if (remaining != null) return false;
          }
          final current = await db.comicDao.getById(book.comic.id);
          if (current?.sourcePath != book.comic.sourcePath) return false;
          final indexed = (await hashes.readChapterIndex(
            comicId: book.comic.id,
          ))[book.comic.id];
          if (indexed == null || indexed.length != book.chapters.length) {
            return false;
          }
          for (var i = 0; i < indexed.length; i++) {
            final before = book.chapters[i], after = indexed[i];
            final stat = await fs.stat(before.chapter.path);
            final verified = checked[before.chapter.path]!;
            if (stat == null ||
                stat.size != verified.size ||
                stat.modifiedAt != verified.modifiedAt) {
              return false;
            }
            if (before.chapter.id != after.chapter.id ||
                before.chapter.path != after.chapter.path ||
                before.chapter.sortKey != after.chapter.sortKey ||
                before.fingerprint != after.fingerprint) {
              return false;
            }
          }
        }
        final mapping = {
          for (var i = 0; i < copy.chapters.length; i++)
            copy.chapters[i].chapter.id: keep.chapters[i].chapter.id,
        };
        return mergeVerifiedComicDuplicate(
          db,
          chapterOriginKey: SyncStorageKeys.chapterOrigin,
          pendingPrivacyKey: SyncStorageKeys.privacyPending,
          keepId: keep.comic.id,
          duplicateId: copy.comic.id,
          chapterIds: mapping,
          afterMerge: () async {
            if (!copy.imported &&
                !copy.incoming &&
                copy.comic.libraryRootId != null) {
              await saveAlternateComicSource(
                db,
                keep.comic.id,
                rootId: copy.comic.libraryRootId!,
                sourcePath: copy.comic.sourcePath,
                coverPath: copy.comic.coverPath,
                chapterSortKeys: {
                  for (var i = 0; i < copy.chapters.length; i++)
                    keep.chapters[i].chapter.id:
                        copy.chapters[i].chapter.sortKey,
                },
                chapterPaths: {
                  for (var i = 0; i < copy.chapters.length; i++)
                    keep.chapters[i].chapter.id: copy.chapters[i].chapter.path,
                },
              );
            }
            await rebind(copy.comic, keep.comic, {
              for (var i = 0; i < copy.chapters.length; i++)
                copy.chapters[i].chapter.sortKey:
                    keep.chapters[i].chapter.sortKey,
            });
          },
        );
      });
      if (merged) repaired++;
    }
  }
  return repaired;
}
