import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/collection_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/reading_progress_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/tag_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';

/// Phase 3 内容管理测试：筛选 / 排序 / 历史 / 标签 / 集合 / 喜欢页
void main() {
  late AppDatabase db;
  late LibraryLocalDataSource local;
  late ComicRepositoryImpl comicRepo;
  late TagRepositoryImpl tagRepo;
  late CollectionRepositoryImpl collectionRepo;
  late ReadingProgressRepositoryImpl progressRepo;
  late ChapterRepositoryImpl chapterRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    local = LibraryLocalDataSource(db);
    comicRepo = ComicRepositoryImpl(local);
    tagRepo = TagRepositoryImpl(local);
    collectionRepo = CollectionRepositoryImpl(local);
    progressRepo = ReadingProgressRepositoryImpl(local);
    chapterRepo = ChapterRepositoryImpl(local);

    // 造 3 本漫画
    for (final title in ['海贼王', '一拳超人', '怪兽8号']) {
      await comicRepo.saveComic(Comic(
        id: 0,
        title: title,
        sortKey: title,
        sourcePath: '/root/$title',
      ));
    }
  });

  tearDown(() async => db.close());

  Future<List<Comic>> comicsInList({
    String? search,
    ComicFilter filter = ComicFilter.all,
    ComicSort sort = ComicSort.title,
    bool descending = false,
  }) async {
    final stream = comicRepo.watchComicList(
      search: search,
      filter: filter,
      sort: sort,
      descending: descending,
    );
    return (await stream.first).map((item) => item.comic).toList();
  }

  group('筛选与排序', () {
    test('标题模糊搜索', () async {
      final comics = await comicsInList(search: '一拳');
      expect(comics.length, 1);
      expect(comics.first.title, '一拳超人');
    });

    test('收藏筛选', () async {
      final all = await comicsInList();
      await comicRepo.setFavorite(all[0].id, true);

      final favorites = await comicsInList(filter: ComicFilter.favorites);
      expect(favorites.length, 1);
      expect(favorites.first.title, all[0].title);
    });

    test('未读 / 已读筛选（基于 lastReadAt）', () async {
      final all = await comicsInList();
      // 模拟阅读一本（保存进度会同步更新 lastReadAt）
      await progressRepo.saveProgress(
          ReadingProgress(comicId: all[1].id, chapterId: 0, page: 5));

      final read = await comicsInList(filter: ComicFilter.read);
      expect(read.map((c) => c.title).toList(), [all[1].title]);

      final unread = await comicsInList(filter: ComicFilter.unread);
      expect(unread.length, 2);
    });

    test('最近阅读排序 + 清空历史', () async {
      final all = await comicsInList();
      await progressRepo.saveProgress(
          ReadingProgress(comicId: all[0].id, chapterId: 0, page: 1));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await progressRepo.saveProgress(
          ReadingProgress(comicId: all[2].id, chapterId: 0, page: 2));

      final history = (await comicRepo.watchHistory().first)
          .map((item) => item.comic.title)
          .toList();
      expect(history, [all[2].title, all[0].title]); // 最近优先

      await comicRepo.clearHistory();
      final afterClear = await comicRepo.watchHistory().first;
      expect(afterClear, isEmpty);
      final unread = await comicsInList(filter: ComicFilter.unread);
      expect(unread.length, 3); // lastReadAt 已清空
    });
  });

  group('标签', () {
    test('创建 / 重名失败 / 删除', () async {
      final created = await tagRepo.createTag('热血');
      expect(created.isSuccess, isTrue);

      final duplicate = await tagRepo.createTag('热血');
      expect(duplicate.isFailure, isTrue);

      final tag = created.dataOrNull!;
      final tags = await tagRepo.watchTags().first;
      expect(tags.first.tag.name, '热血');
      expect(tags.first.comicCount, 0);

      await tagRepo.deleteTag(tag.id);
      expect(await tagRepo.watchTags().first, isEmpty);
    });

    test('漫画打标签 + 标签筛选漫画 + 计数', () async {
      final all = await comicsInList();
      final tag = (await tagRepo.createTag('连载中')).dataOrNull!;

      await tagRepo.setComicTags(all[0].id, [tag.id]);
      await tagRepo.setComicTags(all[1].id, [tag.id]);

      // 计数
      final tags = await tagRepo.watchTags().first;
      expect(tags.first.comicCount, 2);

      // 按标签查漫画
      final comics = await tagRepo.watchComicsByTag(tag.id).first;
      expect(comics.map((c) => c.comic.title).toSet(),
          {all[0].title, all[1].title});

      // 漫画当前标签
      final comicTags = await tagRepo.getComicTags(all[0].id);
      expect(comicTags.dataOrNull!.single.name, '连载中');

      // 全量替换（移除标签）
      await tagRepo.setComicTags(all[0].id, []);
      expect((await tagRepo.getComicTags(all[0].id)).dataOrNull, isEmpty);
    });
  });

  group('集合', () {
    test('创建 / 加入 / 移除 / 级联删除', () async {
      final all = await comicsInList();
      final collection =
          (await collectionRepo.createCollection('周末看')).dataOrNull!;

      await collectionRepo.addComic(collection.id, all[0].id);
      await collectionRepo.addComic(collection.id, all[1].id);
      // 幂等：重复添加不产生重复
      await collectionRepo.addComic(collection.id, all[0].id);

      final counts = await collectionRepo.watchCollections().first;
      expect(counts.single.comicCount, 2);

      final comics =
          await collectionRepo.watchComicsInCollection(collection.id).first;
      expect(comics.length, 2);

      await collectionRepo.removeComic(collection.id, all[0].id);
      expect(
          (await collectionRepo.watchComicsInCollection(collection.id).first)
              .length,
          1);

      // 删除集合（漫画保留）
      await collectionRepo.deleteCollection(collection.id);
      expect(await collectionRepo.watchCollections().first, isEmpty);
      expect((await comicsInList()).length, 3);
    });

    test('重名集合失败', () async {
      expect((await collectionRepo.createCollection('合集A')).isSuccess, isTrue);
      expect((await collectionRepo.createCollection('合集A')).isFailure, isTrue);
    });
  });

  group('喜欢页（以书为单位保存页码）', () {
    // saveChapter 插入后不回填主键，取持久化后的真实 id
    Future<List<Chapter>> chaptersOf(int comicId) async =>
        (await chapterRepo.getChapters(comicId)).dataOrNull!;

    test('切换：加入返回 true，再次切换取消返回 false', () async {
      final comics = await comicsInList();
      await chapterRepo.saveChapter(Chapter(
        id: 0,
        comicId: comics[0].id,
        title: '第1话',
        path: '/root/海贼王/c1',
        sortKey: 'c1',
      ));
      final chapter = (await chaptersOf(comics[0].id)).single;

      final on =
          await comicRepo.toggleFavoritePage(comics[0].id, chapter.id, 1);
      expect(on.dataOrNull, isTrue);
      expect((await comicRepo.getFavoritePages(comics[0].id)).dataOrNull,
          {(chapter.id, 1)});

      final off =
          await comicRepo.toggleFavoritePage(comics[0].id, chapter.id, 1);
      expect(off.dataOrNull, isFalse);
      expect(
          (await comicRepo.getFavoritePages(comics[0].id)).dataOrNull, isEmpty);
    });

    test('跨书隔离：每本书只看到自己的喜欢页', () async {
      final comics = await comicsInList();
      final chapters = <Chapter>[];
      for (final comic in comics.take(2)) {
        await chapterRepo.saveChapter(Chapter(
          id: 0,
          comicId: comic.id,
          title: '第1话',
          path: '${comic.sourcePath}/c1',
          sortKey: 'c1',
        ));
        chapters.add((await chaptersOf(comic.id)).single);
      }

      // A 书两个页码，B 书一个页码
      await comicRepo.toggleFavoritePage(comics[0].id, chapters[0].id, 0);
      await comicRepo.toggleFavoritePage(comics[0].id, chapters[0].id, 2);
      await comicRepo.toggleFavoritePage(comics[1].id, chapters[1].id, 0);

      final a = (await comicRepo.getFavoritePages(comics[0].id)).dataOrNull!;
      expect(a, {(chapters[0].id, 0), (chapters[0].id, 2)});

      final b = (await comicRepo.getFavoritePages(comics[1].id)).dataOrNull!;
      expect(b, {(chapters[1].id, 0)});

      // C 书无记录
      expect(
          (await comicRepo.getFavoritePages(comics[2].id)).dataOrNull, isEmpty);
    });

    test('删除漫画级联清理喜欢页', () async {
      final comics = await comicsInList();
      await chapterRepo.saveChapter(Chapter(
        id: 0,
        comicId: comics[0].id,
        title: '第1话',
        path: '/root/海贼王/c1',
        sortKey: 'c1',
      ));
      final chapter = (await chaptersOf(comics[0].id)).single;

      await comicRepo.toggleFavoritePage(comics[0].id, chapter.id, 0);
      await comicRepo.deleteComic(comics[0].id);
      expect(
          (await comicRepo.getFavoritePages(comics[0].id)).dataOrNull, isEmpty);
    });
  });
}
