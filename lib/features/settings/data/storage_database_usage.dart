import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../library/data/local/keys/library_storage_keys.dart';
import '../../sync/data/local/keys/sync_storage_keys.dart';

typedef StorageDatabaseUsage = ({
  int libraryIndexBytes,
  int pageColorIndexBytes,
  int bookmarkBytes,
  int readingDataBytes,
  int characterBytes,
  int syncDataBytes,
  int cacheBytes,
  int settingsBytes,
  int otherBytes,
  Set<String> filePaths,
  bool isEstimated,
  bool hasUnreadableFiles,
});

enum _Bucket {
  libraryIndex,
  pageColorIndex,
  bookmarks,
  readingData,
  characters,
  syncData,
  cache,
  settings,
  other,
}

/// Looks up allocated B-tree pages and attributes key/value payloads in the
/// shared settings table. Its remaining pages, SQLite overhead and sidecar
/// files are accounted for once in the total.
Future<StorageDatabaseUsage> readStorageDatabaseUsage(
  AppDatabase db,
) => db.transaction(() async {
  final info = await db.customSelect('''
SELECT (SELECT file FROM pragma_database_list WHERE name = 'main') AS path,
       (SELECT page_count FROM pragma_page_count('main')) *
       (SELECT page_size FROM pragma_page_size('main')) AS logical_bytes,
       sqlite_compileoption_used('ENABLE_DBSTAT_VTAB') AS has_dbstat,
       EXISTS(SELECT 1 FROM pragma_function_list
              WHERE name = 'octet_length' AND builtin = 1) AS has_octet_length
''').getSingle();

  final path = info.read<String>('path');
  final filePaths = Set<String>.unmodifiable({
    if (path.isNotEmpty) ...[path, '$path-wal', '$path-shm', '$path-journal'],
  });
  final buckets = List<int>.filled(_Bucket.values.length, 0);
  int size(_Bucket bucket) => buckets[bucket.index];

  var isEstimated = false;
  var hasUnreadableFiles = false;
  if (path.isNotEmpty) {
    final hasDbstat = info.read<int>('has_dbstat') == 1;
    if (hasDbstat) {
      final trees = await db.customSelect('''
SELECT stat.name, COALESCE(schema.tbl_name, stat.name) AS owner,
       stat.pgsize AS bytes
FROM dbstat('main', 1) AS stat
LEFT JOIN main.sqlite_schema AS schema ON schema.name = stat.name
''').get();
      for (final tree in trees) {
        final bucket = _treeBucket(
          tree.read<String>('name'),
          tree.read<String>('owner'),
        );
        if (bucket != _Bucket.other) {
          buckets[bucket.index] += tree.read<int>('bytes');
        }
      }
    }
    final sharedSizes = await _readSharedSizes(
      db,
      hasOctetLength: info.read<int>('has_octet_length') == 1,
    );
    for (final row in sharedSizes) {
      buckets[row.read<int>('bucket')] += row.read<int>('bytes');
    }
    isEstimated = !hasDbstat || sharedSizes.isNotEmpty;

    final lengths = await Future.wait([
      for (final file in filePaths)
        _lengthIfReadable(file, optional: file != path),
    ]);
    final measuredBytes = lengths.whereType<int>().fold(0, (a, b) => a + b);
    final logicalBytes = info.read<int>('logical_bytes');
    // A live WAL can carry pages that have not reached the main file.
    // Keep the captured allocation if a file cannot be measured.
    hasUnreadableFiles = lengths.contains(null) || measuredBytes < logicalBytes;
    final totalBytes = math.max(measuredBytes, logicalBytes);
    buckets[_Bucket.other.index] =
        totalBytes - buckets.fold(0, (a, b) => a + b);
  }

  return (
    libraryIndexBytes: size(_Bucket.libraryIndex),
    pageColorIndexBytes: size(_Bucket.pageColorIndex),
    bookmarkBytes: size(_Bucket.bookmarks),
    readingDataBytes: size(_Bucket.readingData),
    characterBytes: size(_Bucket.characters),
    syncDataBytes: size(_Bucket.syncData),
    cacheBytes: size(_Bucket.cache),
    settingsBytes: size(_Bucket.settings),
    otherBytes: size(_Bucket.other),
    filePaths: filePaths,
    isEstimated: isEstimated,
    hasUnreadableFiles: hasUnreadableFiles,
  );
});

_Bucket _treeBucket(String name, String owner) {
  if (name == 'idx_file_refs_color_hash' || owner.startsWith('page_color_')) {
    return _Bucket.pageColorIndex;
  }
  if (owner.startsWith('page_ocr_')) return _Bucket.libraryIndex;
  return switch (owner) {
    'library_roots' ||
    'comics' ||
    'chapters' ||
    'file_references' => _Bucket.libraryIndex,
    'comic_favorite_pages' => _Bucket.bookmarks,
    'reading_progress' ||
    'tags' ||
    'comic_tags' ||
    'collections' ||
    'collection_comics' => _Bucket.readingData,
    'character_groups' ||
    'character_appearances' ||
    'character_analyzed_pages' => _Bucket.characters,
    'devices' ||
    'sync_events' ||
    'sync_cursors' ||
    'sync_conflicts' ||
    'transfer_tasks' => _Bucket.syncData,
    _ => _Bucket.other,
  };
}

const _sharedSettingsPrefixes = {
  LibraryStorageKeys.bookmarkPrefix: _Bucket.bookmarks,
  LibraryStorageKeys.chapterContentIdentityPrefix: _Bucket.libraryIndex,
  LibraryStorageKeys.missingComicSourcePrefix: _Bucket.libraryIndex,
  LibraryStorageKeys.missingChapterSourcePrefix: _Bucket.libraryIndex,
  'library_cover_content_': _Bucket.libraryIndex,
  'reader_pairing_v1_': _Bucket.readingData,
  'reader_crop_v1_': _Bucket.cache,
  SyncStorageKeys.eventPagePrefix: _Bucket.syncData,
  SyncStorageKeys.chapterOriginPrefix: _Bucket.syncData,
};

Future<List<QueryRow>> _readSharedSizes(
  AppDatabase db, {
  required bool hasOctetLength,
}) => db
    .customSelect(
      '''
SELECT CASE
         ${[for (final _ in _sharedSettingsPrefixes.keys) 'WHEN key GLOB ? THEN ?'].join('\n         ')}
         ELSE ${_Bucket.settings.index}
       END AS bucket,
       SUM(${hasOctetLength ? 'octet_length(key) + octet_length(value)' : 'length(CAST(key AS BLOB)) + length(CAST(value AS BLOB))'}) AS bytes
FROM app_settings GROUP BY bucket
''',
      variables: [
        for (final entry in _sharedSettingsPrefixes.entries) ...[
          Variable<String>('${entry.key}*'),
          Variable<int>(entry.value.index),
        ],
      ],
    )
    .get();

Future<int?> _lengthIfReadable(String path, {required bool optional}) async {
  try {
    return await File(path).length();
  } on PathNotFoundException {
    return optional ? 0 : null;
  } on FileSystemException {
    return null;
  }
}
