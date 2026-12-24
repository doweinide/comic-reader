import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/sync/connectivity/domain/device_connectivity.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/domain/sync_failure.dart';
import 'package:flutter_starter/features/sync/domain/repositories/device_repository.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_event_sink.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_service.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/features/sync/scheduler/data/sync_scheduler_impl.dart';
import 'package:flutter_starter/features/sync/scheduler/domain/sync_scheduler.dart';

const _peer = Device(
  deviceId: 'peer',
  name: 'Peer',
  platform: DevicePlatform.macOS,
  pairStatus: PairStatus.paired,
);

class _Metadata implements SyncService {
  final List<String> calls = [];
  final List<String?> cancellations = [];
  Future<void> Function(String deviceId)? onSync;

  @override
  Future<void> cancelSync({String? deviceId}) async {
    cancellations.add(deviceId);
  }

  @override
  Future<void> syncWithDevice(
    String deviceId, {
    bool fullSync = false,
    bool userInitiated = false,
  }) async {
    calls.add(deviceId);
    await onSync?.call(deviceId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Devices implements DeviceRepository {
  final List<Device> devices = [_peer];

  @override
  Future<List<Device>> getDevices() async {
    listReads++;
    return List.of(devices);
  }

  int listReads = 0;
  int peerReads = 0;

  @override
  Future<Device?> getDevice(String deviceId) async {
    peerReads++;
    return devices.where((d) => d.deviceId == deviceId).firstOrNull;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Reachability implements DeviceConnectivity {
  final controller =
      StreamController<Map<String, DeviceReachability>>.broadcast();
  final Set<String> online = {'peer'};

  void setOnline(String deviceId) {
    online.add(deviceId);
    controller.add({
      for (final id in online)
        id: DeviceReachability(deviceId: id, status: Reachability.reachable),
    });
  }

  @override
  Set<String> get onlineIds => online;

  @override
  Stream<Map<String, DeviceReachability>> watchAll() => controller.stream;

  @override
  Future<void> dispose() => controller.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Network implements Connectivity {
  _Network(this.results);
  List<ConnectivityResult> results;
  bool fail = false;
  final changes = StreamController<List<ConnectivityResult>>.broadcast();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async {
    if (fail) throw StateError('plugin unavailable');
    return results;
  }

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => changes.stream;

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

Future<void> _until(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for scheduler');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  group('automatic scheduler integration', () {
    late _Devices devices;
    late _Metadata metadata;
    late _Reachability connectivity;
    late List<String> resumedPeers;

    SyncSchedulerImpl scheduler({
      bool Function()? transferBusy,
      Duration minInterval = Duration.zero,
      Connectivity? network,
      Duration? pollInterval,
      Duration? retryDelay,
    }) {
      final result = SyncSchedulerImpl(
        syncService: metadata,
        deviceRepository: devices,
        connectivity: connectivity,
        systemConnectivity: network,
        debounce: const Duration(milliseconds: 10),
        minInterval: minInterval,
        pollInterval: pollInterval,
        retryDelay: retryDelay,
        transferBusy: transferBusy,
        resumeTransfers: (peer) async => resumedPeers.add(peer),
      );
      addTearDown(result.dispose);
      return result;
    }

    setUp(() {
      devices = _Devices();
      metadata = _Metadata();
      connectivity = _Reachability();
      resumedPeers = [];
      addTearDown(connectivity.dispose);
    });

    test(
      'startup synchronizes metadata and wakes existing file tasks',
      () async {
        final running = scheduler();
        await running.start();
        await _until(() => metadata.calls.isNotEmpty);
        expect(metadata.calls, ['peer']);
        expect(resumedPeers, ['peer']);
      },
    );

    test('文件登记延后的索引交换等待传输空闲，取消后不自行恢复', () async {
      var busy = false;
      final running = scheduler(transferBusy: () => busy);
      await running.start();
      await _until(() => metadata.calls.length == 1);
      busy = true;
      running.notifyIndexAvailability();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(metadata.calls, ['peer']);
      busy = false;
      await _until(() => metadata.calls.length == 2);
      await running.cancelSync(deviceId: 'peer');
      running.notifyIndexAvailability();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(metadata.calls, ['peer', 'peer']);
    });

    test('outbox bursts are retained during the minimum interval', () async {
      final running = scheduler(minInterval: const Duration(milliseconds: 80));
      await running.start();
      await _until(() => metadata.calls.length == 1);
      for (var i = 0; i < 4; i++) {
        running.notifyOutboxActivity();
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(metadata.calls, ['peer']);
      await _until(() => metadata.calls.length == 2);
      expect(metadata.calls, ['peer', 'peer']);
    });

    test(
      'staggered device cooldowns finish without scheduling each other again',
      () async {
        devices.devices.add(_peer.copyWith(deviceId: 'other'));
        connectivity.online.add('other');
        final running = scheduler(
          minInterval: const Duration(milliseconds: 160),
        );
        await running.start();
        await _until(() => metadata.calls.length == 2);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await running.requestSync('peer', force: true);
        running.notifyOutboxActivity();
        await _until(() => metadata.calls.length >= 5);
        await Future<void>.delayed(const Duration(milliseconds: 360));
        expect(metadata.calls.where((id) => id == 'peer').length, 3);
        expect(metadata.calls.where((id) => id == 'other').length, 2);
      },
    );

    test(
      'outbox arriving during a sync is sent in one follow-up run',
      () async {
        final gate = Completer<void>();
        metadata.onSync = (_) async {
          if (metadata.calls.length == 1) await gate.future;
        };
        final running = scheduler();
        await running.start();
        await _until(() => metadata.calls.length == 1);
        for (var i = 0; i < 3; i++) {
          running.notifyOutboxActivity();
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
        gate.complete();
        await _until(() => metadata.calls.length == 2);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(metadata.calls, ['peer', 'peer']);
      },
    );

    test(
      'remote changes are polled without a local outbox or discovery event',
      () async {
        final running = scheduler(
          pollInterval: const Duration(milliseconds: 60),
        );
        await running.start();
        await _until(() => metadata.calls.length == 1);
        await _until(() => metadata.calls.length == 2);
        expect(metadata.calls, ['peer', 'peer']);
      },
    );

    test(
      'transient connection failure retries without another trigger',
      () async {
        metadata.onSync = (_) async {
          if (metadata.calls.length == 1) {
            throw const SyncFailure(
              SyncFailureKind.connection,
              'connection reset',
            );
          }
        };
        final running = scheduler(retryDelay: const Duration(milliseconds: 40));
        await running.start();
        await _until(() => metadata.calls.length == 2);
        expect(metadata.calls, ['peer', 'peer']);
        expect(
          running.deviceStates['peer']?.status,
          DeviceSyncRunStatus.synced,
        );
      },
    );

    test(
      'connection retries stop after the bounded backoff attempts',
      () async {
        metadata.onSync = (_) async {
          throw const SyncFailure(SyncFailureKind.connection, 'offline');
        };
        final running = scheduler(retryDelay: const Duration(milliseconds: 20));
        await running.start();
        await _until(() => metadata.calls.length == 4);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(metadata.calls.length, 4);
      },
    );

    for (final kind in [SyncFailureKind.auth, SyncFailureKind.sync]) {
      test(
        '$kind during file activity is reported without an automatic retry',
        () async {
          var busy = false;
          metadata.onSync = (_) async {
            busy = true;
            throw SyncFailure(kind, 'requires user action');
          };
          final running = scheduler(transferBusy: () => busy);
          await running.start();
          await _until(
            () =>
                metadata.calls.isNotEmpty &&
                running.deviceStates['peer']?.status !=
                    DeviceSyncRunStatus.syncing,
          );
          expect(
            running.deviceStates['peer']?.status,
            DeviceSyncRunStatus.failed,
          );
          expect(running.deviceStates['peer']?.error, 'requires user action');
          busy = false;
          await Future<void>.delayed(const Duration(milliseconds: 60));
          expect(metadata.calls, ['peer']);
        },
      );
    }

    test(
      'forced request does not leave another automatic run pending',
      () async {
        final running = scheduler();
        await running.start();
        await _until(() => metadata.calls.length == 1);
        await running.requestSync('peer', force: true);
        await Future<void>.delayed(const Duration(milliseconds: 35));
        expect(metadata.calls, ['peer', 'peer']);
      },
    );

    test(
      'cancel stops active work and suppresses polls until local edits',
      () async {
        final gate = Completer<void>();
        metadata.onSync = (_) async {
          if (metadata.calls.length == 1) await gate.future;
        };
        final running = scheduler(
          pollInterval: const Duration(milliseconds: 40),
        );
        await running.start();
        await _until(() => metadata.calls.length == 1);
        running.notifyOutboxActivity();
        await running.cancelSync(deviceId: 'peer');
        gate.complete();
        connectivity.setOnline('peer');
        await Future<void>.delayed(const Duration(milliseconds: 130));
        expect(metadata.cancellations, ['peer']);
        expect(metadata.calls, ['peer']);
        expect(
          running.deviceStates['peer']?.status,
          DeviceSyncRunStatus.canceled,
        );

        running.notifyOutboxActivity();
        await _until(() => metadata.calls.length == 2);
        expect(metadata.calls, ['peer', 'peer']);
      },
    );

    test(
      'remote cancellation also suppresses polling until manual sync',
      () async {
        metadata.onSync = (_) async {
          throw const SyncCancelledException();
        };
        final running = scheduler(
          pollInterval: const Duration(milliseconds: 40),
        );
        await running.start();
        await _until(
          () =>
              running.deviceStates['peer']?.status ==
              DeviceSyncRunStatus.canceled,
        );
        await Future<void>.delayed(const Duration(milliseconds: 130));
        expect(metadata.calls, ['peer']);
        expect(running.deviceStates['peer']?.error, isNull);
        metadata.onSync = null;
        await running.requestSync('peer', force: true);
        expect(metadata.calls, ['peer', 'peer']);
      },
    );

    test('cancel clears pending retry and explicit sync can restart', () async {
      metadata.onSync = (_) async {
        if (metadata.calls.length == 1) {
          throw const SyncFailure(SyncFailureKind.connection, 'offline');
        }
      };
      final running = scheduler(retryDelay: const Duration(milliseconds: 80));
      await running.start();
      await _until(
        () =>
            running.deviceStates['peer']?.status == DeviceSyncRunStatus.failed,
      );
      await running.cancelSync();
      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(metadata.calls, ['peer']);
      expect(metadata.cancellations, [null]);
      await running.requestSync('peer', force: true);
      expect(metadata.calls, ['peer', 'peer']);
    });

    test('cancelling one device leaves other devices polling', () async {
      devices.devices.add(_peer.copyWith(deviceId: 'other'));
      connectivity.online.add('other');
      final running = scheduler(pollInterval: const Duration(milliseconds: 60));
      await running.start();
      await _until(() => metadata.calls.length == 2);
      await running.cancelSync(deviceId: 'peer');
      await _until(
        () => metadata.calls.where((id) => id == 'other').length >= 3,
      );
      expect(metadata.calls.where((id) => id == 'peer').length, 1);
    });

    test(
      'reachability heartbeats do not restart successful synchronization',
      () async {
        final running = scheduler();
        await running.start();
        await _until(() => metadata.calls.length == 1);
        for (var i = 0; i < 3; i++) {
          connectivity.setOnline('peer');
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
        expect(metadata.calls, ['peer']);
      },
    );

    test(
      'busy transfer defers rather than dropping the automatic trigger',
      () async {
        var busy = true;
        final running = scheduler(transferBusy: () => busy);
        await running.start();
        running.notifyOutboxActivity();
        await Future<void>.delayed(const Duration(milliseconds: 35));
        expect(metadata.calls, isEmpty);
        busy = false;
        await _until(() => metadata.calls.length == 1);
      },
    );

    test(
      'newly reachable device syncs metadata and wakes existing file tasks',
      () async {
        connectivity.online.clear();
        final running = scheduler();
        await running.start();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(metadata.calls, isEmpty);
        connectivity.setOnline('peer');
        await _until(() => metadata.calls.length == 1);
        expect(resumedPeers, ['peer']);
      },
    );

    test(
      'network restore retries on mobile and plugin stream errors are handled',
      () async {
        connectivity.online.clear();
        final network = _Network([ConnectivityResult.none]);
        addTearDown(network.changes.close);
        final running = scheduler(network: network);
        await running.start();
        network.changes.addError(StateError('network plugin error'));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(metadata.calls, isEmpty);
        connectivity.online.add('peer');
        network.changes.add([ConnectivityResult.mobile]);
        await _until(
          () => metadata.calls.length == 1,
          timeout: const Duration(seconds: 5),
        );
        expect(resumedPeers, ['peer']);
      },
    );

    test('网络恢复等待期间有本地编辑，仍会唤醒中断的文件队列', () async {
      connectivity.online.clear();
      final network = _Network([ConnectivityResult.none]);
      addTearDown(network.changes.close);
      final running = scheduler(
        network: network,
        minInterval: const Duration(minutes: 1),
      );
      await running.start();
      connectivity.online.add('peer');
      network.changes.add([ConnectivityResult.wifi]);
      await Future<void>.delayed(Duration.zero);
      running.notifyOutboxActivity();
      await _until(() => metadata.calls.isNotEmpty);
      expect(resumedPeers, isEmpty);
      await _until(
        () => resumedPeers.isNotEmpty,
        timeout: const Duration(seconds: 5),
      );
      expect(resumedPeers, ['peer']);
      expect(metadata.calls, ['peer']);
    });

    test('one failed device does not block another paired device', () async {
      devices.devices.add(_peer.copyWith(deviceId: 'other'));
      connectivity.online.add('other');
      metadata.onSync = (deviceId) async {
        if (deviceId == 'peer') throw StateError('offline');
      };
      final running = scheduler();
      await running.start();
      await _until(
        () =>
            running.deviceStates['other']?.status == DeviceSyncRunStatus.synced,
      );
      expect(metadata.calls, containsAll(['peer', 'other']));
      expect(running.deviceStates['peer']?.status, DeviceSyncRunStatus.failed);
    });

    test(
      'unpairing before execution prevents metadata synchronization',
      () async {
        final running = scheduler();
        await running.start();
        devices.devices[0] = _peer.copyWith(pairStatus: PairStatus.unpaired);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(metadata.calls, isEmpty);
      },
    );

    test('传输占用期间不查设备列表，恢复后只核对目标设备一次', () async {
      var busy = true;
      final running = scheduler(transferBusy: () => busy);
      await running.start();
      await Future<void>.delayed(const Duration(milliseconds: 55));
      expect(devices.listReads, 0);
      expect(devices.peerReads, 0);
      busy = false;
      await _until(() => metadata.calls.isNotEmpty);
      expect(devices.listReads, 0);
      expect(devices.peerReads, 1);
    });

    test('快速停止再启动时旧请求不能发布结果，新一轮按设备串行执行', () async {
      final old = Completer<void>();
      final current = Completer<void>();
      metadata.onSync = (_) =>
          metadata.calls.length == 1 ? old.future : current.future;
      final running = scheduler(minInterval: const Duration(minutes: 1));
      await running.start();
      await _until(() => metadata.calls.length == 1);
      await running.stop();
      await running.start();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(metadata.calls, ['peer']);
      old.complete();
      await _until(() => metadata.calls.length == 2);
      expect(running.deviceStates['peer']?.status, DeviceSyncRunStatus.syncing);
      current.complete();
      await _until(
        () =>
            running.deviceStates['peer']?.status == DeviceSyncRunStatus.synced,
      );
    });

    test('stop during metadata prevents publishing a late success', () async {
      final synced = Completer<void>();
      metadata.onSync = (_) => synced.future;
      final running = scheduler();
      await running.start();
      await _until(() => metadata.calls.isNotEmpty);
      await running.stop();
      synced.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        running.deviceStates['peer']?.status,
        isNot(DeviceSyncRunStatus.synced),
      );
    });
  });

  group('scheduler provider wiring', () {
    test('设备忙碌状态独立于任务详情订阅', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final activeStates = <bool>[];
      final active = container.listen(
        syncTransferActiveProvider,
        (_, state) => activeStates.add(state),
        fireImmediately: true,
      );
      final peer = container.listen(
        syncTransferWithDeviceProvider('peer'),
        (_, _) {},
      );
      final other = container.listen(
        syncTransferWithDeviceProvider('other'),
        (_, _) {},
      );
      final store = container.read(transferTaskStoreProvider);

      SyncTask task(String id, String deviceId, SyncTaskState state) =>
          SyncTask(
            id: id,
            deviceId: deviceId,
            type: SyncTaskType.fileTransfer,
            comicSyncKey: 'comic',
            remoteRef: id,
            fileName: '$id.cbz',
            targetPath: '/tmp/$id.cbz',
            totalBytes: 64,
            state: state,
          );

      final pending = task('one', 'peer', SyncTaskState.pending);
      await store.insert(pending);
      expect(active.read(), isFalse);
      final running = pending.copyWith(state: SyncTaskState.running);
      await store.update(running);
      await _until(() => active.read() && peer.read());
      expect(container.exists(transferTasksProvider), isFalse);

      final details = container.listen(transferTasksProvider, (_, _) {});
      expect(
        (await container.read(
          transferTasksProvider.future,
        )).single.transferredBytes,
        0,
      );
      final verifying = running.copyWith(
        state: SyncTaskState.verifying,
        transferredBytes: 32,
      );
      await store.update(verifying);
      await _until(
        () => details.read().valueOrNull?.single.transferredBytes == 32,
      );
      expect(activeStates, [false, true]);
      details.close();
      await container.pump();
      expect(container.exists(transferTasksProvider), isFalse);

      final merging = task('two', 'peer', SyncTaskState.merging);
      final otherTask = task('three', 'other', SyncTaskState.running);
      await store.insert(merging);
      await store.update(verifying.copyWith(state: SyncTaskState.completed));
      await store.insert(otherTask);
      await _until(other.read);
      expect(peer.read(), isTrue);
      await store.update(merging.copyWith(state: SyncTaskState.paused));
      await _until(() => !peer.read());
      expect(active.read(), isTrue);
      await store.update(otherTask.copyWith(state: SyncTaskState.failed));
      await _until(() => !active.read());
      expect(activeStates, [false, true, false]);
      expect(container.exists(transferTasksProvider), isFalse);

      final inbound = container.read(syncServerTransferCountProvider.notifier);
      inbound.state = 1;
      expect(active.read(), isTrue);
      expect(peer.read(), isFalse);
      expect(other.read(), isFalse);
      inbound.state = 0;
      expect(active.read(), isFalse);
    });

    test(
      'file transfer progress does not feed back into metadata sync',
      () async {
        SharedPreferences.setMockInitialValues({});
        final storage = LocalStorage(await SharedPreferences.getInstance());
        final sink = _Sink();
        final metadata = _Metadata();
        final connectivity = _Reachability();
        final network = _Network([ConnectivityResult.wifi]);
        final busy = StateProvider<bool>((ref) => false);
        final scheduler = SyncSchedulerImpl(
          syncService: metadata,
          deviceRepository: _Devices(),
          connectivity: connectivity,
          debounce: const Duration(milliseconds: 5),
          minInterval: Duration.zero,
        );
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            localStorageProvider.overrideWithValue(storage),
            syncEventSinkProvider.overrideWithValue(sink),
            syncSchedulerProvider.overrideWithValue(scheduler),
            syncSystemConnectivityProvider.overrideWithValue(network),
            syncTransferActiveProvider.overrideWith((ref) => ref.watch(busy)),
          ],
        );
        addTearDown(() async {
          await scheduler.dispose();
          container.dispose();
          await sink.activity.close();
          await connectivity.dispose();
          await network.changes.close();
        });
        await container.read(syncSchedulerAutoStartProvider.future);
        await _until(() => metadata.calls.isNotEmpty);
        container.read(busy.notifier).state = true;
        container.read(busy.notifier).state = false;
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(metadata.calls, ['peer']);

        sink.activity.add(null);
        await _until(() => metadata.calls.length == 2);
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(metadata.calls, ['peer', 'peer']);
      },
    );
  });
}
