import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_server_impl.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_sink_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/identity/domain/token_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/sync_failure.dart';

// ============================================================
// 测试基础设施
// ============================================================

/// 内存版令牌存储
class MemoryTokenStore implements SyncTokenStore {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String deviceId) async => _map[deviceId];

  @override
  Future<void> write(String deviceId, String token) async =>
      _map[deviceId] = token;

  @override
  Future<void> delete(String deviceId) async => _map.remove(deviceId);

  @override
  Future<List<String>> listDeviceIds() async => _map.keys.toList();
}

/// 固定身份的 IdentityStore（测试隔离本机 deviceId）
class FixedIdentityStore extends DeviceIdentityStore {
  FixedIdentityStore(super.storage, this.fixedIdentity);

  final DeviceIdentity fixedIdentity;

  @override
  Future<DeviceIdentity> load() async => fixedIdentity;
}

/// 同步节点：数据库 + 事件存储 + 服务 + HTTP（可选）
class SyncNode {
  SyncNode({
    required this.db,
    required this.eventStore,
    required this.deviceRepository,
    required this.tokenStore,
    required this.identity,
    required this.syncService,
    this.server,
  });

  final AppDatabase db;
  final SyncEventLocalDataSource eventStore;
  final DeviceRepositoryImpl deviceRepository;
  final MemoryTokenStore tokenStore;
  final FixedIdentityStore identity;
  final MetadataSyncServiceImpl syncService;
  final PairingServerImpl? server;

  LibraryLocalDataSource local() =>
      LibraryLocalDataSource(db, SyncEventSinkImpl(db, eventStore, identity));

  String get address => '127.0.0.1:${server!.port}';

  String get deviceId => identity.fixedIdentity.deviceId;

  Future<void> close() async {
    await server?.stop();
    await db.close();
  }
}

Future<SyncNode> createNode(String deviceId, {bool withServer = true}) async {
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final eventStore = SyncEventLocalDataSource(db);
  final tokenStore = MemoryTokenStore();
  final identity = FixedIdentityStore(
    LocalStorage(prefs),
    DeviceIdentity(
      deviceId: deviceId,
      name: deviceId,
      platform: DevicePlatform.linux,
    ),
  );
  final deviceRepository = DeviceRepositoryImpl(DeviceLocalDataSource(db));
  final syncService = MetadataSyncServiceImpl(
    db,
    eventStore,
    tokenStore,
    deviceRepository,
    identity,
    SyncClient(),
  );

  PairingServerImpl? server;
  if (withServer) {
    final manifestBuilder = ManifestBuilder(db);
    final routes = SyncRoutes(
      db: db,
      eventStore: eventStore,
      tokenStore: tokenStore,
      localStorage: LocalStorage(prefs),
      syncService: syncService,
      manifestBuilder: manifestBuilder,
      incomingDir: Directory.systemTemp.createTempSync('sync_node_in'),
    );
    final identityValue = await identity.load();
    server = PairingServerImpl(mounts: [routes.mount])
      ..self = identityValue.toDevice();
    await server.start();
  }

  return SyncNode(
    db: db,
    eventStore: eventStore,
    deviceRepository: deviceRepository,
    tokenStore: tokenStore,
    identity: identity,
    syncService: syncService,
    server: server,
  );
}

Future<int> seedComic(
  AppDatabase db,
  String sourcePath, {
  String title = 'Comic',
  bool favorite = false,
}) {
  return db
      .into(db.comics)
      .insert(
        ComicsCompanion.insert(
          title: title,
          sortKey: title,
          sourcePath: sourcePath,
          favorite: Value(favorite),
        ),
      );
}

Future<int> seedChapter(AppDatabase db, int comicId, String sortKey) async {
  final row = await db
      .into(db.chapters)
      .insertReturning(
        ChaptersCompanion.insert(
          comicId: comicId,
          title: sortKey,
          path: '/seed/$sortKey',
          sortKey: sortKey,
        ),
      );
  return row.id;
}

/// 双向配对（共享同一 token）
Future<void> pairNodes(SyncNode a, SyncNode b) async {
  await a.tokenStore.write(b.deviceId, 'shared-token');
  await b.tokenStore.write(a.deviceId, 'shared-token');
  await a.deviceRepository.upsertDevice(
    Device(
      deviceId: b.deviceId,
      name: 'node-b',
      platform: DevicePlatform.linux,
      address: b.address,
      pairStatus: PairStatus.paired,
      lastSeenAt: DateTime.now(),
    ),
  );
  await b.deviceRepository.upsertDevice(
    Device(
      deviceId: a.deviceId,
      name: 'node-a',
      platform: DevicePlatform.linux,
      address: a.address,
      pairStatus: PairStatus.paired,
      lastSeenAt: DateTime.now(),
    ),
  );
}

// ============================================================
// 测试
// ============================================================

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  test('收藏夹连续改名保留对端原 ID、独有成员及大小写，仅广播名称', () async {
    final a = await createNode('device-a', withServer: false);
    final b = await createNode('device-b', withServer: false);
    addTearDown(a.close);
    addTearDown(b.close);
    final local = a.local();
    final source = await local.insertCollection('Read');
    final publicA = await seedComic(a.db, '/a/public');
    final hiddenA = await seedComic(a.db, '/a/hidden');
    await (a.db.update(a.db.comics)..where((c) => c.id.equals(hiddenA))).write(
      const ComicsCompanion(isPrivate: Value(true)),
    );
    await local.addComicToCollection(source.id, publicA);
    await local.addComicToCollection(source.id, hiddenA);
    final publicB = await seedComic(b.db, '/b/public');
    final extraB = await seedComic(b.db, '/b/local-only');
    final original = await b.db.collectionDao.insert(
      CollectionsCompanion.insert(name: 'Read'),
    );
    await b.db.collectionDao.addComic(original, extraB);
    await b.db.collectionDao.addComic(original, publicB);
    await a.eventStore.clearEvents();

    await local.renameCollection(source.id, 'READ');
    for (final event in (await a.eventStore.shareableEventPage()).events) {
      await b.syncService.applyRemoteEvent(event);
      expect(await b.syncService.applyRemoteEvent(event), isFalse);
    }
    expect(await b.db.collectionDao.getByName('Read'), isNull);
    expect((await b.db.collectionDao.getByName('READ'))?.id, original);
    expect((await b.db.collectionDao.getComicIds(original)).toSet(), {
      publicB,
      extraB,
    });
    expect(await a.eventStore.countAll(), 1);

    // 同名目标已存在时保留两端在本机的全部成员。
    final target = await b.db.collectionDao.insert(
      CollectionsCompanion.insert(name: '周末'),
    );
    final previouslyFiled = await seedComic(b.db, '/b/older');
    await b.db.collectionDao.addComic(target, previouslyFiled);
    await local.renameCollection(source.id, '周末');
    for (final event in (await a.eventStore.shareableEventPage()).events) {
      await b.syncService.applyRemoteEvent(event);
    }
    expect(await b.db.collectionDao.getByName('READ'), isNull);
    expect((await b.db.collectionDao.getByName('周末'))?.id, target);
    expect((await b.db.collectionDao.getComicIds(target)).toSet(), {
      publicB,
      extraB,
      previouslyFiled,
    });
  });

  test('迟到的改名保留重用旧名的收藏夹和目标删除墓碑，倒序链不复活中间夹', () async {
    final b = await createNode('device-b', withServer: false);
    addTearDown(b.close);
    final privateId = await seedComic(b.db, '/b/hidden');
    await (b.db.update(b.db.comics)..where((t) => t.id.equals(privateId)))
        .write(const ComicsCompanion(isPrivate: Value(true)));
    final base = DateTime.utc(2026, 5, 1);
    SyncEvent change(int tick, String name, SyncOperation op, [String? old]) =>
        SyncEvent(
          eventId: 'e$tick',
          deviceId: 'peer',
          entityType: 'collection',
          entityId: name,
          operation: op,
          timestamp: base,
          payload: {
            'name': name,
            'previousName': ?old,
            'changedAt': base
                .add(Duration(microseconds: tick))
                .toIso8601String(),
          },
        );
    for (final event in [
      change(1, '旧', SyncOperation.create),
      change(3, '旧', SyncOperation.delete),
      change(4, '旧', SyncOperation.create),
    ]) {
      await b.syncService.applyRemoteEvent(event);
    }
    final replacement = (await b.db.collectionDao.getByName('旧'))!;
    await b.db.collectionDao.addComic(replacement.id, privateId);
    expect(
      await b.syncService.applyRemoteEvent(
        change(2, '新', SyncOperation.update, '旧'),
      ),
      isFalse,
    );
    expect((await b.db.collectionDao.getByName('旧'))?.id, replacement.id);
    expect(await b.db.collectionDao.getComicIds(replacement.id), [privateId]);

    await b.syncService.applyRemoteEvent(change(6, '墓碑', SyncOperation.delete));
    expect(
      await b.syncService.applyRemoteEvent(
        change(5, '墓碑', SyncOperation.update, '旧'),
      ),
      isFalse,
    );
    expect(await b.db.collectionDao.getByName('墓碑'), isNull);
    expect((await b.db.collectionDao.getByName('旧'))?.id, replacement.id);

    await b.syncService.applyRemoteEvent(
      change(10, '起点', SyncOperation.create),
    );
    final start = (await b.db.collectionDao.getByName('起点'))!;
    await b.db.collectionDao.addComic(start.id, privateId);
    await b.syncService.applyRemoteEvent(
      change(12, '终点', SyncOperation.update, '中间'),
    );
    await b.syncService.applyRemoteEvent(
      change(11, '中间', SyncOperation.update, '起点'),
    );
    expect(await b.db.collectionDao.getByName('中间'), isNull);
    expect(await b.db.collectionDao.getByName('起点'), isNull);
    final end = (await b.db.collectionDao.getByName('终点'))!;
    expect(await b.db.collectionDao.getComicIds(end.id), [privateId]);
  });

  test('两端同名收藏夹首次交换历史及并发改名后收敛并保留双方成员', () async {
    final a = await createNode('device-a', withServer: false);
    final b = await createNode('device-b', withServer: false);
    addTearDown(a.close);
    addTearDown(b.close);
    final first = await a.local().insertCollection('周末');
    final second = await b.local().insertCollection('周末');
    final idA = await seedComic(a.db, '/a/a');
    final idB = await seedComic(b.db, '/b/b');
    final bOnA = await seedComic(a.db, '/a/b');
    final aOnB = await seedComic(b.db, '/b/a');
    await a.local().addComicToCollection(first.id, idA);
    await b.local().addComicToCollection(second.id, idB);
    await a.local().renameCollection(first.id, '周日');
    Future<void> exchange() async {
      final fromA = (await a.eventStore.shareableEventPage(
        excludeDeviceId: b.deviceId,
      )).events;
      final fromB = (await b.eventStore.shareableEventPage(
        excludeDeviceId: a.deviceId,
      )).events;
      for (final event in fromA) {
        await b.syncService.applyRemoteEvent(event);
      }
      for (final event in fromB) {
        await a.syncService.applyRemoteEvent(event);
      }
    }

    Future<void> verify(String name) async {
      for (final (node, id, members) in [
        (a, first.id, {idA, bOnA}),
        (b, second.id, {idB, aOnB}),
      ]) {
        expect(
          (await node.db.select(node.db.collections).get()).map((r) => r.name),
          [name],
        );
        expect((await node.db.collectionDao.getByName(name))?.id, id);
        expect((await node.db.collectionDao.getComicIds(id)).toSet(), members);
      }
    }

    await exchange();
    await verify('周日');
    await a.local().renameCollection(first.id, '山');
    await b.local().renameCollection(second.id, '海');
    await exchange();
    await verify('海');
  });

  test('一端移除漫画、另一端只改名，交换后两端均保留移除结果', () async {
    final a = await createNode('device-z', withServer: false);
    final b = await createNode('device-a', withServer: false);
    addTearDown(a.close);
    addTearDown(b.close);
    final bookA = await seedComic(a.db, '/a/book');
    final bookB = await seedComic(b.db, '/b/book');
    final laterA = await seedComic(a.db, '/a/later');
    final laterB = await seedComic(b.db, '/b/later');
    final folder = await a.local().insertCollection('保留');
    await a.local().addComicToCollection(folder.id, bookA);
    await a.local().addComicToCollection(folder.id, laterA);
    for (final event in (await a.eventStore.shareableEventPage()).events) {
      await b.syncService.applyRemoteEvent(event);
    }
    final localB = (await b.db.collectionDao.getByName('保留'))!;
    await b.local().removeComicFromCollection(localB.id, bookB);
    await a.local().renameCollection(folder.id, '另存');
    await b.local().removeComicFromCollection(localB.id, laterB);
    final outgoing = (await a.eventStore.shareableEventPage(
      excludeDeviceId: b.deviceId,
    )).events;
    for (final event in outgoing) {
      await b.syncService.applyRemoteEvent(event);
    }
    for (final event in (await b.eventStore.shareableEventPage(
      excludeDeviceId: a.deviceId,
    )).events) {
      await a.syncService.applyRemoteEvent(event);
    }
    expect(await b.db.collectionDao.getComicIds(localB.id), isEmpty);
    expect(await a.db.collectionDao.getComicIds(folder.id), isEmpty);
  });

  test('进度跨设备同步：A 保存 → B Pull 应用（syncKey 对齐）', () async {
    final a = await createNode('device-a');
    final b = await createNode('device-b');
    addTearDown(a.close);
    addTearDown(b.close);
    await pairNodes(a, b);

    // 两端各有一本同名（同 syncKey）漫画 + 同 sortKey 章节
    final comicA = await seedComic(a.db, '/library-a/naruto');
    final chA = await seedChapter(a.db, comicA, '001');
    final comicB = await seedComic(b.db, '/library-b/naruto');
    final chB = await seedChapter(b.db, comicB, '001');

    // A 保存进度 → 事件进 Outbox
    await a.local().saveProgress(
      ReadingProgress(
        comicId: comicA,
        chapterId: chA,
        page: 7,
        pagePart: ReadingPagePart.right,
        scrollOffset: 0.5,
        pageFraction: 0.625,
        viewportFraction: 0.15,
        updatedAt: DateTime(2026, 1, 1, 12),
      ),
    );
    expect(await a.eventStore.countAll(), 1);

    // B 与 A 同步：Pull 应用 + Push 空转
    await b.syncService.syncWithDevice(a.deviceId);

    final progressB = await b.db.readingProgressDao.getByComic(comicB);
    expect(progressB, isNotNull);
    expect(progressB!.page, 7);
    expect(progressB.pagePart, 'right');
    expect(progressB.scrollOffset, 0.5);
    expect(progressB.pageFraction, 0.625);
    expect(progressB.viewportFraction, 0.15);
    expect(progressB.chapterId, chB); // 映射到 B 自己的章节 id

    // lastReadAt 联动
    final comicRowB = await b.db.comicDao.getById(comicB);
    expect(comicRowB!.lastReadAt, DateTime(2026, 1, 1, 12));

    // B 事件日志包含 A 的事件（去重记录）
    expect(await b.eventStore.countAll(), 1);
  });

  test('指定设备的进度快照只收录唯一公开书，保留未读墓碑和最新事件时间', () async {
    final node = await createNode('source', withServer: false);
    addTearDown(node.close);
    await seedComic(node.db, '/root/未读');
    await seedComic(node.db, '/root/同名');
    await seedComic(node.db, '/other/同名');
    await seedComic(node.db, '/root/重名隐私');
    final hidden = await seedComic(node.db, '/other/重名隐私');
    await (node.db.update(node.db.comics)
          ..where((row) => row.id.equals(hidden)))
        .write(const ComicsCompanion(isPrivate: Value(true)));
    final read = await seedComic(node.db, '/root/在读');
    final chapter = await seedChapter(node.db, read, '02');
    await node.local().saveProgress(
      ReadingProgress(comicId: read, chapterId: chapter, page: 17),
    );
    final lastClear = DateTime.utc(2026, 11, 23);
    await node.eventStore.insertEvent(
      SyncEvent(
        eventId: 'clear',
        deviceId: 'source',
        entityType: 'reading_progress',
        entityId: '未读',
        operation: SyncOperation.delete,
        timestamp: lastClear,
      ),
    );
    final snapshot = {
      for (final item in await node.syncService.progressSnapshot())
        item.entityId: item,
    };
    expect(snapshot.keys, unorderedEquals(['未读', '在读']));
    expect(snapshot['未读']!.operation, SyncOperation.delete);
    expect(snapshot['未读']!.timestamp.toUtc(), lastClear);
    expect(snapshot['在读']!.payload['page'], 17);
    expect(snapshot['在读']!.payload['chapterSortKey'], '02');
  });

  test('比例锚点经本地保存、事件和快照保留，旧事件清除精确位置', () async {
    final a = await createNode('device-a', withServer: false);
    final b = await createNode('device-b', withServer: false);
    addTearDown(a.close);
    addTearDown(b.close);
    final comicA = await seedComic(a.db, '/a/anchor');
    final comicB = await seedComic(b.db, '/b/anchor');
    final chapterA = await seedChapter(a.db, comicA, '001');
    final chapterB = await seedChapter(b.db, comicB, '001');
    await a.local().saveProgress(
      ReadingProgress(
        comicId: comicA,
        chapterId: chapterA,
        page: 3,
        scrollOffset: 450,
        pageFraction: 0.0,
        viewportFraction: 0.35,
        updatedAt: DateTime(2026, 1, 1),
      ),
    );

    final saved = await a.local().getProgress(comicA);
    expect(saved!.pageFraction, 0.0);
    expect(saved.viewportFraction, 0.35);
    final event = (await a.eventStore.eventsSince(null)).single;
    expect(event.payload['pageFraction'], 0.0);
    expect(event.payload['viewportFraction'], 0.35);
    expect(await b.syncService.applyRemoteEvent(event), isTrue);
    final snapshot = (await b.syncService.progressSnapshot()).single;
    expect(snapshot.payload['pageFraction'], 0.0);
    expect(snapshot.payload['viewportFraction'], 0.35);
    expect(snapshot.payload['scrollOffset'], 450.0);

    // 旧端只传像素偏移；不能猜测成比例，也不能遗留上一精确位置。
    expect(
      await b.syncService.applyRemoteEvent(
        SyncEvent(
          eventId: 'legacy-progress',
          deviceId: 'legacy-device',
          entityType: 'reading_progress',
          entityId: event.entityId,
          operation: SyncOperation.update,
          timestamp: DateTime(2026, 1, 2),
          payload: const {
            'chapterSortKey': '001',
            'page': 4,
            'scrollOffset': 725.0,
          },
        ),
      ),
      isTrue,
    );
    final legacy = await b.local().getProgress(comicB);
    expect(legacy!.chapterId, chapterB);
    expect(legacy.page, 4);
    expect(legacy.scrollOffset, 725.0);
    expect(legacy.pageFraction, isNull);
    expect(legacy.viewportFraction, 0.0);
  });

  test('本地和远端比例只保留有效范围，非数字退化为页码', () async {
    final node = await createNode('device-a', withServer: false);
    addTearDown(node.close);
    final comic = await seedComic(node.db, '/a/anchor');
    final chapter = await seedChapter(node.db, comic, '001');
    await node.local().saveProgress(
      ReadingProgress(
        comicId: comic,
        chapterId: chapter,
        pageFraction: 2,
        viewportFraction: -0.5,
        updatedAt: DateTime(2026, 1, 1),
      ),
    );
    final local = await node.local().getProgress(comic);
    expect(local!.pageFraction, 1.0);
    expect(local.viewportFraction, 0.0);
    final event = (await node.eventStore.eventsSince(null)).single;
    expect(event.payload['pageFraction'], 1.0);
    expect(event.payload['viewportFraction'], 0.0);
    expect(ReadingProgress.normalizeFraction(double.nan), isNull);
    expect(ReadingProgress.normalizeFraction(double.infinity), isNull);

    for (final sample in [
      (fraction: -0.2 as Object?, viewport: 2.0, expected: 0.0),
      (fraction: '0.4' as Object?, viewport: 0.4, expected: null),
    ].indexed) {
      expect(
        await node.syncService.applyRemoteEvent(
          SyncEvent(
            eventId: 'remote-anchor-${sample.$1}',
            deviceId: 'device-b',
            entityType: 'reading_progress',
            entityId: event.entityId,
            operation: SyncOperation.update,
            timestamp: DateTime(2026, 1, 2 + sample.$1),
            payload: {
              'chapterSortKey': '001',
              'page': 2,
              'pageFraction': sample.$2.fraction,
              'viewportFraction': sample.$2.viewport,
            },
          ),
        ),
        isTrue,
      );
      final remote = await node.local().getProgress(comic);
      expect(remote!.pageFraction, sample.$2.expected);
      expect(remote.viewportFraction, sample.$2.expected == null ? 0.0 : 1.0);
    }
  });

  test('左右半页经本地、事件、远端和快照保留，竖向锚点独立', () async {
    final a = await createNode('device-a', withServer: false);
    final b = await createNode('device-b', withServer: false);
    addTearDown(a.close);
    addTearDown(b.close);
    final comicA = await seedComic(a.db, '/a/parts');
    final comicB = await seedComic(b.db, '/b/parts');
    final chapterA = await seedChapter(a.db, comicA, '001');
    await seedChapter(b.db, comicB, '001');
    for (final entry in [ReadingPagePart.left, ReadingPagePart.right].indexed) {
      final part = entry.$2;
      await a.local().saveProgress(
        ReadingProgress(
          comicId: comicA,
          chapterId: chapterA,
          page: 7,
          pagePart: part,
          scrollOffset: 540,
          pageFraction: 0.6,
          viewportFraction: 0.2,
          updatedAt: DateTime(2026, 1, 1 + entry.$1),
        ),
      );
      expect((await a.local().getProgress(comicA))!.pagePart, part);
      final event = (await a.eventStore.eventsSince(null)).last;
      expect(event.payload['pagePart'], part.name);
      expect(await b.syncService.applyRemoteEvent(event), isTrue);
      final received = (await b.local().getProgress(comicB))!;
      expect(received.page, 7);
      expect(received.pagePart, part);
      expect(received.scrollOffset, 540);
      expect(received.pageFraction, 0.6);
      expect(received.viewportFraction, 0.2);
      final snapshot = (await b.syncService.progressSnapshot()).single;
      expect(snapshot.payload['pagePart'], part.name);
      expect(snapshot.payload['pageFraction'], 0.6);
      expect(snapshot.payload['viewportFraction'], 0.2);
    }
  });

  test('旧事件和非法部位覆盖为完整页，本地坏值读取和快照同样降级', () async {
    final node = await createNode('device-a', withServer: false);
    addTearDown(node.close);
    final comic = await seedComic(node.db, '/a/parts');
    final chapter = await seedChapter(node.db, comic, '001');
    for (final sample in [
      <String, Object?>{},
      {'pagePart': 'unknown'},
      {'pagePart': 7},
      {'pagePart': null},
    ].indexed) {
      await node.local().saveProgress(
        ReadingProgress(
          comicId: comic,
          chapterId: chapter,
          page: 5,
          pagePart: ReadingPagePart.right,
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      final key = (await node.eventStore.eventsSince(null)).first.entityId;
      expect(
        await node.syncService.applyRemoteEvent(
          SyncEvent(
            eventId: 'legacy-part-${sample.$1}',
            deviceId: 'device-b',
            entityType: 'reading_progress',
            entityId: key,
            operation: SyncOperation.update,
            timestamp: DateTime(2026, 1, 2 + sample.$1),
            payload: {
              'chapterSortKey': '001',
              'page': 5,
              'pageFraction': 0.3,
              'viewportFraction': 0.1,
              ...sample.$2,
            },
          ),
        ),
        isTrue,
      );
      final progress = (await node.local().getProgress(comic))!;
      expect(progress.pagePart, ReadingPagePart.full);
      expect(progress.pageFraction, 0.3);
      expect(progress.viewportFraction, 0.1);
      expect(
        (await node.db.readingProgressDao.getByComic(comic))!.pagePart,
        'full',
      );
    }
    await (node.db.update(node.db.readingProgresses)
          ..where((row) => row.comicId.equals(comic)))
        .write(const ReadingProgressesCompanion(pagePart: Value('corrupt')));
    expect(
      (await node.local().getProgress(comic))!.pagePart,
      ReadingPagePart.full,
    );
    final snapshot = (await node.syncService.progressSnapshot()).single;
    expect(snapshot.payload['pagePart'], 'full');
  });

  test('LWW 冲突：B 本地更新 → A 较旧事件被丢弃并记冲突日志', () async {
    final a = await createNode('device-a');
    final b = await createNode('device-b');
    addTearDown(a.close);
    addTearDown(b.close);
    await pairNodes(a, b);

    final comicA = await seedComic(a.db, '/lib/naruto');
    final chA = await seedChapter(a.db, comicA, '001');
    final comicB = await seedComic(b.db, '/other/naruto');
    final chB = await seedChapter(b.db, comicB, '001');

    // B 本地进度较新
    await b.local().saveProgress(
      ReadingProgress(
        comicId: comicB,
        chapterId: chB,
        page: 9,
        updatedAt: DateTime(2026, 1, 2, 12),
      ),
    );
    // A 进度较旧
    await a.local().saveProgress(
      ReadingProgress(
        comicId: comicA,
        chapterId: chA,
        page: 3,
        updatedAt: DateTime(2026, 1, 1, 12),
      ),
    );

    await b.syncService.syncWithDevice(a.deviceId);

    // B 保留自己的新进度
    final progressB = await b.db.readingProgressDao.getByComic(comicB);
    expect(progressB!.page, 9);

    // 冲突日志记录了远端落败
    final conflicts = await b.eventStore.conflicts();
    expect(conflicts, isNotEmpty);
    expect(conflicts.first.resolution, 'local_wins');
  });

  test('收藏 Merge：A 收藏 → B 同步后收藏', () async {
    final a = await createNode('device-a');
    final b = await createNode('device-b');
    addTearDown(a.close);
    addTearDown(b.close);
    await pairNodes(a, b);

    final comicA = await seedComic(a.db, '/lib/one-piece');
    final comicB = await seedComic(b.db, '/x/one-piece');

    await a.local().setFavorite(comicA, true);

    await b.syncService.syncWithDevice(a.deviceId);

    final comicRowB = await b.db.comicDao.getById(comicB);
    expect(comicRowB!.favorite, isTrue);
  });

  test('首次同步时双方独有漫画后入库，保留两端收藏、标签与收藏夹成员', () async {
    final desktop = await createNode('desktop', withServer: false);
    final mobile = await createNode('mobile', withServer: false);
    addTearDown(desktop.close);
    addTearDown(mobile.close);
    final desktopBook = await seedComic(desktop.db, '/local/mac');
    final mobileBook = await seedComic(mobile.db, '/local/android');
    Future<void> mark(SyncNode node, int book) async {
      final local = node.local();
      await local.setFavorite(book, true);
      final tag = await local.insertTag('待续');
      await local.setComicTags(book, [tag.id]);
      final collection = await local.insertCollection('想读');
      await local.addComicToCollection(collection.id, book);
    }

    await mark(desktop, desktopBook);
    await mark(mobile, mobileBook);
    for (final (sender, receiver) in [(desktop, mobile), (mobile, desktop)]) {
      final page = await sender.eventStore.shareableEventPage(
        excludeDeviceId: receiver.deviceId,
      );
      for (final event in page.events) {
        await receiver.syncService.applyRemoteEvent(event);
      }
    }

    // Desktop mimics a previous merge that acknowledged the reading data and
    // then registered the book without replaying its pending relationships.
    final onDesktop = await seedComic(desktop.db, '/incoming/android');
    await seedChapter(desktop.db, onDesktop, '0');
    final onMobile = await seedComic(mobile.db, '/incoming/mac');
    await seedChapter(mobile.db, onMobile, '0');
    await mobile.syncService.restoreProgress('mac', chapterSortKey: '0');
    await mobile.syncService.restoreProgress('mac', chapterSortKey: '0');
    expect(await desktop.syncService.mergeWithDevices([]), isEmpty);
    for (final node in [desktop, mobile]) {
      final comics = await node.db.comicDao.getAll();
      expect(comics, hasLength(2));
      final collection = await node.db.collectionDao.getByName('想读');
      expect(
        await node.db.collectionDao.getComicIds(collection!.id),
        unorderedEquals(comics.map((c) => c.id)),
      );
      for (final comic in comics) {
        expect(comic.favorite, isTrue);
        expect((await node.db.tagDao.getByComic(comic.id)).map((t) => t.name), [
          '待续',
        ]);
      }
    }
  });

  test('标签 Merge：A 创建并指派 → B 得到标签与关联', () async {
    final a = await createNode('device-a');
    final b = await createNode('device-b');
    addTearDown(a.close);
    addTearDown(b.close);
    await pairNodes(a, b);

    final comicA = await seedComic(a.db, '/lib/naruto');
    final comicB = await seedComic(b.db, '/y/naruto');

    final localA = a.local();
    final tag = await localA.insertTag('连载中');
    await localA.setComicTags(comicA, [tag.id]);

    await b.syncService.syncWithDevice(a.deviceId);

    final tagB = await b.db.tagDao.getByName('连载中');
    expect(tagB, isNotNull);
    final comicTagsB = await b.db.tagDao.getByComic(comicB);
    expect(comicTagsB.map((t) => t.name), contains('连载中'));
  });

  test('Gossip 双向收敛：双向同步后两端事件日志一致', () async {
    final a = await createNode('device-a');
    final b = await createNode('device-b');
    addTearDown(a.close);
    addTearDown(b.close);
    await pairNodes(a, b);

    final comicA = await seedComic(a.db, '/lib/naruto');
    final chA = await seedChapter(a.db, comicA, '001');
    final comicB = await seedComic(b.db, '/z/naruto');
    final chB = await seedChapter(b.db, comicB, '001');

    // A 旧进度 / B 新进度
    await a.local().saveProgress(
      ReadingProgress(
        comicId: comicA,
        chapterId: chA,
        page: 1,
        updatedAt: DateTime(2026, 1, 1),
      ),
    );
    await b.local().saveProgress(
      ReadingProgress(
        comicId: comicB,
        chapterId: chB,
        page: 2,
        updatedAt: DateTime(2026, 1, 2),
      ),
    );

    // 双向各同步一轮
    await a.syncService.syncWithDevice(b.deviceId);
    await b.syncService.syncWithDevice(a.deviceId);

    // 两端事件日志包含全部 2 个事件
    final eventsA = await a.eventStore.eventsSince(null);
    final eventsB = await b.eventStore.eventsSince(null);
    expect(
      eventsA.map((e) => e.eventId).toSet(),
      eventsB.map((e) => e.eventId).toSet(),
    );
    expect(eventsA, hasLength(2));

    // 两端进度一致（LWW → 新者胜）
    expect((await a.db.readingProgressDao.getByComic(comicA))!.page, 2);
    expect((await b.db.readingProgressDao.getByComic(comicB))!.page, 2);
  });

  test('鉴权：错误 token 被拒绝（403）', () async {
    final a = await createNode('device-a');
    final b = await createNode('device-b');
    addTearDown(a.close);
    addTearDown(b.close);

    // 只配对（正确 token），但 B 侧故意用错误 token
    await a.tokenStore.write(b.deviceId, 'correct-token');
    await b.tokenStore.write(a.deviceId, 'wrong-token');
    await b.deviceRepository.upsertDevice(
      Device(
        deviceId: a.deviceId,
        name: 'node-a',
        platform: DevicePlatform.linux,
        address: a.address,
        pairStatus: PairStatus.paired,
      ),
    );

    await expectLater(
      b.syncService.syncWithDevice(a.deviceId),
      throwsA(
        isA<SyncFailure>()
            .having((e) => e.kind, 'kind', SyncFailureKind.auth)
            .having((e) => e.statusCode, 'statusCode', 403),
      ),
    );
  });

  test('离线队列：对端不可达时事件保留，恢复后推送成功', () async {
    final a = await createNode('device-a');
    final b = await createNode('device-b');
    addTearDown(a.close);
    addTearDown(b.close);

    // A 配对 B，但 B 地址不可达（死端口）
    final probe = await ServerSocket.bind('127.0.0.1', 0);
    final deadPort = probe.port;
    await probe.close();
    await a.tokenStore.write(b.deviceId, 'shared-token');
    await b.tokenStore.write(a.deviceId, 'shared-token');
    await a.deviceRepository.upsertDevice(
      Device(
        deviceId: b.deviceId,
        name: 'node-b',
        platform: DevicePlatform.linux,
        address: '127.0.0.1:$deadPort',
        pairStatus: PairStatus.paired,
      ),
    );

    final comicA = await seedComic(a.db, '/lib/naruto');
    final chA = await seedChapter(a.db, comicA, '001');
    await a.local().saveProgress(
      ReadingProgress(
        comicId: comicA,
        chapterId: chA,
        page: 5,
        updatedAt: DateTime(2026, 1, 1),
      ),
    );

    // 离线推送失败：事件仍保留在 Outbox（离线队列）
    await expectLater(
      a.syncService.syncWithDevice(b.deviceId),
      throwsA(anything),
    );
    expect(await a.eventStore.countAll(), 1);
    final cursor = await a.eventStore.cursorOf(b.deviceId);
    expect(cursor?.lastError, isNotNull);

    // B 上线（修正地址）→ A 重试推送成功
    await pairNodes(a, b);
    // B 侧先有同 syncKey 漫画与章节，才能应用远端进度
    final comicB = await seedComic(b.db, '/b/naruto');
    await seedChapter(b.db, comicB, '001');

    await a.syncService.syncWithDevice(b.deviceId);

    final progressB = await b.db.readingProgressDao.getByComic(comicB);
    expect(progressB, isNotNull);
    expect(progressB!.page, 5);
  });

  test('重复事件去重：同一事件二次推送不重复应用', () async {
    final a = await createNode('device-a');
    final b = await createNode('device-b');
    addTearDown(a.close);
    addTearDown(b.close);
    await pairNodes(a, b);

    final event = SyncEvent(
      eventId: 'fixed-event-id',
      deviceId: a.deviceId,
      entityType: 'tag',
      entityId: 'tag-x',
      operation: SyncOperation.create,
      timestamp: DateTime(2026, 1, 1),
      payload: {'name': 'TagX'},
    );

    expect(await b.syncService.applyRemoteEvent(event), isTrue);
    expect(await b.syncService.applyRemoteEvent(event), isFalse); // 去重
    expect(await b.eventStore.countAll(), 1);
    // 幂等：标签只有一个
    final tags = await (b.db.select(
      b.db.tags,
    )..where((t) => t.name.equals('TagX'))).get();
    expect(tags, hasLength(1));
  });
}
