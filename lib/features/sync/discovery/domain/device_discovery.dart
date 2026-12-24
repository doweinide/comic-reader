import '../../domain/entities/device.dart';

/// 发现事件（设备上线 / 下线）
sealed class DiscoveryEvent {
  const DiscoveryEvent();
}

/// 发现新设备（或已在线设备信息刷新）
class DeviceFound extends DiscoveryEvent {
  const DeviceFound(this.device);

  final Device device;
}

/// 设备离线（mDNS 服务消失）
class DeviceLost extends DiscoveryEvent {
  const DeviceLost(this.deviceId);

  final String deviceId;
}

/// 设备发现契约（Phase 8，基于 mDNS / Bonjour）
///
/// 去中心化设计：每台设备同时广播自己并发现邻居，
/// 不依赖固定的"主服务器"。
abstract class DeviceDiscovery {
  /// 开始广播本机服务（局域网内可被发现）
  ///
  /// [self] 本机设备信息；[port] 本机配对服务端口。
  Future<void> startAdvertising({required Device self, required int port});

  /// 停止广播
  Future<void> stopAdvertising();

  /// 监听局域网内的设备（持续流，含上下线事件）
  Stream<DiscoveryEvent> discover();

  /// 停止发现
  Future<void> stopDiscovery();
}
