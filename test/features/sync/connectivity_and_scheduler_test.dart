import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/sync/connectivity/data/device_connectivity_service_impl.dart';
import 'package:flutter_starter/features/sync/connectivity/domain/device_connectivity.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/sync_failure.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/identity/domain/token_store.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/pairing/domain/pairing.dart';
import 'package:flutter_starter/features/sync/scheduler/data/sync_scheduler_impl.dart';

/// Model a refused connection at Dio's transport boundary. This unit test
/// exercises per-device failure handling without racing to claim a TCP port.
class _RefusedAdapter implements HttpClientAdapter {
  int attempts = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    attempts++;
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      error: const SocketException('Connection refused'),
    );
  }

  @override
  void close({bool force = false}) {}
}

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

class FixedIdentityStore extends DeviceIdentityStore {
  FixedIdentityStore(super.storage, this.fixedIdentity);
  final DeviceIdentity fixedIdentity;
  @override
  Future<DeviceIdentity> load() async => fixedIdentity;
}

class FakePairingClient implements PairingClient {
  FakePairingClient({this.pingOk = true, this.deviceId = 'peer'});
  bool pingOk;
  String deviceId;
  int pingCalls = 0;

  @override
  Future<Device> ping(String address) async {
    pingCalls++;
    if (!pingOk) throw Exception('unreachable');
    return Device(
      deviceId: deviceId,
      name: 'peer',
      platform: DevicePlatform.linux,
      address: address,
    );
  }

  @override
  Future<PairingCredential> confirmPairing({
    required String address,
    required String code,
    required Device initiator,
  }) async {
    throw UnimplementedError();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DeviceConnectivity（P0：Discovery ≠ Online）', () {
    test('noteCandidate 不直接视为在线，探测成功后才 reachable', () async {
      final ping = FakePairingClient(deviceId: 'peer-1');
      final connectivity = DeviceConnectivityServiceImpl(
        pingClient: ping,
        syncClient: SyncClient(),
        tokenStore: MemoryTokenStore(),
        selfDeviceId: () async => 'self',
      );
      addTearDown(connectivity.dispose);

      connectivity.noteCandidate('peer-1', '192.168.1.10:8080');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 探测成功 → reachable
      final state = connectivity.of('peer-1');
      expect(state?.isOnline, isTrue);
      expect(state?.confirmedAddress, '192.168.1.10:8080');
      expect(connectivity.onlineIds, contains('peer-1'));
    });

    test('探测失败 → unreachable，不进入 onlineIds', () async {
      final ping = FakePairingClient(pingOk: false);
      final connectivity = DeviceConnectivityServiceImpl(
        pingClient: ping,
        syncClient: SyncClient(),
        tokenStore: MemoryTokenStore(),
        selfDeviceId: () async => 'self',
      );
      addTearDown(connectivity.dispose);

      connectivity.noteCandidate('peer-x', '10.0.0.1:1');
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(connectivity.of('peer-x')?.status, Reachability.unreachable);
      expect(connectivity.onlineIds, isEmpty);
    });

    test('resolveAddress：等待 candidate 验证，失败时不返回未确认地址', () async {
      final ping = FakePairingClient(pingOk: false); // probe 会失败
      final connectivity = DeviceConnectivityServiceImpl(
        pingClient: ping,
        syncClient: SyncClient(),
        tokenStore: MemoryTokenStore(),
        selfDeviceId: () async => 'self',
      );
      addTearDown(connectivity.dispose);

      connectivity.noteCandidate('peer-x', '10.0.0.9:1');
      final addr = await connectivity
          .resolveAddress('peer-x')
          .timeout(const Duration(milliseconds: 200));
      expect(addr, isNull);
    });

    test('confirmReachable：业务成功后直接在线，resolve 秒回', () async {
      final ping = FakePairingClient();
      final connectivity = DeviceConnectivityServiceImpl(
        pingClient: ping,
        syncClient: SyncClient(),
        tokenStore: MemoryTokenStore(),
        selfDeviceId: () async => 'self',
      );
      addTearDown(connectivity.dispose);

      connectivity.confirmReachable('peer-c', '192.168.1.50:8080');
      expect(connectivity.onlineIds, contains('peer-c'));
      final addr = await connectivity.resolveAddress('peer-c');
      expect(addr, '192.168.1.50:8080');
    });
  });

  group('syncNow 并行 + SyncFailure 分类（P1）', () {
    test('单设备连接失败抛 SyncFailure(connection)，不影响其他设备解析', () async {
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final eventStore = SyncEventLocalDataSource(db);
      final tokenStore = MemoryTokenStore();
      final identity = FixedIdentityStore(
        LocalStorage(prefs),
        const DeviceIdentity(
          deviceId: 'self',
          name: 'self',
          platform: DevicePlatform.linux,
        ),
      );
      final repo = DeviceRepositoryImpl(DeviceLocalDataSource(db));

      // 两台设备：一台无地址，一台在 Dio 传输边界收到连接拒绝。
      await repo.upsertDevice(
        const Device(
          deviceId: 'no-addr',
          name: 'no-addr',
          platform: DevicePlatform.linux,
          pairStatus: PairStatus.paired,
        ),
      );
      await tokenStore.write('no-addr', 't');
      await tokenStore.write('dead', 't');
      await repo.upsertDevice(
        const Device(
          deviceId: 'dead',
          name: 'dead',
          platform: DevicePlatform.linux,
          address: 'offline:80',
          pairStatus: PairStatus.paired,
        ),
      );

      final adapter = _RefusedAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final service = MetadataSyncServiceImpl(
        db,
        eventStore,
        tokenStore,
        repo,
        identity,
        SyncClient(dio: dio),
      );

      // syncNow 应并行跑完且不抛（吞掉单设备失败）
      await service.syncNow();

      final c1 = await eventStore.cursorOf('no-addr');
      final c2 = await eventStore.cursorOf('dead');
      expect(c1?.lastError, isNotNull);
      expect(c2?.lastError, isNotNull);
      expect(adapter.attempts, greaterThan(0));
    });

    test('syncWithDevice 无地址 → SyncFailure(connection)', () async {
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final eventStore = SyncEventLocalDataSource(db);
      final tokenStore = MemoryTokenStore();
      final identity = FixedIdentityStore(
        LocalStorage(prefs),
        const DeviceIdentity(
          deviceId: 'self',
          name: 'self',
          platform: DevicePlatform.linux,
        ),
      );
      final repo = DeviceRepositoryImpl(DeviceLocalDataSource(db));
      await repo.upsertDevice(
        const Device(
          deviceId: 'orphan',
          name: 'orphan',
          platform: DevicePlatform.linux,
          pairStatus: PairStatus.paired,
        ),
      );
      await tokenStore.write('orphan', 't');

      final service = MetadataSyncServiceImpl(
        db,
        eventStore,
        tokenStore,
        repo,
        identity,
        SyncClient(),
      );

      await expectLater(
        service.syncWithDevice('orphan'),
        throwsA(
          isA<SyncFailure>().having(
            (e) => e.kind,
            'kind',
            SyncFailureKind.connection,
          ),
        ),
      );
    });
  });

  group('SyncScheduler（P0：触发合并 + 每设备独立）', () {
    test('notifyOutboxActivity 经 debounce 后触发已配对设备同步', () async {
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final eventStore = SyncEventLocalDataSource(db);
      final tokenStore = MemoryTokenStore();
      final identity = FixedIdentityStore(
        LocalStorage(prefs),
        const DeviceIdentity(
          deviceId: 'self',
          name: 'self',
          platform: DevicePlatform.linux,
        ),
      );
      final repo = DeviceRepositoryImpl(DeviceLocalDataSource(db));
      await repo.upsertDevice(
        const Device(
          deviceId: 'peer-online',
          name: 'peer',
          platform: DevicePlatform.linux,
          address: '127.0.0.1:1',
          pairStatus: PairStatus.paired,
        ),
      );
      // 故意不写 token：探测只走 Fake ping，避免 whoami 打真实端口

      final ping = FakePairingClient(deviceId: 'peer-online');
      final connectivity = DeviceConnectivityServiceImpl(
        pingClient: ping,
        syncClient: SyncClient(),
        tokenStore: tokenStore,
        selfDeviceId: () async => 'self',
      );
      addTearDown(connectivity.dispose);
      connectivity.noteCandidate('peer-online', '127.0.0.1:1');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(connectivity.onlineIds, contains('peer-online'));

      final service = MetadataSyncServiceImpl(
        db,
        eventStore,
        tokenStore,
        repo,
        identity,
        SyncClient(),
      );
      final scheduler = SyncSchedulerImpl(
        syncService: service,
        deviceRepository: repo,
        connectivity: connectivity,
        debounce: const Duration(milliseconds: 30),
        minInterval: Duration.zero,
      );
      addTearDown(scheduler.dispose);
      await scheduler.start();

      scheduler.notifyOutboxActivity();
      // debounce 30ms + 同步执行
      await Future<void>.delayed(const Duration(milliseconds: 200));

      // 至少跑过一轮（cursor 出现，即使失败也 markError）
      final cursor = await eventStore.cursorOf('peer-online');
      expect(cursor, isNotNull);
    });
  });
}
