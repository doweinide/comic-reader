import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/secure_storage.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_server_impl.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_client_impl.dart';
import 'package:flutter_starter/features/sync/pairing/domain/pairing.dart';
import 'package:flutter_starter/features/sync/discovery/domain/device_discovery.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart'
    show
        deviceRepositoryProvider,
        pairingClientProvider,
        syncServerNetworkPolicyProvider;

class _DiscoveryPairingClient extends PairingClientImpl {
  @override
  Future<Device> ping(String address) async => Device(
    deviceId: 'peer-1',
    name: '邻居设备',
    platform: DevicePlatform.windows,
    address: address,
  );
}

/// 可控的假发现服务：测试手动注入上下线事件
class FakeDeviceDiscovery implements DeviceDiscovery {
  final StreamController<DiscoveryEvent> _events =
      StreamController<DiscoveryEvent>.broadcast();

  bool advertising = false;
  Device? advertisedSelf;
  int? advertisedPort;

  void emitFound(Device device) => _events.add(DeviceFound(device));
  void emitLost(String deviceId) => _events.add(DeviceLost(deviceId));

  @override
  Future<void> startAdvertising({
    required Device self,
    required int port,
  }) async {
    advertising = true;
    advertisedSelf = self;
    advertisedPort = port;
  }

  @override
  Future<void> stopAdvertising() async => advertising = false;

  @override
  Stream<DiscoveryEvent> discover() => _events.stream;

  @override
  Future<void> stopDiscovery() async {}
}

/// 内存版安全存储（测试环境无插件通道）
class MemorySecureStorage extends SecureStorage {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;

  @override
  Future<void> delete(String key) async => _map.remove(key);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  /// 组装测试容器（统一 override 基础设施依赖）
  Future<ProviderContainer> createContainer(
    AppDatabase db, {
    FakeDeviceDiscovery? discovery,
    PairingClient? pairingClient,
  }) async {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        secureStorageProvider.overrideWithValue(MemorySecureStorage()),
        syncServerNetworkPolicyProvider.overrideWithValue(
          const Stream<bool>.empty(),
        ),
        deviceDiscoveryProvider.overrideWithValue(
          discovery ?? FakeDeviceDiscovery(),
        ),
        if (pairingClient != null)
          pairingClientProvider.overrideWithValue(pairingClient),
      ],
    );
    return container;
  }

  test('start：身份加载 → 服务启动 → mDNS 广播携带端口', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final discovery = FakeDeviceDiscovery();
    final container = await createContainer(db, discovery: discovery);
    addTearDown(container.dispose);
    addTearDown(db.close);

    final controller = container.read(devicesControllerProvider.notifier);
    final ok = await controller.start();

    expect(ok, isTrue);
    expect(discovery.advertising, isTrue);
    expect(discovery.advertisedPort, greaterThan(0));
    expect(discovery.advertisedSelf!.deviceId, isNotEmpty);

    final state = container.read(devicesControllerProvider);
    expect(state.serviceRunning, isTrue);
    expect(state.self, isNotNull);
    expect(state.localAddress, isNotNull);
    await container.read(pairingServerProvider).stop();
  });

  test('发现事件：附近设备入列 / 排除本机 / 离线移除', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final discovery = FakeDeviceDiscovery();
    final container = await createContainer(
      db,
      discovery: discovery,
      pairingClient: _DiscoveryPairingClient(),
    );
    addTearDown(container.dispose);
    addTearDown(db.close);

    final controller = container.read(devicesControllerProvider.notifier);
    await controller.start();
    await container.read(pairingServerProvider).stop();
    final self = container.read(devicesControllerProvider).self!;

    // 陌生设备 → 出现在附近列表
    discovery.emitFound(
      const Device(
        deviceId: 'peer-1',
        name: '邻居设备',
        platform: DevicePlatform.windows,
        address: '192.168.1.9:1234',
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    var state = container.read(devicesControllerProvider);
    expect(state.nearbyUnpaired.map((d) => d.deviceId), ['peer-1']);

    // 本机（自己收到自己的广播）→ 排除
    discovery.emitFound(self);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    state = container.read(devicesControllerProvider);
    expect(state.nearbyUnpaired.length, 1);

    // 离线 → 移除
    discovery.emitLost('peer-1');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    state = container.read(devicesControllerProvider);
    expect(state.nearbyUnpaired, isEmpty);
  });

  test('配对模式：生成 6 位验证码并展示 / 取消清除', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await createContainer(db);
    addTearDown(container.dispose);
    addTearDown(db.close);

    final controller = container.read(devicesControllerProvider.notifier);
    await controller.start();
    await container.read(pairingServerProvider).stop();

    controller.enablePairingMode();
    var state = container.read(devicesControllerProvider);
    expect(state.invite, isNotNull);
    expect(state.invite!.code, hasLength(6));
    expect(state.invite!.isValid, isTrue);

    controller.disablePairingMode();
    state = container.read(devicesControllerProvider);
    expect(state.invite, isNull);
  });

  test('pairWith：验证码正确时落库为已配对', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await createContainer(db);
    addTearDown(container.dispose);
    addTearDown(db.close);

    // 对端（接收方）真实 HTTP 服务
    final remote = PairingServerImpl()
      ..self = const Device(
        deviceId: 'remote-1',
        name: '对端 Mac',
        platform: DevicePlatform.macOS,
      );
    await remote.start();
    addTearDown(remote.stop);
    final code = remote.enterPairingMode();

    final controller = container.read(devicesControllerProvider.notifier);
    await controller.start();
    await container.read(pairingServerProvider).stop();

    final ok = await controller.pairWith(
      Device(
        deviceId: 'remote-1',
        name: '对端 Mac',
        platform: DevicePlatform.macOS,
        address: '127.0.0.1:${remote.port}',
      ),
      code,
    );

    expect(ok, isTrue);
    expect(
      await container.read(deviceRepositoryProvider).getDevice('remote-1'),
      isNotNull,
    );
  });

  test('pairWith：验证码错误返回失败并带原因', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await createContainer(db);
    addTearDown(container.dispose);
    addTearDown(db.close);

    final remote = PairingServerImpl()
      ..self = const Device(
        deviceId: 'remote-x',
        name: 'X',
        platform: DevicePlatform.linux,
      );
    await remote.start();
    remote.enterPairingMode();
    addTearDown(remote.stop);

    final controller = container.read(devicesControllerProvider.notifier);
    await controller.start();
    await container.read(pairingServerProvider).stop();

    final ok = await controller.pairWith(
      Device(
        deviceId: 'remote-x',
        name: 'X',
        platform: DevicePlatform.linux,
        address: '127.0.0.1:${remote.port}',
      ),
      '999999',
    );

    expect(ok, isFalse);
    expect(container.read(devicesControllerProvider).error, contains('验证码错误'));
  });

  test('unpair：删除设备记录', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await createContainer(db);
    addTearDown(container.dispose);
    addTearDown(db.close);

    await container
        .read(deviceRepositoryProvider)
        .upsertDevice(
          const Device(
            deviceId: 'remote-y',
            name: 'Y',
            platform: DevicePlatform.windows,
            pairStatus: PairStatus.paired,
          ),
        );

    final controller = container.read(devicesControllerProvider.notifier);
    await controller.unpair('remote-y');

    expect(
      await container.read(deviceRepositoryProvider).getDevice('remote-y'),
      isNull,
    );
  });
}
