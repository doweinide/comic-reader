import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../files/domain/contracts/file_system_service.dart';
import '../../files/domain/entities/file_entry.dart';
import '../../files/domain/utils/comic_file_rules.dart';
import '../../sync/data/local/keys/sync_storage_keys.dart';

/// Reads current file sizes without opening archives or materializing SAF files.
Future<({int bytes, bool incomplete})> readStorageComicUsage(
  AppDatabase database,
  FileSystemService fileSystem, {
  required List<String> excludedDirectories,
  Set<String> excludedFiles = const {},
  required bool Function() isCancelled,
}) async {
  if (isCancelled()) return (bytes: 0, incomplete: true);
  final directoryPrefixes = [
    for (final directory in excludedDirectories)
      Uri.directory(await _canonicalPath(directory)).path,
  ];
  final fileExclusions = {
    for (final file in excludedFiles) await _canonicalPath(file),
  };

  bool isExcluded(String path) =>
      fileExclusions.contains(path) ||
      directoryPrefixes.any(Uri.directory(path).path.startsWith);

  final chapters = await database
      .customSelect(
        '''SELECT chapters.path, origin.value AS original_source
       FROM chapters
       LEFT JOIN app_settings AS origin ON origin.key = ? || chapters.id''',
        variables: [Variable.withString(SyncStorageKeys.chapterOriginPrefix)],
      )
      .get();
  final visitedChapters = <String>{};
  final countedFiles = <String>{};
  final unavailableChapters = <String>{};
  final unavailableFiles = <String>{};
  var bytes = 0;
  var invalidOrigin = false;

  void count(FileEntry entry, String identity) {
    if (countedFiles.contains(identity)) return;
    if (entry.size <= 0) {
      // A document provider can omit COLUMN_SIZE, reported as 0 by SAF.
      unavailableFiles.add(identity);
      return;
    }
    unavailableFiles.remove(identity);
    countedFiles.add(identity);
    bytes += entry.size;
  }

  Future<void> readSource(String path, String identity, bool isSaf) async {
    if (isCancelled() || visitedChapters.contains(identity)) return;
    try {
      final chapter = await fileSystem.stat(path);
      if (chapter == null) {
        unavailableChapters.add(identity);
        return;
      }
      if (isCancelled()) return;
      if (chapter.type == FileEntryType.directory) {
        final pages = await fileSystem.listDirectory(path);
        final parent = isSaf ? null : Uri.directory(identity);
        for (final page in pages) {
          if (isCancelled()) break;
          if (ComicFileRules.isIgnoredEntry(page.name) ||
              !ComicFileRules.isImageEntry(page)) {
            continue;
          }
          if (parent == null) {
            count(page, _documentIdentity(page.path));
            continue;
          }
          final pagePath = parent.resolveUri(Uri(path: page.name)).toFilePath();
          if (isExcluded(pagePath)) continue;
          if (page.size == 0) {
            // The filesystem listing doesn't follow links. Resolve just this
            // file so linked pages and their targets can share one identity.
            final targetPath = await _canonicalPath(page.path);
            if (targetPath != pagePath) {
              if (isExcluded(targetPath) || countedFiles.contains(targetPath)) {
                continue;
              }
              try {
                final target = await fileSystem.stat(page.path);
                count(target ?? page, targetPath);
              } on Exception {
                unavailableFiles.add(targetPath);
              }
              continue;
            }
          }
          count(page, pagePath);
        }
      } else if (ComicFileRules.isArchiveEntry(chapter)) {
        count(chapter, identity);
      } else {
        unavailableChapters.add(identity);
        return;
      }
      unavailableChapters.remove(identity);
      visitedChapters.add(identity);
    } on Exception {
      // An unavailable source still has an index. Keep the other sources in
      // the aggregate and leave metadata errors local to this calculation.
      unavailableChapters.add(identity);
    }
  }

  for (final chapter in chapters) {
    if (isCancelled()) break;
    var path = chapter.read<String>('path');
    var isSaf = path.startsWith('content://');
    var identity = isSaf ? _documentIdentity(path) : await _canonicalPath(path);
    if (!isSaf && isExcluded(identity)) {
      // File sync can point the chapter at an app-owned copy while keeping its
      // original source. The copy is counted by the app directory inventory.
      final rawOrigin = chapter.readNullable<String>('original_source');
      if (rawOrigin == null) continue;
      try {
        final origin = jsonDecode(rawOrigin);
        if (origin case {
          'path': final String original,
        } when original.isNotEmpty) {
          path = original;
        } else {
          invalidOrigin = true;
          continue;
        }
      } on FormatException {
        invalidOrigin = true;
        continue;
      }
      isSaf = path.startsWith('content://');
      identity = isSaf ? _documentIdentity(path) : await _canonicalPath(path);
      if (!isSaf && isExcluded(identity)) continue;
    }
    await readSource(path, identity, isSaf);
  }

  return (
    bytes: bytes,
    incomplete:
        isCancelled() ||
        invalidOrigin ||
        unavailableChapters.isNotEmpty ||
        unavailableFiles.isNotEmpty,
  );
}

Future<String> _canonicalPath(String path) async {
  final file = File(path);
  try {
    return File(await file.resolveSymbolicLinks()).absolute.path;
  } on FileSystemException {
    return file.absolute.uri.normalizePath().toFilePath();
  }
}

String _documentIdentity(String path) {
  final uri = Uri.tryParse(path);
  if (uri == null) return path;
  // Overlapping tree grants can address the same document through different
  // URIs. Keep the original URI for I/O and use the document ID for counting.
  final id = switch (uri.pathSegments) {
    ['tree', _, 'document', final id] => id,
    ['tree' || 'document', final id] => id,
    _ => null,
  };
  return id == null
      ? path
      : 'content://${uri.authority}/document/${Uri.encodeComponent(id)}';
}
