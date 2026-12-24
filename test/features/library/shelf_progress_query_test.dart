import 'dart:async';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_shelf_snapshot.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';

class _Rows extends QueryInterceptor {
  int shelf = 0;
  int overview = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await super.runSelect(executor, statement, args);
    if (statement.contains('current.page_count')) shelf += rows.length;
    if (statement.contains('WITH bookmark_keys')) overview += rows.length;
    return rows;
  }
}

void main() {
  late AppDatabase db;
  late LibraryLocalDataSource local;
  late _Rows rows;
  setUp(() async {
    rows = _Rows();
    db = AppDatabase.forTesting(NativeDatabase.memory().interceptWith(rows));
    local = LibraryLocalDataSource(db);
    await db.customStatement('''
      WITH RECURSIVE seq(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM seq WHERE i<1000)
      INSERT INTO comics(id,title,sort_key,source_path)
      SELECT i,'Book '||i,printf('%06d',i),'/books/'||i FROM seq''');
    await db.customStatement('''
      INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count)
      SELECT id,id,title,source_path,sort_key,100 FROM comics''');
    await db.appSettingDao.set(BookmarkLocalStore.key(1, 1, 0), '{"note":"a"}');
  });
  tearDown(() => db.close());

  Future<void> save(int id, int page) => local.saveProgress(
    ReadingProgress(comicId: id, chapterId: id, page: page),
  );

  test('跨分块保存复用书序和索引，旧快照及拖动位置保持稳定', () async {
    final list = StreamIterator(local.watchComicList());
    try {
      await list.moveNext();
      final initial = list.current as ComicShelfSnapshot;
      await db.transaction(() async {
        for (final id in [1, 2, 128, 129, 1000]) {
          await save(id, 9);
        }
      });
      await list.moveNext();
      final next = list.current as ComicShelfSnapshot;
      expect(next.ids, same(initial.ids));
      expect(next.positions, same(initial.positions));
      expect(next.byId(130), same(initial.byId(130)));
      expect(next.where((item) => item.hasRead).map((item) => item.comic.id), [
        1,
        2,
        128,
        129,
        1000,
      ]);
      expect(initial.any((item) => item.hasRead), isFalse);
      expect(next.last.readingFraction, .1);
      expect(() => next[0] = initial.first, throwsUnsupportedError);
      expect(() => next.ids[0] = 20, throwsUnsupportedError);
      expect(() => next.positions.clear(), throwsUnsupportedError);
      await local.setComicPrivate(128, true);
      await list.moveNext();
      final hidden = list.current as ComicShelfSnapshot;
      expect(hidden.positions.containsKey(128), isFalse);
      expect(hidden.positions[129], 127);
      expect(next.positions[129], 128);
    } finally {
      await list.cancel();
    }
  });

  test('固定排序只重查变化的漫画，进度不唤醒公开书签，隐私变化仍立即生效', () async {
    final list = StreamIterator(local.watchComicList());
    final marks = StreamIterator(BookmarkLocalStore(db).watchPublicOverview());
    try {
      expect(await list.moveNext(), isTrue);
      final initial = list.current;
      expect(await marks.moveNext(), isTrue);
      expect(marks.current.single.bookmark.note, 'a');
      expect(rows.shelf, 1000);
      expect(rows.overview, 1);
      final hidden = marks.moveNext();
      for (var i = 1; i <= 7; i++) {
        await save(1, i);
        expect(await list.moveNext(), isTrue);
        expect(list.current.first.readingFraction, (i + 1) / 100);
        expect(list.current.last, same(initial.last));
      }
      expect(initial.first.readingFraction, isNull);
      expect(rows.shelf, 1007);
      expect(rows.overview, 1);
      await local.clearProgress(1);
      expect(await list.moveNext(), isTrue);
      expect(list.current.first.hasRead, isFalse);
      expect(rows.shelf, 1008);
      expect(rows.overview, 1);
      await db.transaction(() async {
        await save(2, 5);
        await local.setComicPrivate(1, true);
      });
      expect(await hidden, isTrue);
      expect(marks.current, isEmpty);
      expect(await list.moveNext(), isTrue);
      expect(list.current.length, 999);
      expect(list.current.first.comic.id, 2);
      expect(list.current.first.readingFraction, .06);
    } finally {
      await list.cancel();
      await marks.cancel();
    }
  });

  test('事务合并多个进度，回滚不更新缓存，直接修改进度时刷新', () async {
    final list = StreamIterator(local.watchComicList());
    try {
      await list.moveNext();
      await expectLater(
        db.transaction(() async {
          await save(3, 5);
          throw StateError('rollback');
        }),
        throwsStateError,
      );
      await db.transaction(() async {
        await save(2, 1);
        await save(1, 9);
        await save(2, 19);
      });
      expect(await list.moveNext(), isTrue);
      expect(list.current.take(3).map((e) => e.readingFraction), [
        .1,
        .2,
        null,
      ]);
      // 嵌套事务可能单独通知每次保存，回滚最多额外复核 1 本。
      expect(rows.shelf, inInclusiveRange(1002, 1004));
      await (db.update(db.readingProgresses)..where((t) => t.comicId.equals(1)))
          .write(const ReadingProgressesCompanion(page: Value(2)));
      expect(await list.moveNext(), isTrue);
      expect(list.current.first.readingFraction, .03);
    } finally {
      await list.cancel();
    }
  });

  test('按阅读状态筛选、足迹、详情订阅均能看到保存与清除', () async {
    final read = StreamIterator(
      local.watchComicList(filter: ComicFilter.read, sort: ComicSort.lastRead),
    );
    final recent = StreamIterator(local.watchHistory(limit: 1));
    final detail = StreamIterator(local.watchComic(5));
    try {
      await read.moveNext();
      await recent.moveNext();
      await detail.moveNext();
      expect(read.current, isEmpty);
      expect(recent.current, isEmpty);
      expect(detail.current!.lastReadAt, isNull);
      await save(5, 24);
      await read.moveNext();
      await recent.moveNext();
      await detail.moveNext();
      expect(read.current.single.readingFraction, .25);
      expect(recent.current.single.comic.id, 5);
      expect(detail.current!.lastReadAt, isNotNull);
      await local.clearProgress(5);
      await read.moveNext();
      await recent.moveNext();
      await detail.moveNext();
      expect(read.current, isEmpty);
      expect(recent.current, isEmpty);
      expect(detail.current!.lastReadAt, isNull);
    } finally {
      await read.cancel();
      await recent.cancel();
      await detail.cancel();
    }
  });
}
