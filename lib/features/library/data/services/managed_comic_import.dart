import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:desktop_drop/desktop_drop.dart';

import '../../../../core/database/app_database.dart';
import '../../../../shared/utils/natural_sort.dart';
import '../../../files/data/services/archive_import_service_impl.dart';
import '../../../files/data/services/file_system_service_impl.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../application/models/scan_models.dart';
import '../../application/services/comic_directory_discovery.dart';
import '../../domain/contracts/library_index_identity.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/comic.dart';
import '../datasources/library_local_data_source.dart';
import 'managed_library_location.dart';
import 'comic_info_reader.dart';
import '../../../files/data/archive/comic_archive.dart';

/// Materializes a desktop folder import before changing the library index.
class ManagedComicImport {
  ManagedComicImport({
    required AppDatabase database,
    required this._local,
    required this._identity,
    required Directory libraryDirectory,
    required Directory builtInDirectory,
    required this._runOperation,
    required this._isSessionActive,
    this._openBuiltInDatabase,
    this._onBooksImported,
  }) : _db = database,
       _library = libraryDirectory,
       _builtIn = builtInDirectory;

  static const _files = FileSystemServiceImpl(includeLinks: false);
  final AppDatabase _db;
  final LibraryLocalDataSource _local;
  final LibraryIndexIdentity _identity;
  final Directory _library;
  final Directory _builtIn;
  final Future<T> Function<T>(Future<T> Function()) _runOperation;
  final bool Function() _isSessionActive;
  final AppDatabase Function()? _openBuiltInDatabase;
  final void Function(Set<int> comicIds)? _onBooksImported;

  Future<int> importDirectory(
    String path, {
    bool deleteOriginal = false,
    Uint8List? accessBookmark,
  }) => _runOperation(() async {
    final scoped =
        accessBookmark?.isNotEmpty == true &&
        await DesktopDrop.instance.startAccessingSecurityScopedResource(
          bookmark: accessBookmark!,
        );
    try {
      return await _import(path, deleteOriginal: deleteOriginal);
    } finally {
      if (scoped) {
        await DesktopDrop.instance.stopAccessingSecurityScopedResource(
          bookmark: accessBookmark,
        );
      }
    }
  });

  Future<int> _import(String path, {required bool deleteOriginal}) async {
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FormatException('请选择可直接访问的本地文件夹');
    }
    final source = Directory(await Directory(path).resolveSymbolicLinks());
    await _ensureExternalSource(source.path);
    final activeRoot = await _library.resolveSymbolicLinks();
    if (managedPathContains(activeRoot, source.path) ||
        managedPathContains(
          await _builtIn.resolveSymbolicLinks(),
          source.path,
        )) {
      throw const FormatException('请选择独立的原素材文件夹');
    }
    final books = await const ComicDirectoryDiscovery(
      _files,
    ).findBooks(source.path, importSelectedFolder: true);
    if (books.isEmpty) throw const FormatException('文件夹中没有可导入的漫画');

    await _ensurePublicSources(_db, books);
    await _checkBuiltInSource(
      books,
      deleting: deleteOriginal ? source.path : null,
    );
    for (final book in books) {
      await _ensureExternalSource(book.sourcePath);
      for (final chapter in book.chapters) {
        await _ensureExternalSource(chapter.path);
      }
    }
    if (deleteOriginal) await _ensureDeletionAllowed(_db, source.path);

    final storage = Directory(_child(Directory(activeRoot), 'imports'));
    final storageType = await FileSystemEntity.type(
      storage.path,
      followLinks: false,
    );
    if (storageType == FileSystemEntityType.notFound) {
      await storage.create();
    } else if (storageType != FileSystemEntityType.directory) {
      throw const FormatException('书库导入目录无效');
    }
    final stage = await storage.createTemp('.folder-');
    Directory? published;
    var registered = false;
    try {
      final originals = <_CopiedFile>[];
      final stagedBooks = <_CopiedBook>[];
      for (final book in books) {
        final slot = await Directory(
          _child(stage, stagedBooks.length.toString()),
        ).create();
        stagedBooks.add(
          await _stageBook(
            source.path,
            slot,
            book,
            originals,
            verifyArchiveContents: deleteOriginal,
          ),
        );
      }

      final importedIds = <int>{};
      final destinations = <(String, String)>[];
      final count = await _db.transaction(() async {
        if (!_isSessionActive()) throw StateError('书库已经切换');
        final indexed = await _local.getComics();
        final chapters = await _identity.readChapterIndex();
        await _ensurePublicSources(_db, books);
        final registrations = <_BookRegistration>[];
        final queued = <String>{};
        for (final staged in stagedBooks) {
          if (!queued.add(staged.digest)) {
            await staged.slot.delete(recursive: true);
            continue;
          }
          final (match, isManaged) = await _findExisting(
            staged,
            indexed,
            chapters,
            activeRoot,
          );
          if (match?.isPrivate == true) {
            throw const FormatException('请从隐私文件夹管理已归档的漫画');
          }
          final existingChapters = chapters[match?.id];
          if (isManaged) {
            importedIds.add(match!.id);
            for (var i = 0; i < existingChapters!.length; i++) {
              destinations.add((
                existingChapters[i].chapter.path,
                staged.chapters[i].fingerprint,
              ));
            }
            await staged.slot.delete(recursive: true);
            continue;
          }
          final name = match == null
              ? staged.managedName
              : _basename(match.sourcePath);
          _requireSafeName(name);
          final payload = staged.isArchive
              ? File(_child(staged.slot, 'payload'))
              : Directory(_child(staged.slot, 'payload'));
          await payload.rename(_child(staged.slot, name));
          registrations.add(
            _BookRegistration(staged, name, match, existingChapters),
          );
        }
        if (registrations.isEmpty) return queued.length;
        final output = _child(storage, _basename(stage.path).substring(1));
        if (await FileSystemEntity.type(output, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw StateError('导入目录已经存在，请重试');
        }
        published = await stage.rename(output);
        for (final registration in registrations) {
          final saved = await _register(published!, registration);
          importedIds.add(saved.comicId);
          destinations.addAll(saved.destinations);
        }
        return queued.length;
      });
      registered = true;
      // Only committed IDs are eligible, even if later source cleanup fails.
      if (_isSessionActive()) _onBooksImported?.call(importedIds);
      if (deleteOriginal) {
        await _deleteOriginals(source.path, books, originals, destinations);
      }
      return count;
    } finally {
      if (!registered && published != null && await published!.exists()) {
        await published!.delete(recursive: true);
      }
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }

  Future<_CopiedBook> _stageBook(
    String sourceRoot,
    Directory slot,
    ScannedComic book,
    List<_CopiedFile> originals, {
    required bool verifyArchiveContents,
  }) async {
    final isArchive =
        book.chapters.singleOrNull?.path == book.sourcePath &&
        await FileSystemEntity.type(book.sourcePath, followLinks: false) ==
            FileSystemEntityType.file;
    final payload = _child(slot, 'payload');
    if (!isArchive) {
      await Directory(payload).create();
      await _copyComicInfo(sourceRoot, book.sourcePath, payload);
    }
    final copied = <_CopiedChapter>[];
    for (final chapter in book.chapters) {
      final name = chapter.path == book.sourcePath
          ? ''
          : _basename(chapter.path);
      if (name.isNotEmpty) _requireSafeName(name);
      final destination = name.isEmpty
          ? payload
          : _child(Directory(payload), name);
      final type = await FileSystemEntity.type(
        chapter.path,
        followLinks: false,
      );
      final int size;
      final int pageCount;
      final String fingerprint;
      if (type == FileSystemEntityType.directory) {
        final target = await Directory(destination).create();
        if (chapter.path != book.sourcePath) {
          await _copyComicInfo(sourceRoot, chapter.path, target.path);
        }
        final pages =
            (await _files.listDirectory(chapter.path))
                .where(
                  (entry) =>
                      !ComicFileRules.isIgnoredEntry(entry.name) &&
                      ComicFileRules.isImageEntry(entry),
                )
                .toList()
              ..sort((a, b) => naturalCompare(a.name, b.name));
        if (pages.isEmpty) throw const FormatException('章节中没有可阅读的图片');
        var bytes = 0;
        for (final page in pages) {
          _requireSafeName(page.name);
          final file = await _copyFile(
            sourceRoot,
            page.path,
            _child(target, page.name),
          );
          originals.add(file);
          bytes += file.size;
        }
        size = bytes;
        pageCount = pages.length;
        final verified = await _identity.fingerprintPath(destination);
        if (verified == null) throw StateError('无法校验章节副本');
        fingerprint = verified;
      } else {
        final file = await _copyFile(sourceRoot, chapter.path, destination);
        originals.add(file);
        size = file.size;
        pageCount = await validateComicArchive(
          destination,
          verifyContents: verifyArchiveContents,
          sourceName: chapter.path,
        );
        fingerprint = 'sha256-file:${file.digest}';
      }
      copied.add(_CopiedChapter(chapter, name, size, pageCount, fingerprint));
    }
    final sameArchive = isArchive
        ? copied.single.fingerprint.split(':').last
        : null;
    final digest =
        sameArchive ??
        sha256
            .convert(
              utf8.encode(
                jsonEncode(copied.map((c) => c.fingerprint).toList()),
              ),
            )
            .toString();
    return _CopiedBook(
      original: book,
      slot: slot,
      isArchive: isArchive,
      digest: digest,
      chapters: copied,
      managedName: isArchive
          ? '$digest.${ComicFileRules.managedArchiveExtension(book.sourcePath)}'
          : 'book-$digest',
    );
  }

  Future<void> _copyComicInfo(
    String sourceRoot,
    String source,
    String destination,
  ) async {
    final entry = findComicInfoFile(await _files.listDirectory(source));
    if (entry == null || entry.size > maxComicInfoBytes) return;
    await _copyFile(
      sourceRoot,
      entry.path,
      _child(Directory(destination), 'ComicInfo.xml'),
    );
  }

  Future<_CopiedFile> _copyFile(
    String sourceRoot,
    String path,
    String destination,
  ) async {
    final original = await _sourceFile(sourceRoot, path);
    final copy = File(destination);
    await original.openRead().pipe(copy.openWrite());
    final digest = await _fileDigest(copy);
    return (path: path, size: await copy.length(), digest: digest);
  }

  Future<(Comic?, bool)> _findExisting(
    _CopiedBook staged,
    List<Comic> books,
    Map<int, List<IndexedChapter>> indexed,
    String activeRoot,
  ) async {
    final matches = <(Comic, bool)>[];
    for (final book in books) {
      final previous = indexed[book.id] ?? const [];
      if (previous.length != staged.chapters.length) continue;
      final original = staged.original.sourcePath;
      final exactPath =
          book.sourcePath == original ||
          (_basename(book.sourcePath).toLowerCase() ==
                  _basename(original).toLowerCase() &&
              await _files.samePhysicalFile(book.sourcePath, original));
      final candidate =
          exactPath ||
          Iterable.generate(previous.length).every(
            (i) => previous[i].fingerprint == staged.chapters[i].fingerprint,
          );
      if (!candidate) continue;
      var verified = true;
      for (var i = 0; i < previous.length; i++) {
        final existing = await _identity.fingerprintPath(
          previous[i].chapter.path,
        );
        if (existing != staged.chapters[i].fingerprint) {
          verified = false;
          break;
        }
      }
      if (!verified) continue;
      if (book.isPrivate) return (book, false);
      matches.add((book, exactPath));
    }
    for (final (book, _) in matches) {
      if (await _isManagedHere(book, indexed[book.id]!, activeRoot)) {
        return (book, true);
      }
    }
    final exact = matches.where((match) => match.$2).firstOrNull;
    if (matches.length > 1 && exact == null) {
      throw const FormatException('已有多个相同来源，请整理旧书库后再导入');
    }
    return (exact?.$1 ?? matches.firstOrNull?.$1, false);
  }

  Future<({int comicId, List<(String, String)> destinations})> _register(
    Directory output,
    _BookRegistration registration,
  ) async {
    final staged = registration.staged;
    final slot = Directory(_child(output, _basename(staged.slot.path)));
    final sourcePath = _child(slot, registration.name);
    final old = registration.existing;
    final original = staged.original;
    final cover = original.coverPath;
    final book = Comic(
      id: old?.id ?? 0,
      sourcePath: sourcePath,
      title: old?.title ?? staged.original.title,
      sortKey: old?.sortKey ?? naturalSortKey(staged.original.title),
      coverPath: cover == null
          ? null
          : '$sourcePath${cover.substring(original.sourcePath.length)}',
    );
    final saved = old == null ? await _local.insertComic(book) : book;
    final chapters = <Chapter>[];
    for (var i = 0; i < staged.chapters.length; i++) {
      final current = staged.chapters[i];
      final prior = registration.chapters?[i].chapter;
      final path = current.name.isEmpty
          ? sourcePath
          : _child(Directory(sourcePath), current.name);
      chapters.add(
        Chapter(
          id: prior?.id ?? 0,
          comicId: saved.id,
          title: prior?.title ?? current.original.title,
          sortKey:
              prior?.sortKey ??
              (staged.isArchive ? '0' : current.original.sortKey),
          path: path,
          fileSize: current.size,
          pageCount: current.pageCount,
          fileModifiedAt: (await FileStat.stat(path)).modified,
        ),
      );
    }
    if (old != null) await _identity.reconnect(saved, chapters);
    final entries = old == null
        ? await _local.insertChapters(saved.id, chapters)
        : chapters;
    for (var i = 0; i < entries.length; i++) {
      await _identity.saveFingerprint(
        entries[i],
        staged.chapters[i].fingerprint,
      );
    }
    return (
      comicId: saved.id,
      destinations: [
        for (var i = 0; i < entries.length; i++)
          (entries[i].path, staged.chapters[i].fingerprint),
      ],
    );
  }

  Future<void> _ensureExternalSource(String path) async {
    if (await isWithinManagedLibrary(path, _builtIn)) {
      throw const FormatException('请选择书库以外的原素材文件夹');
    }
  }

  Future<void> _ensurePublicSources(
    AppDatabase db,
    List<ScannedComic> discovered,
  ) async {
    final rows = await db.customSelect('''
SELECT source_path AS path FROM comics WHERE is_private
UNION SELECT ch.path FROM chapters ch JOIN comics c ON c.id = ch.comic_id
  WHERE c.is_private
UNION SELECT f.path FROM file_references f JOIN chapters ch ON ch.id = f.chapter_id
  JOIN comics c ON c.id = ch.comic_id WHERE c.is_private
''').get();
    final hidden = await _existingPaths(
      rows.map((row) => row.read<String>('path')),
    );
    for (final book in discovered) {
      if (hidden.any(
        (path) =>
            _overlap(book.sourcePath, path) ||
            book.chapters.any((chapter) => _overlap(chapter.path, path)),
      )) {
        throw const FormatException('请从隐私文件夹管理已归档的漫画');
      }
    }
  }

  Future<void> _checkBuiltInSource(
    List<ScannedComic> books, {
    String? deleting,
  }) async {
    final openDb = _openBuiltInDatabase;
    if (openDb == null) return;
    final db = openDb();
    try {
      await _ensurePublicSources(db, books);
      if (deleting != null) await _ensureDeletionAllowed(db, deleting);
    } finally {
      await db.close();
    }
  }

  Future<void> _ensureDeletionAllowed(AppDatabase db, String source) async {
    final rows = await db.customSelect('''
SELECT path FROM library_roots
UNION SELECT source_path FROM comics
UNION SELECT path FROM chapters
UNION SELECT path FROM file_references
''').get();
    final paths = await _existingPaths(
      rows.map((row) => row.read<String>('path')),
    );
    if (paths.any((path) => _overlap(source, path))) {
      throw const FormatException('原目录已在书库登记，请关闭删除原素材后再导入');
    }
  }

  Future<void> _deleteOriginals(
    String source,
    List<ScannedComic> books,
    List<_CopiedFile> originals,
    List<(String, String)> destinations,
  ) async {
    try {
      await _checkBuiltInSource(books, deleting: source);
      await _db.transaction(() async {
        if (!_isSessionActive()) throw StateError('书库已经切换');
        await _ensureDeletionAllowed(_db, source);
        final files = <(File, FileStat)>[];
        for (final original in originals) {
          await _ensureExternalSource(original.path);
          final file = await _sourceFile(source, original.path);
          final stat = await file.stat();
          if (stat.size != original.size ||
              await _fileDigest(file) != original.digest) {
            throw StateError('原素材已变化，已保留');
          }
          files.add((file, stat));
        }
        for (final (path, fingerprint) in destinations) {
          if (await _identity.fingerprintPath(path) != fingerprint) {
            throw StateError('无法确认书库中的副本');
          }
        }
        for (final (file, verified) in files) {
          if (!_isSessionActive()) throw StateError('书库已经切换');
          final original = await _sourceFile(source, file.path);
          final current = await original.stat();
          if (current.size != verified.size ||
              current.modified != verified.modified) {
            throw StateError('原素材已变化，已保留');
          }
          await original.delete();
        }
      });
    } catch (error) {
      throw StateError('漫画已导入，未能完整删除原素材：$error');
    }
  }
}

typedef _CopiedFile = ({String path, int size, String digest});

class _CopiedChapter {
  const _CopiedChapter(
    this.original,
    this.name,
    this.size,
    this.pageCount,
    this.fingerprint,
  );

  final ScannedChapter original;
  final String name;
  final int size;
  final int pageCount;
  final String fingerprint;
}

class _CopiedBook {
  const _CopiedBook({
    required this.original,
    required this.slot,
    required this.isArchive,
    required this.digest,
    required this.chapters,
    required this.managedName,
  });

  final ScannedComic original;
  final Directory slot;
  final bool isArchive;
  final String digest;
  final List<_CopiedChapter> chapters;
  final String managedName;
}

class _BookRegistration {
  const _BookRegistration(this.staged, this.name, this.existing, this.chapters);
  final _CopiedBook staged;
  final String name;
  final Comic? existing;
  final List<IndexedChapter>? chapters;
}

Future<File> _sourceFile(String root, String path) async {
  final file = File(path);
  if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.file ||
      path != await file.resolveSymbolicLinks() ||
      !managedPathContains(path, root)) {
    throw const FormatException('原素材路径已变化或包含链接');
  }
  return file;
}

Future<String> _fileDigest(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

Future<List<String>> _existingPaths(Iterable<String> paths) async {
  final resolved = <String>[];
  for (final path in paths.toSet()) {
    if (path.startsWith('content://')) continue;
    resolved.add(path);
    try {
      resolved.add(await File(path).resolveSymbolicLinks());
    } on FileSystemException {
      // A missing source is still an indexed path.
    }
  }
  return resolved;
}

bool _overlap(String first, String second) =>
    managedPathContains(first, second) || managedPathContains(second, first);

Future<bool> _isManagedHere(
  Comic book,
  List<IndexedChapter> chapters,
  String activeRoot,
) async {
  for (final path in [
    book.sourcePath,
    ...chapters.map((entry) => entry.chapter.path),
  ]) {
    try {
      if (!managedPathContains(
        await File(path).resolveSymbolicLinks(),
        activeRoot,
      )) {
        return false;
      }
    } on FileSystemException {
      return false;
    }
  }
  return true;
}

String _basename(String path) => File(path).uri.pathSegments.last;

String _child(Directory directory, String name) =>
    '${directory.path}${Platform.pathSeparator}$name';

void _requireSafeName(String value) {
  if (value.isEmpty ||
      value == '.' ||
      value == '..' ||
      value.contains(RegExp(r'[\\/:\x00-\x1f]'))) {
    throw const FormatException('原素材包含无法导入的文件名');
  }
}
