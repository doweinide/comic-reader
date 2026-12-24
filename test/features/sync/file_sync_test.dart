import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_task_local_data_source.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_server_impl.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/transfer/data/file_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';
import 'package:flutter_starter/features/sync/identity/domain/token_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';

/// 文件同步端到端测试：Manifest 比对 → 任务规划 → 流式传输 → 入库
void main() {
  late AppDatabase serverDb;
  late AppDatabase clientDb;
  late PairingServerImpl server;
  late FileSyncServiceImpl fileSync;
  late Directory tempDir;
  late Directory incomingDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorage(prefs);
    tempDir = await Directory.systemTemp.createTemp('sync_file_test');
    incomingDir = Directory('${tempDir.path}/incoming');

    // ---- 服务端（源漫画库）----
    serverDb = AppDatabase.forTesting(NativeDatabase.memory());
    final comicDir = Directory('${tempDir.path}/server/comic-x')
      ..createSync(recursive: true);
    final comicId = await serverDb
        .into(serverDb.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Comic X',
            sortKey: 'comic x',
            sourcePath: comicDir.path,
          ),
        );
    // 章节 1：文件夹（2 张图）
    final ch1Dir = Directory('${comicDir.path}/001')..createSync();
    File('${ch1Dir.path}/001.jpg').writeAsBytesSync(List.filled(10 * 1024, 1));
    File('${ch1Dir.path}/002.jpg').writeAsBytesSync(List.filled(20 * 1024, 2));
    await serverDb
        .into(serverDb.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '001',
            path: ch1Dir.path,
            sortKey: '001',
            pageCount: const Value(2),
            fileSize: Value(30 * 1024),
          ),
        );
    // 章节 2：文件夹（1 张图）
    final ch2Dir = Directory('${comicDir.path}/002')..createSync();
    File('${ch2Dir.path}/001.jpg').writeAsBytesSync(List.filled(15 * 1024, 3));
    await serverDb
        .into(serverDb.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '002',
            path: ch2Dir.path,
            sortKey: '002',
            pageCount: const Value(1),
            fileSize: Value(15 * 1024),
          ),
        );

    // ---- 客户端（接收端）----
    clientDb = AppDatabase.forTesting(NativeDatabase.memory());
    final tokenStore = MemoryTokenStore();
    // 双向令牌：客户端调用服务端（x-device-id=server-device），
    // 服务端校验请求方（x-device-id=client-device）
    await tokenStore.write('server-device', 'token-123');
    await tokenStore.write('client-device', 'token-123');
    final deviceRepository = DeviceRepositoryImpl(
      DeviceLocalDataSource(clientDb),
    );
    final identityStore = FixedIdentityStore(storage);
    final eventStore = SyncEventLocalDataSource(clientDb);
    final syncService = MetadataSyncServiceImpl(
      clientDb,
      eventStore,
      tokenStore,
      deviceRepository,
      identityStore,
      SyncClient(),
    );

    // ---- HTTP 服务（服务端节点）----
    final routes = SyncRoutes(
      db: serverDb,
      eventStore: SyncEventLocalDataSource(serverDb),
      tokenStore: tokenStore,
      syncService: syncService,
      manifestBuilder: ManifestBuilder(serverDb),
      incomingDir: incomingDir,
      localStorage: storage,
    );
    server = PairingServerImpl(mounts: [routes.mount]);
    await server.start();

    // 客户端视角的对端设备
    await deviceRepository.upsertDevice(
      Device(
        deviceId: 'server-device',
        name: 'server',
        platform: DevicePlatform.linux,
        address: '127.0.0.1:${server.port}',
        pairStatus: PairStatus.paired,
      ),
    );

    final taskStore = TransferTaskLocalDataSource(clientDb);
    final transfer = TransferServiceImpl(
      taskStore,
      SyncClient(),
      tokenStore,
      deviceRepository,
      identityStore,
      ioBufferSize: 16 * 1024,
    );
    fileSync = FileSyncServiceImpl(
      clientDb,
      SyncClient(),
      tokenStore,
      deviceRepository,
      identityStore,
      taskStore,
      transfer,
      ManifestBuilder(clientDb),
      incomingDir,
    );
  });

  tearDown(() async {
    await server.stop();
    await serverDb.close();
    await clientDb.close();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Device peer() => Device(
    deviceId: 'server-device',
    name: 'server',
    platform: DevicePlatform.linux,
    address: '127.0.0.1:${server.port}',
    pairStatus: PairStatus.paired,
  );

  /// 服务端追加一本漫画（单文件夹章节，每页 pages[i] 字节）
  Future<void> addServerComic(
    String dirName,
    String title, {
    required List<int> pages,
  }) async {
    final comicDir = Directory('${tempDir.path}/server/$dirName')
      ..createSync(recursive: true);
    final comicId = await serverDb
        .into(serverDb.comics)
        .insert(
          ComicsCompanion.insert(
            title: title,
            sortKey: title.toLowerCase(),
            sourcePath: comicDir.path,
          ),
        );
    final chDir = Directory('${comicDir.path}/001')..createSync();
    for (var i = 0; i < pages.length; i++) {
      File(
        '${chDir.path}/${(i + 1).toString().padLeft(3, '0')}.jpg',
      ).writeAsBytesSync(List.filled(pages[i], 7));
    }
    await serverDb
        .into(serverDb.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '001',
            path: chDir.path,
            sortKey: '001',
            pageCount: Value(pages.length),
            fileSize: Value(pages.fold(0, (a, b) => a + b)),
          ),
        );
  }

  test('diffWithRemote：本地为空 → 全部文件待下载', () async {
    final diff = await fileSync.diffWithRemote(peer(), 'comic-x');
    expect(diff.toDownload, hasLength(3)); // 2 + 1 张图
    expect(diff.totalBytes, 45 * 1024);
    expect(diff.remoteMissing, isEmpty);
  });

  test('整本同步：规划 → 传输 → 自动入库', () async {
    final created = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'comic-x',
    );
    expect(created, 3);

    final (succeeded, failed) = await fileSync.runPending();
    expect(succeeded, 3);
    expect(failed, 0);

    // 漫画登记进本地库
    final comics = await clientDb.comicDao.getAll();
    expect(comics, hasLength(1));
    expect(comics.first.title, 'Comic X');
    expect(comics.first.sourcePath, '${incomingDir.path}/comic-x');

    // 章节登记（2 章）
    final chapters = await clientDb.chapterDao.getByComic(comics.first.id);
    expect(chapters, hasLength(2));
    final ch1 = chapters.firstWhere((c) => c.sortKey == '001');
    expect(ch1.pageCount, 2);
    expect(ch1.path, '${incomingDir.path}/comic-x/001');

    // 文件落盘且内容一致
    final downloaded1 = File('${incomingDir.path}/comic-x/001/001.jpg');
    expect(downloaded1.existsSync(), isTrue);
    expect(downloaded1.lengthSync(), 10 * 1024);

    // file_references 索引
    final refs = await clientDb.fileReferenceDao.getByChapter(ch1.id);
    expect(refs, hasLength(1));
  });

  test('幂等：完成后再次规划无新任务', () async {
    await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'comic-x',
    );
    await fileSync.runPending();

    final createdAgain = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'comic-x',
    );
    expect(createdAgain, 0); // 已是最新（size + mtime 匹配）
  });

  test('章节同步：只下载指定章节', () async {
    final created = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.selectedChapter,
      comicSyncKey: 'comic-x',
      chapterSortKey: '002',
    );
    expect(created, 1);

    final (succeeded, _) = await fileSync.runPending();
    expect(succeeded, 1);

    // 只有章节 002 入库
    final comics = await clientDb.comicDao.getAll();
    final chapters = await clientDb.chapterDao.getByComic(comics.first.id);
    expect(chapters.map((c) => c.sortKey), ['002']);
  });

  test('收藏策略：仅收藏的漫画被规划', () async {
    // 本地两本：收藏的 comic-x + 未收藏的 comic-y（服务端只有 comic-x）
    await clientDb
        .into(clientDb.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Comic X',
            sortKey: 'comic x',
            sourcePath: '/local/comic-x',
            favorite: const Value(true),
          ),
        );
    await clientDb
        .into(clientDb.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Comic Y',
            sortKey: 'comic y',
            sourcePath: '/local/comic-y',
          ),
        );

    final created = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.favorites,
    );
    expect(created, 3); // 只有 comic-x（收藏）的文件
  });

  test('一键合并 allComics：规划并下载对端全部漫画', () async {
    // 服务端追加第二本漫画 comic-y（1 章 1 图）
    await addServerComic('comic-y', 'Comic Y', pages: [8 * 1024]);

    final created = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.allComics,
    );
    expect(created, 4); // comic-x 3 个文件 + comic-y 1 个文件

    final (succeeded, failed) = await fileSync.runPending();
    expect(succeeded, 4);
    expect(failed, 0);

    // 合并后本地库包含两本
    final comics = await clientDb.comicDao.getAll();
    expect(comics.map((c) => c.title).toSet(), {'Comic X', 'Comic Y'});
    expect(
      File('${incomingDir.path}/comic-y/001/001.jpg').existsSync(),
      isTrue,
    );
  });

  test('一键合并去重：本地已有的漫画不重复下载', () async {
    // 先整本同步 comic-x（模拟本地已有）
    await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'comic-x',
    );
    await fileSync.runPending();

    // 服务端追加 comic-y
    await addServerComic('comic-y', 'Comic Y', pages: [8 * 1024]);

    // 一键合并：comic-x 已是最新（0），只规划 comic-y 的 1 个文件
    final created = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.allComics,
    );
    expect(created, 1);

    await fileSync.runPending();

    final comics = await clientDb.comicDao.getAll();
    expect(comics, hasLength(2));
    // 已有漫画文件未被重复写入
    expect(
      File('${incomingDir.path}/comic-x/001/001.jpg').lengthSync(),
      10 * 1024,
    );
  });

  test('一键合并幂等：完成后再次合并无新任务', () async {
    await addServerComic('comic-y', 'Comic Y', pages: [8 * 1024]);

    await fileSync.planSync(peer: peer(), strategy: FileSyncStrategy.allComics);
    await fileSync.runPending();

    final createdAgain = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.allComics,
    );
    expect(createdAgain, 0);
  });

  test('带宽门禁：networkGate 返回 false 时拒绝执行', () async {
    final gatedSync = FileSyncServiceImpl(
      clientDb,
      SyncClient(),
      MemoryTokenStore(),
      DeviceRepositoryImpl(DeviceLocalDataSource(clientDb)),
      FixedIdentityStore(await _prefs()),
      TransferTaskLocalDataSource(clientDb),
      TransferServiceImpl(
        TransferTaskLocalDataSource(clientDb),
        SyncClient(),
        MemoryTokenStore(),
        DeviceRepositoryImpl(DeviceLocalDataSource(clientDb)),
        FixedIdentityStore(await _prefs()),
      ),
      ManifestBuilder(clientDb),
      incomingDir,
      networkGate: () async => false,
    );

    await expectLater(
      gatedSync.runPending(),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', '当前条件不允许传输漫画文件'),
      ),
    );
  });

  test('僵尸 running 任务：resumeAll / runPending 回收为 pending 并完成', () async {
    await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'comic-x',
    );
    // 模拟 App 被杀：库里任务停在 running，但本进程并不在跑
    final taskStore = TransferTaskLocalDataSource(clientDb);
    for (final task in await taskStore.getAll()) {
      await taskStore.update(task.copyWith(state: SyncTaskState.running));
    }
    expect(
      (await taskStore.getAll()).every((t) => t.state == SyncTaskState.running),
      isTrue,
    );

    final (succeeded, failed) = await fileSync.resumeAll();
    expect(succeeded, 3);
    expect(failed, 0);
    expect(
      (await taskStore.getAll()).every(
        (t) => t.state == SyncTaskState.completed,
      ),
      isTrue,
    );
  });
}

Future<LocalStorage> _prefs() async =>
    LocalStorage(await SharedPreferences.getInstance());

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

/// 固定身份的 IdentityStore
class FixedIdentityStore extends DeviceIdentityStore {
  FixedIdentityStore(super.storage);

  @override
  Future<DeviceIdentity> load() async => DeviceIdentity(
    deviceId: 'client-device',
    name: 'client',
    platform: DevicePlatform.linux,
  );
}
