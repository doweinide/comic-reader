import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../domain/entities/device.dart';
import 'local/keys/sync_storage_keys.dart';

/// Sync 本地数据源：封装 Drift Device DAO 与 Row ↔ Entity 转换（Phase 8）
class DeviceLocalDataSource {
  DeviceLocalDataSource(this._db);

  final AppDatabase _db;

  DeviceDao get _dao => _db.deviceDao;

  Device _toEntity(DeviceRow row) => Device(
    deviceId: row.deviceId,
    name: row.name,
    platform: _platformOf(row.platform),
    appVersion: row.appVersion,
    address: row.address,
    pairStatus: _statusOf(row.pairStatus),
    lastSeenAt: row.lastSeenAt,
  );

  static DevicePlatform _platformOf(String name) {
    final lower = name.toLowerCase();
    for (final p in DevicePlatform.values) {
      if (p.name.toLowerCase() == lower) return p;
    }
    return DevicePlatform.linux;
  }

  static PairStatus _statusOf(String name) {
    for (final s in PairStatus.values) {
      if (s.name == name) return s;
    }
    return PairStatus.unpaired;
  }

  Stream<List<Device>> watchAll() =>
      _dao.watchAll().map((rows) => rows.map(_toEntity).toList());

  Future<List<Device>> getAll() async =>
      (await _dao.getAll()).map(_toEntity).toList();

  Future<Device?> getByDeviceId(String id) async {
    final row = await _dao.getByDeviceId(id);
    return row == null ? null : _toEntity(row);
  }

  Future<void> upsert(Device device) => _dao.upsert(
    DevicesCompanion.insert(
      deviceId: device.deviceId,
      name: device.name,
      platform: device.platform.name,
      appVersion: Value(device.appVersion),
      address: Value(device.address),
      pairStatus: device.pairStatus.name,
      pairedAt: Value(
        device.pairStatus == PairStatus.paired
            ? (device.lastSeenAt ?? DateTime.now())
            : null,
      ),
      lastSeenAt: Value(device.lastSeenAt),
    ),
  );

  Future<String?> getPairedInstallation(String fingerprint) =>
      _db.appSettingDao.get(SyncStorageKeys.pairedInstallation(fingerprint));

  Future<void> savePairedInstallation(
    Device device, {
    required String fingerprint,
    String? replacedDeviceId,
  }) => _db.transaction(() async {
    await upsert(device);
    await _db.appSettingDao.set(
      SyncStorageKeys.pairedInstallation(fingerprint),
      device.deviceId,
    );
    if (replacedDeviceId != null) await remove(replacedDeviceId);
  });

  /// 更新在线时间与地址（保留其余字段）
  Future<void> touch(String deviceId, {String? address, DateTime? seenAt}) {
    final now = seenAt ?? DateTime.now();
    return (_db.update(
      _db.devices,
    )..where((t) => t.deviceId.equals(deviceId))).write(
      DevicesCompanion(
        address: address == null ? const Value.absent() : Value(address),
        lastSeenAt: Value(now),
      ),
    );
  }

  Future<void> remove(String deviceId) => _dao.removeByDeviceId(deviceId);
}
