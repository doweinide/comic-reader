import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/data/repositories/bookmark_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_codec.dart';
import 'package:image/image.dart' as img;

Future<(int, int)> _seed(
  AppDatabase db,
  String title, {
  bool isPrivate = false,
}) async {
  final comic = await db
      .into(db.comics)
      .insert(
        ComicsCompanion.insert(
          title: title,
          sortKey: title,
          sourcePath: '/$title',
          isPrivate: Value(isPrivate),
        ),
      );
  final chapter = await db
      .into(db.chapters)
      .insert(
        ChaptersCompanion.insert(
          comicId: comic,
          title: '第一话',
          path: '/$title/1',
          sortKey: '1',
          pageCount: const Value(3),
        ),
      );
  return (comic, chapter);
}

void main() {
  test('页面快捷标记保留同页的独立书签，撤销按条目恢复', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final (comic, chapter) = await _seed(db, '同页多书签');
    final local = LibraryLocalDataSource(db);
    final store = BookmarkLocalStore(db);
    Bookmark mark(String note) => Bookmark(
      id: 0,
      comicId: comic,
      chapterId: chapter,
      page: 0,
      entryId: Bookmark.newEntryId(),
      note: note,
    );
    final first = mark('上半格'), second = mark('下半格');
    Future<bool> set(bool marked, [Bookmark? record]) =>
        local.setFavoritePage(comic, chapter, 0, marked, bookmark: record);

    expect(await set(true, first), isTrue);
    expect(await set(true, second), isTrue);
    expect(await set(true, second), isFalse);
    expect(await set(true), isFalse);
    await expectLater(set(false), throwsStateError);
    expect(await set(false, first), isTrue);
    expect((await store.getAllAt(comic, chapter, 0)).single.note, '下半格');
    expect(await local.getFavoritePages(comic), {(chapter, 0)});
    expect(await set(true, first), isTrue);
    expect(await set(false, second), isTrue);
    expect(
      (await store.getAllAt(comic, chapter, 0)).single.entryId,
      first.entryId,
    );
    expect(await local.toggleFavoritePage(comic, chapter, 0), isFalse);
    expect(await local.getFavoritePages(comic), isEmpty);
  });

  test('总览合并跨漫画书签和旧喜欢页，并随隐私设置更新', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = BookmarkRepositoryImpl(BookmarkLocalStore(db));
    final (publicComic, publicChapter) = await _seed(db, '公开漫画');
    final (otherComic, otherChapter) = await _seed(db, '第二本');
    final (privateComic, privateChapter) = await _seed(
      db,
      '隐私漫画',
      isPrivate: true,
    );
    for (final (comic, chapter, page) in [
      (publicComic, publicChapter, 0),
      (publicComic, publicChapter, 1),
      (privateComic, privateChapter, 1),
    ]) {
      await db.comicFavoritePageDao.addPage(
        comicId: comic,
        chapterId: chapter,
        page: page,
      );
    }
    for (final (comic, chapter, title) in [
      (publicComic, publicChapter, '公开'),
      (otherComic, otherChapter, '另一本'),
      (privateComic, privateChapter, '隐藏'),
    ]) {
      expect(
        (await repository.save(
          Bookmark(
            id: chapter,
            comicId: comic,
            chapterId: chapter,
            page: 0,
            note: title,
            category: '  名场面  ',
            color: BookmarkColor.blue,
          ),
        )).isSuccess,
        isTrue,
      );
    }

    final overview = StreamIterator(repository.watchPublicOverview());
    addTearDown(overview.cancel);
    expect(await overview.moveNext(), isTrue);
    final entries = overview.current;
    expect(entries, hasLength(3));
    expect(entries.map((entry) => entry.comicTitle).toSet(), {'公开漫画', '第二本'});
    final item = entries.singleWhere((entry) => entry.bookmark.note == '公开');
    expect(item.chapter.path, '/公开漫画/1');
    expect(item.chapterTitle, '第一话');
    expect(item.chapter.pageCount, 3);
    expect(item.bookmark.category, '名场面');
    expect(item.bookmark.color, BookmarkColor.blue);
    final legacy = entries.singleWhere((entry) => entry.bookmark.page == 1);
    expect(legacy.bookmark.category, isNull);
    expect(legacy.bookmark.color, isNull);

    // Replacing an image with the same dimensions and timestamp must still
    // invalidate a source-backed palette when the index publishes a new hash.
    final revisionChange = overview.moveNext();
    await db
        .into(db.fileReferences)
        .insert(
          FileReferencesCompanion.insert(
            chapterId: publicChapter,
            path: '/公开漫画/1',
            fileHash: const Value('updated-source-revision'),
          ),
        );
    expect(await revisionChange, isTrue);
    expect(
      overview.current
          .where((e) => e.chapter.id == publicChapter)
          .map((e) => e.sourceRevision)
          .toSet(),
      {'updated-source-revision'},
    );

    for (final missingKey in [
      'library_missing_comic_$publicComic',
      'library_missing_chapter_$publicChapter',
    ]) {
      final marked = overview.moveNext();
      await db.appSettingDao.set(missingKey, '1');
      expect(await marked, isTrue);
      expect(
        overview.current
            .where((e) => e.chapter.id == publicChapter)
            .every((e) => e.sourceRevision == null),
        isTrue,
      );
      final restored = overview.moveNext();
      await db.appSettingDao.remove(missingKey);
      expect(await restored, isTrue);
    }
    final next = overview.moveNext();
    await LibraryLocalDataSource(db).setComicPrivate(publicComic, true);
    expect(await next, isTrue);
    expect(overview.current.single.comicTitle, '第二本');
  });

  test('大批快照按更新时间排序，保留旧喜欢页、同页注释并跳过损坏记录', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final (comic, chapter) = await _seed(db, '大批快照');
    final store = BookmarkLocalStore(db);
    final snapshot = img.encodePng(img.Image(width: 96, height: 96), level: 0);
    final encoded = base64Encode(snapshot);
    final notes = List.generate(16, (i) => '快照 $i');
    await db.transaction(() async {
      for (var i = 0; i < notes.length; i++) {
        final id = Bookmark.newEntryId();
        await db.appSettingDao.set(
          BookmarkLocalStore.key(comic, chapter, 0, entryId: id),
          jsonEncode({
            'entryId': id,
            'updatedAt': DateTime.utc(2020, 1, i + 1).toIso8601String(),
            'snapshotBase64': encoded,
            'note': notes[i],
          }),
        );
      }
      for (final page in [0, 1]) {
        await db.comicFavoritePageDao.addPage(
          comicId: comic,
          chapterId: chapter,
          page: page,
        );
      }
      await db.appSettingDao.set(
        BookmarkLocalStore.key(comic, chapter, 0),
        jsonEncode({'note': '旧注释'}),
      );
      await db.appSettingDao.set(
        BookmarkLocalStore.key(comic, chapter, 2),
        '{',
      );
    });

    final overview = StreamIterator(store.watchPublicOverview());
    addTearDown(overview.cancel);
    expect(await overview.moveNext(), isTrue);
    final marks = overview.current.map((entry) => entry.bookmark).toList();
    expect(marks, hasLength(notes.length + 2));
    final snapshots = marks.where((mark) => mark.snapshot != null);
    expect(snapshots.map((mark) => mark.note), orderedEquals(notes.reversed));
    expect(snapshots.first.snapshot, snapshot);
    expect(
      marks.singleWhere((m) => m.page == 0 && m.entryId == null).note,
      '旧注释',
    );
    expect(marks.singleWhere((m) => m.page == 1).note, isNull);

    final hidden = overview.moveNext();
    await LibraryLocalDataSource(db).setComicPrivate(comic, true);
    expect(await hidden, isTrue);
    expect(overview.current, isEmpty);
  });

  test('已有页级注释和喜欢页重开后共存于多书签，同页增删改彼此独立', () async {
    final dir = await Directory.systemTemp.createTemp(
      'reader-multiple-bookmarks-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/library.sqlite');
    final original = AppDatabase.forTesting(NativeDatabase(file));
    final (comic, chapter) = await _seed(original, '多书签');
    final legacyKey = 'library_bookmark_v1_${comic}_${chapter}_1';
    final legacyJson = jsonEncode({'id': 4, 'note': '旧注释', 'category': '旧标签'});
    await original.appSettingDao.set(legacyKey, legacyJson);
    await original.comicFavoritePageDao.addPage(
      comicId: comic,
      chapterId: chapter,
      page: 1,
    );
    await original.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final store = BookmarkLocalStore(db);
    final repo = BookmarkRepositoryImpl(store);
    final first = Bookmark.newEntryId(), second = Bookmark.newEntryId();
    Bookmark mark(String id, String note) => Bookmark(
      id: 4,
      comicId: comic,
      chapterId: chapter,
      page: 1,
      entryId: id,
      note: note,
      coverCrop: BookmarkCoverCrop(
        firstPage: 1,
        secondPage: 2,
        left: id == first ? .1 : .2,
        top: .25,
        width: .5,
        height: .5,
      ),
    );

    final creates = await Future.wait([
      repo.save(mark(first, '第一条')),
      repo.save(mark(second, '第二条')),
    ]);
    expect(creates.every((r) => r.isSuccess), isTrue);
    expect(await db.appSettingDao.get(legacyKey), legacyJson);
    expect((await store.getAt(comic, chapter, 1))?.note, '旧注释');
    expect(
      (await store.getAllAt(comic, chapter, 1)).map((b) => b.entryId).toSet(),
      {null, first, second},
    );
    expect(
      (await store.watchPublicOverview().first)
          .map((e) => e.bookmark.identity)
          .toSet()
          .length,
      3,
    );
    expect(await store.getUnifiedLocations(comic), {(chapter, 1)});

    await repo.save(mark(first, '编辑第一条'));
    expect(
      (await store.getAt(comic, chapter, 1, entryId: first))?.note,
      '编辑第一条',
    );
    expect(
      (await store.getAt(comic, chapter, 1, entryId: second))?.note,
      '第二条',
    );
    expect(
      (await store.getAt(comic, chapter, 1, entryId: second))?.coverCrop?.left,
      .2,
    );
    expect(
      (await repo.remove(comic, chapter, 1, entryId: first)).isSuccess,
      isTrue,
    );
    expect(await store.getAt(comic, chapter, 1, entryId: first), isNull);
    expect((await store.getAllAt(comic, chapter, 1)), hasLength(2));
    expect((await repo.remove(comic, chapter, 1)).isSuccess, isTrue);
    expect((await store.getAllAt(comic, chapter, 1)).single.entryId, second);
    expect(await store.getUnifiedLocations(comic), {(chapter, 1)});
    expect(
      (await repo.remove(comic, chapter, 1, entryId: second)).isSuccess,
      isTrue,
    );
    expect(await store.getUnifiedLocations(comic), isEmpty);
  });

  test('按页查询区分相同页码前缀，忽略损坏条目标识', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final (comic, chapter) = await _seed(db, '前缀');
    final id = Bookmark.newEntryId();
    final store = BookmarkLocalStore(db);
    for (final page in [1, 10, 11, 100]) {
      await db.appSettingDao.set(
        BookmarkLocalStore.key(comic, chapter, page, entryId: id),
        jsonEncode({'entryId': id, 'note': 'page $page'}),
      );
    }
    await db.appSettingDao.set(
      BookmarkLocalStore.key(comic, chapter, 1, entryId: Bookmark.newEntryId()),
      jsonEncode({'entryId': id, 'note': '不匹配'}),
    );
    await db.appSettingDao.set(
      BookmarkLocalStore.key(comic, chapter, 1, entryId: 'wrong'),
      '{}',
    );
    expect((await store.getAllAt(comic, chapter, 1)).single.note, 'page 1');
    expect(await store.getAt(comic, chapter, 1), isNull);
    expect((await store.getByComic(comic)).map((b) => b.page).toSet(), {
      1,
      10,
      11,
      100,
    });
    expect(
      () => BookmarkCodec.fromJson(
        {'entryId': 'wrong'},
        comicId: comic,
        chapterId: chapter,
        page: 1,
      ),
      throwsFormatException,
    );
  });

  test('旧记录省略分类和颜色，显式空值可分别清除', () {
    const local = Bookmark(
      id: 1,
      comicId: 1,
      chapterId: 1,
      page: 0,
      category: '对白',
      color: BookmarkColor.red,
    );
    Bookmark decode(Map<String, dynamic> json) => BookmarkCodec.fromJson(
      json,
      comicId: 1,
      chapterId: 1,
      page: 0,
      fallbackMetadata: local,
    );

    final old = decode({'note': '旧设备编辑'});
    expect(old.category, '对白');
    expect(old.color, BookmarkColor.red);
    final clear = decode({'category': '  ', 'color': null});
    expect(clear.category, isNull);
    expect(clear.color, isNull);
    expect(BookmarkCodec.toJson(clear), containsPair('category', null));
    expect(BookmarkCodec.toJson(clear), containsPair('color', null));
    expect(
      () => decode({'category': '字' * (BookmarkCodec.maxCategoryLength + 1)}),
      throwsFormatException,
    );
  });
}
