import 'dart:convert';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/settings/data/managed_library_catalog_copy.dart';

void main() {
  final driftWarn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  late AppDatabase source;
  late AppDatabase destination;
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(
    () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = driftWarn,
  );
  setUp(() {
    source = AppDatabase.forTesting(NativeDatabase.memory());
    destination = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() async {
    await source.close();
    await destination.close();
  });

  test(
    'copies catalog identities, reading data and whitelisted settings',
    () async {
      const oldBook = '/legacy/Library/Original';
      const newRoot = '/bundle/migration/roots/8';
      const newBook = '$newRoot/Original';
      final when = DateTime.utc(2026, 1, 2);
      final digest = 'sha256-file:${'a' * 64}';
      await source
          .into(source.libraryRoots)
          .insert(
            LibraryRootsCompanion.insert(
              id: const Value(8),
              path: '/legacy/Library',
              name: 'Library',
            ),
          );
      await source
          .into(source.comics)
          .insert(
            ComicsCompanion.insert(
              id: const Value(21),
              title: 'Original',
              sortKey: 'custom-order',
              sourcePath: oldBook,
              coverPath: const Value('$oldBook/old-cover.png'),
              author: const Value('Author'),
              libraryRootId: const Value(8),
              isPrivate: const Value(true),
              favorite: const Value(true),
              createdAt: Value(when),
            ),
          );
      await source
          .into(source.comics)
          .insert(
            ComicsCompanion.insert(
              id: const Value(22),
              title: 'Skipped',
              sortKey: 'skipped',
              sourcePath: '/legacy/skipped.cbz',
            ),
          );
      await source
          .into(source.chapters)
          .insert(
            ChaptersCompanion.insert(
              id: const Value(31),
              comicId: 21,
              title: 'Chapter',
              path: '$oldBook/chapter.cbz',
              sortKey: '004',
            ),
          );
      await source.readingProgressDao.upsert(
        ReadingProgressesCompanion.insert(
          comicId: 21,
          chapterId: const Value(31),
          page: const Value(2),
          pageFraction: const Value(.25),
          updatedAt: Value(when),
        ),
      );
      final folder = await source.collectionDao.insert(
        CollectionsCompanion.insert(id: const Value(64), name: 'Collection'),
      );
      await source.collectionDao.addComic(folder, 21);
      await source.collectionDao.addComic(folder, 22);
      final tag = await source.tagDao.insert(
        TagsCompanion.insert(id: const Value(72), name: 'Tag'),
      );
      await source.tagDao.setComicTags(21, [tag]);
      await source.comicFavoritePageDao.addPage(
        comicId: 21,
        chapterId: 31,
        page: 1,
      );
      await source.appSettingDao.set(
        'reader_config',
        '{"mode":"doublePage","unknown":"/legacy/private"}',
      );
      await source.appSettingDao.set(
        'reader_config_comic_22',
        '{"mode":"continuous"}',
      );
      await source.appSettingDao.set(
        'reader_pairing_v1_21_31',
        '{"sourceKeys":["part/001.png","/legacy/private/secret.png"]}',
      );
      final order = LibraryStorageKeys.shelfOrder('all');
      await source.appSettingDao.set(order, '[22,21,21]');
      await source.appSettingDao.set('device_token', 'secret');
      await source.appSettingDao.set(
        LibraryStorageKeys.chapterContentIdentity(31),
        '{"path":"/legacy/old","digest":"stale"}',
      );
      // More than one settings batch, with IDs ordered differently from the page numbers.
      for (var page = 0; page < 18; page++) {
        await source.appSettingDao.set(
          LibraryStorageKeys.bookmark(21, 31, page),
          jsonEncode({
            'id': page,
            'note': 'Page $page',
            'externalPath': '/legacy/secret',
          }),
        );
      }

      await copyManagedLibraryCatalog(
        source: source,
        destination: destination,
        comics: const {
          21: ExportedLibraryComic(
            sourcePath: newBook,
            coverPath: '$newBook/cover.png',
          ),
        },
        chapters: {
          31: ExportedLibraryChapter(
            path: '$newBook/chapter.cbz',
            fileSize: 54,
            modifiedAt: when,
            pageCount: 20,
            digest: digest,
          ),
        },
        rootPaths: const {8: newRoot},
      );

      final book = (await destination.comicDao.getAll()).single;
      expect(book.id, 21);
      expect(book.sourcePath, newBook);
      expect(book.coverPath, '$newBook/cover.png');
      expect(book.author, 'Author');
      expect(book.createdAt, when.toLocal());
      expect(book.isPrivate, isTrue);
      expect(book.favorite, isTrue);
      expect(book.libraryRootId, 8);
      expect((await destination.libraryRootDao.getById(8))!.path, newRoot);
      expect(await destination.collectionDao.getComicIds(64), [21]);
      expect((await destination.tagDao.getByComic(21)).single.id, 72);
      expect(
        (await destination.comicFavoritePageDao.getByComic(21)).single.page,
        1,
      );
      final chapter = (await destination.chapterDao.getByComic(21)).single;
      expect(chapter.id, 31);
      expect(chapter.path, '$newBook/chapter.cbz');
      expect(chapter.fileSize, 54);
      expect(chapter.pageCount, 20);
      expect(chapter.sortKey, '004');
      final progress = (await destination.readingProgressDao.getByComic(21))!;
      expect(progress.chapterId, chapter.id);
      expect(progress.pageFraction, .25);
      expect(
        await ComicHashService(
          destination,
        ).savedFingerprint(chapter.id, chapter.path),
        digest,
      );
      final bookmarks = await BookmarkLocalStore(destination).getByComic(21);
      expect(bookmarks, hasLength(18));
      expect(bookmarks.map((item) => item.note), contains('Page 17'));
      expect(
        await destination.appSettingDao.get('reader_config_comic_22'),
        isNull,
      );
      expect(await destination.appSettingDao.get('device_token'), isNull);
      expect(await destination.appSettingDao.get(order), '[21]');
      expect(
        await destination.appSettingDao.get('reader_pairing_v1_21_31'),
        '{"sourceKeys":["part/001.png"]}',
      );
      final exportedSettings = await destination
          .select(destination.appSettings)
          .get();
      expect(
        exportedSettings.map((setting) => setting.value),
        everyElement(isNot(contains('/legacy/'))),
      );
      expect(await source.appSettingDao.get('device_token'), 'secret');
    },
  );

  test('missing chapter rolls back copied books and logical roots', () async {
    final root = await source.libraryRootDao.insert(
      LibraryRootsCompanion.insert(path: '/legacy', name: 'Library'),
    );
    final comic = await source
        .into(source.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Book',
            sortKey: 'book',
            sourcePath: '/legacy/book.cbz',
            libraryRootId: Value(root),
          ),
        );
    await expectLater(
      copyManagedLibraryCatalog(
        source: source,
        destination: destination,
        comics: {
          comic: const ExportedLibraryComic(sourcePath: '/bundle/book.cbz'),
        },
        chapters: {
          99: ExportedLibraryChapter(
            path: '/bundle/book.cbz',
            fileSize: 0,
            modifiedAt: null,
            pageCount: 1,
            digest: 'sha256-file:${'a' * 64}',
          ),
        },
        rootPaths: {root: '/bundle'},
      ),
      throwsStateError,
    );
    expect(await destination.comicDao.getAll(), isEmpty);
    expect(await destination.libraryRootDao.getAll(), isEmpty);
  });
}
