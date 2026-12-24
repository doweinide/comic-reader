/// 运行平台
enum DevicePlatform { windows, macOS, iOS, android, linux }

/// 配对状态
enum PairStatus {
  /// 未配对
  unpaired,

  /// 配对中（等待验证码 / 用户确认）
  pairing,

  /// 已配对（受信任设备）
  paired,

  /// 已拉黑（拒绝连接）
  blocked,
}

/// 同步设备（设备即节点：每台设备都是对等的 Sync Node）
class Device {
  const Device({
    required this.deviceId,
    required this.name,
    required this.platform,
    this.appVersion,
    this.address,
    this.pairStatus = PairStatus.unpaired,
    this.lastSeenAt,
    this.pairingFingerprint,
  });

  /// 设备唯一标识（首次启动生成，持久化）
  final String deviceId;

  /// 设备名称（如 "Lan 的 MacBook Pro"）
  final String name;

  final DevicePlatform platform;

  /// 应用版本
  final String? appVersion;

  /// 网络地址（`ip:port`）
  final String? address;

  final PairStatus pairStatus;

  /// 最近一次在线时间
  final DateTime? lastSeenAt;

  /// Optional app-scoped value sent only during the pairing-code exchange.
  final String? pairingFingerprint;

  Device copyWith({
    String? deviceId,
    String? name,
    DevicePlatform? platform,
    String? appVersion,
    String? address,
    PairStatus? pairStatus,
    DateTime? lastSeenAt,
  }) => Device(
    deviceId: deviceId ?? this.deviceId,
    name: name ?? this.name,
    platform: platform ?? this.platform,
    appVersion: appVersion ?? this.appVersion,
    address: address ?? this.address,
    pairStatus: pairStatus ?? this.pairStatus,
    lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    pairingFingerprint: pairingFingerprint,
  );
}
