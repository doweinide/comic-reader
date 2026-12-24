import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';

void main() {
  test('历史先过滤再截取，章节数随入库和隐私变化更新', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = ComicRepositoryImpl(LibraryLocalDataSource(db));
    final date = DateTime(2026, 11, 8);

    Future<int> addComic(
      String name,
      DateTime? lastRead, {
      bool private = false,
    }) => db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: name,
            sortKey: name,
            sourcePath: '/books/$name',
            lastReadAt: Value(lastRead),
            isPrivate: Value(private),
          ),
        );

    final first = await addComic('first', date);
    final tied = await addComic('tied', date);
    final hidden = await addComic(
      'private',
      date.add(const Duration(days: 1)),
      private: true,
    );
    await addComic('unread', null);

    final history = StreamIterator(repo.watchHistory(limit: 1));
    addTearDown(history.cancel);
    Future<void> expectNext(int id, int chapterCount) async {
      expect(await history.moveNext(), isTrue);
      final item = history.current.single;
      expect(item.comic.id, id);
      expect(item.chapterCount, chapterCount);
    }

    await expectNext(first, 0);
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: first,
            title: 'Chapter',
            path: '/books/first/chapter',
            sortKey: '01',
          ),
        );
    await expectNext(first, 1);
    expect((await repo.setComicPrivate(first, true)).isSuccess, isTrue);
    await expectNext(tied, 0);

    final all = await repo.watchHistory(limit: 2, excludePrivate: false).first;
    expect(all.map((item) => item.comic.id), [hidden, first]);
    expect(await repo.watchHistory(limit: 0).first, isEmpty);
  });
}
