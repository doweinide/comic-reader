import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../library/data/local/keys/library_storage_keys.dart';
import '../../library/data/services/comic_hash_service.dart';
import '../../library/domain/entities/bookmark_codec.dart';
import '../../reader/domain/entities/reader_config.dart';

class ExportedLibraryComic {
  const ExportedLibraryComic({required this.sourcePath, this.coverPath});

  final String sourcePath;
  final String? coverPath;
}

class ExportedLibraryChapter {
  const ExportedLibraryChapter({
    required this.path,
    required this.fileSize,
    required this.modifiedAt,
    required this.pageCount,
    required this.digest,
  });

  final String path;
  final int fileSize;
  final DateTime? modifiedAt;
  final int pageCount;
  final String digest;
}

const _readerConfigKey = 'reader_config';
const _comicConfigPrefix = 'reader_config_comic_';
const _pairingPrefix = 'reader_pairing_v1_';
const _catalogBatchSize = 256;
const _settingBatchSize = 16;
final _shelfScope = RegExp(
  r'^(?:all|ungrouped|favorites|folders|(?:collection|folder)_[1-9]\d*)$',
);

/// Copies typed catalog rows and known settings into the export database. File
/// references and content fingerprints come from the verified output files.
Future<void> copyManagedLibraryCatalog({
  required AppDatabase source,
  required AppDatabase destination,
  required Map<int, ExportedLibraryComic> comics,
  required Map<int, ExportedLibraryChapter> chapters,
  required Map<int, String> rootPaths,
}) => source.transaction(() {
  // Drift's active transaction is zone scoped. A target transaction shadows
  // the source transaction, so reads must use the zone that opened it.
  final sourceZone = Zone.current;
  return destination.transaction(() async {
    if ((await (destination.select(
      destination.comics,
    )..limit(1)).get()).isNotEmpty) {
      throw StateError('导出书库已有漫画索引');
    }
    for (final rootIds in _chunks(rootPaths.keys)) {
      final roots = await sourceZone.run(
        () => (source.select(
          source.libraryRoots,
        )..where((table) => table.id.isIn(rootIds))).get(),
      );
      _requireUnchanged(roots.length, rootIds.length);
      await destination.batch((batch) {
        batch.insertAll(destination.libraryRoots, [
          for (final row in roots) row.copyWith(path: rootPaths[row.id]!),
        ]);
      });
    }
    for (final comicIds in _chunks(comics.keys)) {
      final rows = await sourceZone.run(
        () => (source.select(
          source.comics,
        )..where((table) => table.id.isIn(comicIds))).get(),
      );
      _requireUnchanged(rows.length, comicIds.length);
      await destination.batch((batch) {
        batch.insertAll(destination.comics, [
          for (final row in rows)
            row.copyWith(
              sourcePath: comics[row.id]!.sourcePath,
              coverPath: Value(comics[row.id]!.coverPath),
              libraryRootId: Value(
                rootPaths.containsKey(row.libraryRootId)
                    ? row.libraryRootId
                    : null,
              ),
            ),
        ]);
      });
    }
    final chapterOwners = <int, int>{};
    for (final chapterIds in _chunks(chapters.keys)) {
      final rows = await sourceZone.run(
        () => (source.select(
          source.chapters,
        )..where((table) => table.id.isIn(chapterIds))).get(),
      );
      _requireUnchanged(rows.length, chapterIds.length);
      await destination.batch((batch) {
        for (final row in rows) {
          final exported = chapters[row.id]!;
          if (!comics.containsKey(row.comicId) ||
              !ComicHashService.isContentFingerprint(exported.digest)) {
            throw StateError('导出章节与书库索引不一致');
          }
          chapterOwners[row.id] = row.comicId;
          batch.insert(
            destination.chapters,
            row.copyWith(
              path: exported.path,
              fileSize: exported.fileSize,
              fileModifiedAt: Value(exported.modifiedAt),
              pageCount: exported.pageCount,
            ),
          );
          batch.insert(
            destination.fileReferences,
            FileReferencesCompanion.insert(
              chapterId: row.id,
              path: exported.path,
              fileSize: Value(exported.fileSize),
              modifiedAt: Value(exported.modifiedAt),
              fileHash: Value(exported.digest),
            ),
          );
          batch.insert(
            destination.appSettings,
            AppSettingsCompanion.insert(
              key: LibraryStorageKeys.chapterContentIdentity(row.id),
              value: jsonEncode({
                'path': exported.path,
                'digest': exported.digest,
              }),
            ),
          );
        }
      });
    }
    await _copyRelations(
      source,
      sourceZone,
      destination,
      comics.keys,
      chapterOwners,
    );
    await _copySettings(source, sourceZone, destination, comics, chapterOwners);
  });
});

void _requireUnchanged(int actual, int expected) {
  if (actual != expected) throw StateError('导出期间书库索引已变化，请重新导出');
}

Iterable<List<int>> _chunks(Iterable<int> ids) sync* {
  var chunk = <int>[];
  for (final id in ids) {
    chunk.add(id);
    if (chunk.length == _catalogBatchSize) {
      yield chunk;
      chunk = <int>[];
    }
  }
  if (chunk.isNotEmpty) yield chunk;
}

Future<void> _copyRelations(
  AppDatabase source,
  Zone sourceZone,
  AppDatabase destination,
  Iterable<int> comicIds,
  Map<int, int> chapterOwners,
) async {
  final tags = await sourceZone.run(() => source.select(source.tags).get());
  final collections = await sourceZone.run(
    () => source.select(source.collections).get(),
  );
  await destination.batch((batch) {
    batch.insertAll(destination.tags, tags);
    batch.insertAll(destination.collections, collections);
  });
  for (final ids in _chunks(comicIds)) {
    final (
      tagLinks,
      collectionLinks,
      progress,
      favoritePages,
    ) = await sourceZone.run(
      () async => (
        await (source.select(
          source.comicTags,
        )..where((table) => table.comicId.isIn(ids))).get(),
        await (source.select(
          source.collectionComics,
        )..where((table) => table.comicId.isIn(ids))).get(),
        await (source.select(
          source.readingProgresses,
        )..where((table) => table.comicId.isIn(ids))).get(),
        await (source.select(
          source.comicFavoritePages,
        )..where((table) => table.comicId.isIn(ids))).get(),
      ),
    );
    await destination.batch((batch) {
      batch.insertAll(destination.comicTags, tagLinks);
      batch.insertAll(destination.collectionComics, collectionLinks);
      batch.insertAll(destination.readingProgresses, [
        for (final row in progress)
          if (chapterOwners[row.chapterId] == row.comicId)
            row
          else
            row.copyWith(chapterId: const Value(null)),
      ]);
      batch.insertAll(destination.comicFavoritePages, [
        for (final row in favoritePages)
          if (row.chapterId == null ||
              chapterOwners[row.chapterId] == row.comicId)
            row,
      ]);
    });
  }
}

Future<void> _copySettings(
  AppDatabase source,
  Zone sourceZone,
  AppDatabase destination,
  Map<int, ExportedLibraryComic> comics,
  Map<int, int> chapterOwners,
) async {
  var after = '';
  while (true) {
    final rows = await sourceZone.run(
      () =>
          (source.select(source.appSettings)
                ..where((table) {
                  final key = table.key;
                  return key.isBiggerThanValue(after) &
                      (key.equals(_readerConfigKey) |
                          key.like('$_comicConfigPrefix%') |
                          key.like('$_pairingPrefix%') |
                          key.like('${LibraryStorageKeys.shelfOrderPrefix}%') |
                          key.like('${LibraryStorageKeys.bookmarkPrefix}%'));
                })
                ..orderBy([(table) => OrderingTerm.asc(table.key)])
                ..limit(_settingBatchSize))
              .get(),
    );
    if (rows.isEmpty) return;
    await destination.batch((batch) {
      for (final row in rows) {
        final value = _portableValue(row, comics, chapterOwners);
        if (value == null) continue;
        batch.insert(destination.appSettings, row.copyWith(value: value));
      }
    });
    after = rows.last.key;
  }
}

String? _portableValue(
  AppSettingRow row,
  Map<int, ExportedLibraryComic> comics,
  Map<int, int> chapterOwners,
) {
  final key = row.key;
  if (key.startsWith(LibraryStorageKeys.shelfOrderPrefix)) {
    final scope = key.substring(LibraryStorageKeys.shelfOrderPrefix.length);
    if (!_shelfScope.hasMatch(scope)) return null;
    final order = jsonDecode(row.value);
    if (order is! List) return null;
    return jsonEncode(
      {
        for (final id in order.whereType<int>())
          if (id > 0 && (scope == 'folders' || comics.containsKey(id))) id,
      }.toList(),
    );
  }
  if (LibraryStorageKeys.parseBookmark(key) case final location?) {
    if (chapterOwners[location.chapterId] != location.comicId) return null;
    final bookmark = BookmarkCodec.fromJson(
      jsonDecode(row.value) as Map<String, dynamic>,
      comicId: location.comicId,
      chapterId: location.chapterId,
      page: location.page,
    );
    if (bookmark.entryId != location.entryId) {
      throw const FormatException('书签标识与存储记录不一致');
    }
    return jsonEncode(BookmarkCodec.toJson(bookmark));
  }
  if (key == _readerConfigKey ||
      (key.startsWith(_comicConfigPrefix) &&
          comics.containsKey(
            int.tryParse(key.substring(_comicConfigPrefix.length)),
          ))) {
    return jsonEncode(
      ReaderConfig.fromJson(
        jsonDecode(row.value) as Map<String, dynamic>,
      ).toJson(),
    );
  }
  if (!key.startsWith(_pairingPrefix)) return null;
  final parts = key.substring(_pairingPrefix.length).split('_');
  if (parts.length != 2) return null;
  final comicId = int.tryParse(parts.first);
  final chapterId = int.tryParse(parts.last);
  if (comicId == null || chapterOwners[chapterId] != comicId) return null;
  final value = jsonDecode(row.value) as Map<String, dynamic>;
  final keys = (value['sourceKeys'] as List).whereType<String>().where((key) {
    final normalized = key.replaceAll('\\', '/');
    return normalized.isNotEmpty &&
        !normalized.startsWith('/') &&
        !normalized.contains(':') &&
        !normalized.split('/').contains('..');
  }).toList();
  return jsonEncode({'sourceKeys': keys});
}
