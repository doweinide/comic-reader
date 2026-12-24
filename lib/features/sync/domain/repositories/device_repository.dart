import '../entities/device.dart';

/// 设备仓库契约（Phase 8）
///
/// 持久化「受信任设备」（已配对 / 已拉黑）；
/// 附近未配对设备由 [DeviceDiscovery] 实时提供，不经本仓库。
abstract class DeviceRepository {
  /// 监听全部已持久化设备（响应式，按最近在线倒序）
  Stream<List<Device>> watchDevices();

  /// 全部已持久化设备（一次性读取）
  Future<List<Device>> getDevices();

  /// 单个设备
  Future<Device?> getDevice(String deviceId);

  /// 写入 / 更新设备（配对完成、地址或在线时间变化时）
  Future<void> upsertDevice(Device device);

  /// Installation last verified through a successful pairing-code exchange.
  Future<String?> getPairedInstallation(String fingerprint);

  /// Replace an installation's trusted device row and update its fingerprint.
  Future<void> savePairedInstallation(
    Device device, {
    required String fingerprint,
    String? replacedDeviceId,
  });

  /// 更新最近在线时间与地址（发现 / ping 命中时）
  Future<void> touchDevice(String deviceId, {String? address});

  /// 删除设备（解除配对）
  Future<void> removeDevice(String deviceId);
}
