import '../domain/entities/device.dart';
import '../domain/repositories/device_repository.dart';
import 'device_local_data_source.dart';

/// [DeviceRepository] Drift 实现（Phase 8）
class DeviceRepositoryImpl implements DeviceRepository {
  DeviceRepositoryImpl(this._local);

  final DeviceLocalDataSource _local;

  @override
  Stream<List<Device>> watchDevices() => _local.watchAll();

  @override
  Future<List<Device>> getDevices() => _local.getAll();

  @override
  Future<Device?> getDevice(String deviceId) => _local.getByDeviceId(deviceId);

  @override
  Future<void> upsertDevice(Device device) => _local.upsert(device);

  @override
  Future<String?> getPairedInstallation(String fingerprint) =>
      _local.getPairedInstallation(fingerprint);

  @override
  Future<void> savePairedInstallation(
    Device device, {
    required String fingerprint,
    String? replacedDeviceId,
  }) => _local.savePairedInstallation(
    device,
    fingerprint: fingerprint,
    replacedDeviceId: replacedDeviceId,
  );

  @override
  Future<void> touchDevice(String deviceId, {String? address}) =>
      _local.touch(deviceId, address: address);

  @override
  Future<void> removeDevice(String deviceId) => _local.remove(deviceId);
}
