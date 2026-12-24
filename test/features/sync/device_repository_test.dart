import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';

void main() {
  late AppDatabase db;
  late DeviceRepositoryImpl repository;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = DeviceRepositoryImpl(DeviceLocalDataSource(db));
  });

  tearDown(() async => db.close());

  Device buildDevice({
    String id = 'device-1',
    String? nameOverride,
    String address = '192.168.1.10:8080',
    PairStatus status = PairStatus.paired,
  }) =>
      Device(
        deviceId: id,
        name: nameOverride ?? '测试设备',
        platform: DevicePlatform.macOS,
        appVersion: '1.0.0',
        address: address,
        pairStatus: status,
        lastSeenAt: DateTime(2026, 8, 16, 12),
      );

  test('upsert + getDevice 往返保留全部字段', () async {
    await repository.upsertDevice(buildDevice());

    final loaded = await repository.getDevice('device-1');
    expect(loaded, isNotNull);
    expect(loaded!.name, '测试设备');
    expect(loaded.platform, DevicePlatform.macOS);
    expect(loaded.appVersion, '1.0.0');
    expect(loaded.address, '192.168.1.10:8080');
    expect(loaded.pairStatus, PairStatus.paired);
  });

  test('同 deviceId 重复 upsert 为更新而非新增', () async {
    await repository.upsertDevice(buildDevice());
    await repository.upsertDevice(buildDevice(nameOverride: '改名后'));

    final all = await repository.getDevices();
    expect(all.length, 1);
    expect(all.first.name, '改名后');
  });

  test('watchDevices 响应式推送（upsert / remove 触发新值）', () async {
    final emitted = <List<Device>>[];
    final sub = repository.watchDevices().listen(emitted.add);
    // Drift watch 首帧异步到达
    await Future<void>.delayed(const Duration(milliseconds: 100));

    await repository.upsertDevice(buildDevice());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await repository.upsertDevice(buildDevice(id: 'device-2'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await repository.removeDevice('device-1');
    await Future<void>.delayed(const Duration(milliseconds: 100));

    await sub.cancel();
    // 初始空 + 1台 + 2台 + 1台
    expect(emitted.length, greaterThanOrEqualTo(4));
    expect(emitted.last.length, 1);
    expect(emitted.last.first.deviceId, 'device-2');
  });

  test('touchDevice 只更新在线时间与地址', () async {
    await repository.upsertDevice(buildDevice(address: '10.0.0.1:9000'));
    await repository.touchDevice('device-1', address: '10.0.0.2:9001');

    final loaded = await repository.getDevice('device-1');
    expect(loaded!.address, '10.0.0.2:9001');
    expect(loaded.name, '测试设备'); // 其余字段不变
    expect(loaded.lastSeenAt, isNotNull);
  });

  test('removeDevice 删除后 getDevice 返回 null', () async {
    await repository.upsertDevice(buildDevice());
    await repository.removeDevice('device-1');
    expect(await repository.getDevice('device-1'), isNull);
  });
}
