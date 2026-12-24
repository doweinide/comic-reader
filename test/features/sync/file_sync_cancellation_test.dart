import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/manifest.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/transfer/data/file_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_task_local_data_source.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';

import 'file_sync_test.dart' show MemoryTokenStore, FixedIdentityStore;

const _peer = Device(
  deviceId: 'peer',
  name: 'Peer',
  platform: DevicePlatform.macOS,
  pairStatus: PairStatus.paired,
  address: 'peer:80',
);

class _WaitingAdapter implements HttpClientAdapter {
  final entered = Completer<void>();
  final cancelled = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final response = Completer<ResponseBody>();
    entered.complete();
    unawaited(
      cancelFuture?.then((_) {
        cancelled.complete();
        response.complete(ResponseBody.fromString('{"comics":[]}', 200));
      }),
    );
    return response.future;
  }

  @override
  void close({bool force = false}) {}
}

class _ManifestClient extends SyncClient {
  @override
  Future<ComicManifest> fetchManifest({
    required String address,
    required String token,
    required String selfDeviceId,
    required String comicSyncKey,
    String? privacyPassword,
  }) async => ComicManifest(
    syncKey: comicSyncKey,
    title: comicSyncKey,
    chapters: const [
      ChapterManifestEntry(
        sortKey: '001',
        title: '001',
        isDirectory: true,
        files: [
          FileManifestEntry(
            name: '001.jpg',
            size: 20,
            modifiedAtMs: 0,
            ref: 'one',
          ),
          FileManifestEntry(
            name: '002.jpg',
            size: 20,
            modifiedAtMs: 0,
            ref: 'two',
          ),
        ],
      ),
    ],
  );
}

class _DelayedTaskStore extends TransferTaskLocalDataSource {
  _DelayedTaskStore(super.db);

  final entered = Completer<void>();
  final release = Completer<void>();
  final committed = Completer<void>();

  @override
  Future<void> insert(SyncTask task) async {
    if (!entered.isCompleted) {
      entered.complete();
      await release.future;
    }
    await super.insert(task);
    if (!committed.isCompleted) committed.complete();
  }
}

class _DelayedReadTaskStore extends TransferTaskLocalDataSource {
  _DelayedReadTaskStore(super.db);

  final entered = Completer<void>();
  final release = Completer<void>();

  @override
  Future<List<SyncTask>> getAll() async {
    if (!entered.isCompleted) {
      entered.complete();
      await release.future;
    }
    return super.getAll();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late Directory temp;
  late MemoryTokenStore tokens;
  late DeviceRepositoryImpl devices;
  late FixedIdentityStore identity;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    temp = await Directory.systemTemp.createTemp('file_cancel');
    SharedPreferences.setMockInitialValues({});
    identity = FixedIdentityStore(
      LocalStorage(await SharedPreferences.getInstance()),
    );
    tokens = MemoryTokenStore();
    await tokens.write('peer', 'token');
    devices = DeviceRepositoryImpl(DeviceLocalDataSource(db));
    await devices.upsertDevice(_peer);
  });

  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  FileSyncServiceImpl service(
    SyncClient client,
    TransferTaskLocalDataSource store,
  ) => FileSyncServiceImpl(
    db,
    client,
    tokens,
    devices,
    identity,
    store,
    TransferServiceImpl(store, client, tokens, devices, identity),
    ManifestBuilder(db),
    temp,
  );

  test(
    'cancel stops the actual pending library request and leaves no tasks',
    () async {
      final adapter = _WaitingAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final store = TransferTaskLocalDataSource(db);
      final sync = service(SyncClient(dio: dio), store);
      final result = expectLater(
        sync.planSync(peer: _peer, strategy: FileSyncStrategy.allComics),
        throwsA(isA<SyncCancelledException>()),
      );
      await adapter.entered.future;
      await sync.cancelSync(deviceId: _peer.deviceId);
      await result;
      await adapter.cancelled.future;
      await Future<void>.delayed(Duration.zero);
      expect(await store.getAll(), isEmpty);
    },
  );

  test(
    'late task commit is paused and later files are never planned',
    () async {
      final store = _DelayedTaskStore(db);
      final sync = service(_ManifestClient(), store);
      final result = expectLater(
        sync.planSync(
          peer: _peer,
          strategy: FileSyncStrategy.wholeComic,
          comicSyncKey: 'comic',
        ),
        throwsA(isA<SyncCancelledException>()),
      );
      await store.entered.future;
      await sync.cancelSync(deviceId: _peer.deviceId);
      await result;
      store.release.complete();
      await store.committed.future;
      for (var i = 0; i < 100; i++) {
        final tasks = await store.getAll();
        if (tasks.single.state == SyncTaskState.paused) break;
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      final tasks = await store.getAll();
      expect(tasks, hasLength(1));
      expect(tasks.single.state, SyncTaskState.paused);
      expect(tasks.single.fileName, '001.jpg');
      expect(await sync.runPending(), (0, 0));
    },
  );

  test('closing the library drains a pending task write', () async {
    final store = _DelayedTaskStore(db);
    final sync = service(_ManifestClient(), store);
    Future<int> plan() => sync.planSync(
      peer: _peer,
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'comic',
    );
    final cancelled = expectLater(
      plan(),
      throwsA(isA<SyncCancelledException>()),
    );
    await store.entered.future;
    var closed = false;
    final closing = sync.close().then((_) => closed = true);
    await cancelled;
    await expectLater(plan(), throwsA(isA<SyncCancelledException>()));
    expect(closed, isFalse);
    store.release.complete();
    await closing;
    final tasks = await store.getAll();
    expect(tasks, hasLength(1));
    expect(tasks.single.state, SyncTaskState.paused);
  });

  test('规划按文件身份去重，保留其他任务和本地断点', () async {
    final store = TransferTaskLocalDataSource(db);
    final sync = service(_ManifestClient(), store);
    SyncTask storedTask(
      String id, {
      String deviceId = 'peer',
      String comicSyncKey = 'comic',
      String chapterSortKey = '001',
      String fileName = '002.jpg',
      SyncTaskState state = SyncTaskState.paused,
    }) => SyncTask(
      id: id,
      deviceId: deviceId,
      type: SyncTaskType.fileTransfer,
      comicSyncKey: comicSyncKey,
      chapterSortKey: chapterSortKey,
      fileName: fileName,
      remoteRef: id,
      targetPath: '${temp.path}/$id.jpg',
      state: state,
      transferredBytes: 2,
    );

    final existing = [
      storedTask('active', fileName: '001.jpg'),
      storedTask('old', state: SyncTaskState.completed),
      storedTask('other-device', deviceId: 'other'),
      storedTask('other-comic', comicSyncKey: 'other'),
      storedTask('other-chapter', chapterSortKey: '002'),
    ];
    for (final task in existing) {
      await store.insert(task);
    }
    final partial = File('${temp.path}/comic/001/002.jpg.part');
    await partial.parent.create(recursive: true);
    await partial.writeAsBytes([1, 2, 3]);

    Future<int> plan() => sync.planSync(
      peer: _peer,
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'comic',
    );

    expect(await plan(), 1);
    expect(await plan(), 0);
    final tasks = {for (final task in await store.getAll()) task.id: task};
    expect(tasks, hasLength(5));
    expect(tasks.containsKey('old'), isFalse);
    for (final task in existing.where((task) => task.id != 'old')) {
      expect(tasks[task.id]?.state, SyncTaskState.paused);
      expect(tasks[task.id]?.transferredBytes, 2);
    }
    final newTask = tasks.values.singleWhere((task) => task.remoteRef == 'two');
    expect(newTask.fileName, '002.jpg');
    expect(newTask.state, SyncTaskState.pending);
    expect(newTask.transferredBytes, 3);
    expect(await partial.readAsBytes(), [1, 2, 3]);
  });

  test(
    'one device cancellation preserves other pending tasks and existing files',
    () async {
      final store = TransferTaskLocalDataSource(db);
      final sync = service(_ManifestClient(), store);
      final completeFile = File('${temp.path}/complete.jpg')
        ..writeAsBytesSync([1, 2, 3]);
      final partFile = File('${temp.path}/partial.jpg.part')
        ..writeAsBytesSync([4, 5]);
      SyncTask task(
        String id,
        String peerId,
        String path,
        SyncTaskState state,
      ) => SyncTask(
        id: id,
        deviceId: peerId,
        type: SyncTaskType.fileTransfer,
        comicSyncKey: 'comic',
        remoteRef: id,
        fileName: '$id.jpg',
        targetPath: path,
        state: state,
        transferredBytes: 2,
        totalBytes: 20,
      );
      await store.insert(
        task(
          'pending',
          'peer',
          '${temp.path}/partial.jpg',
          SyncTaskState.pending,
        ),
      );
      await store.insert(
        task('done', 'peer', completeFile.path, SyncTaskState.completed),
      );
      await store.insert(
        task('stale', 'peer', '${temp.path}/stale.jpg', SyncTaskState.running),
      );
      await store.insert(
        task('other', 'other', '${temp.path}/other.jpg', SyncTaskState.pending),
      );
      await sync.cancelSync(deviceId: 'peer');
      expect((await store.getById('pending'))!.state, SyncTaskState.paused);
      expect((await store.getById('pending'))!.transferredBytes, 2);
      expect((await store.getById('done'))!.state, SyncTaskState.completed);
      expect((await store.getById('stale'))!.state, SyncTaskState.paused);
      expect((await store.getById('other'))!.state, SyncTaskState.pending);
      expect(await completeFile.readAsBytes(), [1, 2, 3]);
      expect(await partFile.readAsBytes(), [4, 5]);
      await sync.cancelSync();
      expect((await store.getById('other'))!.state, SyncTaskState.paused);
      expect(await store.getAll(), hasLength(4));
    },
  );

  test('a delayed cancellation cannot pause a newer explicit plan', () async {
    final store = _DelayedReadTaskStore(db);
    final sync = service(_ManifestClient(), store);
    final cancellation = sync.cancelSync(deviceId: _peer.deviceId);
    await store.entered.future;
    expect(
      await sync.planSync(
        peer: _peer,
        strategy: FileSyncStrategy.wholeComic,
        comicSyncKey: 'new-comic',
      ),
      2,
    );
    store.release.complete();
    await cancellation;
    final tasks = await store.getAll();
    expect(tasks, hasLength(2));
    expect(tasks.every((task) => task.state == SyncTaskState.pending), isTrue);
  });
}
