import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/data/local/keys/sync_storage_keys.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_protocol.dart';

class _ControlledStorage extends LocalStorage {
  _ControlledStorage(super.prefs);

  final writes = <String>[];
  Completer<void>? gate;
  bool saveSucceeds = true;

  @override
  Future<bool> setString(String key, String value) async {
    writes.add(value);
    await gate?.future;
    // SharedPreferences 可能先更新内存缓存，再返回磁盘保存失败。
    await super.setString(key, value);
    return saveSucceeds;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<DeviceIdentityStore> createStore() async {
    final prefs = await SharedPreferences.getInstance();
    return DeviceIdentityStore(LocalStorage(prefs));
  }

  test('首次生成 UUID v4 并持久化，二次加载保持一致', () async {
    final store = await createStore();

    final first = await store.load();
    expect(
      first.deviceId,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(first.name, isNotEmpty);
    expect(first.platform, DeviceIdentityStore.currentPlatform);

    final second = await store.load();
    expect(second.deviceId, first.deviceId); // 稳定
  });

  test('rename 更新名称并持久化', () async {
    final store = await createStore();

    await store.load();
    await store.rename('客厅的 Mac');

    final reloaded = await store.load();
    expect(reloaded.name, '客厅的 Mac');
  });

  test('首次并发加载共享一次持久化，广播和事件始终使用同一身份', () async {
    final storage = _ControlledStorage(await SharedPreferences.getInstance())
      ..gate = Completer<void>();
    final store = DeviceIdentityStore(storage);
    final loads = List.generate(8, (_) => store.load());
    storage.gate!.complete();
    final identities = await Future.wait(loads);
    expect(storage.writes, hasLength(1));
    expect(
      identities.map((identity) => identity.deviceId).toSet(),
      hasLength(1),
    );
    expect(
      (await DeviceIdentityStore(storage).load()).deviceId,
      identities.first.deviceId,
    );
  });

  test('身份保存失败不发布临时身份，重试必须重新持久化同一个 ID', () async {
    final storage = _ControlledStorage(await SharedPreferences.getInstance())
      ..saveSucceeds = false;
    final store = DeviceIdentityStore(storage);
    await expectLater(store.load(), throwsA(isA<CacheException>()));
    expect(store.cachedDeviceId, isNull);
    await expectLater(store.load(), throwsA(isA<CacheException>()));
    storage.saveSucceeds = true;
    final identity = await store.load();
    expect(storage.writes, hasLength(3));
    expect(storage.writes.toSet(), {identity.deviceId});
  });

  test('空白身份修复为持久身份，正常旧身份保持不变', () async {
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setString(SyncStorageKeys.deviceId, '   ');
    final first = await DeviceIdentityStore(storage).load();
    expect(first.deviceId.trim(), isNotEmpty);
    expect(storage.getString(SyncStorageKeys.deviceId), first.deviceId);
    expect(
      (await DeviceIdentityStore(storage).load()).deviceId,
      first.deviceId,
    );
  });

  test('toDevice 生成通用设备实体', () async {
    final store = await createStore();
    final identity = await store.load();

    final device = identity.toDevice(address: '192.168.1.5:1234');
    expect(device.deviceId, identity.deviceId);
    expect(device.name, identity.name);
    expect(device.platform, identity.platform);
    expect(device.address, '192.168.1.5:1234');
    expect(device.pairStatus, PairStatus.unpaired);
  });

  test('重装生成新事件身份并沿用设备指纹，普通探测不发送指纹', () async {
    const fingerprint = '1234567890abcdef1234567890abcdef';
    Future<DeviceIdentity> installation() async {
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorage(await SharedPreferences.getInstance());
      return DeviceIdentityStore(
        storage,
        loadPairingFingerprint: () async => fingerprint,
      ).load();
    }

    final old = await installation();
    final fresh = await installation();
    expect(fresh.deviceId, isNot(old.deviceId));
    expect(old.pairingFingerprint, fingerprint);
    expect(fresh.pairingFingerprint, fingerprint);

    final device = fresh.toDevice().copyWith(platform: DevicePlatform.android);
    expect(
      PairingProtocol.deviceToJson(device),
      isNot(contains('pairingFingerprint')),
    );
    expect(
      PairingProtocol.deviceFromJson(
        PairingProtocol.deviceToJson(device, includePairingFingerprint: true),
      ).pairingFingerprint,
      fingerprint,
    );
  });
}
