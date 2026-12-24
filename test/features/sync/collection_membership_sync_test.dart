import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/protocol/sync_protocol.dart';

import 'metadata_sync_e2e_test.dart' show SyncNode, createNode, seedComic;

void main() {
  late SyncNode phone;
  late SyncNode mac;
  late Router router;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    phone = await createNode('phone', withServer: false);
    mac = await createNode('mac', withServer: false);
    await phone.tokenStore.write('mac', 'paired');
    router = Router();
    SyncRoutes(
      db: phone.db,
      syncService: phone.syncService,
      eventStore: phone.eventStore,
      tokenStore: phone.tokenStore,
      manifestBuilder: ManifestBuilder(phone.db),
      incomingDir: Directory.systemTemp,
      localStorage: LocalStorage(await SharedPreferences.getInstance()),
    ).mount(router);
    addTearDown(phone.close);
    addTearDown(mac.close);
  });

  Future<int> archive(SyncNode node, String name, int contents) async {
    final path = '/${node.deviceId}/$name';
    final comic = await seedComic(node.db, path);
    final chapter = await node.db
        .into(node.db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comic,
            title: '卷',
            path: path,
            sortKey: '0',
          ),
        );
    await node.db
        .into(node.db.fileReferences)
        .insert(
          FileReferencesCompanion.insert(
            chapterId: chapter,
            path: path,
            fileHash: Value(
              'sha256-file:${contents.toRadixString(16).padLeft(64, '0')}',
            ),
          ),
        );
    return comic;
  }

  Future<(List<SyncEvent>, String)> pull({
    String? cursor,
    required String session,
  }) async {
    final events = <SyncEvent>[];
    while (true) {
      final result = await router.call(
        shelf.Request(
          'GET',
          Uri.http('phone', '/sync/events', {
            'cursor': ?cursor,
            'paged': '1',
            'limit': '3',
          }),
          headers: {
            'x-device-id': 'mac',
            'authorization': 'Bearer paired',
            'x-sync-protocol': SyncProtocol.version,
            'x-sync-content': 'collection,collection_comic',
            'x-sync-session': session,
          },
        ),
      );
      expect(result.statusCode, 200);
      final json = jsonDecode(await result.readAsString());
      events.addAll(SyncProtocol.eventsFromJson(json['events']));
      cursor = json['nextCursor'] as String;
      if (json['hasMore'] == false) return (events, cursor);
    }
  }

  test('被动手机补送喜欢夹八本书，异名、后到文件及先到成员都归到桌面本书', () async {
    final folder = await phone.db.collectionDao.insert(
      CollectionsCompanion.insert(name: '喜欢'),
    );
    final desktopIds = <int>[];
    for (var i = 0; i < 8; i++) {
      final id = await archive(phone, '手机-$i.zip', i);
      await phone.db.collectionDao.addComic(folder, id);
      if (i < 5) desktopIds.add(await archive(mac, '本地-$i.cbz', i));
    }
    final otherEdition = await archive(mac, '手机-7.zip', 88);
    final hidden = await archive(phone, '隐私.zip', 99);
    await (phone.db.update(phone.db.comics)..where((c) => c.id.equals(hidden)))
        .write(const ComicsCompanion(isPrivate: Value(true)));
    await phone.db.collectionDao.addComic(folder, hidden);

    final (changes, cursor) = await pull(session: 'first');
    final links = changes.where((e) => e.entityType == 'collection_comic');
    expect(links, hasLength(8));
    for (final event in links) {
      expect(event.payload['archiveSha256'], isNotNull);
      await mac.syncService.applyRemoteEvent(event);
    }
    await mac.syncService.applyRemoteEvent(
      changes.singleWhere((e) => e.entityType == 'collection'),
    );
    final destination = (await mac.db.collectionDao.getByName('喜欢'))!;
    expect(
      await mac.db.collectionDao.getComicIds(destination.id),
      unorderedEquals(desktopIds),
    );

    for (var i = 5; i < 8; i++) {
      desktopIds.add(await archive(mac, '本地-$i.cbz', i));
      await mac.syncService.restoreProgress('本地-$i.cbz', chapterSortKey: '0');
    }
    expect(
      await mac.db.collectionDao.getComicIds(destination.id),
      unorderedEquals(desktopIds),
    );
    expect(
      await mac.db.collectionDao.getComicIds(destination.id),
      isNot(contains(otherEdition)),
    );
    expect((await pull(session: 'idle', cursor: cursor)).$1, isEmpty);
    // Removal from a differently named desktop copy wins against the old link.
    await mac.local().removeComicFromCollection(
      destination.id,
      desktopIds.last,
    );
    final deletion = (await mac.eventStore.shareableEventPage(
      excludeDeviceId: 'phone',
    )).events.single;
    expect(deletion.operation, SyncOperation.delete);
    await phone.syncService.applyRemoteEvent(deletion);
    expect(
      await phone.db.collectionDao.getComicIds(folder),
      hasLength(8),
    ); // 7 public + 1 private
    await mac.syncService.applyRemoteEvent(links.last);
    expect(
      await mac.db.collectionDao.getComicIds(destination.id),
      hasLength(7),
    );
  });

  test('旧游标确认的成员只重发新增的内容证明，原事件可挂接异名文件', () async {
    // The archive proof can become available after the collection upgrade.
    await phone.syncService.backfillCollections();
    final folder = await phone.local().insertCollection('喜欢');
    final comic = await archive(phone, '手机.zip', 15);
    final chapter = (await phone.db.chapterDao.getByComic(comic)).single;
    final ref = (await phone.db.fileReferenceDao.getByChapter(
      chapter.id,
    )).single;
    // A legacy member operation was recorded before its proof was indexed.
    await (phone.db.update(phone.db.fileReferences)
          ..where((row) => row.chapterId.equals(chapter.id)))
        .write(const FileReferencesCompanion(fileHash: Value(null)));
    await phone.local().addComicToCollection(folder.id, comic);
    final oldPage = await phone.eventStore.shareableEventPage(
      entityTypes: {'collection', 'collection_comic'},
    );
    // Earlier senders committed the same event ID with only the filename.
    for (final event in await phone.eventStore.eventsSince(null)) {
      await mac.syncService.applyRemoteEvent(event);
    }
    await (phone.db.update(phone.db.fileReferences)
          ..where((row) => row.chapterId.equals(chapter.id)))
        .write(FileReferencesCompanion(fileHash: Value(ref.fileHash)));
    final desktop = await archive(mac, '电脑.cbz', 15);
    final (delta, next) = await pull(
      session: 'upgrade',
      cursor: oldPage.nextCursor,
    );
    expect(delta.map((e) => e.entityId), ['喜欢\x1f手机.zip']);
    final link = delta.single;
    await mac.syncService.applyRemoteEvent(link);
    await mac.syncService.applyRemoteEvent(link);
    final dest = (await mac.db.collectionDao.getByName('喜欢'))!;
    expect(await mac.db.collectionDao.getComicIds(dest.id), [desktop]);
    expect((await pull(session: 'retry', cursor: next)).$1, isEmpty);
  });

  test('升级后用已保存游标补回缺失收藏夹和成员，并保留两端较新删除', () async {
    final local = phone.local();
    final source = await seedComic(phone.db, '/phone/public-book');
    final desktop = await seedComic(mac.db, '/mac/public-book');
    final favorites = await local.insertCollection('喜欢');
    await local.addComicToCollection(favorites.id, source);
    final deleted = await local.insertCollection('已删除');
    await local.addComicToCollection(deleted.id, source);
    await local.deleteCollection(deleted.id);
    await local.insertCollection('稍后读');
    await local.insertCollection('手机空夹');
    final oldPage = await phone.eventStore.shareableEventPage(
      entityTypes: {'collection', 'collection_comic'},
    );

    // Simulate an upgraded desktop whose cursor advanced with its old build.
    // One projection is missing despite known event IDs. Another was never
    // materialized or entered in the desktop log at all.
    for (final event in oldPage.events.where(
      (e) => e.entityId == '喜欢' || e.payload['collectionName'] == '喜欢',
    )) {
      await mac.eventStore.insertEvent(event);
    }
    await mac.syncService.applyRemoteEvent(
      oldPage.events.singleWhere((e) => e.entityId == '稍后读'),
    );
    final readLater = (await mac.db.collectionDao.getByName('稍后读'))!;
    await mac.local().deleteCollection(readLater.id);

    final (events, cursor) = await pull(
      session: 'upgrade-repair',
      cursor: oldPage.nextCursor,
    );
    expect(events.map((e) => e.eventId), oldPage.events.map((e) => e.eventId));
    for (final event in events) {
      await mac.syncService.applyRemoteEvent(event);
    }
    final folder = (await mac.db.collectionDao.getByName('喜欢'))!;
    expect(await mac.db.collectionDao.getComicIds(folder.id), [desktop]);
    expect(await mac.db.collectionDao.getByName('稍后读'), isNull);
    expect(await mac.db.collectionDao.getByName('已删除'), isNull);
    expect(await mac.db.collectionDao.getByName('手机空夹'), isNotNull);
    expect((await pull(session: 'idle', cursor: cursor)).$1, isEmpty);
  });

  test('游标无增量时，桌面从已确认的历史补回喜欢夹丢失的七本书', () async {
    final local = mac.local();
    final folder = await local.insertCollection('原分组');
    final expected = <int>[];
    for (var i = 0; i < 9; i++) {
      final book = await archive(mac, '同一本-$i.cbz', i);
      await local.addComicToCollection(folder.id, book);
      expected.add(book);
    }
    final removed = await archive(mac, '已移出.cbz', 9);
    final replaced = await archive(mac, '已换版本.cbz', 10);
    final hidden = await archive(mac, '已隐藏.cbz', 11);
    for (final book in [removed, replaced, hidden]) {
      await local.addComicToCollection(folder.id, book);
    }
    await local.renameCollection(folder.id, '喜欢');
    await local.removeComicFromCollection(folder.id, removed);
    await mac.syncService.backfillCollections();
    await (mac.db.update(mac.db.comics)..where((row) => row.id.equals(hidden)))
        .write(const ComicsCompanion(isPrivate: Value(true)));
    const types = {'collection', 'collection_comic'};
    final acknowledged = (await mac.eventStore.shareableEventPage(
      entityTypes: types,
    )).nextCursor;
    final eventCount = await mac.eventStore.countAll();

    // Simulate older installs losing links as local comic rows were replaced.
    final lost = [...expected.skip(2), replaced, hidden];
    await (mac.db.delete(mac.db.collectionComics)..where(
          (row) => row.collectionId.equals(folder.id) & row.comicId.isIn(lost),
        ))
        .go();
    await (mac.db.delete(
      mac.db.comics,
    )..where((row) => row.id.isIn([...expected.skip(2), replaced]))).go();
    for (var i = 2; i < expected.length; i++) {
      expected[i] = await archive(mac, '同一本-$i.cbz', i);
    }
    await archive(mac, '已换版本.cbz', 12);
    expect(
      await mac.db.collectionDao.getComicIds(folder.id),
      unorderedEquals(expected.take(2)),
    );
    expect(
      (await mac.eventStore.shareableEventPage(
        cursor: acknowledged,
        entityTypes: types,
      )).events,
      isEmpty,
    );

    await mac.syncService.backfillCollections();
    expect(
      await mac.db.collectionDao.getComicIds(folder.id),
      unorderedEquals(expected),
    );
    await mac.syncService.backfillCollections();
    final idle = await mac.eventStore.shareableEventPage(
      cursor: acknowledged,
      entityTypes: types,
    );
    expect(idle.events, isEmpty);
    expect(await mac.eventStore.countAll(), eventCount);
    expect(
      await mac.db.collectionDao.getComicIds(folder.id),
      unorderedEquals(expected),
    );
  });

  test('按时间处理离线删除与改名，两端重复同步后保留更新的删除', () async {
    final time = DateTime.utc(2026, 1, 1);
    SyncEvent event(
      String id,
      int change,
      SyncOperation operation,
      String name, {
      String? previousName,
    }) => SyncEvent(
      eventId: id,
      deviceId: id,
      entityType: 'collection',
      entityId: name,
      operation: operation,
      timestamp: time,
      payload: {
        'name': name,
        'previousName': ?previousName,
        'changedAt': time.add(Duration(microseconds: change)).toIso8601String(),
      },
    );
    final create = event('create', 1, SyncOperation.create, '喜欢');
    final rename = event(
      'rename',
      2,
      SyncOperation.update,
      '新名',
      previousName: '喜欢',
    );
    final remove = event('delete', 3, SyncOperation.delete, '喜欢');
    for (final operation in [create, rename, remove, create, rename, remove]) {
      await phone.syncService.applyRemoteEvent(operation);
    }
    for (final operation in [create, remove, rename, create, rename, remove]) {
      await mac.syncService.applyRemoteEvent(operation);
    }
    expect(await phone.db.select(phone.db.collections).get(), isEmpty);
    expect(await mac.db.select(mac.db.collections).get(), isEmpty);
  });

  test('接收对端未来的收藏夹操作后，本机改名和成员变更保留因果顺序', () async {
    final time = DateTime.now().toUtc().add(const Duration(hours: 1));
    await mac.syncService.applyRemoteEvent(
      SyncEvent(
        eventId: 'future-folder',
        deviceId: 'phone',
        entityType: 'collection',
        entityId: '喜欢',
        operation: SyncOperation.create,
        timestamp: time,
        payload: {'name': '喜欢', 'changedAt': time.toIso8601String()},
      ),
    );
    final folder = (await mac.db.collectionDao.getByName('喜欢'))!;
    await mac.local().renameCollection(folder.id, '改名');
    final id = await seedComic(mac.db, '/mac/book');
    await mac.local().addComicToCollection(folder.id, id);
    final actions = (await mac.eventStore.shareableEventPage(
      excludeDeviceId: 'phone',
    )).events;
    expect(actions.length, 2);
    expect(actions[0].changedAt.isAfter(time), isTrue);
    expect(actions[1].changedAt.isAfter(actions[0].changedAt), isTrue);
  });

  test('迟到的旧名成员按原收藏夹生效，多次改名仍保留中间名称的移除', () async {
    await seedComic(mac.db, '/mac/removed');
    final kept = await seedComic(mac.db, '/mac/kept');
    final base = DateTime.utc(2026, 1, 1);
    SyncEvent action(
      int tick,
      SyncOperation operation,
      String name, {
      String? previousName,
      String? comic,
    }) => SyncEvent(
      eventId: 'timeline-$tick',
      deviceId: 'phone',
      entityType: comic == null ? 'collection' : 'collection_comic',
      entityId: comic == null ? name : '$name\x1f$comic',
      operation: operation,
      timestamp: base,
      payload: {
        if (comic == null) ...{'name': name, 'previousName': ?previousName},
        if (comic != null) ...{'collectionName': name, 'comicSyncKey': comic},
        'changedAt': base.add(Duration(microseconds: tick)).toIso8601String(),
      },
    );
    final add = action(2, SyncOperation.create, '原名', comic: 'removed');
    for (final event in [
      action(1, SyncOperation.create, '原名'),
      add,
      action(3, SyncOperation.update, '中间名', previousName: '原名'),
      action(4, SyncOperation.delete, '中间名', comic: 'removed'),
      action(5, SyncOperation.update, '最终名', previousName: '中间名'),
      action(7, SyncOperation.create, '原名'),
      action(6, SyncOperation.create, '原名', comic: 'kept'),
      add,
    ]) {
      await mac.syncService.applyRemoteEvent(event);
    }
    final original = (await mac.db.collectionDao.getByName('最终名'))!;
    final replacement = (await mac.db.collectionDao.getByName('原名'))!;
    expect(await mac.db.collectionDao.getComicIds(original.id), [kept]);
    expect(await mac.db.collectionDao.getComicIds(replacement.id), isEmpty);
  });

  test('手机合并两个来源后更换成员地址，桌面已确认的旧地址仍可补齐', () async {
    final folder = await phone.local().insertCollection('喜欢');
    final source = await archive(phone, '原名.zip', 21);
    await phone.local().addComicToCollection(folder.id, source);
    for (final event in await phone.eventStore.eventsSince(null)) {
      await mac.syncService.applyRemoteEvent(event);
    }
    await (phone.db.update(phone.db.comics)..where((c) => c.id.equals(source)))
        .write(const ComicsCompanion(sourcePath: Value('/手机/归并.cbz')));
    await phone.eventStore.rebindComicEvents('原名.zip', '归并.cbz', {'0': '0'});
    final local = await archive(mac, '桌面.cbz', 21);
    await phone.syncService.backfillCollections();
    final events = (await phone.eventStore.shareableEventPage()).events;
    for (final event in events) {
      await mac.syncService.applyRemoteEvent(event);
    }
    final dest = (await mac.db.collectionDao.getByName('喜欢'))!;
    expect(await mac.db.collectionDao.getComicIds(dest.id), [local]);
    expect(await mac.eventStore.conflicts(), isEmpty);
  });

  test('移除与出站事件同事务，失败保留夹内成员，重试后不被旧记录复活', () async {
    final local = phone.local();
    final folder = await local.insertCollection('喜欢');
    final book = await archive(phone, '有书签.zip', 11);
    await local.addComicToCollection(folder.id, book);
    await phone.db.customStatement("""
      CREATE TRIGGER block_member_log BEFORE INSERT ON sync_events
      WHEN NEW.entity_type='collection_comic'
      BEGIN SELECT RAISE(FAIL, '模拟日志写入失败'); END
    """);
    await expectLater(
      local.removeComicFromCollection(folder.id, book),
      throwsA(anything),
    );
    expect(await phone.db.collectionDao.getComicIds(folder.id), [book]);
    await phone.db.customStatement('DROP TRIGGER block_member_log');
    await local.removeComicFromCollection(folder.id, book);
    await phone.syncService.backfillCollections();
    final latest = await phone.eventStore.latestFor(
      'collection_comic',
      '喜欢\x1f有书签.zip',
    );
    expect(latest?.operation, SyncOperation.delete);
    final desktop = await archive(mac, '桌面.cbz', 11);
    final (events, _) = await pull(session: 'retry');
    for (final event in events) {
      await mac.syncService.applyRemoteEvent(event);
    }
    final dest = (await mac.db.collectionDao.getByName('喜欢'))!;
    expect(
      await mac.db.collectionDao.getComicIds(dest.id),
      isNot(contains(desktop)),
    );
  });
}
