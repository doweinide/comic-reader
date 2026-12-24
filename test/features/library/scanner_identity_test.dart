import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/archive_import_service_impl.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/library/application/models/scan_models.dart';
import 'package:flutter_starter/features/library/application/usecases/scan_library.dart';
import 'package:flutter_starter/features/library/application/usecases/open_comic_file.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/library_root_repository_impl.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/library/data/services/library_index_identity_store.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/library_root.dart';
import 'package:flutter_starter/features/library/domain/contracts/thumbnail_service.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';

class _CompletedScanner extends Fake implements LibraryScanner {
  @override
  Stream<ScanProgress> scan(LibraryRoot root) => Stream.value(
    ScanProgress(phase: ScanPhase.completed, rootPath: root.path),
  );

  @override
  void cancel() {}
}

class _RecordingThumbnails implements ThumbnailService {
  final calls = <bool>[];
  final cached = <int>{};
  int? failCacheCheck;
  int? failGeneration;

  @override
  Future<bool> exists(int comicId) async {
    if (comicId == failCacheCheck) throw FileSystemException('缓存不可读');
    return cached.contains(comicId);
  }

  @override
  Future<bool> generate(
    Comic comic,
    Chapter? firstChapter, {
    bool force = false,
  }) async {
    if (comic.id == failGeneration) throw FileSystemException('缓存不可写');
    cached.add(comic.id);
    calls.add(force);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected thumbnail operation');
}

class _SelectCounter extends QueryInterceptor {
  int count = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    count++;
    return super.runSelect(executor, statement, args);
  }
}

class _RacingHashes extends ComicHashService {
  _RacingHashes(super.db, this.duringHash);
  final Future<void> Function() duringHash;

  @override
  Future<String?> fingerprintPathCancellable(
    String path, {
    bool Function()? isCancelled,
  }) async {
    final digest = await super.fingerprintPathCancellable(
      path,
      isCancelled: isCancelled,
    );
    await duringHash();
    return digest;
  }
}

class _RejectingHashes extends ComicHashService {
  _RejectingHashes(super.db);
  @override
  Future<String?> fingerprintPath(String path) async => null;
}

class _CancelingHashes extends ComicHashService {
  _CancelingHashes(super.db, this.afterRead);
  final void Function() afterRead;
  int reads = 0;
  @override
  Future<String?> fingerprintPath(String path) async {
    final result = await super.fingerprintPath(path);
    reads++;
    afterRead();
    return result;
  }
}

class _RecordingDirectoryListings extends FileSystemServiceImpl {
  final listings = <(String, bool)>[];

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) {
    listings.add((path, includeMetadata));
    return super.listDirectory(path, includeMetadata: includeMetadata);
  }
}

class _SafContents implements FileSystemService, FileContentHashing {
  final pages = <String, List<int>>{
    'content://tree/1.png': [1, 2],
    'content://tree/2.png': [3, 4],
  };
  int calls = 0;
  @override
  Future<bool> isDirectory(String path) async => path == 'content://tree';
  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async => [
    for (final entry in pages.entries)
      FileEntry(
        name: entry.key.split('/').last,
        path: entry.key,
        type: FileEntryType.image,
        size: 2,
        modifiedAt: DateTime(2026),
      ),
  ];
  @override
  Future<String> contentSha256(String path) async {
    calls++;
    return sha256.convert(pages[path]!).toString();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected cached or whole-file IO');
}

void main() {
  late AppDatabase db;
  late _SelectCounter selects;
  late Directory temp;
  late Directory source;
  late LibraryRoot root;
  late ComicRepositoryImpl comics;
  late ChapterRepositoryImpl chapters;
  late LibraryRootRepositoryImpl roots;
  late ComicHashService hashes;
  late LibraryIndexIdentityStore identity;
  late LibraryScanner scanner;

  setUp(() async {
    selects = _SelectCounter();
    db = AppDatabase.forTesting(NativeDatabase.memory().interceptWith(selects));
    temp = await Directory.systemTemp.createTemp('scanner_identity_');
    source = await Directory('${temp.path}/root').create();
    final local = LibraryLocalDataSource(db);
    comics = ComicRepositoryImpl(local);
    chapters = ChapterRepositoryImpl(local);
    roots = LibraryRootRepositoryImpl(
      local,
      files: const FileSystemServiceImpl(),
    );
    root = (await roots.addRoot(source.path)).dataOrNull!;
    hashes = ComicHashService(db);
    identity = LibraryIndexIdentityStore(db, hashes);
    scanner = LibraryScanner(
      fileSystem: const FileSystemServiceImpl(),
      comicRepository: comics,
      chapterRepository: chapters,
      libraryRootRepository: roots,
      identity: identity,
      importsPath: '${temp.path}/imports',
      syncIncomingPath: '${temp.path}/sync_incoming',
      privacyPath: '${temp.path}/private',
      migratedPath: '${source.path}/migration',
    );
  });
  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });
  Future<ScanResult> scan([LibraryRoot? target]) async {
    final result = await scanner.scan(target ?? root).toList();
    expect(result.last.phase, ScanPhase.completed, reason: result.last.error);
    return result.last.result!;
  }

  Future<Directory> book(String name, List<List<int>> pages) async {
    final dir = await Directory('${source.path}/$name').create();
    for (var i = 0; i < pages.length; i++) {
      await File('${dir.path}/$i.png').writeAsBytes(pages[i]);
    }
    return dir;
  }

  Future<List<Comic>> books() async => (await comics.getComics()).dataOrNull!;
  Future<List<Chapter>> pagesOf(int comicId) async =>
      (await chapters.getChapters(comicId)).dataOrNull!;

  test('迁移后的目录保留现有章节与逻辑书架分组', () async {
    final migrated = await Directory(
      '${source.path}/migration/roots/7/Comic',
    ).create(recursive: true);
    final chapter = await File('${migrated.path}/Volume.cbz').writeAsBytes([1]);
    final tracked = (await roots.addRoot(migrated.parent.path)).dataOrNull!;
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '原书名',
            sortKey: '0',
            sourcePath: migrated.path,
            libraryRootId: Value(root.id),
          ),
        );
    final chapterId = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '原章节',
            sortKey: '0',
            path: chapter.path,
          ),
        );
    expect((await scan(tracked)).comicsScanned, 0);
    final result = await scan();
    expect(result.comicsScanned, 0);
    expect(result.comicsAdded, 0);
    expect(result.comicsMissing, 0);
    expect(result.chaptersMissing, 0);
    final current = (await books()).single;
    expect(current.id, comicId);
    expect(current.libraryRootId, root.id);
    expect(current.title, '原书名');
    expect((await pagesOf(comicId)).single.id, chapterId);
  });

  test(
    'logical move out of privacy keeps reachable managed sources discoverable',
    () async {
      final privateBook = await Directory(
        '${temp.path}/private/series',
      ).create(recursive: true);
      final good = await File(
        '${privateBook.path}/part1.zip',
      ).writeAsBytes([1]);
      final comicId = await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: 'series',
              sortKey: 'series',
              sourcePath: privateBook.path,
              libraryRootId: Value(root.id),
            ),
          );
      Future<int> addChapter(String path, String key) => db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: comicId,
              title: key,
              path: path,
              sortKey: key,
            ),
          );
      final present = await addChapter(good.path, '1');
      final missing = await addChapter('${privateBook.path}/part2.zip', '2');
      final result = await scan();
      expect(result.comicsMissing, 0);
      expect(result.chaptersMissing, 1);
      expect(await identity.watchMissingComics().first, isEmpty);
      expect(await identity.watchMissingChapters().first, {missing});
      expect((await pagesOf(comicId)).map((row) => row.id), contains(present));
    },
  );

  for (final importFirst in [true, false]) {
    test(
      'import and scan reuse one archive when importFirst=$importFirst',
      () async {
        final sourceFile = await File('${source.path}/source.zip').writeAsBytes(
          ZipEncoder().encode(Archive()..addFile(ArchiveFile('1.png', 1, [1]))),
        );
        final renamed = await sourceFile.copy('${temp.path}/renamed.cbz');
        final open = OpenComicFile(
          imports: ArchiveImportServiceImpl(
            fileSystem: const FileSystemServiceImpl(),
            storageDirectory: Directory('${temp.path}/imports'),
          ),
          comics: comics,
          chapters: chapters,
          identity: identity,
        );
        if (!importFirst) await scan();
        final imported = (await open(renamed.path)).dataOrNull!;
        final chapter = (await pagesOf(imported.id)).single;
        await scan();
        expect((await books()).single.id, imported.id);
        expect((await pagesOf(imported.id)).single.id, chapter.id);
        expect(await sourceFile.exists(), isTrue);
      },
    );
  }

  test(
    'two external roots share one book and its annotations across rescans and root removal',
    () async {
      final first = await book('edition one', [
        [1, 2],
        [3, 4],
      ]);
      await scan();
      final kept = (await books()).single;
      final chapter = (await pagesOf(kept.id)).single;
      await db.appSettingDao.set(
        'library_bookmark_v1_${kept.id}_${chapter.id}_0',
        '{"note":"here"}',
      );
      final other = await Directory('${temp.path}/second').create();
      final otherRoot = (await roots.addRoot(other.path)).dataOrNull!;
      final duplicate = await Directory('${other.path}/another title').create();
      for (var i = 0; i < 2; i++) {
        await File('${first.path}/$i.png').copy('${duplicate.path}/$i.png');
      }
      final different = await Directory('${other.path}/edition one').create();
      await File('${different.path}/0.png').writeAsBytes([1, 2]);
      await File('${different.path}/1.png').writeAsBytes([4, 3]);
      await scan(otherRoot);
      await scan();
      await scan(otherRoot);
      expect(await books(), hasLength(2));
      expect((await pagesOf(kept.id)).single.path, first.path);
      expect((await roots.removeRoot(root.id)).isSuccess, isTrue);
      expect(
        (await books()).singleWhere((b) => b.id == kept.id).sourcePath,
        duplicate.path,
      );
      expect((await pagesOf(kept.id)).single.id, chapter.id);
      expect(
        await db.appSettingDao.get(
          'library_bookmark_v1_${kept.id}_${chapter.id}_0',
        ),
        '{"note":"here"}',
      );
      await scan(otherRoot);
      expect(await books(), hasLength(2));
      expect(await Directory(first.path).exists(), isTrue);
    },
  );

  test(
    'a verified copy of a private book never creates a public row, including after promotion',
    () async {
      final path = await File('${source.path}/One.cbz').writeAsBytes([7]);
      await scan();
      final original = (await books()).single;
      await (db.update(db.comics)..where((c) => c.id.equals(original.id)))
          .write(const ComicsCompanion(isPrivate: Value(true)));
      final dir = await Directory('${temp.path}/second').create();
      await path.copy('${dir.path}/Two.cbz');
      final second = (await roots.addRoot(dir.path)).dataOrNull!;
      await scan(second);
      expect((await books()).single.isPrivate, isTrue);
      expect((await roots.removeRoot(root.id)).isSuccess, isTrue);
      final promoted = (await books()).single;
      expect(promoted.id, original.id);
      expect(promoted.isPrivate, isTrue);
      expect(promoted.sourcePath, '${dir.path}/Two.cbz');
    },
  );

  test(
    'scans preserve managed chapters and ignore unregistered private or incoming files',
    () async {
      final original = await book('series', [
        [1],
      ]);
      await scan();
      final comic = (await books()).single;
      final chapter = (await pagesOf(comic.id)).single;
      final incoming = await Directory('${temp.path}/sync_incoming').create();
      final overlay = await Directory(
        '${incoming.path}/series/${chapter.sortKey}',
      ).create(recursive: true);
      await File('${overlay.path}/0.png').writeAsBytes([1]);
      await File('${overlay.path}/1.png').writeAsBytes([2]);
      await (db.update(
        db.chapters,
      )..where((c) => c.id.equals(chapter.id))).write(
        ChaptersCompanion(path: Value(overlay.path), pageCount: const Value(2)),
      );
      final incomingRoot = (await roots.addRoot(incoming.path)).dataOrNull!;
      final privateDir = await Directory('${temp.path}/private').create();
      await File('${privateDir.path}/hidden.zip').writeAsBytes([1]);
      final privateRoot = (await roots.addRoot(privateDir.path)).dataOrNull!;
      await scan(incomingRoot);
      await scan(privateRoot);
      await scan();
      expect((await books()).single.id, comic.id);
      final registered = (await pagesOf(comic.id)).single;
      expect(registered.id, chapter.id);
      expect(registered.path, overlay.path);
      expect(registered.pageCount, 2);
      expect(await original.exists(), isTrue);
      expect(await identity.watchMissingChapters().first, isEmpty);
    },
  );
  Future<void> saveUserData(Comic comic, Chapter chapter) async {
    await (db.update(db.comics)..where((t) => t.id.equals(comic.id))).write(
      const ComicsCompanion(
        author: Value('user author'),
        favorite: Value(true),
        isPrivate: Value(true),
      ),
    );
    await db.readingProgressDao.upsert(
      ReadingProgressesCompanion.insert(
        comicId: comic.id,
        chapterId: Value(chapter.id),
        page: const Value(1),
        pageFraction: const Value(.61),
        viewportFraction: const Value(.15),
      ),
    );
    await db.comicFavoritePageDao.addPage(
      comicId: comic.id,
      chapterId: chapter.id,
      page: 1,
    );
    await db.appSettingDao.set(
      'reader_pairing_v1_${comic.id}_${chapter.id}',
      '{"sourceKeys":["1.png"]}',
    );
  }

  test(
    'rename reconnects book/chapter IDs, progress, likes, privacy and user metadata',
    () async {
      final dir = await book('Before', [
        [1, 2],
        [3, 4],
      ]);
      await scan();
      final comic = (await books()).single;
      final chapter = (await pagesOf(comic.id)).single;
      await saveUserData(comic, chapter);
      await dir.rename('${source.path}/After');
      final result = await scan();
      expect(result.comicsAdded, 0);
      final restored = (await books()).single;
      expect(restored.id, comic.id);
      expect(restored.author, 'user author');
      expect(restored.favorite, isTrue);
      expect(restored.isPrivate, isTrue);
      expect(restored.title, 'After');
      final newChapter = (await pagesOf(comic.id)).single;
      expect(newChapter.id, chapter.id);
      expect(newChapter.path, '${source.path}/After');
      final progress = await db.readingProgressDao.getByComic(comic.id);
      expect(progress!.chapterId, chapter.id);
      expect(progress.pageFraction, .61);
      expect(
        (await db.comicFavoritePageDao.getByComic(comic.id)).single.chapterId,
        chapter.id,
      );
      expect(
        await db.appSettingDao.get(
          'reader_pairing_v1_${comic.id}_${chapter.id}',
        ),
        isNotNull,
      );
      expect(await identity.watchMissingComics().first, isEmpty);
    },
  );

  test(
    'same-path rescans preserve private flag, author and favorites',
    () async {
      await book('T', [
        [1, 2],
        [3, 4],
      ]);
      await scan();
      final comic = (await books()).single;
      await saveUserData(comic, (await pagesOf(comic.id)).single);
      await scan();
      final current = (await books()).single;
      expect(current.author, 'user author');
      expect(current.isPrivate, isTrue);
      expect(current.favorite, isTrue);
    },
  );

  test(
    'case-only directory and archive renames use physical identity safely',
    () async {
      final dir = await book('CaseBook', [
        [1, 2],
        [3, 4],
      ]);
      final archive = await File(
        '${source.path}/OneShot.CBZ',
      ).writeAsBytes([8, 7]);
      await scan();
      final before = {for (final comic in await books()) comic.title: comic.id};
      await dir.rename('${source.path}/casebook');
      await archive.rename('${source.path}/oneshot.cbz');
      await scan();
      final after = await books();
      expect(after.length, 2);
      expect(
        after.firstWhere((c) => c.sourcePath.endsWith('/casebook')).id,
        before['CaseBook'],
      );
      expect(
        after.firstWhere((c) => c.sourcePath.endsWith('/oneshot.cbz')).id,
        before['OneShot'],
      );
      expect(await identity.watchMissingComics().first, isEmpty);
      expect(await identity.watchMissingChapters().first, isEmpty);
    },
  );

  test(
    'cross-root move reconnects even after scanning the empty old root',
    () async {
      final dir = await book('Before', [
        [1, 2],
        [3, 4],
      ]);
      await scan();
      final comic = (await books()).single;
      final chapterId = (await pagesOf(comic.id)).single.id;
      final second = await Directory('${temp.path}/second').create();
      final nextRoot = (await roots.addRoot(second.path)).dataOrNull!;
      await dir.rename('${second.path}/New title');
      final missing = await scan();
      expect(missing.comicsRemoved, 0);
      expect(missing.comicsMissing, 1);
      expect((await books()).single.id, comic.id);
      expect(await identity.watchMissingComics().first, {comic.id});
      await scan(nextRoot);
      expect((await books()).single.libraryRootId, nextRoot.id);
      expect((await pagesOf(comic.id)).single.id, chapterId);
      expect(await identity.watchMissingComics().first, isEmpty);
    },
  );

  test(
    'chapter rename reconnects a unique strong identity independently',
    () async {
      final dir = await Directory('${source.path}/Series').create();
      final first = await Directory('${dir.path}/ch1').create();
      final second = await Directory('${dir.path}/ch2').create();
      await File('${first.path}/1.png').writeAsBytes([1, 2]);
      await File('${second.path}/1.png').writeAsBytes([3, 4]);
      await scan();
      final comic = (await books()).single;
      final before = await pagesOf(comic.id);
      await first.rename('${dir.path}/ch8');
      await scan();
      final after = await pagesOf(comic.id);
      expect(after.length, 2);
      expect(after.firstWhere((c) => c.title == 'ch8').id, before.first.id);
      expect(await identity.watchMissingChapters().first, isEmpty);
    },
  );

  test(
    'unchanged rescan keeps read page count and avoids catalog writes',
    () async {
      await File('${source.path}/Book.cbz').writeAsBytes([1, 2, 3]);
      await scan();
      final comic = (await books()).single;
      final chapter = (await pagesOf(comic.id)).single;
      await (db.update(db.chapters)..where((row) => row.id.equals(chapter.id)))
          .write(const ChaptersCompanion(pageCount: Value(32)));
      final writes = <String>[];
      final subscription = db.tableUpdates().listen((changes) {
        writes.addAll(changes.map((change) => change.table));
      });
      addTearDown(subscription.cancel);
      final result = await scan();
      expect(result.comicsUpdated, 0);
      expect(result.chaptersUpdated, 0);
      expect((await pagesOf(comic.id)).single.pageCount, 32);
      expect(writes, isNot(contains('comics')));
      expect(writes, isNot(contains('chapters')));
      expect(writes, isNot(contains('file_references')));
    },
  );

  test('equal size and mtime do not reconnect different contents', () async {
    final dir = await book('Old', [
      [1, 2],
      [3, 4],
    ]);
    await scan();
    final old = (await books()).single;
    final changed = await dir.rename('${source.path}/New');
    final page = File('${changed.path}/0.png');
    final modified = (await page.stat()).modified;
    await page.writeAsBytes([9, 8]);
    await page.setLastModified(modified);
    await scan();
    expect((await books()).length, 2);
    expect(await identity.watchMissingComics().first, {old.id});
    expect(
      (await books()).firstWhere((c) => c.title == 'New').id,
      isNot(old.id),
    );
  });

  test(
    'duplicate previous identities remain ambiguous instead of merging',
    () async {
      final a = await book('A', [
        [1, 2],
      ]);
      final b = await book('B', [
        [1, 2],
      ]);
      await scan();
      final oldIds = (await books()).map((c) => c.id).toSet();
      await a.rename('${source.path}/C');
      await b.delete(recursive: true);
      await scan();
      expect((await books()).length, 3);
      expect(await identity.watchMissingComics().first, oldIds);
    },
  );

  test(
    'duplicate incoming identities do not claim one missing original twice',
    () async {
      final dir = await book('A', [
        [1, 2],
      ]);
      await scan();
      final original = (await books()).single;
      await dir.delete(recursive: true);
      await book('B', [
        [1, 2],
      ]);
      await book('C', [
        [1, 2],
      ]);
      await scan();
      expect((await books()).length, 3);
      expect(await identity.watchMissingComics().first, {original.id});
    },
  );

  test(
    'missing chapter retains progress and explicit removal only removes indices',
    () async {
      final dir = await book('A', [
        [1, 2],
        [3, 4],
      ]);
      await scan();
      final comic = (await books()).single;
      final chapter = (await pagesOf(comic.id)).single;
      await saveUserData(comic, chapter);
      await identity.markComicMissing(comic.id, true);
      await identity.forgetComic(comic.id);
      expect(await books(), isEmpty);
      expect(await db.readingProgressDao.getByComic(comic.id), isNull);
      expect(await dir.exists(), isTrue);
      expect(await identity.watchMissingComics().first, isEmpty);
    },
  );

  test(
    'every chapter receives content hash and non-first changes refresh revision',
    () async {
      final dir = await Directory('${source.path}/Series').create();
      for (var i = 1; i <= 3; i++) {
        await File('${dir.path}/$i.cbz').writeAsBytes([i, 2]);
      }
      await scan();
      final comic = (await books()).single;
      final entries = await pagesOf(comic.id);
      for (final chapter in entries) {
        expect(
          await identity.savedFingerprint(chapter),
          startsWith('sha256-file:'),
        );
      }
      final target = entries.last;
      final before = await identity.watchSourceRevision(target.path).first;
      final file = File(target.path);
      final modified = (await file.stat()).modified;
      await file.writeAsBytes([9, 2]);
      await file.setLastModified(modified);
      await scan();
      expect(
        await identity.watchSourceRevision(target.path).first,
        isNot(before),
      );
      expect((await pagesOf(comic.id)).last.id, target.id);
    },
  );

  test(
    'directory identity reads ordered image contents, not hidden files or timestamps',
    () async {
      final dir = await book('A', [
        [1, 2],
        [3, 4],
      ]);
      final before = await hashes.fingerprintPath(dir.path);
      await File('${dir.path}/.hidden.png').writeAsBytes([9]);
      await File('${dir.path}/notes.txt').writeAsBytes([5]);
      expect(await hashes.fingerprintPath(dir.path), before);
      final file = File('${dir.path}/1.png');
      final modified = (await file.stat()).modified;
      await file.writeAsBytes([3, 5]);
      await file.setLastModified(modified);
      expect(await hashes.fingerprintPath(dir.path), isNot(before));
    },
  );

  test('directory fingerprint pass skips metadata used by discovery', () async {
    final dir = await book('A', [
      [1, 2, 3],
      [4, 5],
    ]);
    final fs = _RecordingDirectoryListings();
    identity = LibraryIndexIdentityStore(
      db,
      ComicHashService(db, fileSystem: fs),
    );
    scanner = LibraryScanner(
      fileSystem: fs,
      comicRepository: comics,
      chapterRepository: chapters,
      libraryRootRepository: roots,
      identity: identity,
    );

    await scan();

    expect(fs.listings, [
      (source.path, true),
      (dir.path, true),
      (dir.path, false),
    ]);
    final comic = (await books()).single;
    final chapter = (await pagesOf(comic.id)).single;
    expect(chapter.fileSize, 5);
    expect(chapter.pageCount, 2);
    expect(
      await identity.savedFingerprint(chapter),
      startsWith('sha256-pages:'),
    );
  });

  test(
    'failed fresh content check invalidates a prior identity instead of reusing it',
    () async {
      final dir = await book('A', [
        [1, 2],
      ]);
      await scan();
      final comic = (await books()).single;
      final chapter = (await pagesOf(comic.id)).single;
      final rejecting = LibraryIndexIdentityStore(db, _RejectingHashes(db));
      final failedHashScanner = LibraryScanner(
        fileSystem: const FileSystemServiceImpl(),
        comicRepository: comics,
        chapterRepository: chapters,
        libraryRootRepository: roots,
        identity: rejecting,
      );
      await failedHashScanner.scan(root).toList();
      expect(await identity.savedFingerprint(chapter), isNull);
      expect(await identity.watchSourceRevision(chapter.path).first, isNull);
      await dir.rename('${source.path}/B');
      await scan();
      expect((await books()).length, 2);
      expect(await identity.watchMissingComics().first, {comic.id});
    },
  );

  test(
    'file replacement invalidation cannot resurrect an older AppSettings fingerprint',
    () async {
      await book('A', [
        [1, 2],
      ]);
      await scan();
      final comic = (await books()).single;
      final chapter = (await pagesOf(comic.id)).single;
      expect(await identity.savedFingerprint(chapter), isNotNull);
      await (db.update(db.fileReferences)
            ..where((t) => t.chapterId.equals(chapter.id)))
          .write(const FileReferencesCompanion(fileHash: Value(null)));
      expect(await identity.savedFingerprint(chapter), isNull);
      expect(await identity.watchSourceRevision(chapter.path).first, isNull);
      final updated = await hashes.ensureChapterHash(chapter.id, chapter.path);
      expect(updated, isNotNull);
      expect(await identity.watchSourceRevision(chapter.path).first, updated);
    },
  );

  test(
    'single and batched fingerprints verify matching references in one read',
    () async {
      final dir = await book('A', [
        [1, 2],
      ]);
      await book('B', [
        [3, 4],
      ]);
      await scan();
      final [comic, other] = await books();
      final chapter = (await pagesOf(comic.id)).single;
      final digest = await hashes.fingerprintPath(dir.path);
      expect(digest, startsWith('sha256-pages:'));
      final duplicate = await db
          .into(db.fileReferences)
          .insert(
            FileReferencesCompanion.insert(
              chapterId: chapter.id,
              path: chapter.path,
              fileHash: Value(digest),
            ),
          );
      await db.fileReferenceDao.upsert(
        FileReferencesCompanion.insert(
          chapterId: chapter.id,
          path: '${chapter.path}/other',
        ),
      );

      selects.count = 0;
      expect(await identity.savedFingerprint(chapter), digest);
      expect(selects.count, 1);
      selects.count = 0;
      final index = await identity.readChapterIndex();
      expect(selects.count, 1);
      expect(index[comic.id]!.single.fingerprint, digest);
      expect(index[other.id]!.single.fingerprint, startsWith('sha256-pages:'));

      await (db.update(db.fileReferences)
            ..where((row) => row.id.equals(duplicate)))
          .write(const FileReferencesCompanion(fileHash: Value(null)));
      expect(await identity.savedFingerprint(chapter), isNull);
      expect(
        (await identity.readChapterIndex())[comic.id]!.single.fingerprint,
        isNull,
      );
      await db.fileReferenceDao.removeByChapter(chapter.id);
      expect(await identity.savedFingerprint(chapter), isNull);
      final unreferenced =
          (await identity.readChapterIndex())[comic.id]!.single;
      expect(unreferenced.chapter.id, chapter.id);
      expect(unreferenced.fingerprint, isNull);
    },
  );

  test(
    'cancel during identity reads stops before mutating indices or reading the next chapter',
    () async {
      await book('A', [
        [1, 2],
      ]);
      await book('B', [
        [3, 4],
      ]);
      late LibraryScanner cancellable;
      final cancelHashes = _CancelingHashes(db, () => cancellable.cancel());
      cancellable = LibraryScanner(
        fileSystem: const FileSystemServiceImpl(),
        comicRepository: comics,
        chapterRepository: chapters,
        libraryRootRepository: roots,
        identity: LibraryIndexIdentityStore(db, cancelHashes),
      );
      final progress = await cancellable.scan(root).toList();
      expect(progress.last.phase, ScanPhase.canceled);
      expect(cancelHashes.reads, 1);
      expect(await books(), isEmpty);
      expect((await roots.getRoots()).dataOrNull!.single.lastScanAt, isNull);
    },
  );

  test('混合章节漫画从压缩包首章取首页，重扫纠正旧的后章封面', () async {
    final comicDir = await Directory('${source.path}/Mixed').create();
    final nextDir = await Directory('${comicDir.path}/02').create();
    final page = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
    );
    final later = await File('${nextDir.path}/1.png').writeAsBytes(page);
    final archive = Archive()..addFile(ArchiveFile('1.png', page.length, page));
    final first = await File(
      '${comicDir.path}/01.cbz',
    ).writeAsBytes(ZipEncoder().encode(archive));
    await scan();
    final comic = (await books()).single;
    final firstChapter = (await pagesOf(comic.id)).first;
    expect(firstChapter.path, first.path);
    expect(comic.coverPath, isNull);
    // 旧版本可能把第二章首图写进 coverPath，却记录了正确的首章摘要。
    await (db.update(db.comics)..where((row) => row.id.equals(comic.id))).write(
      ComicsCompanion(coverPath: Value(later.path)),
    );
    await db.appSettingDao.set(
      LibraryStorageKeys.coverContentIdentity(comic.id),
      (await identity.savedFingerprint(firstChapter))!,
    );
    await scan();
    expect((await books()).single.coverPath, isNull);
    expect(await identity.savedCoverFingerprint(comic.id), isNull);
  });

  test(
    'post-scan schedules every chapter and refreshes existing covers only after content changes',
    () async {
      final dir = await book('A', [
        [1, 2],
        [3, 4],
      ]);
      final thumbs = _RecordingThumbnails();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          comicRepositoryProvider.overrideWithValue(comics),
          chapterRepositoryProvider.overrideWithValue(chapters),
          libraryScannerProvider.overrideWithValue(scanner),
          libraryIndexIdentityProvider.overrideWithValue(identity),
          comicHashServiceProvider.overrideWithValue(hashes),
          thumbnailServiceProvider.overrideWithValue(thumbs),
        ],
      );
      final subscription = container.listen(scanControllerProvider, (_, _) {});
      final controller = container.read(scanControllerProvider.notifier);
      await controller.scan(root);
      await controller.postScanTasks;
      expect(thumbs.calls, [true]);
      await controller.scan(root);
      await controller.postScanTasks;
      expect(thumbs.calls, [true]);
      thumbs.cached.clear();
      await controller.scan(root);
      await controller.postScanTasks;
      expect(thumbs.calls, [true, false]);
      final page = File('${dir.path}/0.png');
      final modified = (await page.stat()).modified;
      await page.writeAsBytes([8, 9]);
      await page.setLastModified(modified);
      await controller.scan(root);
      await controller.postScanTasks;
      expect(thumbs.calls, [true, false, true]);
      final comic = (await books()).single;
      final chapter = (await pagesOf(comic.id)).single;
      expect(
        await identity.savedCoverFingerprint(comic.id),
        await identity.savedFingerprint(chapter),
      );
      subscription.close();
      container.dispose();
    },
  );

  test('已建索引的扫描后维护按批读库，重复执行不再写封面版本', () async {
    for (var i = 1; i <= 5; i++) {
      await book('Book$i', [
        [i],
      ]);
    }
    await scan();
    final thumbnails = _RecordingThumbnails();
    final container = ProviderContainer(
      overrides: [
        libraryScannerProvider.overrideWithValue(_CompletedScanner()),
        libraryIndexIdentityProvider.overrideWithValue(identity),
        comicHashServiceProvider.overrideWithValue(hashes),
        thumbnailServiceProvider.overrideWithValue(thumbnails),
      ],
    );
    addTearDown(container.dispose);
    container.listen(scanControllerProvider, (_, _) {});
    final controller = container.read(scanControllerProvider.notifier);
    await controller.scan(root);
    await controller.postScanTasks;
    expect(thumbnails.calls, List.filled(5, true));

    final updates = <String>[];
    final subscription = db.tableUpdates().listen((batch) {
      updates.addAll(batch.map((change) => change.table));
    });
    addTearDown(subscription.cancel);
    selects.count = 0;
    await controller.scan(root);
    await controller.postScanTasks;
    expect(thumbnails.calls, List.filled(5, true));
    // Books with cover versions, their validated chapters, and the end cursor.
    expect(selects.count, 3);
    expect(updates, isEmpty);

    final firstBatch = await identity.maintenanceBatchAfter(0, limit: 2);
    final nextBatch = await identity.maintenanceBatchAfter(
      firstBatch.last.comic.id,
      limit: 2,
    );
    expect(
      [...firstBatch, ...nextBatch].map((item) => item.comic.id).toSet(),
      hasLength(4),
    );
  });

  test('先更新每本封面再补缺失摘要，并发登记的新摘要优先', () async {
    await book('A', [
      [1],
    ]);
    await book('B', [
      [2],
    ]);
    await scan();
    final batch = await identity.maintenanceBatchAfter(0);
    final chapter = batch.first.chapters.single.chapter;
    await identity.clearFingerprint(chapter);
    final thumbnails = _RecordingThumbnails();
    final newer = 'sha256-pages:${'f' * 64}';
    final racingHashes = _RacingHashes(db, () async {
      expect(thumbnails.cached, {for (final book in batch) book.comic.id});
      await identity.saveFingerprint(chapter, newer);
    });
    final container = ProviderContainer(
      overrides: [
        libraryScannerProvider.overrideWithValue(_CompletedScanner()),
        libraryIndexIdentityProvider.overrideWithValue(
          LibraryIndexIdentityStore(db, racingHashes),
        ),
        thumbnailServiceProvider.overrideWithValue(thumbnails),
      ],
    );
    addTearDown(container.dispose);
    container.listen(scanControllerProvider, (_, _) {});
    final controller = container.read(scanControllerProvider.notifier);
    await controller.scan(root);
    await controller.postScanTasks;
    expect(await identity.savedFingerprint(chapter), newer);
  });

  test('单本封面缓存读写失败后仍生成其余封面并补齐缺失摘要', () async {
    for (var i = 1; i <= 3; i++) {
      await book('Book$i', [
        [i],
      ]);
    }
    await scan();
    final batch = await identity.maintenanceBatchAfter(0);
    final first = batch.first.chapters.single;
    await identity.clearFingerprint(first.chapter);
    final thumbnails = _RecordingThumbnails()
      ..failCacheCheck = batch.first.comic.id
      ..failGeneration = batch[1].comic.id;
    final container = ProviderContainer(
      overrides: [
        libraryScannerProvider.overrideWithValue(_CompletedScanner()),
        libraryIndexIdentityProvider.overrideWithValue(identity),
        thumbnailServiceProvider.overrideWithValue(thumbnails),
      ],
    );
    addTearDown(container.dispose);
    container.listen(scanControllerProvider, (_, _) {});
    final controller = container.read(scanControllerProvider.notifier);
    await controller.scan(root);
    await controller.postScanTasks;
    expect(thumbnails.cached, {batch.last.comic.id});
    expect(await identity.savedFingerprint(first.chapter), first.fingerprint);
    expect(await identity.savedCoverFingerprint(batch[1].comic.id), isNull);

    thumbnails
      ..failCacheCheck = null
      ..failGeneration = null;
    await controller.scan(root);
    await controller.postScanTasks;
    expect(thumbnails.cached, {for (final book in batch) book.comic.id});
  });

  test('封面生成期间首章摘要变化时丢弃旧版本标记', () async {
    await book('A', [
      [1],
    ]);
    await scan();
    final before = (await identity.maintenanceBatchAfter(0)).single;
    final first = before.chapters.single;
    await identity.saveCoverFingerprint(
      before.comic,
      first.chapter,
      first.fingerprint!,
    );
    expect(
      await identity.savedCoverFingerprint(before.comic.id),
      first.fingerprint,
    );
    await identity.clearFingerprint(first.chapter);
    await identity.saveCoverFingerprint(
      before.comic,
      first.chapter,
      first.fingerprint!,
    );
    expect(await identity.savedCoverFingerprint(before.comic.id), isNull);
  });

  test(
    'SAF directory fingerprints use fresh native content, never weak cached bytes',
    () async {
      final fs = _SafContents();
      final saf = ComicHashService(db, fileSystem: fs);
      final first = await saf.fingerprintPath('content://tree');
      // Device roots and physical page names differ. The same ordered page
      // contents must still match the version exchanged by color indexing.
      final local = await book('other-location', [
        [1, 2],
        [3, 4],
      ]);
      expect(first, await hashes.fingerprintPath(local.path));
      fs.pages['content://tree/2.png'] = [3, 5];
      final second = await saf.fingerprintPath('content://tree');
      expect(first, startsWith('sha256-pages:'));
      expect(second, isNot(first));
      expect(fs.calls, 4);
    },
  );
}
