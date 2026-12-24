import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/collection_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_collection.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_shelf_order.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_sink_impl.dart';

void main() {
  late AppDatabase db;
  late CollectionRepositoryImpl groups;
  late ComicRepositoryImpl comics;
  late SyncEventLocalDataSource events;
  late SyncEventSinkImpl sink;
  late Comic book;
  late ComicCollection source;
  late ComicCollection target;
  late ComicCollection other;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    events = SyncEventLocalDataSource(db);
    sink = SyncEventSinkImpl(
      db,
      events,
      DeviceIdentityStore(LocalStorage(await SharedPreferences.getInstance())),
    );
    final local = LibraryLocalDataSource(db, sink);
    groups = CollectionRepositoryImpl(local);
    comics = ComicRepositoryImpl(local);
    book = (await comics.saveComic(
      const Comic(
        id: 0,
        title: 'Book',
        sortKey: 'book',
        sourcePath: '/books/book',
      ),
    )).dataOrNull!;
    await comics.setFavorite(book.id, true);
    source = (await groups.createCollection('Source')).dataOrNull!;
    target = (await groups.createCollection('Target')).dataOrNull!;
    other = (await groups.createCollection('Other')).dataOrNull!;
    await events.clearEvents();
  });

  tearDown(() async {
    await sink.dispose();
    await db.close();
  });

  Future<Set<int>> memberships() async =>
      (await groups.watchMemberships().first)[book.id] ?? <int>{};

  test('夹内换位按可见顺序选封面，总览排序同步重排已有摘要', () async {
    final hidden = (await comics.saveComic(
      const Comic(
        id: 0,
        title: 'Private',
        sortKey: 'z',
        sourcePath: '/private',
        isPrivate: true,
      ),
    )).dataOrNull!;
    final next = (await comics.saveComic(
      const Comic(
        id: 0,
        title: 'Next',
        sortKey: 'n',
        sourcePath: '/next',
        coverPath: '/next/first.png',
      ),
    )).dataOrNull!;
    for (final id in [book.id, hidden.id, next.id]) {
      await groups.addComic(source.id, id);
    }
    await groups.addComic(target.id, book.id);
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        collectionRepositoryProvider.overrideWithValue(groups),
      ],
    );
    addTearDown(container.dispose);
    container.listen(collectionsProvider, (_, _) {});
    final initial = await container.read(collectionsProvider.future);
    CollectionWithCount sourceSummary(List<CollectionWithCount> all) =>
        all.singleWhere((g) => g.collection.id == source.id);
    expect(sourceSummary(initial).cover?.comicId, book.id);

    final notifier = container.read(libraryShelfOrderProvider.notifier);
    await notifier.saveOrder(LibraryShelfOrderScope.folder(source.id), [
      hidden.id,
      99999,
      next.id,
    ]);
    final ordered = await container.read(collectionsProvider.future);
    final visible = sourceSummary(ordered);
    expect(visible.comicCount, 2);
    expect(visible.cover, (
      comicId: next.id,
      path: '/next/first.png',
      isPrivate: false,
    ));
    expect(
      ordered.singleWhere((g) => g.collection.id == target.id).cover?.comicId,
      book.id,
    );
    expect(
      ordered.singleWhere((g) => g.collection.id == other.id).cover,
      isNull,
    );

    // 夹本身换位即时保留同一批摘要，不出现 loading 或回退到自然顺序。
    await notifier.saveOrder(LibraryShelfOrderScope.folders, [
      target.id,
      source.id,
    ]);
    final moved = container.read(collectionsProvider);
    expect(moved.isLoading, isFalse);
    expect(moved.requireValue.map((g) => g.collection.id), [
      target.id,
      source.id,
      other.id,
    ]);
    expect(sourceSummary(moved.requireValue), same(visible));

    final privacy = container.read(privacyFolderUnlockedProvider.notifier);
    privacy.unlock();
    final unlocked = sourceSummary(
      await container.read(collectionsProvider.future),
    );
    expect(unlocked.comicCount, 3);
    expect(unlocked.cover?.comicId, hidden.id);
    privacy.lock();
    expect(
      sourceSummary(
        await container.read(collectionsProvider.future),
      ).cover?.comicId,
      next.id,
    );

    final changed = Completer<void>();
    container.listen(collectionsProvider, (_, value) {
      final g = value.valueOrNull
          ?.where((g) => g.collection.id == source.id)
          .firstOrNull;
      if (!changed.isCompleted &&
          g?.comicCount == 1 &&
          g?.cover?.comicId == book.id) {
        changed.complete();
      }
    });
    await groups.removeComic(source.id, next.id);
    await changed.future.timeout(const Duration(seconds: 3));
  });

  test('改名保留成员和原 ID，空白、重名及失效 ID 不修改数据', () async {
    await groups.addComic(source.id, book.id);
    await events.clearEvents();
    expect((await groups.renameCollection(source.id, '   ')).isFailure, isTrue);
    expect(
      (await groups.renameCollection(source.id, 'Target')).isFailure,
      isTrue,
    );
    expect((await groups.renameCollection(-1, '改名')).isFailure, isTrue);
    expect(
      (await groups.renameCollection(source.id, ' Source ')).isSuccess,
      isTrue,
    );
    expect(await events.countAll(), 0);

    await db.customStatement('''
      CREATE TRIGGER reject_rename BEFORE INSERT ON sync_events
      WHEN NEW.entity_type = 'collection' AND NEW.operation = 'update'
      BEGIN SELECT RAISE(ABORT, 'failed rename event'); END
    ''');
    expect((await groups.renameCollection(source.id, '改名')).isFailure, isTrue);
    expect((await db.collectionDao.getByName('Source'))?.id, source.id);
    expect(await db.collectionDao.getByName('改名'), isNull);
    expect(await events.countAll(), 0);
    await db.customStatement('DROP TRIGGER reject_rename');

    expect(
      (await groups.renameCollection(source.id, ' 改名 ')).isSuccess,
      isTrue,
    );
    expect((await db.collectionDao.getByName('改名'))?.id, source.id);
    expect(await db.collectionDao.getByName('Source'), isNull);
    expect(await memberships(), {source.id});
  });

  test('跨组移动仅替换来源，保留其他归属、收藏与源路径', () async {
    await groups.addComic(source.id, book.id);
    await groups.addComic(other.id, book.id);
    await events.clearEvents();

    final result = await groups.moveComic(
      comicId: book.id,
      fromCollectionId: source.id,
      toCollectionId: target.id,
    );

    expect(result.isSuccess, isTrue);
    expect(await memberships(), {target.id, other.id});
    final saved = (await comics.getComic(book.id)).dataOrNull!;
    expect(saved.favorite, isTrue);
    expect(saved.sourcePath, book.sourcePath);
    final changes = await events.eventsSince(null);
    expect(changes.map((e) => e.entityType).toSet(), {'collection_comic'});
    expect(
      changes
          .map((e) => (e.payload['collectionName'], e.payload['member']))
          .toSet(),
      {('Target', true), ('Source', false)},
    );
  });

  test('未分组或平铺拖入只加目标，重复放置不重复发事件', () async {
    await groups.addComic(other.id, book.id);
    await events.clearEvents();
    for (var i = 0; i < 2; i++) {
      expect(
        (await groups.moveComic(
          comicId: book.id,
          toCollectionId: target.id,
        )).isSuccess,
        isTrue,
      );
    }
    expect(await memberships(), {other.id, target.id});
    expect(await events.countAll(), 1);
  });

  test('拖到未分组清空全部归属并为每条关系记录墓碑', () async {
    await groups.addComic(source.id, book.id);
    await groups.addComic(other.id, book.id);
    await events.clearEvents();
    expect((await groups.moveComic(comicId: book.id)).isSuccess, isTrue);
    expect(await memberships(), isEmpty);
    expect(await groups.watchMemberships().first, isEmpty);
    final changes = await events.eventsSince(null);
    expect(changes.length, 2);
    expect(changes.every((e) => e.payload['member'] == false), isTrue);
    await groups.moveComic(comicId: book.id);
    expect(await events.countAll(), 2);
  });

  test('同源同目标不修改成员或同步事件', () async {
    await groups.addComic(source.id, book.id);
    await events.clearEvents();
    expect(
      (await groups.moveComic(
        comicId: book.id,
        fromCollectionId: source.id,
        toCollectionId: source.id,
      )).isSuccess,
      isTrue,
    );
    expect(await memberships(), {source.id});
    expect(await events.countAll(), 0);
  });

  test('已删除的目标或来源、已删除的漫画返回失败并保留原关系', () async {
    await groups.addComic(source.id, book.id);
    await groups.deleteCollection(target.id);
    await events.clearEvents();
    expect(
      (await groups.moveComic(
        comicId: book.id,
        fromCollectionId: source.id,
        toCollectionId: target.id,
      )).isFailure,
      isTrue,
    );
    expect(await memberships(), {source.id});
    expect(
      (await groups.moveComic(
        comicId: book.id,
        fromCollectionId: target.id,
        toCollectionId: other.id,
      )).isFailure,
      isTrue,
    );
    expect(await memberships(), {source.id});
    expect(
      (await groups.moveComic(
        comicId: book.id + 999,
        toCollectionId: other.id,
      )).isFailure,
      isTrue,
    );
    expect(await events.countAll(), 0);
  });

  test('目标已有成员时仅移出源，不产生重复加入事件', () async {
    await groups.addComic(source.id, book.id);
    await groups.addComic(target.id, book.id);
    await events.clearEvents();
    await groups.moveComic(
      comicId: book.id,
      fromCollectionId: source.id,
      toCollectionId: target.id,
    );
    expect(await memberships(), {target.id});
    final changes = await events.eventsSince(null);
    expect(changes.length, 1);
    expect(changes.single.payload['collectionName'], source.name);
    expect(changes.single.payload['member'], isFalse);
  });

  test('隐私漫画跨组仍本地持久化，但不产生广播事件', () async {
    await comics.setComicPrivate(book.id, true);
    await groups.addComic(source.id, book.id);
    await events.clearEvents();
    await groups.moveComic(
      comicId: book.id,
      fromCollectionId: source.id,
      toCollectionId: target.id,
    );
    expect(await memberships(), {target.id});
    expect(await events.countAll(), 0);
    expect((await comics.getComic(book.id)).dataOrNull!.isPrivate, isTrue);
  });

  test('成员索引只推送事务完成后的归属，集合删除自动更新', () async {
    await groups.addComic(source.id, book.id);
    final iterator = StreamIterator(groups.watchMemberships());
    try {
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current[book.id], {source.id});
      await groups.moveComic(
        comicId: book.id,
        fromCollectionId: source.id,
        toCollectionId: target.id,
      );
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current[book.id], {target.id});
      await groups.deleteCollection(target.id);
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, isEmpty);
    } finally {
      await iterator.cancel();
    }
  });
}
