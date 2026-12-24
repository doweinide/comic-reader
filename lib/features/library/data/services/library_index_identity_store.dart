import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/contracts/library_index_identity.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/comic.dart';
import 'alternate_comic_sources.dart';
import 'comic_hash_service.dart';
import '../local/bookmark_local_store.dart';
import '../local/comic_row_mapping.dart';
import '../local/keys/library_storage_keys.dart';

/// Persist strong identities and missing-source markers without a schema change.
class LibraryIndexIdentityStore implements LibraryIndexIdentity {
  LibraryIndexIdentityStore(
    this._db,
    this._hashes, {
    this.onFingerprintIndexed,
  });
  final AppDatabase _db;
  final ComicHashService _hashes;
  final Future<void> Function(Chapter chapter, String digest)?
  onFingerprintIndexed;
  static const _comicMissing = LibraryStorageKeys.missingComicSourcePrefix;
  static const _chapterMissing = LibraryStorageKeys.missingChapterSourcePrefix;

  @override
  Future<Map<int, List<IndexedChapter>>> readChapterIndex() =>
      _hashes.readChapterIndex();

  @override
  Future<String?> fingerprintPath(String path) => _hashes.fingerprintPath(path);
  @override
  Future<String?> savedFingerprint(Chapter chapter) =>
      _hashes.savedFingerprint(chapter.id, chapter.path);
  @override
  Future<void> saveFingerprint(Chapter chapter, String fingerprint) async {
    await _hashes.saveFingerprint(chapter.id, chapter.path, fingerprint);
    await onFingerprintIndexed?.call(chapter, fingerprint);
  }

  @override
  Future<void> clearFingerprint(Chapter chapter) async {
    await _db.appSettingDao.remove(ComicHashService.identityKey(chapter.id));
    await (_db.update(_db.fileReferences)
          ..where((t) => t.chapterId.equals(chapter.id)))
        .write(const FileReferencesCompanion(fileHash: Value(null)));
  }

  /// A single snapshot supplies covers and validated chapter hashes for this
  /// batch. No transaction is held during image decoding or filesystem reads.
  @override
  Future<List<IndexedComic>> maintenanceBatchAfter(
    int comicId, {
    int limit = 64,
  }) => _db.transaction(() async {
    final comics = _db.comics;
    final settings = _db.appSettings;
    final coverKey =
        const Variable(LibraryStorageKeys.coverContentIdentityPrefix) +
        comics.id.dartCast<String>();
    final query =
        _db.select(comics).join([
            leftOuterJoin(
              settings,
              settings.key.equalsExp(coverKey),
              useColumns: false,
            ),
          ])
          ..addColumns([settings.value])
          ..where(comics.id.isBiggerThanValue(comicId))
          ..orderBy([OrderingTerm.asc(comics.id)])
          ..limit(limit.clamp(1, 128));
    final rows = await query.get();
    if (rows.isEmpty) return [];
    final chapters = await _hashes.readChapterIndex(
      comicIds: [for (final row in rows) row.readTable(comics).id],
    );
    return [
      for (final row in rows)
        (
          comic: row.readTable(comics).toComic(),
          coverFingerprint: row.read(settings.value),
          chapters:
              chapters[row.readTable(comics).id] ?? const <IndexedChapter>[],
        ),
    ];
  });

  @override
  Future<void> fillMissingFingerprint(
    Chapter chapter, {
    required bool Function() isCancelled,
  }) async {
    if (isCancelled() || await savedFingerprint(chapter) != null) return;
    final digest = await _hashes.fingerprintPathCancellable(
      chapter.path,
      isCancelled: isCancelled,
    );
    if (digest == null || isCancelled()) return;
    await _db.transaction(() async {
      final live = await (_db.select(
        _db.chapters,
      )..where((row) => row.id.equals(chapter.id))).getSingleOrNull();
      if (live == null ||
          live.path != chapter.path ||
          live.fileSize != chapter.fileSize ||
          live.fileModifiedAt != chapter.fileModifiedAt ||
          await savedFingerprint(chapter) != null ||
          isCancelled()) {
        return;
      }
      // A newer scan or file transfer wins any race with this background read.
      await _hashes.saveFingerprint(chapter.id, chapter.path, digest);
    });
  }

  @override
  Future<String?> savedCoverFingerprint(int comicId) =>
      _db.appSettingDao.get(LibraryStorageKeys.coverContentIdentity(comicId));

  @override
  Future<void> saveCoverFingerprint(
    Comic comic,
    Chapter first,
    String fingerprint,
  ) => _db.transaction(() async {
    final key = LibraryStorageKeys.coverContentIdentity(comic.id);
    final current = await _db.comicDao.getById(comic.id);
    if (current == null) return;
    final chapters = _db.chapters;
    final currentFirst =
        await (_db.select(chapters)
              ..where((row) => row.comicId.equals(comic.id))
              ..orderBy([
                (row) => OrderingTerm.asc(row.sortKey),
                (row) => OrderingTerm.asc(row.id),
              ])
              ..limit(1))
            .getSingleOrNull();
    // A concurrent rescan can replace the source while a cover is being
    // rendered. Leave its cache eligible for the next maintenance pass.
    if (current.sourcePath != comic.sourcePath ||
        current.coverPath != comic.coverPath ||
        currentFirst?.id != first.id ||
        currentFirst?.path != first.path ||
        await _hashes.savedFingerprint(first.id, first.path) != fingerprint) {
      await _db.appSettingDao.remove(key);
      return;
    }
    await _db.appSettingDao.set(key, fingerprint);
  });

  @override
  Future<void> rememberAlternateSource({
    required Comic owner,
    required List<IndexedChapter> verifiedChapters,
    required int rootId,
    required String sourcePath,
    required String? coverPath,
    required Map<int, String> chapterPaths,
    required Map<int, String> chapterSortKeys,
  }) => _db.transaction(() async {
    final current = await _db.comicDao.getById(owner.id);
    final indexed = (await _hashes.readChapterIndex(
      comicId: owner.id,
    ))[owner.id];
    if (current == null ||
        current.sourcePath != owner.sourcePath ||
        current.isPrivate != owner.isPrivate ||
        current.libraryRootId != owner.libraryRootId ||
        indexed == null ||
        indexed.length != verifiedChapters.length ||
        await _db.libraryRootDao.getById(rootId) == null) {
      throw StateError('目录或书籍已变化，请重新扫描');
    }
    for (var i = 0; i < indexed.length; i++) {
      final live = indexed[i], old = verifiedChapters[i];
      if (live.chapter.id != old.chapter.id ||
          live.chapter.path != old.chapter.path ||
          live.fingerprint != old.fingerprint ||
          live.fingerprint == null) {
        throw StateError('章节已变化，请重新扫描');
      }
    }
    await saveAlternateComicSource(
      _db,
      owner.id,
      rootId: rootId,
      sourcePath: sourcePath,
      coverPath: coverPath,
      chapterPaths: chapterPaths,
      chapterSortKeys: chapterSortKeys,
    );
  });

  @override
  Future<void> reconnect(
    Comic comic,
    List<Chapter> chapters,
  ) => _db.transaction(() async {
    final occupying =
        await (_db.select(_db.comics)..where(
              (t) =>
                  t.sourcePath.equals(comic.sourcePath) &
                  t.id.equals(comic.id).not(),
            ))
            .get();
    if (occupying.isNotEmpty) throw StateError('新来源已被另一漫画占用');
    final current = await _db.comicDao.getById(comic.id);
    if (current == null) throw StateError('待重关联的漫画已移除');
    if (current.coverPath != comic.coverPath) {
      await _db.appSettingDao.remove(
        LibraryStorageKeys.coverContentIdentity(comic.id),
      );
    }
    await (_db.update(_db.comics)..where((t) => t.id.equals(comic.id))).write(
      ComicsCompanion(
        sourcePath: Value(comic.sourcePath),
        title: Value(comic.title),
        sortKey: Value(comic.sortKey),
        coverPath: Value(comic.coverPath),
        libraryRootId: Value(comic.libraryRootId),
        updatedAt: Value(DateTime.now()),
      ),
    );
    for (final chapter in chapters) {
      final old = await (_db.select(
        _db.chapters,
      )..where((t) => t.id.equals(chapter.id))).getSingleOrNull();
      if (old == null || old.comicId != comic.id) throw StateError('章节身份已变化');
      await (_db.update(
        _db.chapters,
      )..where((t) => t.id.equals(chapter.id))).write(
        ChaptersCompanion(
          path: Value(chapter.path),
          title: Value(chapter.title),
          sortKey: Value(chapter.sortKey),
          pageCount: Value(chapter.pageCount),
          fileSize: Value(chapter.fileSize),
          fileModifiedAt: Value(chapter.fileModifiedAt),
        ),
      );
      final refs = await _db.fileReferenceDao.getByChapter(chapter.id);
      if (refs.isEmpty) {
        await _db.fileReferenceDao.upsert(
          FileReferencesCompanion.insert(
            chapterId: chapter.id,
            path: chapter.path,
            fileSize: Value(chapter.fileSize),
            modifiedAt: Value(chapter.fileModifiedAt),
          ),
        );
      } else {
        await (_db.update(
          _db.fileReferences,
        )..where((t) => t.chapterId.equals(chapter.id))).write(
          FileReferencesCompanion(
            path: Value(chapter.path),
            fileSize: Value(chapter.fileSize),
            modifiedAt: Value(chapter.fileModifiedAt),
          ),
        );
      }
      await markChapterMissing(chapter.id, false);
    }
    await markComicMissing(comic.id, false);
  });

  @override
  Future<void> markComicMissing(int comicId, bool missing) =>
      _mark('$_comicMissing$comicId', missing);
  @override
  Future<void> markChapterMissing(int chapterId, bool missing) =>
      _mark('$_chapterMissing$chapterId', missing);
  Future<void> _mark(String key, bool missing) async {
    if (missing) {
      await _db.appSettingDao.set(key, '1');
    } else {
      await _db.appSettingDao.remove(key);
    }
  }

  Stream<Set<int>> _watch(String prefix) =>
      (_db.select(
        _db.appSettings,
      )..where((t) => t.key.like('$prefix%'))).watch().map(
        (rows) => {
          for (final row in rows)
            if (int.tryParse(row.key.substring(prefix.length))
                case final int id)
              id,
        },
      );
  @override
  Stream<Set<int>> watchMissingComics() => _watch(_comicMissing);
  @override
  Stream<Set<int>> watchMissingChapters() => _watch(_chapterMissing);

  @override
  Stream<String?> watchSourceRevision(String path) =>
      (_db.select(
        _db.fileReferences,
      )..where((t) => t.path.equals(path))).watch().map((rows) {
        final hashes = rows.map((row) => row.fileHash).toSet();
        final hash = hashes.length == 1 ? hashes.single : null;
        return hash != null && ComicHashService.isContentFingerprint(hash)
            ? hash
            : null;
      }).distinct();

  @override
  Future<void> forgetComic(int comicId) => _db.transaction(() async {
    final chapters = await _db.chapterDao.getByComic(comicId);
    await BookmarkLocalStore(_db).removeComic(comicId);
    await forgetAlternateComicSources(_db, removedComicIds: {comicId});
    await _db.comicDao.remove(comicId);
    await markComicMissing(comicId, false);
    await _db.appSettingDao.remove(
      LibraryStorageKeys.coverContentIdentity(comicId),
    );
    for (final chapter in chapters) {
      await markChapterMissing(chapter.id, false);
      await _db.appSettingDao.remove(ComicHashService.identityKey(chapter.id));
    }
  });
}
