import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/utils/uuid.dart';
import '../../../sync/data/local/keys/sync_storage_keys.dart';
import '../../domain/managed_library_folder_name.dart';
import '../local/keys/library_storage_keys.dart';
import 'alternate_comic_sources.dart';

const managedLibraryDatabaseName = '.comic-library.sqlite';
const managedLibraryMigrationManifestName = '.comic-library-migration.json';
const managedLibraryMigratedContentDirectoryName = 'migration';
const managedLibraryActivePathKey = 'managed_library_active_path';
const _libraryIdKey = 'managed_library_id';
const _libraryRootKey = 'managed_library_root';

/// Identifies the same library on either side of an interrupted folder rename.
class ManagedLibraryRename {
  ManagedLibraryRename({
    required this.sourcePath,
    required String name,
    required this.libraryId,
    this.previousName,
  }) : name = name.trim() {
    final error = validateManagedLibraryFolderName(this.name);
    if (error != null) throw FormatException(error);

    final source = Directory(sourcePath);
    if (!source.isAbsolute ||
        source.path == source.parent.path ||
        sourcePath.contains('\x00') ||
        libraryId.trim().isEmpty) {
      throw const FormatException('原书库目录无效');
    }
  }

  final String sourcePath;
  final String name;
  final String libraryId;
  final String? previousName;

  String get destinationPath => _child(Directory(sourcePath).parent, name);

  String toJson() => jsonEncode({
    'sourcePath': sourcePath,
    'name': name,
    'libraryId': libraryId,
    if (previousName != null) 'previousName': previousName,
  });

  static ManagedLibraryRename? tryParse(String? value) {
    if (value == null) return null;
    try {
      final decoded = jsonDecode(value);
      if (decoded case {
        'sourcePath': final String sourcePath,
        'name': final String name,
        'libraryId': final String libraryId,
      }) {
        final Object? previousName = decoded['previousName'];
        if (previousName != null && previousName is! String) return null;
        return ManagedLibraryRename(
          sourcePath: sourcePath,
          name: name,
          libraryId: libraryId,
          previousName: previousName as String?,
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

Future<Directory> prepareManagedLibraryLocation(
  String path,
  Directory builtIn, {
  required bool allowCreate,
}) async {
  final directory = Directory(await Directory(path).resolveSymbolicLinks());
  final builtInPath = await builtIn.resolveSymbolicLinks();
  if (managedPathContains(directory.path, builtInPath) ||
      managedPathContains(builtInPath, directory.path) ||
      await isWithinManagedLibrary(directory.parent.path, builtIn)) {
    throw const FormatException('请选择独立的书库文件夹');
  }

  final markers = [
    managedLibraryDatabaseName,
    managedLibraryMigrationManifestName,
  ];
  var exists = false;
  for (final name in markers) {
    final type = await FileSystemEntity.type(
      _child(directory, name),
      followLinks: false,
    );
    if (type == FileSystemEntityType.file) {
      exists = true;
    } else if (type != FileSystemEntityType.notFound) {
      throw const FormatException('书库目录的标记文件无效');
    }
  }
  if (exists) return directory;
  if (!allowCreate) {
    throw const FormatException('未找到原书库，请重新选择书库文件夹');
  }
  await for (final entry in directory.list(followLinks: false)) {
    if (entry is File && entry.uri.pathSegments.last == '.DS_Store') continue;
    throw const FormatException('请选择空文件夹、已有书库或旧书库导出的文件夹');
  }
  return directory;
}

QueryExecutor managedLibraryDatabaseExecutor(Directory directory) =>
    driftDatabase(
      name: AppConstants.databaseName,
      native: DriftNativeOptions(
        databasePath: () async => _child(directory, managedLibraryDatabaseName),
      ),
    );

/// A selected library keeps a stable identity when its directory is moved.
Future<String> initializeManagedLibrary(
  AppDatabase db,
  Directory directory, {
  String? expectedId,
  String? renamedTo,
}) => db.transaction(() async {
  final settings = db.appSettingDao;
  final existingId = await settings.get(_libraryIdKey);
  if (expectedId != null && existingId != expectedId) {
    throw const FormatException('该目录不是原书库');
  }
  final oldRoot = await settings.get(_libraryRootKey);
  if (oldRoot != null && oldRoot != directory.path) {
    await _relocateLibraryPaths(db, oldRoot, directory.path);
  }
  final id = existingId ?? generateUuidV4();
  await settings.set(_libraryIdKey, id);
  await settings.set(_libraryRootKey, directory.path);
  if (renamedTo != null) {
    await settings.set(LibraryStorageKeys.managedLibraryDisplayName, renamedTo);
  }
  return id;
});

/// The supplied default root also protects app-managed data without a marker.
Future<bool> isWithinManagedLibrary(String path, Directory activeRoot) async {
  final root = await activeRoot.resolveSymbolicLinks();
  final type = await FileSystemEntity.type(path, followLinks: false);
  if (type == FileSystemEntityType.link) return true;
  if (type != FileSystemEntityType.file &&
      type != FileSystemEntityType.directory) {
    return true;
  }
  final resolved = type == FileSystemEntityType.directory
      ? await Directory(path).resolveSymbolicLinks()
      : await File(path).resolveSymbolicLinks();
  if (managedPathContains(resolved, root)) return true;
  var directory = type == FileSystemEntityType.directory
      ? Directory(resolved)
      : File(resolved).parent;
  while (true) {
    for (final name in [
      managedLibraryDatabaseName,
      managedLibraryMigrationManifestName,
    ]) {
      if (await FileSystemEntity.type(
            _child(directory, name),
            followLinks: false,
          ) !=
          FileSystemEntityType.notFound) {
        return true;
      }
    }
    final parent = directory.parent;
    if (parent.path == directory.path) return false;
    directory = parent;
  }
}

bool managedPathContains(String path, String directory) {
  final windows = _windowsRoot.hasMatch(directory);
  return _relativePath(path, _normalizedRoot(directory, windows), windows) !=
      null;
}

final _windowsRoot = RegExp(r'^(?:[a-zA-Z]:[/\\]|\\\\|//[^/])');
final _trailingSlashes = RegExp(r'/+$');

String _normalizePath(String path, bool windows) =>
    windows ? path.replaceAll('\\', '/') : path;

String _normalizedRoot(String root, bool windows) =>
    _normalizePath(root, windows).replaceFirst(_trailingSlashes, '');

/// The suffix starts with a separator. Preserve an empty suffix for roots.
String? _relativePath(String path, String root, bool windows) {
  final normalized = _normalizePath(path, windows);
  final candidate = windows ? normalized.toLowerCase() : normalized;
  final prefix = windows ? root.toLowerCase() : root;
  if (candidate == prefix || candidate.startsWith('$prefix/')) {
    return normalized.substring(root.length);
  }
  return null;
}

String _child(Directory parent, String name) =>
    File.fromUri(parent.uri.resolveUri(Uri(pathSegments: [name]))).path;

Future<void> _relocateLibraryPaths(
  AppDatabase db,
  String oldRoot,
  String newRoot,
) async {
  // Stored paths follow the previous device, which may use a different
  // separator than this host. Windows can also store mixed separators.
  final oldWindows = _windowsRoot.hasMatch(oldRoot);
  final normalizedRoot = _normalizedRoot(oldRoot, oldWindows);
  final oldPrefix = '$normalizedRoot/';
  final matching = oldWindows ? ' COLLATE NOCASE' : '';
  for (final (table, column) in const [
    ('comics', 'source_path'),
    ('comics', 'cover_path'),
    ('chapters', 'path'),
    ('file_references', 'path'),
    ('library_roots', 'path'),
    ('transfer_tasks', 'target_path'),
  ]) {
    final path = oldWindows ? "replace($column, char(92), '/')" : column;
    final suffix = 'substr($path, length(?) + 1)';
    final nativeSuffix = Platform.isWindows
        ? "replace($suffix, '/', char(92))"
        : suffix;
    await db.customStatement(
      'UPDATE $table SET $column = ? || $nativeSuffix '
      'WHERE $path$matching = ? OR substr($path, 1, length(?))$matching = ?',
      [newRoot, normalizedRoot, normalizedRoot, oldPrefix, oldPrefix],
    );
  }

  String relocate(String path) {
    final suffix = _relativePath(path, normalizedRoot, oldWindows);
    if (suffix == null) return path;
    return '$newRoot${suffix.replaceAll('/', Platform.pathSeparator)}';
  }

  const originPrefix = SyncStorageKeys.chapterOriginPrefix;
  const fingerprintPrefix = LibraryStorageKeys.chapterContentIdentityPrefix;
  final origins =
      await (db.select(db.appSettings)..where(
            (t) =>
                (t.key.isBiggerOrEqualValue(originPrefix) &
                    t.key.isSmallerThanValue('$originPrefix:')) |
                (t.key.isBiggerOrEqualValue(fingerprintPrefix) &
                    t.key.isSmallerThanValue('$fingerprintPrefix:')),
          ))
          .get();
  for (final origin in origins) {
    try {
      final value = jsonDecode(origin.value);
      if (value is! Map<String, dynamic>) continue;
      var changed = false;
      for (final field in ['path', 'coverPath']) {
        if (value[field] case final String path) {
          final relocated = relocate(path);
          if (relocated == path) continue;
          value[field] = relocated;
          changed = true;
        }
      }
      if (changed) {
        await db.appSettingDao.set(origin.key, jsonEncode(value));
      }
    } on FormatException {
      // Malformed optional caches must not prevent the library from opening.
    }
  }
  await relocateAlternateComicSources(db, relocate);
}
