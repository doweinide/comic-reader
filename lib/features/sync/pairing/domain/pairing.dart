import '../../domain/entities/device.dart';
import '../../domain/sync_constants.dart';

/// 配对凭证（验证码校验通过后双方各持一份）
class PairingCredential {
  const PairingCredential({
    required this.token,
    required this.pairedAt,
    this.peerDeviceId,
    this.peerPairingFingerprint,
  });

  /// 配对令牌（256-bit 随机 hex，后续 Phase 9/10 通信鉴权用）
  final String token;

  /// 配对完成时间
  final DateTime pairedAt;

  /// 对端真实 deviceId（confirm 响应带回）
  ///
  /// 发起方必须用它落库 / 存 token，不能用 mDNS 服务名——
  /// 两者在部分平台上可能不一致，会导致令牌键错位、同步 403。
  final String? peerDeviceId;

  final String? peerPairingFingerprint;
}

/// 配对服务端契约（接收方）
///
/// 流程（6 位验证码，Phase 8）：
/// 1. 用户在本机开启「允许配对」→ [enterPairingMode] 生成验证码并展示
/// 2. 发起方拿到码后调用本机 HTTP 接口提交（[PairingClient.confirmPairing]）
/// 3. 服务端校验通过 → 签发 token → 通过 [onPeerPaired] 通知业务层落库
abstract class PairingServer {
  /// 服务端口（start 后有效；0 表示未启动）
  int get port;

  /// 启动服务（端口由系统动态分配）
  Future<void> start();

  /// 停止服务
  Future<void> stop();

  /// 进入配对模式：生成 6 位验证码，有效期 [SyncConstants.pairingCodeTtl]
  ///
  /// 返回待展示的验证码；重复调用会重置验证码与有效期。
  String enterPairingMode();

  /// 退出配对模式（超时 / 用户取消 / 配对完成）
  void exitPairingMode();

  /// 当前是否处于配对模式
  bool get isPairingModeActive;

  /// 对端验证码校验通过时的回调（发起方设备信息 + 签发的凭证）
  ///
  /// 由实现方注入：用于落库为已配对设备。
  /// 必须在 token + 设备行都写入成功后再返回；抛错则配对 HTTP 失败，
  /// 避免「发起方已保存、接收方 UI 仍为 0 台」的不对称状态。
  set onPeerPaired(
    Future<void> Function(Device initiator, PairingCredential credential)
    callback,
  );
}

/// 配对客户端契约（发起方）
abstract class PairingClient {
  /// 连接测试：目标设备是否在线，返回其设备信息
  Future<Device> ping(String address);

  /// 提交配对请求
  ///
  /// [address] 目标设备地址（ip:port）；[code] 目标设备屏幕上显示的
  /// 6 位验证码；[initiator] 本机设备信息。
  /// 成功返回对端签发的凭证；验证码错误抛出 [PairingRejectedException]。
  Future<PairingCredential> confirmPairing({
    required String address,
    required String code,
    required Device initiator,
  });
}

/// 配对被拒绝（验证码错误 / 对端未开启配对模式 / 尝试次数超限）
class PairingRejectedException implements Exception {
  PairingRejectedException(this.reason);

  /// 拒绝原因（用户可读）
  final String reason;

  @override
  String toString() => '配对被拒绝：$reason';
}
