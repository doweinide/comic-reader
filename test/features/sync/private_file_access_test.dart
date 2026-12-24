import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/files/data/local/keys/privacy_storage_keys.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/connectivity/domain/device_connectivity.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/data/local/private_transfer_registry.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_sink_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/transfer/data/file_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_task_local_data_source.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';

import 'privacy_sync_test.dart' show FixedIdentityStore, MemoryTokenStore;

/// Real shelf routes and Dio request encoding, without requiring a TCP port.
void main() {
  late AppDatabase serverDb;
  late AppDatabase clientDb;
  late Directory temp;
  late LocalStorage storage;
  late Router router;
  late SyncClient client;
  late _ShelfAdapter adapter;
  late MemoryTokenStore tokens;
  late FixedIdentityStore identity;
  late DeviceRepositoryImpl devices;
  late TransferServiceImpl transfer;
  late FileSyncServiceImpl fileSync;
  late TransferTaskLocalDataSource tasks;
  late String privateRef;
  late String publicRef;
  late int publicComicId;
  late int privateComicId;
  late SyncEventLocalDataSource serverEvents;
  late _GatedHashBuilder manifestBuilder;
  var allowNetwork = true;
  var throwNetwork = false;
  const password = 'private-file-password';
  const privateBytes = [9, 8, 7, 6, 5, 4, 3, 2];
  const publicBytes = [1, 2, 3, 4];
  const peer = Device(
    deviceId: 'server',
    name: 'server',
    platform: DevicePlatform.linux,
    address: 'in-process:80',
    pairStatus: PairStatus.paired,
  );

  setUp(() async {
    allowNetwork = true;
    throwNetwork = false;
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
    await PrivacyPasswordStore(storage).setPassword(password);
    temp = await Directory.systemTemp.createTemp('private_file_access');
    serverDb = AppDatabase.forTesting(NativeDatabase.memory());
    clientDb = AppDatabase.forTesting(NativeDatabase.memory());

    Future<(int, String)> addSource(
      String name,
      bool isPrivate,
      List<int> bytes,
    ) async {
      final dir = await Directory('${temp.path}/$name').create();
      await File('${dir.path}/1.jpg').writeAsBytes(bytes);
      final comic = await serverDb
          .into(serverDb.comics)
          .insertReturning(
            ComicsCompanion.insert(
              title: name,
              sortKey: name,
              sourcePath: dir.path,
              isPrivate: Value(isPrivate),
            ),
          );
      final chapter = await serverDb
          .into(serverDb.chapters)
          .insertReturning(
            ChaptersCompanion.insert(
              comicId: comic.id,
              title: 'chapter',
              sortKey: '001',
              path: dir.path,
              pageCount: const Value(1),
            ),
          );
      return (comic.id, ManifestBuilder.encodeFileRef(chapter.id, '1.jpg'));
    }

    final private = await addSource('private', true, privateBytes);
    privateComicId = private.$1;
    privateRef = private.$2;
    final public = await addSource('public', false, publicBytes);
    publicComicId = public.$1;
    publicRef = public.$2;
    tokens = MemoryTokenStore();
    await tokens.write('self', 'token');
    await tokens.write('server', 'token');
    identity = FixedIdentityStore(storage);
    serverEvents = SyncEventLocalDataSource(serverDb);
    manifestBuilder = _GatedHashBuilder(serverDb);
    router = Router();
    SyncRoutes(
      db: serverDb,
      eventStore: serverEvents,
      tokenStore: tokens,
      syncService: MetadataSyncServiceImpl(
        serverDb,
        serverEvents,
        tokens,
        DeviceRepositoryImpl(DeviceLocalDataSource(serverDb)),
        identity,
        SyncClient(),
      ),
      manifestBuilder: manifestBuilder,
      incomingDir: Directory('${temp.path}/uploads'),
      localStorage: storage,
      networkGate: () async {
        if (throwNetwork) throw StateError('unknown network');
        return allowNetwork;
      },
    ).mount(router);
    final dio = Dio(BaseOptions(validateStatus: (_) => true));
    adapter = _ShelfAdapter(router.call);
    dio.httpClientAdapter = adapter;
    client = SyncClient(dio: dio);
    devices = DeviceRepositoryImpl(DeviceLocalDataSource(clientDb));
    await devices.upsertDevice(peer);
    tasks = TransferTaskLocalDataSource(clientDb);
    transfer = TransferServiceImpl(
      tasks,
      client,
      tokens,
      devices,
      identity,
      maxRetries: 0,
    );
    fileSync = FileSyncServiceImpl(
      clientDb,
      client,
      tokens,
      devices,
      identity,
      tasks,
      transfer,
      ManifestBuilder(clientDb),
      Directory('${temp.path}/downloads'),
    );
  });

  tearDown(() async {
    await serverDb.close();
    await clientDb.close();
    await temp.delete(recursive: true);
  });

  void useConnectivity(DeviceConnectivity connectivity) {
    transfer = TransferServiceImpl(
      tasks,
      client,
      tokens,
      devices,
      identity,
      maxRetries: 0,
      connectivity: connectivity,
    );
    fileSync = FileSyncServiceImpl(
      clientDb,
      client,
      tokens,
      devices,
      identity,
      tasks,
      transfer,
      ManifestBuilder(clientDb),
      Directory('${temp.path}/downloads'),
      connectivity: connectivity,
    );
  }

  Future<SyncTask> publicTransferTask(String id) async {
    final task = SyncTask(
      id: id,
      deviceId: peer.deviceId,
      type: SyncTaskType.fileTransfer,
      comicSyncKey: 'public',
      remoteRef: publicRef,
      fileName: '1.jpg',
      targetPath: '${temp.path}/$id.jpg',
      totalBytes: publicBytes.length,
    );
    await tasks.insert(task);
    return task;
  }

  Future<int> planPublic() => fileSync.planSync(
    peer: peer,
    strategy: FileSyncStrategy.wholeComic,
    comicSyncKey: 'public',
  );

  test('规划和传输等待超过800ms的地址验证，所有请求只使用确认后的地址', () async {
    final verified = Completer<String?>();
    final connectivity = _ControlledConnectivity(() => verified.future);
    useConnectivity(connectivity);
    final task = await publicTransferTask('slow-verified');
    final planning = planPublic();
    final downloading = transfer.transfer(task).drain<void>();
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(connectivity.resolveCalls, 2);
    expect(adapter.requestCount, 0);
    verified.complete('verified:80');
    expect(await planning, 1);
    await downloading;
    expect(adapter.requestUris, isNotEmpty);
    expect(adapter.requestUris.every((uri) => uri.host == 'verified'), isTrue);
    expect(await File(task.targetPath).readAsBytes(), publicBytes);
    expect((await tasks.getById(task.id))!.state, SyncTaskState.completed);
  });

  test('地址验证失败返回null时，规划和传输不向仓库旧地址发送请求', () async {
    useConnectivity(_ControlledConnectivity(() async => null));
    final task = await publicTransferTask('unreachable');
    await expectLater(planPublic(), throwsStateError);
    await expectLater(transfer.transfer(task).drain<void>(), throwsStateError);
    expect(adapter.requestCount, 0);
    expect((await tasks.getById(task.id))!.state, SyncTaskState.paused);
    expect(await File(task.targetPath).exists(), isFalse);
  });

  test('地址身份校验异常时，规划和传输不绕过确认继续请求', () async {
    useConnectivity(
      _ControlledConnectivity(() async {
        throw StateError('地址对应其他设备');
      }),
    );
    final task = await publicTransferTask('identity-mismatch');
    await expectLater(planPublic(), throwsStateError);
    await expectLater(transfer.transfer(task).drain<void>(), throwsStateError);
    expect(adapter.requestCount, 0);
    expect((await tasks.getById(task.id))!.state, SyncTaskState.failed);
  });

  test('没有连通性记录时，规划和传输先用持久地址探测再使用新确认地址', () async {
    final connectivity = _ControlledConnectivity(
      () async => 'verified:80',
      known: false,
    );
    useConnectivity(connectivity);
    final task = await publicTransferTask('restored-candidate');
    expect(await planPublic(), 1);
    await transfer.transfer(task).drain<void>();
    expect(connectivity.resolveCalls, 0);
    expect(connectivity.probeCandidates, [peer.address, peer.address]);
    expect(adapter.requestUris, isNotEmpty);
    expect(adapter.requestUris.every((uri) => uri.host == 'verified'), isTrue);
    expect(await File(task.targetPath).readAsBytes(), publicBytes);
  });

  Future<shelf.Response> request(
    String path, {
    String? privacyPassword,
    String method = 'GET',
    Map<String, String> headers = const {},
    List<int>? body,
  }) => router.call(
    shelf.Request(
      method,
      Uri.parse('http://in-process$path'),
      headers: {
        'authorization': 'Bearer token',
        'x-device-id': 'self',
        'x-privacy-password': ?privacyPassword,
        ...headers,
      },
      body: body,
    ),
  );

  const proofId = '69d002b2-cfcc-44b9-aa7b-e988c13725bf';
  Future<shelf.Response> proofRequest(
    String path, {
    bool poll = false,
    String? privacyPassword,
    String device = 'self',
  }) {
    final uri = Uri.parse(path);
    return request(
      uri
          .replace(
            queryParameters: {
              ...uri.queryParameters,
              'operation': proofId,
              if (poll) 'poll': '1',
            },
          )
          .toString(),
      headers: {'x-sync-archive-proof': '1', 'x-device-id': device},
      privacyPassword: privacyPassword,
    ).timeout(const Duration(seconds: 3));
  }

  Future<shelf.Response> finishProof(
    String path, {
    String? privacyPassword,
  }) async {
    final deadline = Stopwatch()..start();
    while (deadline.elapsed < const Duration(seconds: 3)) {
      final response = await proofRequest(
        path,
        poll: true,
        privacyPassword: privacyPassword,
      );
      if (response.statusCode != 202) return response;
      await response.read().drain<void>();
    }
    throw TimeoutException('文件校验已释放，轮询仍未结束');
  }

  Future<void> addArchiveCopy(String folder) async {
    final directory = await Directory('${temp.path}/$folder').create();
    final file = await File(
      '${directory.path}/archive.cbz',
    ).writeAsBytes(publicBytes);
    final comic = await serverDb
        .into(serverDb.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Archive',
            sortKey: 'archive',
            sourcePath: file.path,
          ),
        );
    await serverDb
        .into(serverDb.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comic,
            title: 'Archive',
            sortKey: '0',
            path: file.path,
            pageCount: const Value(1),
            fileSize: Value(publicBytes.length),
          ),
        );
  }

  test('快速读取普通漫画的清单直接返回 200', () async {
    final response = await proofRequest('/sync/manifest?comic=public');
    expect(response.statusCode, 200);
    final manifest = jsonDecode(await response.readAsString()) as Map;
    expect(manifest['syncKey'], 'public');
  });

  for (final path in ['/sync/library', '/sync/manifest?comic=archive.cbz']) {
    test('$path 在同名压缩包慢校验期间快回 202，开始与轮询共用一次核对', () async {
      await addArchiveCopy('one');
      await addArchiveCopy('two');
      final gate = manifestBuilder.pauseHashes();
      final starting = proofRequest(path);
      await manifestBuilder.hashStarted.future.timeout(
        const Duration(seconds: 3),
      );
      try {
        for (final response in [
          await starting,
          await proofRequest(path),
          await proofRequest(path, poll: true),
        ]) {
          expect(response.statusCode, 202);
          final pending = jsonDecode(await response.readAsString()) as Map;
          expect(pending['state'], 'planning');
          expect(pending['operation'], proofId);
        }
        final otherPeer = await proofRequest(
          path,
          poll: true,
          device: 'server',
        );
        expect(otherPeer.statusCode, 410);
        expect(manifestBuilder.reads, hasLength(1));
      } finally {
        gate.complete();
      }
      final response = await finishProof(path);
      expect(response.statusCode, 200);
      final result = jsonDecode(await response.readAsString()) as Map;
      if (path == '/sync/library') {
        final archive = (result['comics'] as List).singleWhere(
          (item) => item['syncKey'] == 'archive.cbz',
        );
        expect(archive['chapterCount'], 1);
        expect(archive['ambiguous'], isNot(true));
      } else {
        expect(result['syncKey'], 'archive.cbz');
        final chapter = (result['chapters'] as List).single;
        expect((chapter['files'] as List).single['name'], 'archive.cbz');
      }
      expect(
        manifestBuilder.reads,
        unorderedEquals([
          '${temp.path}/one/archive.cbz',
          '${temp.path}/two/archive.cbz',
        ]),
      );
    });
  }

  test('私密书库的回执拒绝公开范围或未带隐私密码的轮询', () async {
    await addArchiveCopy('one');
    await addArchiveCopy('two');
    final gate = manifestBuilder.pauseHashes();
    const path = '/sync/library?scope=privacy';
    try {
      expect(
        (await proofRequest(path, privacyPassword: password)).statusCode,
        202,
      );
      expect((await proofRequest(path, poll: true)).statusCode, 403);
      final public = await proofRequest('/sync/library', poll: true);
      expect(public.statusCode, 409);
      expect(
        jsonDecode(await public.readAsString()),
        isNot(contains('comics')),
      );
    } finally {
      gate.complete();
    }
    final response = await finishProof(path, privacyPassword: password);
    expect(response.statusCode, 200);
    final comics = jsonDecode(await response.readAsString())['comics'] as List;
    expect(comics.map((item) => item['syncKey']), contains('private'));
  });

  test('私密变更发生在 Hash 完成与领取回执之间时，公共轮询拿不到摘要', () async {
    final path = '/file/hash?ref=$publicRef';
    final gate = manifestBuilder.pauseHashes();
    try {
      final response = await proofRequest(path);
      expect(response.statusCode, 202);
      await manifestBuilder.hashStarted.future.timeout(
        const Duration(seconds: 3),
      );
    } finally {
      gate.complete();
    }
    await manifestBuilder.hashFinished.future.timeout(
      const Duration(seconds: 3),
    );
    await (serverDb.update(serverDb.comics)
          ..where((row) => row.id.equals(publicComicId)))
        .write(const ComicsCompanion(isPrivate: Value(true)));
    for (final invalid in <String?>[null, 'wrong']) {
      final denied = await proofRequest(
        path,
        poll: true,
        privacyPassword: invalid,
      );
      expect(denied.statusCode, 403);
      expect(jsonDecode(await denied.readAsString()), isNot(contains('hash')));
    }
    final authorized = await proofRequest(
      path,
      poll: true,
      privacyPassword: password,
    );
    expect(authorized.statusCode, 200);
    expect(
      jsonDecode(await authorized.readAsString())['hash'],
      sha256.convert(publicBytes).toString(),
    );
    expect(manifestBuilder.reads, hasLength(1));
  });

  test('私有下载和 Hash：缺密码/错密码拒绝，正确密码支持 Range', () async {
    for (final endpoint in ['download', 'hash']) {
      for (final invalid in <String?>[null, 'wrong']) {
        final response = await request(
          '/file/$endpoint?ref=$privateRef',
          privacyPassword: invalid,
        );
        expect(response.statusCode, 403);
        await response.read().drain<void>();
      }
    }
    final download = await client.downloadStream(
      address: peer.address!,
      token: 'token',
      selfDeviceId: 'self',
      ref: privateRef,
      start: 3,
      privacyPassword: password,
    );
    expect(download.statusCode, 206);
    expect(download.totalSize, privateBytes.length);
    final received = await download.bytes.expand((chunk) => chunk).toList();
    expect(received, privateBytes.sublist(3));
    expect(
      await client.fetchFileHash(
        address: peer.address!,
        token: 'token',
        selfDeviceId: 'self',
        ref: privateRef,
        privacyPassword: password,
      ),
      sha256.convert(privateBytes).toString(),
    );
  });

  test('公共 ref 缓存后改为私有，每次请求重新检查归属', () async {
    final first = await request('/file/download?ref=$publicRef');
    expect(first.statusCode, 200);
    expect(await first.read().expand((chunk) => chunk).toList(), publicBytes);
    await (serverDb.update(serverDb.comics)
          ..where((t) => t.id.equals(publicComicId)))
        .write(const ComicsCompanion(isPrivate: Value(true)));
    final second = await request('/file/download?ref=$publicRef');
    expect(second.statusCode, 403);
    final hash = await request('/file/hash?ref=$publicRef');
    expect(hash.statusCode, 403);
  });

  test('本机未设置隐私密码时拒绝私有文件；公共文件与非法 ref 正确响应', () async {
    await storage.remove(PrivacyStorageKeys.privacyPasswordHash);
    final private = await request(
      '/file/download?ref=$privateRef',
      privacyPassword: password,
    );
    expect(private.statusCode, 403);
    final public = await request('/file/download?ref=$publicRef');
    expect(public.statusCode, 200);
    await public.read().drain<void>();
    expect((await request('/file/hash?ref=invalid')).statusCode, 404);
  });

  test('私有目标上传与续传偏移查询受相同密码保护', () async {
    const query = 'comic=private&chapter=001&file=1.jpg';
    for (final endpoint in ['offset', 'upload']) {
      final response = await request(
        endpoint == 'offset'
            ? '/file/upload/offset?$query'
            : '/file/upload?$query&total=4',
        method: endpoint == 'offset' ? 'GET' : 'POST',
        headers: {'x-offset': '0'},
        body: endpoint == 'offset' ? null : publicBytes,
      );
      expect(response.statusCode, 403);
    }
    expect(await Directory('${temp.path}/uploads').exists(), isFalse);
    await client.uploadStream(
      address: peer.address!,
      token: 'token',
      selfDeviceId: 'self',
      comicSyncKey: 'private',
      chapterSortKey: '001',
      fileName: '1.jpg',
      privacyPassword: password,
      offset: 0,
      totalSize: publicBytes.length,
      body: Stream.value(publicBytes),
    );
    final offset = await client.fetchUploadOffset(
      address: peer.address!,
      token: 'token',
      selfDeviceId: 'self',
      comicSyncKey: 'private',
      chapterSortKey: '001',
      fileName: '1.jpg',
      privacyPassword: password,
    );
    expect(offset.completed, isTrue);
    expect(offset.offset, publicBytes.length);
  });

  test('文件端点保留配对鉴权，隐私密码不能替代设备令牌', () async {
    for (final endpoint in ['hash', 'download']) {
      final uri = Uri.parse('http://in-process/file/$endpoint?ref=$privateRef');
      final noAuth = await router.call(
        shelf.Request('GET', uri, headers: {'x-privacy-password': password}),
      );
      expect(noAuth.statusCode, 401);
      final wrongToken = await router.call(
        shelf.Request(
          'GET',
          uri,
          headers: {
            'authorization': 'Bearer incorrect',
            'x-device-id': 'self',
            'x-privacy-password': password,
          },
        ),
      );
      expect(wrongToken.statusCode, 403);
    }
  });

  test('服务端网络门禁拒绝文件/Hash/上传偏移但允许元数据，检测异常仍拒绝', () async {
    allowNetwork = false;
    for (final detectionThrows in [false, true]) {
      throwNetwork = detectionThrows;
      for (final endpoint in ['download', 'hash']) {
        expect(
          (await request('/file/$endpoint?ref=$publicRef')).statusCode,
          503,
        );
      }
      const identity = 'comic=public&chapter=001&file=1.jpg';
      expect((await request('/file/upload/offset?$identity')).statusCode, 503);
      expect(
        (await request(
          '/file/upload?$identity&total=4',
          method: 'POST',
          headers: {'x-offset': '0'},
          body: publicBytes,
        )).statusCode,
        503,
      );
      expect((await request('/sync/library')).statusCode, 200);
    }
    expect(await Directory('${temp.path}/uploads').exists(), isFalse);
  });

  test('传输先拒绝，重新授权后续传与 Hash 校验贯通，密码不写任务', () async {
    final path = '${temp.path}/received.jpg';
    final task = SyncTask(
      id: 'private-task',
      deviceId: peer.deviceId,
      type: SyncTaskType.fileTransfer,
      comicSyncKey: 'private',
      remoteRef: privateRef,
      fileName: '1.jpg',
      targetPath: path,
      totalBytes: privateBytes.length,
    );
    await tasks.insert(task);
    await expectLater(
      transfer.transfer(task).drain<void>(),
      throwsA(isA<SyncHttpException>()),
    );
    expect((await tasks.getById(task.id))!.state, SyncTaskState.failed);
    await File('$path.part').writeAsBytes(privateBytes.sublist(0, 3));
    await fileSync.verifyPrivacyPassword(peer, password);
    await transfer.resume(task.id);
    expect((await tasks.getById(task.id))!.state, SyncTaskState.pending);
    await transfer.transfer(task).drain<void>();
    expect(await File(path).readAsBytes(), privateBytes);
    expect((await tasks.getById(task.id))!.state, SyncTaskState.completed);
    final rows = await clientDb.select(clientDb.transferTasks).get();
    expect(
      jsonEncode(rows.map((row) => row.toJson()).toList()),
      isNot(contains(password)),
    );
  });

  test(
    'an unrelated private authorization cannot expose a public task moved into privacy',
    () async {
      await fileSync.verifyPrivacyPassword(peer, password);
      expect(
        await fileSync.planSync(
          peer: peer,
          strategy: FileSyncStrategy.wholeComic,
          comicSyncKey: 'public',
        ),
        1,
      );
      await (serverDb.update(serverDb.comics)
            ..where((c) => c.id.equals(publicComicId)))
          .write(const ComicsCompanion(isPrivate: Value(true)));
      expect(await fileSync.runPending(), (0, 1));
      expect(await clientDb.comicDao.getAll(), isEmpty);
      expect((await tasks.getAll()).single.state, SyncTaskState.failed);
    },
  );

  test('显式私有整本规划到入库保留隐私标记，默认来源列表仍隐藏', () async {
    final count = await fileSync.planSync(
      peer: peer,
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'private',
      privacyPassword: password,
    );
    expect(count, 1);
    expect(
      await PrivateTransferRegistry(clientDb).isPrivate('private'),
      isTrue,
    );
    expect(await fileSync.runPending(), (1, 0));
    final comics = await clientDb.comicDao.getAll();
    expect(comics.single.isPrivate, isTrue);
    final chapter = (await clientDb.chapterDao.getByComic(
      comics.single.id,
    )).single;
    expect(await File('${chapter.path}/1.jpg').readAsBytes(), privateBytes);
    final settings = await clientDb.select(clientDb.appSettings).get();
    expect(settings.any((row) => row.value.contains(password)), isFalse);
    final receiver = Router();
    final events = SyncEventLocalDataSource(clientDb);
    SyncRoutes(
      db: clientDb,
      eventStore: events,
      tokenStore: tokens,
      syncService: MetadataSyncServiceImpl(
        clientDb,
        events,
        tokens,
        devices,
        identity,
        client,
      ),
      manifestBuilder: ManifestBuilder(clientDb),
      incomingDir: Directory('${temp.path}/receiver-incoming'),
      localStorage: storage,
    ).mount(receiver);
    final visible = await receiver.call(
      shelf.Request(
        'GET',
        Uri.parse('http://receiver/sync/library'),
        headers: {'authorization': 'Bearer token', 'x-device-id': 'self'},
      ),
    );
    expect(
      (jsonDecode(await visible.readAsString()) as Map)['comics'],
      isEmpty,
    );
  });

  test('新传输实例不继承隐私密码，重启后需重新授权', () async {
    await fileSync.verifyPrivacyPassword(peer, password);
    final restarted = TransferServiceImpl(
      tasks,
      client,
      tokens,
      devices,
      identity,
      maxRetries: 0,
    );
    final task = SyncTask(
      id: 'restart-task',
      deviceId: peer.deviceId,
      type: SyncTaskType.fileTransfer,
      comicSyncKey: 'private',
      remoteRef: privateRef,
      fileName: '1.jpg',
      targetPath: '${temp.path}/restart.jpg',
      totalBytes: privateBytes.length,
    );
    await tasks.insert(task);
    await expectLater(
      restarted.transfer(task).drain<void>(),
      throwsA(isA<SyncHttpException>()),
    );
    expect((await tasks.getById(task.id))!.state, SyncTaskState.failed);
  });

  test('网络不允许或检测异常时下载/上传不发出任何请求', () async {
    for (final direction in TransferDirection.values) {
      for (final throws in [false, true]) {
        final gated = TransferServiceImpl(
          tasks,
          client,
          tokens,
          devices,
          identity,
          maxRetries: 0,
          networkGate: () async {
            if (throws) throw StateError('network unavailable');
            return false;
          },
        );
        final id = '${direction.name}-$throws';
        final target = '${temp.path}/$id.jpg';
        if (direction == TransferDirection.upload) {
          await File(target).writeAsBytes(publicBytes);
        }
        final task = SyncTask(
          id: id,
          deviceId: peer.deviceId,
          type: SyncTaskType.fileTransfer,
          direction: direction,
          comicSyncKey: 'public',
          chapterSortKey: '001',
          remoteRef: publicRef,
          fileName: '1.jpg',
          targetPath: target,
          totalBytes: publicBytes.length,
        );
        await tasks.insert(task);
        await expectLater(
          gated.transfer(task).drain<void>(),
          throwsA(isA<StateError>()),
        );
        expect((await tasks.getById(task.id))!.state, SyncTaskState.paused);
        expect(
          (await tasks.getById(task.id))!.error,
          SyncTask.waitingForConnection,
        );
      }
    }
    expect(adapter.requestCount, 0);
  });

  test('已领取的旧任务在开始前暂停/取消，不能被重新启动', () async {
    for (final state in [SyncTaskState.paused, SyncTaskState.canceled]) {
      final task = SyncTask(
        id: 'stale-${state.name}',
        deviceId: peer.deviceId,
        type: SyncTaskType.fileTransfer,
        comicSyncKey: 'public',
        remoteRef: publicRef,
        fileName: '1.jpg',
        targetPath: '${temp.path}/stale-${state.name}.jpg',
        totalBytes: publicBytes.length,
      );
      await tasks.insert(task.copyWith(state: state));
      await transfer.transfer(task).drain<void>();
      expect((await tasks.getById(task.id))!.state, state);
    }
    expect(adapter.requestCount, 0);
  });

  test('隐私来源记录跨数据库重开保留，其他设备公共来源不能降级', () async {
    final file = File('${temp.path}/privacy.sqlite');
    var db = AppDatabase.forTesting(NativeDatabase(file));
    await PrivateTransferRegistry(db).markPrivate('peer-a', 'comic-1');
    await db.close();
    db = AppDatabase.forTesting(NativeDatabase(file));
    try {
      final registry = PrivateTransferRegistry(db);
      expect(await registry.isPrivate('comic-1'), isTrue);
      expect(await registry.isPrivate('comic-2'), isFalse);
      await registry.markPrivate('peer-b', 'comic-1');
      expect(await registry.isPrivate('comic-1'), isTrue);
    } finally {
      await db.close();
    }
  });

  test('私有书进度/清除/收藏/标签与合集关系不产生广播事件', () async {
    final sink = SyncEventSinkImpl(serverDb, serverEvents, identity);
    try {
      await sink.recordProgress(
        comicId: privateComicId,
        page: 3,
        scrollOffset: 0,
      );
      await sink.recordProgressCleared(comicId: privateComicId);
      await sink.recordFavorite(comicId: privateComicId, favorite: true);
      await sink.recordComicTag(
        comicId: privateComicId,
        tagName: 'private-tag',
        assigned: true,
      );
      await sink.recordCollectionComic(
        comicId: privateComicId,
        collectionName: 'private-collection',
        member: true,
      );
      expect(await serverEvents.countAll(), 0);
      await sink.recordFavorite(comicId: publicComicId, favorite: true);
      expect(await serverEvents.countAll(), 1);
    } finally {
      await sink.dispose();
    }
  });

  SyncEvent event(
    String id,
    String comicKey, {
    String type = 'favorite',
    Map<String, dynamic>? payload,
    int order = 0,
  }) => SyncEvent(
    eventId: id,
    deviceId: 'origin',
    entityType: type,
    entityId: switch (type) {
      'comic_tag' => '$comicKey\x1Ftag',
      'collection_comic' => 'collection\x1F$comicKey',
      _ => comicKey,
    },
    operation: SyncOperation.update,
    timestamp: DateTime.utc(2026, 1, 1).add(Duration(seconds: order)),
    payload: payload ?? {'favorite': true},
  );

  test('历史私有与未知书事件不会被 Pull 拉走，隐藏事件不阻塞公共分页', () async {
    var index = 0;
    for (final type in [
      'favorite',
      'reading_progress',
      'comic_tag',
      'collection_comic',
    ]) {
      await serverEvents.insertEvent(
        event('private-${index++}', 'private', type: type, order: index),
      );
    }
    await serverEvents.insertEvent(
      event('unknown', 'removed-private', order: 8),
    );
    await serverEvents.insertEvent(event('public', 'public', order: 9));
    final visible = await client.pullEvents(
      address: peer.address!,
      token: 'token',
      selfDeviceId: 'self',
      limit: 1,
    );
    expect(visible.map((item) => item.eventId), ['public']);
    expect((await serverEvents.eventsSince(null)).length, 6);
    await (serverDb.update(serverDb.comics)
          ..where((t) => t.id.equals(publicComicId)))
        .write(const ComicsCompanion(isPrivate: Value(true)));
    expect(
      await client.pullEvents(
        address: peer.address!,
        token: 'token',
        selfDeviceId: 'self',
      ),
      isEmpty,
    );
    await serverDb.comicDao.remove(publicComicId);
    expect((await serverEvents.shareableEventPage()).events, isEmpty);
  });

  test('显式 Push 与自动同步过滤历史私有事件，公共收藏正常应用', () async {
    for (final private in [true, false]) {
      final name = private ? 'private' : 'public';
      await clientDb
          .into(clientDb.comics)
          .insert(
            ComicsCompanion.insert(
              title: name,
              sortKey: name,
              sourcePath: '/client/$name',
              isPrivate: Value(private),
            ),
          );
    }
    final store = SyncEventLocalDataSource(clientDb);
    final service = MetadataSyncServiceImpl(
      clientDb,
      store,
      tokens,
      devices,
      identity,
      client,
    );
    try {
      await service.pushEvents(peer.deviceId, [
        event('direct-private', 'private'),
        event('direct-public', 'public'),
      ]);
      expect(await serverEvents.exists('direct-private'), isFalse);
      expect(await serverEvents.exists('direct-public'), isTrue);
      await store.insertEvent(event('queued-private', 'private', order: 1));
      await store.insertEvent(event('queued-public', 'public', order: 2));
      await service.syncWithDevice(peer.deviceId);
      expect(await serverEvents.exists('queued-private'), isFalse);
      expect(await serverEvents.exists('queued-public'), isTrue);
      expect(
        (await serverDb.comicDao.getById(privateComicId))!.favorite,
        isFalse,
      );
      expect(
        (await serverDb.comicDao.getById(publicComicId))!.favorite,
        isTrue,
      );
      expect(await store.exists('queued-private'), isTrue);
    } finally {
      await service.dispose();
    }
  });

  test('普通配对元数据 Push 不能修改本机私有书收藏', () async {
    await client.pushEvents(
      address: peer.address!,
      token: 'token',
      selfDeviceId: 'self',
      events: [event('untrusted-private', 'private')],
    );
    expect(
      (await serverDb.comicDao.getById(privateComicId))!.favorite,
      isFalse,
    );
    expect(await serverEvents.exists('untrusted-private'), isFalse);
  });

  test('本机尚无漫画文件时暂存公开来源的阅读进度', () async {
    final readAt = DateTime.utc(2026, 1, 1, 0, 0, 0, 670);
    final sourceProgress = SyncEvent(
      eventId: 'server-public-progress',
      deviceId: peer.deviceId,
      entityType: 'reading_progress',
      entityId: 'public',
      operation: SyncOperation.update,
      timestamp: readAt,
      payload: const {'chapterSortKey': '001', 'page': 0, 'pageFraction': 0.45},
    );
    await serverEvents.insertEvent(sourceProgress);
    final store = SyncEventLocalDataSource(clientDb);
    final service = MetadataSyncServiceImpl(
      clientDb,
      store,
      tokens,
      devices,
      identity,
      client,
    );
    try {
      expect(await clientDb.comicDao.getAll(), isEmpty);
      expect(await service.mergeWithDevices([peer.deviceId]), isEmpty);
      final received = await serverEvents.eventsSince(null);
      final placement = received.singleWhere(
        (event) => event.entityType == 'privacy_placement',
      );
      expect(placement.entityId, startsWith('book:'));
      expect(placement.payload['private'], isTrue);
      final progress = (await store.eventsSince(
        null,
      )).singleWhere((event) => event.entityType == 'reading_progress');
      expect(progress.entityId, 'public');
      expect(progress.deviceId, peer.deviceId);
      expect(progress.eventId, sourceProgress.eventId);
      expect(progress.changedAt, readAt);
      expect(progress.payload['pageFraction'], 0.45);
    } finally {
      await service.dispose();
    }
  });
}

class _GatedHashBuilder extends ManifestBuilder {
  _GatedHashBuilder(super.db);

  final reads = <String>[];
  final hashStarted = Completer<void>();
  final hashFinished = Completer<void>();
  Completer<void>? _gate;

  Completer<void> pauseHashes() => _gate = Completer<void>();

  @override
  Future<String> hashPath(String path) => _read(path, super.hashPath);

  @override
  Future<ContentSampleHash> sampleHashPath(String path) =>
      _read(path, super.sampleHashPath);

  Future<T> _read<T>(String path, Future<T> Function(String) read) async {
    final gate = _gate;
    if (gate == null) return read(path);
    reads.add(path);
    if (!hashStarted.isCompleted) hashStarted.complete();
    await gate.future;
    final hash = await read(path);
    if (!hashFinished.isCompleted) hashFinished.complete();
    return hash;
  }
}

class _ShelfAdapter implements HttpClientAdapter {
  _ShelfAdapter(this.handler);

  final shelf.Handler handler;
  int requestCount = 0;
  final List<Uri> requestUris = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    requestUris.add(options.uri);
    final response = await handler(
      shelf.Request(
        options.method,
        options.uri,
        headers: options.headers.map((key, value) => MapEntry(key, '$value')),
        body: requestStream,
      ),
    );
    return ResponseBody(
      response.read().map(Uint8List.fromList),
      response.statusCode,
      headers: response.headers.map((key, value) => MapEntry(key, [value])),
    );
  }

  @override
  void close({bool force = false}) {}
}

class _ControlledConnectivity implements DeviceConnectivity {
  _ControlledConnectivity(this.resolve, {this.known = true});
  final Future<String?> Function() resolve;
  final bool known;
  int resolveCalls = 0;
  final List<String?> probeCandidates = [];

  @override
  DeviceReachability? of(String deviceId) => known
      ? DeviceReachability(deviceId: deviceId, status: Reachability.stale)
      : null;
  @override
  Future<String?> resolveAddress(String deviceId) {
    resolveCalls++;
    return resolve();
  }

  @override
  Future<String?> probe(String deviceId, {String? candidateAddress}) {
    probeCandidates.add(candidateAddress);
    return resolve();
  }

  @override
  Stream<Map<String, DeviceReachability>> watchAll() => const Stream.empty();
  @override
  Set<String> get onlineIds => {};
  @override
  void noteCandidate(String deviceId, String address) {}
  @override
  void noteCandidateLost(String deviceId) {}
  @override
  void confirmReachable(String deviceId, String address) {}
  @override
  Future<void> dispose() async {}
}
