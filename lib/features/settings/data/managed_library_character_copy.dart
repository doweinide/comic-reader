import 'dart:async';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../files/data/services/file_system_service_impl.dart';
import '../../reader/data/services/reader_engine_impl.dart';
import '../../reader/domain/contracts/comic_source.dart';

typedef _ReadSource = Future<T> Function<T>(Future<T> Function());

/// Copies character albums for chapters already materialized at the destination.
/// Chapter IDs, comic IDs and privacy must agree across the two catalogs.
Future<void> copyManagedLibraryCharacters({
  required AppDatabase source,
  required AppDatabase destination,
  required Map<int, ({String digest, int pageCount})> chapters,
}) {
  if (chapters.isEmpty) return Future.value();

  final callerZone = Zone.current;
  return source.transaction(() {
    // Drift can resolve only one connection's transaction in a zone.
    final sourceZone = Zone.current;
    return callerZone.run(
      () => _copyAlbums(
        source,
        destination,
        chapters.keys,
        <T>(Future<T> Function() read) => sourceZone.run(read),
      ),
    );
  });
}

Future<void> _copyAlbums(
  AppDatabase source,
  AppDatabase destination,
  Iterable<int> chapterIds,
  _ReadSource readSource,
) async {
  final migrated = <ChapterRow>[];
  for (final ids in chapterIds.slices(400)) {
    final sourceChapters = source.chapters;
    final sourceBooks = source.comics;
    final indexedSource = await readSource(
      () =>
          (source.selectOnly(sourceChapters).join([
                  innerJoin(
                    sourceBooks,
                    sourceBooks.id.equalsExp(sourceChapters.comicId),
                    useColumns: false,
                  ),
                ])
                ..addColumns([
                  sourceChapters.id,
                  sourceChapters.comicId,
                  sourceBooks.isPrivate,
                ])
                ..where(sourceChapters.id.isIn(ids)))
              .get(),
    );
    final sourceOwners = {
      for (final row in indexedSource)
        row.read(sourceChapters.id)!: (
          row.read(sourceChapters.comicId)!,
          row.read(sourceBooks.isPrivate)!,
        ),
    };

    final targetChapters = destination.chapters;
    final targetBooks = destination.comics;
    final indexedTarget =
        await (destination.select(targetChapters).join([
                innerJoin(
                  targetBooks,
                  targetBooks.id.equalsExp(targetChapters.comicId),
                  useColumns: false,
                ),
              ])
              ..addColumns([targetBooks.isPrivate])
              ..where(targetChapters.id.isIn(ids)))
            .get();
    for (final row in indexedTarget) {
      final chapter = row.readTable(targetChapters);
      if (sourceOwners[chapter.id] ==
          (chapter.comicId, row.read(targetBooks.isPrivate)!)) {
        migrated.add(chapter);
      }
    }
  }
  if (migrated.isEmpty) return;

  await destination.transaction(() async {
    final groups = <int, int>{};
    for (final ids
        in migrated.map((entry) => entry.comicId).toSet().slices(400)) {
      final originals = await readSource(
        () => (source.select(
          source.characterGroups,
        )..where((row) => row.comicId.isIn(ids))).get(),
      );
      await destination.batch((batch) {
        batch.insertAll(destination.characterGroups, originals);
      });
      for (final group in originals) {
        groups[group.id] = group.comicId;
      }
    }

    final reader = ReaderEngineImpl(const FileSystemServiceImpl());
    for (final chapter in migrated) {
      await _copyChapterAlbum(
        source,
        destination,
        reader,
        chapter,
        groups,
        readSource,
      );
    }
  });
}

Future<void> _copyChapterAlbum(
  AppDatabase source,
  AppDatabase destination,
  ReaderEngineImpl reader,
  ChapterRow chapter,
  Map<int, int> groups,
  _ReadSource readSource,
) async {
  final analyzed = await readSource(
    () =>
        (source.select(source.characterAnalyzedPages)..where(
              (row) =>
                  row.chapterId.equals(chapter.id) &
                  row.comicId.equals(chapter.comicId),
            ))
            .get(),
  );
  final appearances = source.characterAppearances;
  // Read keys first so an album with many faces cannot load every crop at once.
  final detectedKeys = await readSource(
    () =>
        (source.selectOnly(appearances, distinct: true)
              ..addColumns([appearances.sourceKey])
              ..where(
                appearances.chapterId.equals(chapter.id) &
                    appearances.comicId.equals(chapter.comicId),
              ))
            .map((row) => row.read(appearances.sourceKey)!)
            .get(),
  );
  final checkpoints = {for (final row in analyzed) row.sourceKey: row};
  final sourceKeys = {...checkpoints.keys, ...detectedKeys};
  if (sourceKeys.isEmpty) return;

  final content = reader.sourceFor(chapter.path);
  try {
    final pages = <String, PageEntry>{};
    final duplicateKeys = <String>{};
    for (final page in await content.getPages(chapter.path)) {
      if (pages.containsKey(page.sourceKey)) duplicateKeys.add(page.sourceKey);
      pages[page.sourceKey] = page;
    }
    for (final key in sourceKeys) {
      final page = pages[key];
      if (page == null || duplicateKeys.contains(key)) continue;
      final bytes = await content.readPage(chapter.path, page.index);
      final revision = await _revision(bytes);
      final checkpoint = checkpoints[key];
      if (checkpoint != null && checkpoint.sourceRevision == revision) {
        await destination
            .into(destination.characterAnalyzedPages)
            .insert(checkpoint.copyWith(page: page.index));
      }
      final valid = await readSource(
        () =>
            (source.select(appearances)..where(
                  (row) =>
                      row.chapterId.equals(chapter.id) &
                      row.comicId.equals(chapter.comicId) &
                      row.sourceKey.equals(key) &
                      row.sourceRevision.equals(revision),
                ))
                .get(),
      );
      if (valid.isEmpty) continue;
      await destination.batch((batch) {
        batch.insertAll(destination.characterAppearances, [
          for (final row in valid)
            row.copyWith(
              page: page.index,
              groupId: Value(
                groups[row.groupId] == chapter.comicId ? row.groupId : null,
              ),
            ),
        ]);
      });
    }
  } finally {
    await content.dispose();
  }
}

Future<String> _revision(Uint8List bytes) =>
    Isolate.run(() => sha256.convert(bytes).toString());

extension<T> on Iterable<T> {
  Iterable<List<T>> slices(int size) sync* {
    var batch = <T>[];
    for (final value in this) {
      batch.add(value);
      if (batch.length == size) {
        yield batch;
        batch = [];
      }
    }
    if (batch.isNotEmpty) yield batch;
  }
}
