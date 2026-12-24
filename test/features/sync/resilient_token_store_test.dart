import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/secure_storage.dart';
import 'package:flutter_starter/features/sync/data/local/keys/sync_storage_keys.dart';
import 'package:flutter_starter/features/sync/identity/data/resilient_token_store.dart';

class _SecureStorage extends SecureStorage {
  String? value = 'old-token';
  bool locked = false;
  Completer<String?>? pendingRead;

  @override
  Future<String?> read(String key) =>
      pendingRead?.future ?? Future.value(value);

  @override
  Future<void> write(String key, String value) async {
    if (locked) throw StateError('Keychain owner changed');
    this.value = value;
  }

  @override
  Future<void> delete(String key) async {
    if (locked) throw StateError('Keychain owner changed');
    value = null;
  }
}

class _FailingLocalStorage extends LocalStorage {
  _FailingLocalStorage(super.prefs);

  @override
  Future<bool> setString(String key, String value) async => false;
}

void main() {
  const deviceId = 'peer';
  const key = '${SyncStorageKeys.deviceTokenPrefix}$deviceId';
  late LocalStorage local;
  late _SecureStorage secure;
  late ResilientSyncTokenStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    local = LocalStorage(await SharedPreferences.getInstance());
    secure = _SecureStorage();
    store = ResilientSyncTokenStore(secure, local);
  });

  test('解除配对后即使 Keychain 无法删除或覆写，重启也不恢复旧令牌', () async {
    await local.setString(key, 'old-token');
    secure.locked = true;

    await store.delete(deviceId);

    expect(secure.value, 'old-token');
    expect(await store.read(deviceId), isNull);
    final restarted = ResilientSyncTokenStore(secure, local);
    expect(await restarted.read(deviceId), isNull);
    expect(await restarted.listDeviceIds(), isEmpty);
    expect(local.getString(key), '');
  });

  test('重新配对覆盖撤销标记，优先使用新令牌', () async {
    await store.delete(deviceId);
    await store.write(deviceId, 'new-token');

    expect(await store.read(deviceId), 'new-token');
    expect(await store.listDeviceIds(), [deviceId]);
  });

  test('首次读取旧 Keychain 令牌时迁移到本地备份', () async {
    expect(await store.read(deviceId), 'old-token');
    expect(local.getString(key), 'old-token');
  });

  test('等待旧 Keychain 读取期间解除配对，迟到结果不能覆盖撤销标记', () async {
    secure.pendingRead = Completer<String?>();
    final reading = store.read(deviceId);
    await store.delete(deviceId);
    secure.pendingRead!.complete('old-token');

    expect(await reading, isNull);
    expect(local.getString(key), '');
  });

  test('等待旧 Keychain 读取期间重新配对，迟到结果不能覆盖新令牌', () async {
    secure.pendingRead = Completer<String?>();
    final reading = store.read(deviceId);
    await store.write(deviceId, 'new-token');
    secure.pendingRead!.complete('old-token');

    expect(await reading, 'new-token');
    expect(local.getString(key), 'new-token');
  });

  test('等待 Keychain 空结果期间重新配对，读取仍返回新的本地令牌', () async {
    secure.pendingRead = Completer<String?>();
    final reading = store.read(deviceId);
    await store.write(deviceId, 'new-token');
    secure.pendingRead!.complete(null);

    expect(await reading, 'new-token');
  });

  test('本地写入返回 false 时不报告配对或撤销成功', () async {
    final failing = ResilientSyncTokenStore(
      secure,
      _FailingLocalStorage(await SharedPreferences.getInstance()),
    );
    await expectLater(
      failing.write(deviceId, 'new-token'),
      throwsA(isA<CacheException>()),
    );
    await expectLater(failing.delete(deviceId), throwsA(isA<CacheException>()));
    expect(secure.value, 'old-token');
  });
}
