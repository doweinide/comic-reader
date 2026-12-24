import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/services/synced_comic_duplicate_repair.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/data/local/keys/sync_storage_keys.dart';

void main() {
  const root = '/support/sync_incoming';
  const path = '$root/book/book.zip';
  late AppDatabase db;
  late int rootId;
  late int original, originalChapter, shadow, shadowChapter;

  Future<int> repair({
    Future<void> Function(ComicRow, ComicRow, Map<String, String>)? onMerged,
  }) => repairSyncedComicDuplicates(
    db,
    root,
    comicKey: SyncKeys.comicSyncKey,
    chapterOriginKey: SyncStorageKeys.chapterOrigin,
    onMerged: onMerged,
  );

  Future<(int, int)> book(String source, String chapter, {int? rootId}) async {
    final id = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Book',
            sortKey: 'book',
            sourcePath: source,
            libraryRootId: Value(rootId),
          ),
        );
    final ch = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: id,
            title: 'One',
            path: chapter,
            sortKey: 'one',
          ),
        );
    return (id, ch);
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    rootId = await db
        .into(db.libraryRoots)
        .insert(LibraryRootsCompanion.insert(path: root, name: '同步漫画'));
    (original, originalChapter) = await book('/books/book', path);
    (shadow, shadowChapter) = await book('$root/book', path, rootId: rootId);
  });
  tearDown(() => db.close());

  test(
    'managed rescan aliases preserve both bookmarks, latest progress and library membership',
    () async {
      final saved = DateTime.utc(2026, 11);
      final firstKey = LibraryStorageKeys.bookmark(
        original,
        originalChapter,
        3,
      );
      final secondKey = LibraryStorageKeys.bookmark(shadow, shadowChapter, 9);
      await db.appSettingDao.set(firstKey, '{"note":"desktop"}');
      await db.appSettingDao.set(
        secondKey,
        '{"note":"phone","snapshotBase64":"BA=="}',
      );
      await db.appSettingDao.set(
        'reader_pairing_v1_${shadow}_$shadowChapter',
        '{"sourceKeys":["a"]}',
      );
      await db
          .into(db.readingProgresses)
          .insert(
            ReadingProgressesCompanion.insert(
              comicId: shadow,
              chapterId: Value(shadowChapter),
              page: const Value(9),
              updatedAt: Value(saved),
            ),
          );
      await db
          .into(db.readingProgresses)
          .insert(
            ReadingProgressesCompanion.insert(
              comicId: original,
              chapterId: Value(originalChapter),
              page: const Value(3),
              updatedAt: Value(saved.subtract(const Duration(days: 1))),
            ),
          );
      final group = await db.collectionDao.insert(
        CollectionsCompanion.insert(name: '读过'),
      );
      await db.collectionDao.addComic(group, shadow);
      final tag = await db.tagDao.insert(TagsCompanion.insert(name: '荐'));
      await db.tagDao.setComicTags(shadow, [tag]);
      await (db.update(db.comics)..where((r) => r.id.equals(shadow))).write(
        ComicsCompanion(favorite: const Value(true), lastReadAt: Value(saved)),
      );
      await db.comicFavoritePageDao.addPage(
        comicId: shadow,
        chapterId: shadowChapter,
        page: 8,
      );

      expect(await repair(), 1);
      expect(await repair(), 0);
      final kept = (await db.comicDao.getAll()).single;
      expect(kept.id, original);
      expect(kept.sourcePath, '/books/book');
      expect(kept.favorite, isTrue);
      expect(kept.lastReadAt!.isAtSameMomentAs(saved), isTrue);
      expect(await db.appSettingDao.get(firstKey), '{"note":"desktop"}');
      expect(await db.appSettingDao.get(secondKey), isNull);
      expect(
        await db.appSettingDao.get(
          LibraryStorageKeys.bookmark(original, originalChapter, 9),
        ),
        '{"note":"phone","snapshotBase64":"BA=="}',
      );
      expect(
        await db.appSettingDao.get(
          'reader_pairing_v1_${original}_$originalChapter',
        ),
        '{"sourceKeys":["a"]}',
      );
      final progress = await db.readingProgressDao.getByComic(original);
      expect(progress?.page, 9);
      expect(progress?.chapterId, originalChapter);
      expect(await db.collectionDao.getComicIds(group), [original]);
      expect(await db.tagDao.getComicIdsByTag(tag), [original]);
      final favorite = (await db.comicFavoritePageDao.getByComic(
        original,
      )).single;
      expect((favorite.chapterId, favorite.page), (originalChapter, 8));
    },
  );

  test(
    'different legacy notes on one page become independent portable entries',
    () async {
      final originalKey = LibraryStorageKeys.bookmark(
        original,
        originalChapter,
        0,
      );
      final duplicateKey = LibraryStorageKeys.bookmark(
        shadow,
        shadowChapter,
        0,
      );
      await db.appSettingDao.set(originalKey, '{"note":"A"}');
      await db.appSettingDao.set(duplicateKey, '{"note":"B"}');
      expect(
        await repair(
          onMerged: (_, _, _) async {
            // Rebinding a newer event can select the duplicate as the page-level
            // winner. The original annotation must survive even in this order.
            await db.appSettingDao.set(
              originalKey,
              jsonEncode({'note': 'B', 'updatedAt': '2026-01-01T00:00:00Z'}),
            );
          },
        ),
        1,
      );
      final rows = await BookmarkLocalStore(db).getByComic(original);
      expect(rows.map((r) => r.note), unorderedEquals(['A', 'B']));
      expect(rows.singleWhere((r) => r.note == 'A').entryId, hasLength(32));
      expect(await db.appSettingDao.get(duplicateKey), isNull);
      expect(await repair(), 0);
    },
  );

  test(
    'a same-name external source without a shared path or a private source is kept',
    () async {
      await (db.update(db.chapters)
            ..where((ch) => ch.id.equals(originalChapter)))
          .write(const ChaptersCompanion(path: Value('/books/book/book.zip')));
      expect(await repair(), 0);
      await (db.update(db.chapters)
            ..where((ch) => ch.id.equals(originalChapter)))
          .write(const ChaptersCompanion(path: Value(path)));
      await (db.update(db.comics)..where((r) => r.id.equals(original))).write(
        const ComicsCompanion(isPrivate: Value(true)),
      );
      expect(await repair(), 0);
      expect(await db.comicDao.getAll(), hasLength(2));
    },
  );
  test(
    'keeps a named album and rolls back if remapping chapter events fails',
    () async {
      final group = await db
          .into(db.characterGroups)
          .insert(
            CharacterGroupsCompanion.insert(
              comicId: shadow,
              name: const Value('主角'),
            ),
          );
      await (db.update(db.chapters)..where((ch) => ch.id.equals(shadowChapter)))
          .write(const ChaptersCompanion(sortKey: Value('scanned')));
      await expectLater(
        repair(
          onMerged: (from, to, keys) async {
            expect(from.id, shadow);
            expect(to.id, original);
            expect(keys, {'scanned': 'one'});
            throw StateError('could not remap');
          },
        ),
        throwsStateError,
      );
      expect(await db.comicDao.getAll(), hasLength(2));
      expect((await db.select(db.characterGroups).getSingle()).comicId, shadow);
      expect(await repair(), 1);
      final album = await db.select(db.characterGroups).getSingle();
      expect((album.comicId, album.id, album.name), (original, group, '主角'));
    },
  );
  test(
    'a third private identity or a retained external origin blocks folding',
    () async {
      final (third, _) = await book('/private/Book', '/private/Book/1');
      await (db.update(db.comics)..where((row) => row.id.equals(third))).write(
        const ComicsCompanion(isPrivate: Value(true)),
      );
      expect(await repair(), 0);
      expect(await db.comicDao.getAll(), hasLength(3));
      await db.comicDao.remove(third);
      await db.appSettingDao.set(
        SyncStorageKeys.chapterOrigin(shadowChapter),
        '{"path":"/authorized/original"}',
      );
      expect(await repair(), 0);
      expect(await db.comicDao.getAll(), hasLength(2));
    },
  );
}
