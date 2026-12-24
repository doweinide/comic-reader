import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_library_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_index_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_ocr_provider.dart';
import 'package:flutter_starter/features/sync/connectivity/domain/device_connectivity.dart';
import 'package:flutter_starter/features/sync/data/local/keys/sync_storage_keys.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/domain/repositories/device_repository.dart';
import 'package:flutter_starter/features/sync/identity/domain/token_store.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_event_sink.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_service.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/features/sync/scheduler/domain/sync_scheduler.dart';
import 'package:flutter_starter/features/sync/transfer/data/network_guarded_stream.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';

import 'devices_controller_test.dart' show MemorySecureStorage;

const _peer = Device(
  deviceId: 'peer',
  name: 'Peer',
  platform: DevicePlatform.macOS,
  pairStatus: PairStatus.paired,
);

class _Network implements Connectivity {
  final changes = StreamController<List<ConnectivityResult>>.broadcast(
    sync: true,
  );

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [
    ConnectivityResult.wifi,
  ];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => changes.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Reachability implements DeviceConnectivity {
  final changes = StreamController<Map<String, DeviceReachability>>.broadcast();

  @override
  Set<String> get onlineIds => {'peer'};

  @override
  Stream<Map<String, DeviceReachability>> watchAll() => changes.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Devices implements DeviceRepository {
  @override
  Future<List<Device>> getDevices() async => [_peer];

  @override
  Future<Device?> getDevice(String deviceId) async =>
      deviceId == _peer.deviceId ? _peer : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Tokens implements SyncTokenStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Metadata implements SyncService {
  int calls = 0;

  @override
  Future<void> syncWithDevice(
    String deviceId, {
    bool fullSync = false,
    bool userInitiated = false,
  }) async {
    calls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sink implements SyncEventSink {
  final activity = StreamController<void>.broadcast();

  @override
  Stream<void> get onOutboxActivity => activity.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Scheduler implements SyncScheduler {
  int notifications = 0;
  int indexNotifications = 0;

  @override
  Future<void> start() async {}

  @override
  void notifyOutboxActivity() => notifications++;

  @override
  void notifyIndexAvailability() => indexNotifications++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Files implements FileSyncService {
  final plans = <FileSyncStrategy>[];
  int runs = 0;
  int pauses = 0;
  int resumes = 0;
  final resumedPeers = <String>[];

  @override
  Future<int> planSync({
    required Device peer,
    required FileSyncStrategy strategy,
    String? comicSyncKey,
    String? chapterSortKey,
    int recentLimit = 20,
    String? privacyPassword,
  }) async {
    plans.add(strategy);
    return 1;
  }

  @override
  Future<int> resumePeerTransfers(
    String deviceId, {
    bool includePaused = false,
    bool notifyPeer = false,
  }) async {
    expect(includePaused, isFalse);
    expect(notifyPeer, isFalse);
    resumedPeers.add(deviceId);
    return 0;
  }

  @override
  Future<(int, int)> runPending() async {
    runs++;
    return (0, 0);
  }

  @override
  Future<void> pauseAll({bool networkInterrupted = false}) async => pauses++;

  @override
  Future<(int, int)> resumeAll() async {
    resumes++;
    return (0, 0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _until(FutureOr<bool> Function() predicate) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (await predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  fail('Selection change did not reach the expected state');
}

void main() {
  late LocalStorage storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
  });

  test('切换管理书库隔离设备身份、配对令牌和同步选项', () async {
    final secure = MemorySecureStorage();
    ProviderContainer openLibrary(String? id) {
      final container = ProviderContainer(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          secureStorageProvider.overrideWithValue(secure),
          managedLibraryIdProvider.overrideWithValue(id),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    final builtIn = openLibrary(null);
    final builtInId = await builtIn.read(deviceIdentityStoreProvider).load();
    final builtInTokens = builtIn.read(syncTokenStoreProvider);
    await builtInTokens.write('same-phone', 'built-in-token');
    await builtIn
        .read(syncSelectionProvider.notifier)
        .set(const SyncSelection(comicFiles: false));

    final first = openLibrary('first');
    final firstId = await first.read(deviceIdentityStoreProvider).load();
    final firstTokens = first.read(syncTokenStoreProvider);
    expect(await firstTokens.read('same-phone'), isNull);
    expect(await firstTokens.listDeviceIds(), isEmpty);
    expect(first.read(syncSelectionProvider).comicFiles, isTrue);
    await firstTokens.write('same-phone', 'first-token');
    await first
        .read(syncSelectionProvider.notifier)
        .set(const SyncSelection(pageOcrIndex: false));

    final second = openLibrary('second');
    final secondId = await second.read(deviceIdentityStoreProvider).load();
    final secondTokens = second.read(syncTokenStoreProvider);
    expect(await secondTokens.read('same-phone'), isNull);
    await secondTokens.write('same-phone', 'second-token');
    expect({
      builtInId.deviceId,
      firstId.deviceId,
      secondId.deviceId,
    }, hasLength(3));
    expect(second.read(syncSelectionProvider).pageOcrIndex, isTrue);

    // With no local token, fallback must read only the active library's key.
    final scopedStorage = first.read(libraryLocalStorageProvider);
    await scopedStorage.remove(
      '${SyncStorageKeys.deviceTokenPrefix}same-phone',
    );
    final reopened = openLibrary('first');
    expect(
      (await reopened.read(deviceIdentityStoreProvider).load()).deviceId,
      firstId.deviceId,
    );
    final reopenedTokens = reopened.read(syncTokenStoreProvider);
    expect(await reopenedTokens.read('same-phone'), 'first-token');
    expect(await reopenedTokens.listDeviceIds(), ['same-phone']);
    expect(reopened.read(syncSelectionProvider).pageOcrIndex, isFalse);
    await reopenedTokens.delete('same-phone');
    expect(await secondTokens.read('same-phone'), 'second-token');
    expect(await builtInTokens.read('same-phone'), 'built-in-token');
    expect(builtIn.read(syncSelectionProvider).comicFiles, isFalse);
  });

  test('台词与颜色分别按同步选择唤醒调度，新公开版本到达后可补拉台词', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final ocrWrites = StreamController<void>.broadcast(sync: true);
    final writes = StreamController<void>.broadcast(sync: true);
    final scheduler = _Scheduler();
    final network = _Network();
    final sink = _Sink();
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        pageColorLocalWritesProvider.overrideWithValue(writes.stream),
        pageOcrLocalWritesProvider.overrideWithValue(ocrWrites.stream),
        appDatabaseProvider.overrideWithValue(db),
        syncSchedulerProvider.overrideWithValue(scheduler),
        syncSystemConnectivityProvider.overrideWithValue(network),
        syncEventSinkProvider.overrideWithValue(sink),
        fileSyncServiceProvider.overrideWithValue(_Files()),
        syncTransferActiveProvider.overrideWithValue(false),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await writes.close();
      await ocrWrites.close();
      await db.close();
      await network.changes.close();
      await sink.activity.close();
    });
    await container.read(syncSchedulerAutoStartProvider.future);
    expect(container.exists(pageColorIndexProvider), isFalse);
    writes.add(null);
    expect(scheduler.notifications, 1);
    await container
        .read(syncSelectionProvider.notifier)
        .set(SyncSelection.all.copyWith(pageColorIndex: false));
    final afterChange = scheduler.notifications;
    writes.add(null);
    expect(scheduler.notifications, afterChange);
    ocrWrites.add(null);
    expect(scheduler.indexNotifications, 1);
    expect(scheduler.notifications, afterChange);
    expect(container.exists(pageColorIndexProvider), isFalse);
    expect(container.exists(pageOcrIndexProvider), isFalse);

    // File transfer may commit a newly verified chapter after this round's
    // metadata exchange. Only a new visible edition wakes the next exchange.
    await db.customStatement(
      "INSERT INTO comics(id,title,sort_key,source_path) VALUES(1,'漫画','1','/demo')",
    );
    await db.customStatement(
      "INSERT INTO chapters(id,comic_id,title,path,sort_key) VALUES(1,1,'卷','a.cbz','1')",
    );
    await db.customStatement(
      "INSERT INTO file_references(chapter_id,path) VALUES(1,'a.cbz')",
    );
    final hashes = ComicHashService(db);
    final digest = "sha256-file:${'a' * 64}";
    Future<void> register(String hash) =>
        hashes.saveFingerprint(1, 'a.cbz', hash);
    await expectLater(
      db.transaction(() async {
        await register(digest);
        throw StateError('rollback');
      }),
      throwsStateError,
    );
    await register(digest);
    await _until(() => scheduler.indexNotifications == 2);
    await register(digest);
    await db.customStatement('UPDATE comics SET is_private=1 WHERE id=1');
    await register("sha256-file:${'b' * 64}");
    await Future<void>.delayed(Duration.zero);
    expect(scheduler.indexNotifications, 2);
    await container
        .read(syncSelectionProvider.notifier)
        .set(SyncSelection.all.copyWith(pageOcrIndex: false));
    final disabled = scheduler.notifications;
    ocrWrites.add(null);
    await db.customStatement('UPDATE comics SET is_private=0 WHERE id=1');
    await register("sha256-file:${'c' * 64}");
    await Future<void>.delayed(Duration.zero);
    expect(scheduler.indexNotifications, 2);
    expect(scheduler.notifications, disabled);
  });

  test('selection persists across a fresh provider container', () async {
    final first = ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );
    const selected = SyncSelection(
      readerSettings: false,
      readingProgress: false,
      favorites: false,
      bookmarks: true,
      tags: false,
      collections: true,
      comicFiles: false,
      pageColorIndex: true,
    );
    expect(
      first.read(syncSelectionProvider).toJson(),
      SyncSelection.all.toJson(),
    );
    await first.read(syncSelectionProvider.notifier).set(selected);
    expect(
      jsonDecode(storage.getString(SyncStorageKeys.contentSelection)!),
      selected.toJson(),
    );
    first.dispose();

    final restored = ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );
    addTearDown(restored.dispose);
    expect(restored.read(syncSelectionProvider).toJson(), selected.toJson());
  });

  test(
    'legacy selections adopt new options while preserving an empty selection',
    () async {
      const empty = SyncSelection(
        readerSettings: false,
        readingProgress: false,
        favorites: false,
        bookmarks: false,
        tags: false,
        collections: false,
        comicFiles: false,
        pageColorIndex: false,
        pageOcrIndex: false,
      );
      final emptyLegacy = empty.toJson()
        ..remove('readerSettings')
        ..remove('pageColorIndex')
        ..remove('pageOcrIndex');
      final filesOnly = empty.copyWith(comicFiles: true);
      final filesOnlyLegacy = filesOnly.toJson()..remove('readerSettings');
      for (final (data, expected) in [
        (
          {'favorites': false, 'comicFiles': false},
          const SyncSelection(favorites: false, comicFiles: false),
        ),
        (emptyLegacy, empty),
        (filesOnlyLegacy, filesOnly),
        (
          {...emptyLegacy, 'comicFiles': true},
          empty.copyWith(
            comicFiles: true,
            pageColorIndex: true,
            pageOcrIndex: true,
          ),
        ),
        (
          {...emptyLegacy, 'pageOcrIndex': true},
          empty.copyWith(pageOcrIndex: true, readerSettings: true),
        ),
        (
          {'pageColorIndex': false},
          const SyncSelection(pageColorIndex: false, pageOcrIndex: false),
        ),
        (
          {'pageColorIndex': true, 'pageOcrIndex': false},
          const SyncSelection(pageOcrIndex: false),
        ),
        (
          {'pageColorIndex': false, 'pageOcrIndex': true},
          const SyncSelection(pageColorIndex: false),
        ),
        (
          {'pageColorIndex': 'true'},
          const SyncSelection(pageColorIndex: false, pageOcrIndex: false),
        ),
        ({'readerSettings': false}, const SyncSelection(readerSettings: false)),
      ]) {
        await storage.setString(
          SyncStorageKeys.contentSelection,
          jsonEncode(data),
        );
        final container = ProviderContainer(
          overrides: [localStorageProvider.overrideWithValue(storage)],
        );
        addTearDown(container.dispose);
        expect(container.read(syncSelectionProvider), expected);
      }
    },
  );

  test('changing selection preserves every running service instance', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final network = _Network();
    final reachability = _Reachability();
    final directory = Directory.systemTemp.createTempSync('selection_identity');
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        appDatabaseProvider.overrideWithValue(db),
        syncTokenStoreProvider.overrideWithValue(_Tokens()),
        syncSystemConnectivityProvider.overrideWithValue(network),
        deviceConnectivityProvider.overrideWithValue(reachability),
        syncStorageBaseDirProvider.overrideWithValue(directory),
        syncTransferActiveProvider.overrideWithValue(false),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
      await network.changes.close();
      await reachability.changes.close();
      directory.deleteSync(recursive: true);
    });
    final metadata = container.read(metadataSyncServiceProvider);
    final files = container.read(fileSyncServiceProvider);
    final transfer = container.read(transferServiceProvider);
    final routes = container.read(syncRoutesProvider);
    final merge = container.read(libraryMergeServiceProvider);
    final scheduler = container.read(syncSchedulerProvider);
    final policy = container.read(syncServerNetworkPolicyProvider);

    await container
        .read(syncSelectionProvider.notifier)
        .set(const SyncSelection(readingProgress: false, comicFiles: false));

    expect(container.read(metadataSyncServiceProvider), same(metadata));
    expect(container.read(fileSyncServiceProvider), same(files));
    expect(container.read(transferServiceProvider), same(transfer));
    expect(container.read(syncRoutesProvider), same(routes));
    expect(container.read(libraryMergeServiceProvider), same(merge));
    expect(container.read(syncSchedulerProvider), same(scheduler));
    expect(container.read(syncServerNetworkPolicyProvider), same(policy));
  });

  test('legacy auto-receive settings do not plan new files', () async {
    final metadata = _Metadata();
    final files = _Files();
    final network = _Network();
    final reachability = _Reachability();
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        metadataSyncServiceProvider.overrideWithValue(metadata),
        deviceRepositoryProvider.overrideWithValue(_Devices()),
        deviceConnectivityProvider.overrideWithValue(reachability),
        syncSystemConnectivityProvider.overrideWithValue(network),
        fileSyncServiceProvider.overrideWithValue(files),
        syncTransferActiveProvider.overrideWithValue(false),
      ],
    );
    addTearDown(() async {
      await container.read(syncSchedulerProvider).stop();
      container.dispose();
      await network.changes.close();
      await reachability.changes.close();
    });
    await storage.setBool('sync_auto_favorites', true);
    await storage.setBool('sync_auto_recent', true);
    final scheduler = container.read(syncSchedulerProvider);
    await scheduler.start();
    await scheduler.requestSync('peer', force: true);
    expect(metadata.calls, 1);
    expect(files.plans, isEmpty);
    expect(files.runs, 0);
    expect(files.resumedPeers, ['peer']);
  });

  test(
    'disabling files pauses persisted tasks and keeps their offsets',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final network = _Network();
      final reachability = _Reachability();
      final sink = _Sink();
      final scheduler = _Scheduler();
      final directory = Directory.systemTemp.createTempSync('selection_pause');
      final container = ProviderContainer(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          appDatabaseProvider.overrideWithValue(db),
          syncTokenStoreProvider.overrideWithValue(_Tokens()),
          syncSystemConnectivityProvider.overrideWithValue(network),
          deviceConnectivityProvider.overrideWithValue(reachability),
          syncStorageBaseDirProvider.overrideWithValue(directory),
          syncEventSinkProvider.overrideWithValue(sink),
          syncSchedulerProvider.overrideWithValue(scheduler),
          syncTransferActiveProvider.overrideWithValue(true),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
        await network.changes.close();
        await reachability.changes.close();
        await sink.activity.close();
        directory.deleteSync(recursive: true);
      });
      final tasks = container.read(transferTaskStoreProvider);
      final target = File('${directory.path}/page.jpg.part')
        ..writeAsBytesSync([1, 2, 3]);
      await tasks.insert(
        SyncTask(
          id: 'pending',
          deviceId: 'peer',
          type: SyncTaskType.fileTransfer,
          comicSyncKey: 'comic',
          remoteRef: 'remote/page.jpg',
          fileName: 'page.jpg',
          targetPath: '${directory.path}/page.jpg',
          totalBytes: 10,
          transferredBytes: 3,
        ),
      );
      await container.read(syncSchedulerAutoStartProvider.future);
      expect((await tasks.getById('pending'))!.state, SyncTaskState.pending);

      await container
          .read(syncSelectionProvider.notifier)
          .set(const SyncSelection(comicFiles: false));
      await _until(
        () async =>
            (await tasks.getById('pending'))?.state == SyncTaskState.paused,
      );
      expect((await tasks.getAll()).map((task) => task.id), ['pending']);
      expect((await tasks.getById('pending'))!.transferredBytes, 3);
      expect(target.readAsBytesSync(), [1, 2, 3]);

      await container
          .read(syncSelectionProvider.notifier)
          .set(SyncSelection.all);
      await Future<void>.delayed(Duration.zero);
      expect((await tasks.getById('pending'))!.state, SyncTaskState.paused);
      expect(scheduler.notifications, 2);
      expect(target.readAsBytesSync(), [1, 2, 3]);
    },
  );

  test(
    'file revocation closes old server streams without resuming them',
    () async {
      final network = _Network();
      final sink = _Sink();
      final files = _Files();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localStorageProvider.overrideWithValue(storage),
          syncSystemConnectivityProvider.overrideWithValue(network),
          syncEventSinkProvider.overrideWithValue(sink),
          syncSchedulerProvider.overrideWithValue(_Scheduler()),
          fileSyncServiceProvider.overrideWithValue(files),
          syncTransferActiveProvider.overrideWithValue(true),
        ],
      );
      final policy = container.read(syncServerNetworkPolicyProvider);
      final changes = <bool>[];
      final subscription = policy.listen(changes.add);
      var sourceStarted = false;
      var sourceCanceled = false;
      final source = StreamController<List<int>>(
        onListen: () => sourceStarted = true,
        onCancel: () => sourceCanceled = true,
      );
      final old = StreamIterator(
        networkGuardedStream(
          source.stream,
          networkGate: () async =>
              container.read(syncSelectionProvider).comicFiles,
          policyChanges: policy,
        ),
      );
      addTearDown(() async {
        await old.cancel();
        await subscription.cancel();
        await source.close();
        container.dispose();
        await network.changes.close();
        await sink.activity.close();
      });
      await container.read(syncSchedulerAutoStartProvider.future);
      final closed = expectLater(
        old.moveNext(),
        throwsA(isA<SyncNetworkPolicyException>()),
      );
      await _until(() => sourceStarted);
      await container
          .read(syncSelectionProvider.notifier)
          .set(const SyncSelection(comicFiles: false));
      await closed;
      expect(changes.last, isFalse);
      expect(sourceCanceled, isTrue);
      expect(files.pauses, 1);

      await container
          .read(syncSelectionProvider.notifier)
          .set(SyncSelection.all);
      expect(changes.last, isTrue);
      expect(await old.moveNext(), isFalse);
      expect(files.resumes, 0);
      expect(files.runs, 0);
      final fresh = networkGuardedStream(
        Stream.value([4, 5]),
        networkGate: () async =>
            container.read(syncSelectionProvider).comicFiles,
        policyChanges: policy,
      );
      expect(await fresh.toList(), [
        [4, 5],
      ]);
    },
  );
}
