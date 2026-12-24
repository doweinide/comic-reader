import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/uuid.dart';
import '../../../platform/security_scoped_access.dart';
import '../../files/data/services/archive_import_service_impl.dart';
import '../../files/domain/contracts/file_system_service.dart';
import '../../files/domain/entities/file_entry.dart';
import '../../files/domain/utils/comic_file_rules.dart';
import '../../library/data/local/bookmark_palette_cache.dart';
import '../../library/data/local/keys/library_storage_keys.dart';
import '../../library/data/services/comic_hash_service.dart';
import '../../library/data/services/comic_info_reader.dart';
import '../../files/data/archive/comic_archive.dart';
import '../../library/data/services/managed_library_location.dart';
import '../../sync/domain/sync_keys.dart';
import '../../sync/metadata/domain/sync_event_sink.dart';
import '../domain/library_backup.dart';
import '../domain/managed_library_export_name.dart';
import 'library_backup_service.dart';
import 'managed_library_catalog_copy.dart';
import 'managed_library_character_copy.dart';
import 'managed_library_search_index_copy.dart';
import 'managed_library_sync_seed.dart';

class ManagedLibraryExportResult {
  const ManagedLibraryExportResult(
    this.path,
    this.comicCount, {
    this.fromBuiltIn = false,
  });

  final String path;
  final int comicCount;
  final bool fromBuiltIn;
}

typedef _ExportCatalog = (List<ComicRow>, Map<int, List<ChapterRow>>);

/// Builds a usable library in a staging directory before publishing it.
/// The legacy JSON format remains readable for already exported libraries.
class ManagedLibraryMigration {
  ManagedLibraryMigration({
    required AppDatabase database,
    required FileSystemService fileSystem,
    this._builtInStorage,
    this._currentStorage,
    this._openBuiltInDatabase,
    this._readShelfOrders,
    SyncEventSink? events,
  }) : _db = database,
       _files = fileSystem,
       _backup = LibraryBackupService(database, events: events),
       _hashes = ComicHashService(database, fileSystem: fileSystem);

  static const manifestFileName = managedLibraryMigrationManifestName;
  static const contentDirectoryName =
      managedLibraryMigratedContentDirectoryName;
  static const _format = 'comic-reader-managed-library';
  static const _version = 1;
  static const _importedKey = 'managed_library_migration_v1';
  static const _maxManifestBytes = 2 * LibraryBackup.maxBytes;
  static final _exportIdPattern = RegExp(r'^[a-f0-9]{32}$');

  final AppDatabase _db;
  final FileSystemService _files;
  final Directory? _builtInStorage;
  final Directory? _currentStorage;
  final AppDatabase Function()? _openBuiltInDatabase;
  final Map<String, List<int>> Function(bool fromBuiltIn)? _readShelfOrders;
  final LibraryBackupService _backup;
  final ComicHashService _hashes;

  Future<ManagedLibraryExportResult> exportTo(
    String parentPath, {
    bool includePrivate = false,
    String? libraryName,
  }) async {
    if (libraryName != null) {
      final error = validateManagedLibraryExportName(libraryName);
      if (error != null) throw FormatException(error);
    }
    final parent = await Directory(parentPath).resolveSymbolicLinks();
    for (final storage in {?_builtInStorage, ?_currentStorage}) {
      if (await isWithinManagedLibrary(parent, storage)) {
        throw const FormatException('请选择书库目录之外的导出位置');
      }
    }
    final name = libraryName?.trim() ?? _defaultExportName();
    final destination = _join(parent, [name]);
    _requireUnusedExportPath(destination);

    final catalog = await _readCatalog(_db, includePrivate: includePrivate);
    if (catalog.$1.isNotEmpty) {
      return _exportLibrary(
        _db,
        parent,
        destination,
        catalog,
        includePrivate: includePrivate,
        fromBuiltIn: false,
      );
    }

    final openBuiltInDatabase = _openBuiltInDatabase;
    if (openBuiltInDatabase != null) {
      final database = openBuiltInDatabase();
      try {
        final legacy = await _readCatalog(
          database,
          includePrivate: includePrivate,
        );
        if (legacy.$1.isNotEmpty) {
          for (final root in await database.libraryRootDao.getAll()) {
            await SecurityScopedAccess.startAccessing(root.path);
          }
          return await _exportLibrary(
            database,
            parent,
            destination,
            legacy,
            includePrivate: includePrivate,
            fromBuiltIn: true,
          );
        }
      } finally {
        await database.close();
      }
    }
    throw FormatException(includePrivate ? '没有可导出的漫画' : '没有可导出的公开漫画');
  }

  Future<_ExportCatalog> _readCatalog(
    AppDatabase database, {
    required bool includePrivate,
  }) => database.transaction(() async {
    final query = database.select(database.comics)
      ..orderBy([(row) => OrderingTerm.asc(row.id)]);
    if (!includePrivate) query.where((row) => row.isPrivate.equals(false));
    final comics = await query.get();
    final chapters = <int, List<ChapterRow>>{};
    if (comics.isNotEmpty) {
      final rows = await (database.select(
        database.chapters,
      )..orderBy([(row) => OrderingTerm.asc(row.id)])).get();
      for (final row in rows) {
        (chapters[row.comicId] ??= []).add(row);
      }
    }
    return (comics, chapters);
  });

  Future<ManagedLibraryExportResult> _exportLibrary(
    AppDatabase source,
    String parent,
    String destination,
    _ExportCatalog catalog, {
    required bool includePrivate,
    required bool fromBuiltIn,
  }) async {
    final (books, originalChapters) = catalog;
    _requireUnusedExportPath(destination);
    final stage = await Directory(parent).createTemp('.comic-library-export-');
    try {
      final comics = <int, ExportedLibraryComic>{};
      final chapters = <int, ExportedLibraryChapter>{};
      final rootPaths = <int, String>{};
      for (final book in books) {
        final sources = originalChapters[book.id] ?? const [];
        if (sources.isEmpty) {
          throw StateError('《${book.title}》没有可迁移的章节');
        }
        final rootId = book.libraryRootId;
        final root = rootId == null
            ? null
            : rootPaths.putIfAbsent(
                rootId,
                () => _join(stage.path, [
                  contentDirectoryName,
                  'roots',
                  '$rootId',
                ]),
              );
        if (root != null) await Directory(root).create(recursive: true);
        final content = book.isPrivate
            ? _join(stage.path, [contentDirectoryName, 'private'])
            : root ?? _join(stage.path, [contentDirectoryName, 'books']);
        comics[book.id] = await _copyBook(content, book, sources, chapters);
      }

      final target = AppDatabase(
        NativeDatabase.createInBackground(
          File(_join(stage.path, [managedLibraryDatabaseName])),
        ),
      );
      try {
        // Each copier owns its connection's transaction. The staging
        // directory is only published after all copies succeed.
        // All database copiers read the same source transaction. File copying
        // is completed first so slow disk IO does not hold the database lock.
        await source.transaction(() async {
          await _verifyExportSources(source, catalog, includePrivate);
          await copyManagedLibraryCatalog(
            source: source,
            destination: target,
            comics: comics,
            chapters: chapters,
            rootPaths: rootPaths,
          );
          final revisions = {
            for (final entry in chapters.entries)
              entry.key: (
                digest: entry.value.digest,
                pageCount: entry.value.pageCount,
              ),
          };
          await copyManagedLibrarySearchIndexes(
            source: source,
            destination: target,
            chapters: revisions,
          );
          await copyManagedLibraryCharacters(
            source: source,
            destination: target,
            chapters: revisions,
          );
          await stageManagedLibrarySyncMetadata(
            source: source,
            destination: target,
          );
          await _verifyExportSources(source, catalog, includePrivate);
          // Older libraries kept their manual order in local preferences.
          final orders = _readShelfOrders?.call(fromBuiltIn) ?? const {};
          for (final order in orders.entries) {
            final key = LibraryStorageKeys.shelfOrder(order.key);
            if (await target.appSettingDao.get(key) == null) {
              await target.appSettingDao.set(key, jsonEncode(order.value));
            }
          }
          await initializeManagedLibrary(target, stage);
          final integrity = await target
              .customSelect('PRAGMA quick_check')
              .get();
          if (integrity.length != 1 ||
              integrity.single.data.values.single != 'ok' ||
              (await target.customSelect('PRAGMA foreign_key_check').get())
                  .isNotEmpty) {
            throw StateError('导出书库数据库完整性校验失败');
          }
        });
      } finally {
        await target.close();
      }
      final base = fromBuiltIn ? _builtInStorage : _currentStorage;
      if (base != null) {
        final cache = File(_join(base.path, [BookmarkPaletteCache.fileName]));
        if (await FileSystemEntity.type(cache.path, followLinks: false) ==
            FileSystemEntityType.file) {
          await BookmarkPaletteCache(cache).copyTo(
            BookmarkPaletteCache(
              File(_join(stage.path, [BookmarkPaletteCache.fileName])),
            ),
          );
        }
      }
      // Keep the final check and publish in the same isolate turn so two
      // exports cannot interleave them.
      _requireUnusedExportPath(destination);
      stage.renameSync(destination);
      return ManagedLibraryExportResult(
        destination,
        books.length,
        fromBuiltIn: fromBuiltIn,
      );
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }

  String _defaultExportName() {
    final id = generateUuidV4().substring(0, 8);
    final day = DateTime.now().toIso8601String().substring(0, 10);
    return '漫画书库-$day-$id';
  }

  void _requireUnusedExportPath(String path) {
    if (FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw FileSystemException('导出位置已有同名文件或文件夹，请换一个书库名称', path);
    }
  }

  Future<void> _verifyExportSources(
    AppDatabase source,
    _ExportCatalog catalog,
    bool includePrivate,
  ) async {
    final current = await _readCatalog(source, includePrivate: includePrivate);
    if (!_sameSources(catalog, current)) {
      throw StateError('导出期间书库来源发生变化，请重试');
    }
  }

  bool _sameSources(_ExportCatalog expected, _ExportCatalog current) {
    final (books, chapters) = expected;
    final (latestBooks, latestChapters) = current;
    if (books.length != latestBooks.length) return false;
    for (final (index, book) in books.indexed) {
      final latest = latestBooks[index];
      if (book.id != latest.id ||
          book.sourcePath != latest.sourcePath ||
          book.coverPath != latest.coverPath ||
          book.libraryRootId != latest.libraryRootId ||
          book.isPrivate != latest.isPrivate) {
        return false;
      }
      final previous = chapters[book.id] ?? const [];
      final next = latestChapters[book.id] ?? const [];
      if (previous.length != next.length) return false;
      for (final (index, chapter) in previous.indexed) {
        if (chapter.id != next[index].id ||
            chapter.path != next[index].path ||
            chapter.sortKey != next[index].sortKey ||
            chapter.fileSize != next[index].fileSize ||
            chapter.fileModifiedAt != next[index].fileModifiedAt) {
          return false;
        }
      }
    }
    return true;
  }

  Future<ExportedLibraryComic> _copyBook(
    String content,
    ComicRow comic,
    List<ChapterRow> sources,
    Map<int, ExportedLibraryChapter> chapters,
  ) async {
    final bookFolder = _join(content, ['${comic.id}']);
    final anchor = _join(bookFolder, [_filename(comic.sourcePath)]);
    final singleArchive =
        sources.length == 1 &&
        sources.single.path == comic.sourcePath &&
        !await _files.isDirectory(sources.single.path);
    if (!singleArchive) {
      await Directory(anchor).create(recursive: true);
      if (await _files.isDirectory(comic.sourcePath)) {
        await _copyComicInfo(comic.sourcePath, anchor);
      }
    }

    for (final chapter in sources) {
      final entry = await _files.stat(chapter.path);
      if (entry == null) {
        throw StateError('《${comic.title}》的章节「${chapter.title}」无法读取');
      }
      final directory = entry.type == FileEntryType.directory;
      final target =
          singleArchive || (directory && chapter.path == comic.sourcePath)
          ? anchor
          : _join(anchor, ['.chapters', '${chapter.id}', _segment(entry.name)]);
      final int pages, size;
      if (directory) {
        (pages, size) = await _copyImages(chapter.path, target);
        if (chapter.path != comic.sourcePath) {
          await _copyComicInfo(chapter.path, target);
        }
        if (pages == 0) {
          throw StateError('《${comic.title}》的章节「${chapter.title}」没有图片');
        }
      } else if (ComicFileRules.isArchiveEntry(entry)) {
        size = await _copyFile(chapter.path, target);
        pages = await validateComicArchive(target, verifyContents: true);
      } else {
        throw StateError('《${comic.title}》的章节「${chapter.title}」格式不受支持');
      }
      final digest = await _hashes.fingerprintPath(target);
      if (digest == null) {
        throw StateError('《${comic.title}》的章节「${chapter.title}」校验失败');
      }
      chapters[chapter.id] = ExportedLibraryChapter(
        path: target,
        fileSize: size,
        modifiedAt: (await FileStat.stat(target)).modified,
        pageCount: pages,
        digest: digest,
      );
    }

    String? cover;
    if (comic.coverPath case final path?) {
      final entry = await _files.stat(path);
      if (entry?.type == FileEntryType.image) {
        cover = _join(bookFolder, ['.cover', _segment(entry!.name)]);
        await _copyFile(path, cover);
      }
    }
    return ExportedLibraryComic(sourcePath: anchor, coverPath: cover);
  }

  Future<(int, int)> _copyImages(String source, String destination) async {
    if (await FileSystemEntity.type(source, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw FileSystemException('漫画章节不是普通目录', source);
    }
    final images = await _images(source);
    final names = <String>{};
    await Directory(destination).create(recursive: true);
    var size = 0;
    for (final image in images) {
      _segment(image.name);
      if (!names.add(image.name.toLowerCase())) {
        throw FileSystemException('章节含有大小写重名的图片', source);
      }
      size += await _copyFile(image.path, _join(destination, [image.name]));
    }
    final current = await _images(source);
    if (current.length != images.length ||
        current.any((entry) => !names.contains(entry.name.toLowerCase()))) {
      throw FileSystemException('复制期间章节图片发生变化，请重试', source);
    }
    return (images.length, size);
  }

  Future<List<FileEntry>> _images(String path) async => [
    for (final entry in await _files.listDirectory(
      path,
      includeMetadata: false,
    ))
      if (!ComicFileRules.isIgnoredEntry(entry.name) &&
          ComicFileRules.isImageEntry(entry))
        entry,
  ];

  Future<void> _copyComicInfo(String source, String target) async {
    final entry = findComicInfoFile(await _files.listDirectory(source));
    if (entry == null || entry.size > maxComicInfoBytes) return;
    await _copyFile(entry.path, _join(target, ['ComicInfo.xml']));
  }

  Future<int> _copyFile(String source, String destination) async {
    final file = File(await _files.cacheFile(source));
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FileSystemException('漫画文件不是普通文件', source);
    }
    final before = await file.stat();
    final target = File(destination);
    await target.parent.create(recursive: true);
    // Hash the exact bytes read during copy, then independently read back
    // the persisted destination. This detects equal-length corruption.
    final sourceDigest = await sha256.bind(file.openRead()).first;
    await file.copy(destination);
    final copiedDigest = await sha256.bind(target.openRead()).first;
    final after = await file.stat();
    if (before.size != after.size ||
        before.modified != after.modified ||
        before.changed != after.changed ||
        await target.length() != before.size ||
        sourceDigest != copiedDigest) {
      throw FileSystemException('复制期间漫画文件发生变化，请重试', source);
    }
    return before.size;
  }

  /// Validates all content before writing. Called with the selected library's
  /// database before activating it, so chapter and metadata writes are atomic.
  Future<bool> restoreIfPresent(String libraryPath) async {
    final root = await Directory(libraryPath).resolveSymbolicLinks();
    final manifest = File(_join(root, [manifestFileName]));
    final kind = await FileSystemEntity.type(manifest.path, followLinks: false);
    if (kind == FileSystemEntityType.notFound) return false;
    if (kind != FileSystemEntityType.file) {
      throw const FormatException('漫画书库迁移清单必须是普通文件');
    }
    if (await manifest.length() > _maxManifestBytes) {
      throw const FormatException('漫画书库迁移清单超过 64 MiB 限制');
    }
    final decoded = jsonDecode(await manifest.readAsString());
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != _format ||
        decoded['version'] != _version) {
      throw const FormatException('漫画书库迁移清单版本无效');
    }
    final id = decoded['id'];
    if (id is! String || !_exportIdPattern.hasMatch(id)) {
      throw const FormatException('漫画书库迁移标识无效');
    }
    if (await _db.appSettingDao.get(_importedKey) == id) return true;
    final metadata = LibraryBackup.parse(jsonEncode(decoded['metadata']));
    final rawBooks = decoded['books'];
    if (rawBooks is! List || rawBooks.length != metadata.comics.length) {
      throw const FormatException('漫画书库迁移条目与元数据不一致');
    }
    if (rawBooks.isEmpty) {
      throw const FormatException('此导出目录没有漫画，请从原书库重新导出');
    }
    final books = <_MigrationBook>[];
    final sourceStats = <String, (int, DateTime)>{};
    for (final (index, raw) in rawBooks.indexed) {
      final item = metadata.comics[index];
      if (item['private'] != false) {
        throw const FormatException('迁移书库只能包含公开漫画');
      }
      final book = _MigrationBook.fromJson(raw, index);
      final anchor = _join(root, book.path);
      if (SyncKeys.comicSyncKey(anchor) != item['key']) {
        throw const FormatException('漫画书库迁移来源与元数据不一致');
      }
      await _existingPath(root, book.path);
      for (final chapter in book.chapters) {
        final (path, type) = await _existingPath(root, chapter.path);
        final stat = await FileStat.stat(path);
        var size = stat.size;
        if (type == FileSystemEntityType.directory) {
          final images = await _images(path);
          if (images.length != chapter.pageCount) {
            throw FileSystemException('迁移图片数量与清单不符', path);
          }
          size = 0;
          for (final image in images) {
            if (await FileSystemEntity.type(image.path, followLinks: false) !=
                FileSystemEntityType.file) {
              throw FileSystemException('迁移漫画包含非普通图片文件', path);
            }
            size += await File(image.path).length();
          }
        } else {
          final entry = await _files.stat(path);
          if (entry == null || !ComicFileRules.isArchiveEntry(entry)) {
            throw FileSystemException('迁移章节不是受支持的压缩包', path);
          }
        }
        if (await _hashes.fingerprintPath(path) != chapter.digest) {
          throw FileSystemException('迁移章节内容校验失败', path);
        }
        sourceStats[path] = (size, stat.modified);
      }
      books.add(book);
    }
    await _db.transaction(() async {
      if (await _db.appSettingDao.get(_importedKey) == id) return;
      final existing = await (_db.select(_db.comics)..limit(1)).get();
      if (existing.isNotEmpty ||
          await _db.appSettingDao.get(_importedKey) != null) {
        throw StateError('所选书库已有索引，无法重复应用迁移清单');
      }
      final mappings = <int, int>{};
      for (final (index, book) in books.indexed) {
        final item = metadata.comics[index];
        final comicId = await _db
            .into(_db.comics)
            .insert(
              ComicsCompanion.insert(
                title: item['title'] as String,
                sortKey: item['sortKey'] as String,
                sourcePath: _join(root, book.path),
                createdAt: Value(book.createdAt),
              ),
            );
        mappings[index] = comicId;
        for (final chapter in book.chapters) {
          final path = _join(root, chapter.path);
          final (size, modified) = sourceStats[path]!;
          final chapterId = await _db
              .into(_db.chapters)
              .insert(
                ChaptersCompanion.insert(
                  comicId: comicId,
                  title: chapter.title,
                  path: path,
                  sortKey: chapter.sortKey,
                  pageCount: Value(chapter.pageCount),
                  fileSize: Value(size),
                  fileModifiedAt: Value(modified),
                ),
              );
          await _db.fileReferenceDao.upsert(
            FileReferencesCompanion.insert(
              chapterId: chapterId,
              path: path,
              fileSize: Value(size),
              modifiedAt: Value(modified),
              fileHash: Value(chapter.digest),
            ),
          );
          await _hashes.saveFingerprint(chapterId, path, chapter.digest);
        }
      }
      final restored = await _backup.restoreMapped(metadata, mappings);
      if (restored.skipped > 0 || restored.skippedLocations > 0) {
        throw const FormatException('迁移书库的阅读记录无法匹配对应章节');
      }
      await _db.appSettingDao.set(_importedKey, id);
    });
    return true;
  }

  Future<(String, FileSystemEntityType)> _existingPath(
    String root,
    List<String> path,
  ) async {
    var local = root;
    var type = FileSystemEntityType.directory;
    for (final (index, segment) in path.indexed) {
      local = _join(local, [segment]);
      type = await FileSystemEntity.type(local, followLinks: false);
      if (type == FileSystemEntityType.link ||
          type == FileSystemEntityType.notFound ||
          (index < path.length - 1 && type != FileSystemEntityType.directory)) {
        throw FileSystemException('迁移路径缺失或不是普通文件', local);
      }
    }
    return (local, type);
  }
}

class _MigrationBook {
  const _MigrationBook({
    required this.path,
    required this.createdAt,
    required this.chapters,
  });

  final List<String> path;
  final DateTime createdAt;
  final List<_MigrationChapter> chapters;

  factory _MigrationBook.fromJson(Object? raw, int index) {
    if (raw is! Map<String, dynamic> ||
        raw['createdAt'] is! String ||
        raw['chapters'] is! List) {
      throw const FormatException('漫画书库迁移条目无效');
    }
    final path = _path(raw['path']);
    final createdAt = DateTime.tryParse(raw['createdAt'] as String);
    if (path.length != 3 || path[1] != '$index' || createdAt == null) {
      throw const FormatException('漫画书库迁移来源无效');
    }
    final rawChapters = raw['chapters'] as List;
    if (rawChapters.isEmpty || rawChapters.length > 100000) {
      throw const FormatException('漫画书库迁移章节数量无效');
    }
    final chapters = [
      for (final (index, raw) in rawChapters.indexed)
        _MigrationChapter.fromJson(raw, path, index),
    ];
    if (chapters.map((chapter) => chapter.sortKey).toSet().length !=
        chapters.length) {
      throw const FormatException('漫画书库迁移章节排序键重复');
    }
    return _MigrationBook(path: path, createdAt: createdAt, chapters: chapters);
  }
}

class _MigrationChapter {
  const _MigrationChapter({
    required this.path,
    required this.title,
    required this.sortKey,
    required this.pageCount,
    required this.digest,
  });

  final List<String> path;
  final String title;
  final String sortKey;
  final int pageCount;
  final String digest;

  factory _MigrationChapter.fromJson(
    Object? raw,
    List<String> bookPath,
    int index,
  ) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('漫画书库迁移章节无效');
    }
    final path = _path(raw['path']);
    final title = raw['title'];
    final sortKey = raw['sortKey'];
    final pageCount = raw['pageCount'];
    final digest = raw['digest'];
    if ((path.length != 3 &&
            (path.length != 6 ||
                path[3] != '.chapters' ||
                path[4] != '$index')) ||
        path.take(3).join('/') != bookPath.join('/') ||
        title is! String ||
        sortKey is! String ||
        pageCount is! int ||
        pageCount < 0 ||
        digest is! String ||
        !ComicHashService.isContentFingerprint(digest)) {
      throw const FormatException('漫画书库迁移章节无效');
    }
    return _MigrationChapter(
      path: path,
      title: title,
      sortKey: sortKey,
      pageCount: pageCount,
      digest: digest,
    );
  }
}

String _join(String root, List<String> path) {
  final separator = Platform.pathSeparator;
  return '${root.endsWith(separator) ? root : '$root$separator'}'
      '${path.join(separator)}';
}

String _filename(String path) => _segment(
  path.replaceAll('\\', '/').split('/').where((part) => part.isNotEmpty).last,
);

List<String> _path(Object? value) {
  if (value is! List ||
      value.length < 3 ||
      value.first != ManagedLibraryMigration.contentDirectoryName) {
    throw const FormatException('漫画书库迁移路径无效');
  }
  return value.map(_segment).toList();
}

final _invalidFilenameCharacter = RegExp(r'[\\/:*?"<>|\x00-\x1f]');
final _reservedFilename = RegExp(
  r'^(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',
  caseSensitive: false,
);

String _segment(Object? value) {
  if (value is! String ||
      value.isEmpty ||
      value.endsWith('.') ||
      value.endsWith(' ') ||
      _invalidFilenameCharacter.hasMatch(value) ||
      _reservedFilename.hasMatch(value)) {
    throw FormatException('漫画书库迁移遇到不兼容的文件名：$value');
  }
  return value;
}
