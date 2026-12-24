import 'dart:io';

import 'package:drift/drift.dart' show Value;

import '../../../../core/database/app_database.dart';
import '../../../../platform/security_scoped_access.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../files/domain/entities/file_entry.dart';
import '../../../sync/data/local/keys/sync_storage_keys.dart';
import '../../../sync/domain/sync_keys.dart';
import '../../domain/directory_move.dart';
import '../../domain/entities/comic.dart';
import '../../domain/entities/library_root.dart';
import '../datasources/library_local_data_source.dart';
import '../local/keys/library_storage_keys.dart';
import 'alternate_comic_sources.dart';
import 'managed_library_location.dart'
    show managedLibraryMigratedContentDirectoryName;

/// Only the path displayed in the confirmation may be unlinked. Associations
/// are updated locally in the same transaction and never emit sync tombstones.
class LocalSourceRemoval {
  LocalSourceRemoval(
    this._db,
    this._files, {
    required String managedDirectory,
    required String incomingDirectory,
    required this.privacyUnlocked,
    this.onRebound,
  }) : _managed = _Location(managedDirectory),
       _incoming = _Location(incomingDirectory);

  final AppDatabase _db;
  final FileSystemService _files;
  final _Location _managed;
  final _Location _incoming;
  final bool Function() privacyUnlocked;
  final AlternateSourceRebound? onRebound;

  bool canDeleteRoot(LibraryRoot root) => _externalFolder(_Location(root.path));

  bool _externalFolder(_Location path) =>
      path.isDeletable && !path.overlaps(_managed) && !path.overlaps(_incoming);

  Future<void> deleteComic(Comic comic) => _db.transaction(() async {
    final current = await _db.comicDao.getById(comic.id);
    if (current == null) return;
    if (current.sourcePath != comic.sourcePath) {
      throw StateError('漫画来源已变化，请重新打开菜单');
    }
    final scope = await _DeletionScope.create(current.sourcePath, _files);
    final roots = await _db.libraryRootDao.getAll();
    if (!scope.location.isDeletable ||
        await scope.contains(_managed.raw) ||
        await scope.contains(_incoming.raw)) {
      throw StateError('此路径也是应用目录，请从漫画来源管理');
    }
    if (await scope.within(_managed.raw) || await scope.within(_incoming.raw)) {
      final storage = [
        _incoming.raw,
        '${_managed.raw}/imports',
        '${_managed.raw}/$managedLibraryMigratedContentDirectoryName',
        '${_managed.raw}/${LibraryDirectoryNames.totalFolderName}',
        '${_managed.raw}/${LibraryDirectoryNames.privacyFolderName}',
      ];
      var managedBook = false;
      for (final folder in storage) {
        if (await scope.within(folder) && !await scope.contains(folder)) {
          managedBook = true;
          break;
        }
      }
      if (!managedBook) throw StateError('此路径属于应用存储，无法作为单本漫画删除');
    }
    for (final root in roots) {
      if (await scope.contains(root.path)) {
        throw StateError('此路径也是来源目录，请从漫画来源管理');
      }
    }
    for (final book in await _db.comicDao.getAll()) {
      if (book.id != comic.id && await scope.overlaps(book.sourcePath)) {
        throw StateError('此来源与其他漫画共用，请从漫画来源管理');
      }
    }
    await _guardWrites(scope, [current]);
    await _guardOtherChapters(scope, {comic.id});
    _checkPrivacy([current]);
    if (await _removeIndexOrPromote(comic.id, scope)) {
      await forgetAlternateComicSources(_db, removedComicIds: {comic.id});
    }
    _checkPrivacy([current]);
    await _unlink(scope.physical.raw);
  });

  Future<void> deleteRoot(LibraryRoot root) async {
    final removed = await _db.transaction(() async {
      final current = await _db.libraryRootDao.getById(root.id);
      if (current == null) return <String>[];
      final scope = await _DeletionScope.create(current.path, _files);
      if (current.path != root.path ||
          !_externalFolder(scope.location) ||
          await scope.overlaps(_managed.raw) ||
          await scope.overlaps(_incoming.raw)) {
        throw StateError('来源目录已变化，或属于应用存储');
      }
      final roots = await _db.libraryRootDao.getAll();
      final affectedRoots = [
        for (final r in roots)
          if (await scope.contains(r.path)) r,
      ];
      // Logical root membership can change independently from physical files.
      final books = [
        for (final book in await _db.comicDao.getAll())
          if (await scope.contains(book.sourcePath)) book,
      ];
      await _guardWrites(scope, books);
      _checkPrivacy(books);
      await _guardOtherChapters(scope, {for (final book in books) book.id});
      final removedBooks = {
        for (final book in books)
          if (await _removeIndexOrPromote(book.id, scope)) book.id,
      };
      await forgetAlternateComicSources(
        _db,
        removedComicIds: removedBooks,
        removedRootIds: {for (final r in affectedRoots) r.id},
      );
      for (final r in affectedRoots) {
        await _db.libraryRootDao.remove(r.id);
      }
      _checkPrivacy(books);
      await _unlink(scope.physical.raw);
      return [for (final r in affectedRoots) r.path];
    });
    for (final path in removed) {
      await SecurityScopedAccess.removeBookmark(path);
    }
  }

  void _checkPrivacy(Iterable<ComicRow> books) {
    if (books.any((book) => book.isPrivate) && !privacyUnlocked()) {
      throw StateError('请先解锁隐私文件夹，再删除此来源');
    }
  }

  Future<bool> _removeIndexOrPromote(int comicId, _DeletionScope scope) async {
    final promoted = await promoteAlternateComicSource(
      _db,
      _files,
      comicId,
      excluded: scope.contains,
      onRebound: onRebound,
    );
    if (!promoted) {
      // Chapter metadata stored in app_settings has no foreign-key cascade.
      final chapters = await _db.chapterDao.getByComic(comicId);
      await _db.batch((batch) {
        batch.deleteWhere(
          _db.appSettings,
          (s) => s.key.isIn([
            LibraryStorageKeys.coverContentIdentity(comicId),
            '${LibraryStorageKeys.missingComicSourcePrefix}$comicId',
            SyncStorageKeys.privacyPending(comicId),
            'reader_config_comic_$comicId',
          ]),
        );
        for (final chapter in chapters) {
          batch.deleteWhere(
            _db.appSettings,
            (s) => s.key.isIn([
              LibraryStorageKeys.chapterContentIdentity(chapter.id),
              '${LibraryStorageKeys.missingChapterSourcePrefix}${chapter.id}',
              SyncStorageKeys.chapterOrigin(chapter.id),
              'reader_pairing_v1_${comicId}_${chapter.id}',
            ]),
          );
        }
      });
      await LibraryLocalDataSource(_db).deleteComic(comicId);
    }
    return !promoted;
  }

  Future<void> _guardWrites(_DeletionScope scope, List<ComicRow> books) async {
    final keys = {for (final b in books) SyncKeys.comicSyncKey(b.sourcePath)};
    final tasks = await (_db.select(
      _db.transferTasks,
    )..where((t) => t.state.isNotIn(['completed', 'canceled']))).get();
    for (final task in tasks) {
      final ownsTarget = await scope.contains(task.targetPath);
      if (!ownsTarget && !keys.contains(task.comicSyncKey)) continue;
      if (task.state != 'paused' && task.state != 'failed') {
        throw StateError('此来源正在参与文件传输，请先暂停传输再删除');
      }
      // A former download targeting the soon-to-be-deleted tree must not be
      // restarted there by a later network recovery.
      if (ownsTarget) {
        await (_db.update(
          _db.transferTasks,
        )..where((t) => t.id.equals(task.id))).write(
          TransferTasksCompanion(
            state: const Value('canceled'),
            error: const Value('本地来源已移除'),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }
    }
  }

  Future<void> _guardOtherChapters(
    _DeletionScope source,
    Set<int> selected,
  ) async {
    final rows = await _db.customSelect('''
      SELECT comic_id, path FROM chapters
      UNION ALL
      SELECT c.comic_id, f.path FROM chapters c
      JOIN file_references f ON f.chapter_id = c.id AND f.path <> c.path
    ''').get();
    for (final row in rows) {
      if (!selected.contains(row.read<int>('comic_id')) &&
          await source.overlaps(row.read<String>('path'))) {
        throw StateError('其他漫画也在使用此来源中的文件，请先整理其来源');
      }
    }
  }

  Future<void> _unlink(String path) async {
    final files = _files;
    if (files is! SourceFileDeletion) throw UnsupportedError('当前来源不支持删除');
    await (files as SourceFileDeletion).deleteSource(path);
  }
}

/// SAF document IDs are scoped to their provider. In addition to hierarchical
/// external-storage document IDs, a tree grant identifies its own descendants
/// even for providers which use opaque child IDs.
class _Location {
  _Location(this.raw) {
    final path = raw;
    if (path.startsWith('content://')) {
      final uri = Uri.parse(path);
      final parts = uri.pathSegments;
      final treeIndex = parts.indexOf('tree');
      if (treeIndex < 0 || treeIndex + 1 >= parts.length) return;
      authority = uri.authority;
      tree = parts[treeIndex + 1];
      final doc = parts.indexOf('document');
      key = doc >= 0 && doc + 1 < parts.length ? parts[doc + 1] : tree!;
      isDeletable = key.isNotEmpty && !key.endsWith(':');
    } else {
      final segments = path.replaceAll(Platform.pathSeparator, '/').split('/');
      if (segments.contains('.') || segments.contains('..')) return;
      final uri = Uri.file(path);
      if (!uri.hasAbsolutePath) return;
      key = uri.normalizePath().toFilePath().replaceAll(
        Platform.pathSeparator,
        '/',
      );
      key = key.replaceFirst(RegExp(r'/+$'), '');
      final volumeRoot =
          Platform.isWindows &&
          (RegExp(r'^[a-zA-Z]:$').hasMatch(key) ||
              (uri.authority.isNotEmpty &&
                  uri.pathSegments.where((p) => p.isNotEmpty).length < 2));
      isDeletable = key.isNotEmpty && !volumeRoot;
    }
  }

  final String raw;
  String? authority;
  String? tree;
  String key = '';
  bool isDeletable = false;

  bool contains(_Location other) =>
      key.isNotEmpty &&
      authority == other.authority &&
      (key == other.key ||
          (tree != null && key == tree && tree == other.tree) ||
          (hierarchical && other.key.startsWith('$key/')));

  bool get hierarchical =>
      authority == null || authority == 'com.android.externalstorage.documents';

  bool overlaps(_Location other) => contains(other) || other.contains(this);
}

/// Resolve the physical parent of the removal target, leaving a terminal link
/// intact so deletion unlinks that link. Other sources may reach the same
/// directory through a different mount spelling or an intermediate link.
class _DeletionScope {
  _DeletionScope(this.location, this.physical, this.files);
  final FileSystemService files;
  final _documentChildren = <String, Future<Set<String>>>{};
  final _Location location;
  final _Location physical;
  final _resolved = <String, Future<_Location>>{};

  static Future<_DeletionScope> create(
    String path,
    FileSystemService files,
  ) async {
    final location = _Location(path);
    if (!location.isDeletable || location.authority != null) {
      return _DeletionScope(location, location, files);
    }
    final file = File(location.key);
    final parent = await file.parent.resolveSymbolicLinks();
    final leaf = location.key.split('/').last;
    return _DeletionScope(location, _Location('$parent/$leaf'), files);
  }

  Future<_Location> _resolve(String raw) => _resolved.putIfAbsent(
    raw,
    () async {
      final location = _Location(raw);
      if (location.authority != null || !location.isDeletable) return location;
      try {
        return _Location(await File(raw).resolveSymbolicLinks());
      } on FileSystemException {
        // Missing descendants (such as a pending download) still belong to the
        // physical location of their first existing ancestor.
        final file = File(raw);
        final parent = file.parent.path;
        if (parent == raw) return location;
        final base = await _resolve(parent);
        return _Location('${base.key}/${location.key.split('/').last}');
      }
    },
  );

  Future<bool> _containsPhysical(_Location outer, _Location inner) async {
    if (outer.contains(inner)) return true;
    if (outer.authority != inner.authority ||
        !outer.isDeletable ||
        !inner.isDeletable) {
      return false;
    }
    if (outer.authority != null) {
      // Providers may assign opaque IDs. Two independently granted trees can
      // overlap, and a slash inside an ID has no hierarchy guarantees.
      if (outer.hierarchical) return false;
      final children = await _documentChildren.putIfAbsent(
        outer.raw,
        () => _loadDocumentChildren(outer),
      );
      return children.contains(inner.key);
    }
    // Some macOS volumes preserve case but compare paths case-insensitively.
    // Verify filesystem identity before treating a case variant as shared.
    final left = outer.key.toLowerCase(), right = inner.key.toLowerCase();
    if (right != left && !right.startsWith('$left/')) return false;
    try {
      final prefix = inner.key
          .split('/')
          .take(outer.key.split('/').length)
          .join('/');
      return await FileSystemEntity.identical(outer.raw, prefix);
    } on FileSystemException {
      return false;
    }
  }

  Future<Set<String>> _loadDocumentChildren(_Location parent) async {
    final entry = await files.stat(parent.raw);
    if (entry == null) {
      throw StateError('无法确认文件所属目录，请先检查漫画来源的授权');
    }
    if (entry.type != FileEntryType.directory) return const {};
    final pending = [parent.raw];
    final result = <String>{parent.key};
    while (pending.isNotEmpty) {
      final rows = await files.listDirectory(
        pending.removeLast(),
        includeMetadata: false,
      );
      for (final row in rows) {
        if (result.add(_Location(row.path).key) &&
            row.type == FileEntryType.directory) {
          pending.add(row.path);
        }
      }
    }
    return result;
  }

  Future<bool> contains(String path) async =>
      location.contains(_Location(path)) ||
      await _containsPhysical(physical, await _resolve(path));

  Future<bool> within(String path) async =>
      _Location(path).contains(location) ||
      await _containsPhysical(await _resolve(path), physical);

  Future<bool> overlaps(String path) async =>
      await contains(path) || await within(path);
}
