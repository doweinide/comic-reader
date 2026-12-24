import '../../domain/entities/device.dart';

/// 配对协议 DTO（Phase 8，HTTP JSON）
///
/// GET  /ping          → 设备信息（连接测试）
/// POST /pair/confirm  → 配对（验证码 + 发起方信息 → token）
///
/// 错误统一返回 `{"error": "原因"}`。
class PairingProtocol {
  const PairingProtocol._();

  static Map<String, dynamic> deviceToJson(
    Device device, {
    bool includePairingFingerprint = false,
  }) => {
    'deviceId': device.deviceId,
    'name': device.name,
    'platform': device.platform.name,
    if (device.appVersion != null) 'appVersion': device.appVersion,
    // 发起方带上自己的服务地址，接收方落库后才能反向同步
    if (device.address != null) 'address': device.address,
    if (includePairingFingerprint && device.platform == DevicePlatform.android)
      'pairingFingerprint': ?device.pairingFingerprint,
  };

  static Device deviceFromJson(Map<String, dynamic> json) => Device(
    deviceId: json['deviceId'] as String,
    name: json['name'] as String? ?? '未知设备',
    platform: _platformOf(json['platform'] as String?),
    appVersion: json['appVersion'] as String?,
    address: json['address'] as String?,
    pairingFingerprint: pairingFingerprintOf(json['pairingFingerprint']),
  );

  static String? pairingFingerprintOf(Object? value) =>
      value is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(value)
      ? value
      : null;

  static DevicePlatform _platformOf(String? name) {
    if (name == null) return DevicePlatform.linux;
    for (final p in DevicePlatform.values) {
      if (p.name == name) return p;
    }
    return DevicePlatform.linux;
  }

  /// 错误响应体
  static Map<String, dynamic> error(String reason) => {'error': reason};
}
