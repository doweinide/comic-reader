import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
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
import 'package:flutter_starter/features/sync/transfer/data/transfer_service_impl.dart';
import 'package:flutter_starter/features/sync/identity/domain/token_store.dart';
import 'package:flutter_starter/features/sync/transfer/domain/transfer_service.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/core/utils/uuid.dart';

/// 传输端到端测试：真实 shelf HTTP + 流式传输 / 断点续传
void main() {
  late AppDatabase db;
  late TransferTaskLocalDataSource taskStore;
  late PairingServerImpl server;
  late TransferServiceImpl transfer;
  late Directory tempDir;
  late File sourceFile;
  late String remoteRef;
  late DeviceRepositoryImpl deviceRepository;
  late SyncTokenStore tokenStore;
  late DeviceIdentityStore identityStore;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = LocalStorage(prefs);

    tempDir = await Directory.systemTemp.createTemp('sync_transfer_test');

    // 服务端：漫画 + 文件夹章节（1 张"图片"，300KB 随机内容）
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Test Comic',
            sortKey: 'test comic',
            sourcePath: '/srv/test-comic',
          ),
        );
    final chapterDir = Directory('${tempDir.path}/chapter-001')..createSync();
    sourceFile = File('${chapterDir.path}/001.jpg');
    final rng = Random(42);
    sourceFile.writeAsBytesSync(
      List<int>.generate(300 * 1024, (_) => rng.nextInt(256)),
    );
    final chapterRow = await db
        .into(db.chapters)
        .insertReturning(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '001',
            path: chapterDir.path,
            sortKey: '001',
            pageCount: const Value(1),
            fileSize: Value(sourceFile.lengthSync()),
          ),
        );
    remoteRef = ManifestBuilder.encodeFileRef(chapterRow.id, '001.jpg');

    // 令牌 / 设备（客户端视角的"对端"）
    // 双向令牌：客户端调用（x-device-id=peer-device）+ 服务端校验请求方（x-device-id=client-device）
    tokenStore = MemoryTokenStore();
    await tokenStore.write('peer-device', 'token-123');
    await tokenStore.write('client-device', 'token-123');
    deviceRepository = DeviceRepositoryImpl(DeviceLocalDataSource(db));
    await deviceRepository.upsertDevice(
      Device(
        deviceId: 'peer-device',
        name: 'peer',
        platform: DevicePlatform.linux,
        address: 'unused',
        pairStatus: PairStatus.paired,
      ),
    );

    identityStore = FixedIdentityStore(storage);
    final eventStore = SyncEventLocalDataSource(db);
    final syncService = MetadataSyncServiceImpl(
      db,
      eventStore,
      tokenStore,
      deviceRepository,
      identityStore,
      SyncClient(),
    );

    // HTTP 服务（真实端口）
    final routes = SyncRoutes(
      db: db,
      eventStore: eventStore,
      tokenStore: tokenStore,
      syncService: syncService,
      manifestBuilder: ManifestBuilder(db),
      incomingDir: Directory('${tempDir.path}/incoming'),
      localStorage: storage,
    );
    server = PairingServerImpl(mounts: [routes.mount]);
    await server.start();

    // 客户端地址指向本机服务
    await deviceRepository.upsertDevice(
      Device(
        deviceId: 'peer-device',
        name: 'peer',
        platform: DevicePlatform.linux,
        address: '127.0.0.1:${server.port}',
        pairStatus: PairStatus.paired,
      ),
    );

    taskStore = TransferTaskLocalDataSource(db);
    transfer = TransferServiceImpl(
      taskStore,
      SyncClient(),
      tokenStore,
      deviceRepository,
      identityStore,
      ioBufferSize: 64 * 1024,
    );
  });

  tearDown(() async {
    await server.stop();
    await db.close();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  SyncTask newTask(
    String targetPath, {
    String? fileHash,
    TransferDirection direction = TransferDirection.download,
    String comicSyncKey = 'test-comic',
    String fileName = '001.jpg',
  }) => SyncTask(
    id: generateUuidV4(),
    deviceId: 'peer-device',
    type: SyncTaskType.fileTransfer,
    direction: direction,
    comicSyncKey: comicSyncKey,
    comicTitle: 'Test Comic',
    chapterSortKey: '001',
    chapterTitle: '001',
    remoteRef: direction == TransferDirection.download ? remoteRef : '',
    fileName: fileName,
    targetPath: targetPath,
    totalBytes: sourceFile.lengthSync(),
    fileHash: fileHash,
  );

  test('流式下载：完整传输 + 目标文件内容一致 + 任务完成', () async {
    final target = File('${tempDir.path}/downloaded.jpg');
    final task = newTask(target.path);
    await taskStore.insert(task);

    final progresses = <TransferProgress>[];
    await for (final progress in transfer.transfer(task)) {
      progresses.add(progress);
    }

    expect(target.existsSync(), isTrue);
    expect(
      sha256.convert(await target.readAsBytes()),
      sha256.convert(await sourceFile.readAsBytes()),
    );

    final stored = await taskStore.getById(task.id);
    expect(stored!.state, SyncTaskState.completed);
    expect(stored.transferredBytes, sourceFile.lengthSync());
    expect(progresses, isNotEmpty);
    expect(progresses.last.transferredBytes, sourceFile.lengthSync());
  });

  test('下载断点续传：已有 .part 从偏移继续，最终内容一致', () async {
    final target = File('${tempDir.path}/resumed.jpg');
    final task = newTask(target.path);
    await taskStore.insert(task);

    // 预置 .part：前 100KB（模拟上次传输中断）
    final partFile = File('${target.path}.part');
    final sourceBytes = await sourceFile.readAsBytes();
    await partFile.writeAsBytes(sourceBytes.sublist(0, 100 * 1024));

    await for (final _ in transfer.transfer(task)) {}

    expect(target.existsSync(), isTrue);
    expect(
      sha256.convert(await target.readAsBytes()),
      sha256.convert(sourceBytes),
    );
    // .part 已转正
    expect(partFile.existsSync(), isFalse);
    final stored = await taskStore.getById(task.id);
    expect(stored!.state, SyncTaskState.completed);
  });

  test('完整性校验：Hash 不匹配 → 删 .part + 任务失败', () async {
    final target = File('${tempDir.path}/corrupt.cbz');
    final task = newTask(
      target.path,
      fileName: 'corrupt.cbz',
      fileHash: sha256.convert([]).toString(),
    );
    await taskStore.insert(task);

    await expectLater(transfer.transfer(task).drain<void>(), throwsA(anything));

    expect(target.existsSync(), isFalse);
    expect(File('${target.path}.part').existsSync(), isFalse);
    final stored = await taskStore.getById(task.id);
    expect(stored!.state, SyncTaskState.failed);
    expect(stored.error, contains('校验失败'));
  });

  test('网络中断：对端不可达 → 重试超限后等待自动续传', () async {
    // 指向死端口
    final probe = await ServerSocket.bind('127.0.0.1', 0);
    final deadPort = probe.port;
    await probe.close();
    final (db2, taskStore2, transfer2, dbClose) = await _buildOfflineTransfer(
      deadPort,
    );

    final target = File('${tempDir.path}/offline.jpg');
    final task = newTask(target.path);
    await taskStore2.insert(task);

    await expectLater(
      transfer2.transfer(task).drain<void>(),
      throwsA(anything),
    );
    final stored = await taskStore2.getById(task.id);
    expect(stored!.state, SyncTaskState.paused);
    expect(stored.error, SyncTask.waitingForConnection);

    await dbClose();
  });

  test('取消：删除 .part 且任务转 canceled', () async {
    final target = File('${tempDir.path}/cancel.jpg');
    final task = newTask(target.path);
    await taskStore.insert(task);

    // 先取消（任务未运行 → 直接落库 + 清 .part）
    await transfer.cancel(task.id);
    final stored = await taskStore.getById(task.id);
    expect(stored!.state, SyncTaskState.canceled);
  });

  test('流式上传：单请求推送 + 远端落盘内容一致', () async {
    final localFile = File('${tempDir.path}/upload-src.jpg');
    final bytes = await sourceFile.readAsBytes();
    await localFile.writeAsBytes(bytes);

    final task = newTask(
      localFile.path,
      direction: TransferDirection.upload,
      comicSyncKey: 'up-comic',
      fileName: '001.jpg',
    );
    await taskStore.insert(task);

    await for (final _ in transfer.transfer(task)) {}

    final stored = await taskStore.getById(task.id);
    expect(stored!.state, SyncTaskState.completed);
    expect(stored.transferredBytes, bytes.length);

    final arrived = File('${tempDir.path}/incoming/up-comic/001/001.jpg');
    expect(arrived.existsSync(), isTrue);
    expect(sha256.convert(await arrived.readAsBytes()), sha256.convert(bytes));
  });

  test('上传断点续传：对端已有 .part 前缀则从偏移继续', () async {
    final localFile = File('${tempDir.path}/upload-resume-src.jpg');
    final bytes = await sourceFile.readAsBytes();
    await localFile.writeAsBytes(bytes);

    // 预置服务端 .part 前 80KB（模拟上次上传中断）
    final part = File('${tempDir.path}/incoming/up-resume/001/002.jpg.part');
    await part.parent.create(recursive: true);
    await part.writeAsBytes(bytes.sublist(0, 80 * 1024));

    final task = newTask(
      localFile.path,
      direction: TransferDirection.upload,
      comicSyncKey: 'up-resume',
      fileName: '002.jpg',
    );
    await taskStore.insert(task);

    await for (final _ in transfer.transfer(task)) {}

    final stored = await taskStore.getById(task.id);
    expect(stored!.state, SyncTaskState.completed);

    final arrived = File('${tempDir.path}/incoming/up-resume/001/002.jpg');
    expect(arrived.existsSync(), isTrue);
    expect(sha256.convert(await arrived.readAsBytes()), sha256.convert(bytes));
  });
}

/// 独立实例：指向不可达端口的传输栈
Future<
  (
    AppDatabase,
    TransferTaskLocalDataSource,
    TransferServiceImpl,
    Future<void> Function(),
  )
>
_buildOfflineTransfer(int deadPort) async {
  final prefs = await SharedPreferences.getInstance();
  final storage = LocalStorage(prefs);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final tokenStore = MemoryTokenStore();
  await tokenStore.write('peer-device', 'token-123');
  final deviceRepository = DeviceRepositoryImpl(DeviceLocalDataSource(db));
  await deviceRepository.upsertDevice(
    Device(
      deviceId: 'peer-device',
      name: 'peer',
      platform: DevicePlatform.linux,
      address: '127.0.0.1:$deadPort',
      pairStatus: PairStatus.paired,
    ),
  );
  final taskStore = TransferTaskLocalDataSource(db);
  final transfer = TransferServiceImpl(
    taskStore,
    SyncClient(),
    tokenStore,
    deviceRepository,
    FixedIdentityStore(storage),
    maxRetries: 1,
  );
  return (db, taskStore, transfer, db.close);
}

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
