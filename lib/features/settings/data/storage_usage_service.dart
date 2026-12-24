import 'dart:io';

import '../../../core/database/app_database.dart';
import '../../../platform/app_storage_locations.dart';
import '../../files/domain/contracts/file_system_service.dart';
import '../../library/data/services/managed_library_location.dart'
    show managedLibraryMigratedContentDirectoryName;
import '../../library/domain/directory_move.dart';
import '../domain/storage_usage.dart';
import 'storage_comic_usage.dart';
import 'storage_database_usage.dart';

Future<StorageUsage> readStorageUsage({
  required AppDatabase database,
  required FileSystemService fileSystem,
  required Directory appSupport,
  required AppStorageLocations locations,
  required bool Function() isCancelled,
}) async {
  if (isCancelled()) return StorageUsage(bytesByCategory: const {});
  final databaseUsage = await readStorageDatabaseUsage(database);
  final files = _StorageFiles(
    isCancelled: isCancelled,
    bytes: {
      StorageCategory.libraryIndex: databaseUsage.libraryIndexBytes,
      StorageCategory.pageColorIndex: databaseUsage.pageColorIndexBytes,
      StorageCategory.bookmarks: databaseUsage.bookmarkBytes,
      StorageCategory.readingData: databaseUsage.readingDataBytes,
      StorageCategory.characters: databaseUsage.characterBytes,
      StorageCategory.syncData: databaseUsage.syncDataBytes,
      StorageCategory.cache: databaseUsage.cacheBytes,
      StorageCategory.settings: databaseUsage.settingsBytes,
      StorageCategory.other: databaseUsage.otherBytes,
    },
    incomplete: {
      if (databaseUsage.hasUnreadableFiles) StorageCategory.other,
      if (locations.cacheLocationUnavailable) StorageCategory.cache,
      if (locations.preferenceLocationUnavailable) StorageCategory.settings,
    },
  );

  final preferenceFiles = <File>[
    for (final file in locations.preferenceFiles) await _canonicalFile(file),
  ];
  final databasePaths = <String>{
    for (final path in databaseUsage.filePaths)
      (await _canonicalFile(File(path))).path,
  };
  files.excludedFiles.addAll(databasePaths);
  files.excludedFiles.addAll(preferenceFiles.map((file) => file.path));

  final support = await _canonicalDirectory(appSupport);
  final caches = await Future.wait(
    locations.cacheDirectories.map(_canonicalDirectory),
  );
  final preferenceDirectories = await Future.wait(
    locations.preferenceDirectories.map(_canonicalDirectory),
  );
  await files.scanDirectory(support);
  for (final directory in caches) {
    await files.scanDirectory(
      directory,
      category: StorageCategory.cache,
      optional: true,
    );
  }
  for (final directory in preferenceDirectories) {
    await files.scanDirectory(
      directory,
      category: StorageCategory.settings,
      optional: true,
    );
  }
  for (final file in preferenceFiles) {
    if (!databasePaths.contains(file.path)) {
      await files.addFile(file, StorageCategory.settings, optional: true);
    }
  }

  if (!isCancelled()) {
    final comics = await readStorageComicUsage(
      database,
      fileSystem,
      excludedDirectories: [
        support.path,
        ...caches.map((directory) => directory.path),
        ...preferenceDirectories.map((directory) => directory.path),
      ],
      excludedFiles: files.excludedFiles,
      isCancelled: isCancelled,
    );
    files.add(StorageCategory.localComics, comics.bytes);
    if (comics.incomplete) files.incomplete.add(StorageCategory.localComics);
  }

  return StorageUsage(
    bytesByCategory: files.bytes,
    incompleteCategories: files.incomplete,
    databaseBreakdownEstimated: databaseUsage.isEstimated,
  );
}

class _StorageFiles {
  _StorageFiles({
    required this.isCancelled,
    required this.bytes,
    required this.incomplete,
  });

  final bool Function() isCancelled;
  final Map<StorageCategory, int> bytes;
  final Set<StorageCategory> incomplete;
  final Set<String> excludedFiles = {};
  final Set<String> visitedDirectories = {};

  void add(StorageCategory category, int size) {
    bytes.update(category, (total) => total + size, ifAbsent: () => size);
  }

  Future<void> scanDirectory(
    Directory directory, {
    StorageCategory? category,
    bool optional = false,
    bool syncIncoming = false,
  }) async {
    if (isCancelled() || !visitedDirectories.add(directory.path)) return;

    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (isCancelled()) return;
        final name = _baseName(entity.path);
        final entryCategory = category ?? _supportCategory(name);
        if (entity is Directory) {
          await scanDirectory(
            entity,
            category: entryCategory,
            syncIncoming:
                syncIncoming || (category == null && name == 'sync_incoming'),
          );
        } else if (entity is File && !excludedFiles.contains(entity.path)) {
          final pendingTransfer =
              syncIncoming &&
              (name.endsWith('.part') || name.endsWith('.copy'));
          await addFile(
            entity,
            pendingTransfer ? StorageCategory.syncData : entryCategory,
          );
        }
      }
    } on FileSystemException catch (error) {
      if (optional && error is PathNotFoundException) return;
      if (category == null) {
        incomplete.addAll(const [
          StorageCategory.localComics,
          StorageCategory.bookmarks,
          StorageCategory.characters,
          StorageCategory.backups,
          StorageCategory.syncData,
          StorageCategory.cache,
          StorageCategory.settings,
          StorageCategory.other,
        ]);
      } else {
        incomplete.add(category);
        if (syncIncoming) incomplete.add(StorageCategory.syncData);
      }
    }
  }

  Future<void> addFile(
    File file,
    StorageCategory category, {
    bool optional = false,
  }) async {
    if (isCancelled()) return;
    try {
      if (optional && await FileSystemEntity.isLink(file.path)) return;
      add(category, await file.length());
    } on FileSystemException catch (error) {
      if (!optional || error is! PathNotFoundException) {
        incomplete.add(category);
      }
    }
  }
}

StorageCategory _supportCategory(String name) => switch (name) {
  'imports' ||
  managedLibraryMigratedContentDirectoryName ||
  'sync_incoming' ||
  LibraryDirectoryNames.totalFolderName ||
  LibraryDirectoryNames.privacyFolderName => StorageCategory.localComics,
  'backups' => StorageCategory.backups,
  'character_models' => StorageCategory.characters,
  'bookmark_palette_v1.cache' ||
  'bookmark_palette_v1.cache.tmp' => StorageCategory.bookmarks,
  'thumbnails' || 'reader_page_cache_v1' || 'shares' => StorageCategory.cache,
  'shared_preferences.json' => StorageCategory.settings,
  _ when name.endsWith('.secure') => StorageCategory.settings,
  _ => StorageCategory.other,
};

String _baseName(String path) {
  return path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);
}

Future<Directory> _canonicalDirectory(Directory directory) async {
  final absolute = Directory(directory.absolute.uri.toFilePath());
  try {
    return Directory(await absolute.resolveSymbolicLinks());
  } on FileSystemException {
    return absolute;
  }
}

Future<File> _canonicalFile(File file) async {
  final parent = await _canonicalDirectory(file.parent);
  return File.fromUri(
    parent.uri.resolveUri(Uri(pathSegments: [file.uri.pathSegments.last])),
  );
}
