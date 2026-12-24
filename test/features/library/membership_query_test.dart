import 'dart:async';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/collection_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/tag_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';

class _QueryRecorder extends QueryInterceptor {
  final selects = <String>[];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects.add(statement.toUpperCase());
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  test('标签和合集直接统计成员章节数，并响应章节入库', () async {
    final recorder = _QueryRecorder();
    final db = AppDatabase.forTesting(
      NativeDatabase.memory().interceptWith(recorder),
    );
    addTearDown(db.close);
    final local = LibraryLocalDataSource(db);
    final tags = TagRepositoryImpl(local);
    final collections = CollectionRepositoryImpl(local);

    Future<int> addComic(String name, String sortKey, {bool private = false}) =>
        db
            .into(db.comics)
            .insert(
              ComicsCompanion.insert(
                title: name,
                sortKey: sortKey,
                sourcePath: '/books/$name',
                isPrivate: Value(private),
              ),
            );

    Future<int> addChapter(int comicId, int number) => db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: 'Chapter $number',
            sortKey: '$number',
            path: '/books/$comicId/$number',
          ),
        );

    final later = await addComic('Later', '10', private: true);
    final first = await addComic('First', '02');
    final unrelated = await addComic('Unrelated', '01');
    await addChapter(later, 1);
    await addChapter(later, 2);
    await addChapter(unrelated, 1);
    final tag = (await tags.createTag('标签')).dataOrNull!;
    final collection = (await collections.createCollection('合集')).dataOrNull!;
    for (final comic in [later, first]) {
      await tags.setComicTags(comic, [tag.id]);
      await collections.addComic(collection.id, comic);
    }

    recorder.selects.clear();
    final byTag = StreamIterator(tags.watchComicsByTag(tag.id));
    final byCollection = StreamIterator(
      collections.watchComicsInCollection(collection.id),
    );
    addTearDown(byTag.cancel);
    addTearDown(byCollection.cancel);
    final streams = [byTag, byCollection];
    for (final stream in streams) {
      expect(await stream.moveNext(), isTrue);
      expect(stream.current.map((item) => item.comic.id), [first, later]);
      expect(stream.current.map((item) => item.chapterCount), [0, 2]);
      expect(stream.current.last.comic.isPrivate, isTrue);
    }
    expect(recorder.selects, hasLength(2));
    for (final statement in recorder.selects) {
      expect(statement, isNot(contains('GROUP BY')));
    }

    await addChapter(first, 1);
    for (final stream in streams) {
      expect(await stream.moveNext(), isTrue);
      expect(stream.current.map((item) => item.chapterCount), [1, 2]);
    }
  });

  test('书架按章节顺序显示全书进度，位置和章节页数变化会刷新', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final local = LibraryLocalDataSource(db);
    final collection = await local.insertCollection('合集');
    final book = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '漫画',
            sortKey: 'book',
            sourcePath: '/book',
          ),
        );
    await local.addComicToCollection(collection.id, book);

    Future<int> addChapter(String title, String order, int pages) => db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: book,
            title: title,
            path: '/book/$title',
            sortKey: order,
            pageCount: Value(pages),
          ),
        );

    final second = await addChapter('第二章', '02', 20);
    await addChapter('第一章', '01', 10);
    final third = await addChapter('第三章', '02', 0);
    final shelf = StreamIterator(local.watchComicList());
    final members = StreamIterator(
      local.watchComicsInCollection(collection.id),
    );
    for (final feed in [shelf, members]) {
      addTearDown(feed.cancel);
    }

    Future<void> expectPosition(double? fraction) async {
      for (final feed in [shelf, members]) {
        expect(await feed.moveNext(), isTrue);
        final item = feed.current.single;
        expect(item.chapterCount, 3);
        expect(
          item.readingFraction,
          fraction == null ? isNull : closeTo(fraction, 1e-8),
        );
      }
    }

    await expectPosition(null);
    await local.saveProgress(
      ReadingProgress(comicId: book, chapterId: second, page: 9),
    );
    await expectPosition(.5);
    await (db.update(
      db.readingProgresses,
    )..where((row) => row.comicId.equals(book))).write(
      ReadingProgressesCompanion(chapterId: Value(third), page: const Value(4)),
    );
    await expectPosition(null);
    await (db.update(db.chapters)..where((row) => row.id.equals(third))).write(
      const ChaptersCompanion(pageCount: Value(5)),
    );
    await expectPosition(1);
    await local.clearProgress(book);
    await expectPosition(null);
  });

  test('目录查询只统计当前范围，漫画归档后更新公开数量和隐私列表', () async {
    final recorder = _QueryRecorder();
    final db = AppDatabase.forTesting(
      NativeDatabase.memory().interceptWith(recorder),
    );
    addTearDown(db.close);
    final repo = ComicRepositoryImpl(LibraryLocalDataSource(db));
    Future<int> addRoot(String name) => db
        .into(db.libraryRoots)
        .insert(LibraryRootsCompanion.insert(name: name, path: '/$name'));
    Future<int> addComic(String title, int? rootId, {bool private = false}) =>
        db
            .into(db.comics)
            .insert(
              ComicsCompanion.insert(
                title: title,
                sortKey: title,
                sourcePath: '/$title',
                libraryRootId: Value(rootId),
                isPrivate: Value(private),
              ),
            );

    final firstRoot = await addRoot('first');
    final secondRoot = await addRoot('second');
    final book = await addComic('b', firstRoot);
    final earlier = await addComic('a', firstRoot);
    final hidden = await addComic('c', firstRoot, private: true);
    await addComic('other', secondRoot);
    await addComic('no root', null);
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: book,
            title: 'ch',
            path: '/b/ch',
            sortKey: 'ch',
          ),
        );

    final counts = StreamIterator(repo.watchPublicCountsByRoot());
    final folder = StreamIterator(repo.watchPublicComicsByRoot(firstRoot));
    final privateFolder = StreamIterator(repo.watchPrivateComics());
    addTearDown(counts.cancel);
    addTearDown(folder.cancel);
    addTearDown(privateFolder.cancel);

    recorder.selects.clear();
    expect(await counts.moveNext(), isTrue);
    expect(counts.current, {firstRoot: 2, secondRoot: 1});
    expect(recorder.selects.single, contains('GROUP BY'));
    expect(recorder.selects.single, isNot(contains('CHAPTERS')));

    expect(await folder.moveNext(), isTrue);
    expect(folder.current.map((item) => item.comic.id), [earlier, book]);
    expect(folder.current.map((item) => item.chapterCount), [0, 1]);
    expect(await privateFolder.moveNext(), isTrue);
    expect(privateFolder.current.single.comic.id, hidden);

    await repo.setComicPrivate(book, true);
    expect(await counts.moveNext(), isTrue);
    expect(counts.current, {firstRoot: 1, secondRoot: 1});
    expect(await folder.moveNext(), isTrue);
    expect(folder.current.single.comic.id, earlier);
    expect(await privateFolder.moveNext(), isTrue);
    expect(privateFolder.current.map((item) => item.comic.id), [book, hidden]);
    expect(privateFolder.current.first.chapterCount, 1);
  });
}
