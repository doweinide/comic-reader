/// 同步失败分类（P1：避免 discovery / connection / auth / sync 错误互相污染 UI）
enum SyncFailureKind {
  /// 发现层失败（mDNS / 广播）
  discovery,

  /// 连接层失败（TCP 不可达 / 超时 / 地址过期）
  connection,

  /// 鉴权失败（401/403，令牌无效或对端已解除配对）
  auth,

  /// 同步协议 / 应用失败（事件应用、清单比对等）
  sync,

  /// 网络环境不满足（例如系统无网）
  network,
}

/// 结构化同步失败
///
/// UI 按 [kind] 决定展示位置与文案风格：
/// - connection / network → 设备行「离线」，不弹全局错误
/// - auth → 设备行「请重新配对」
/// - sync → 同步页错误条
/// - discovery → 设备页服务状态，不进入同步错误流
class SyncFailure implements Exception {
  const SyncFailure(
    this.kind,
    this.message, {
    this.deviceId,
    this.statusCode = 0,
  });

  final SyncFailureKind kind;
  final String message;
  final String? deviceId;
  final int statusCode;

  /// 从任意异常归类（未知异常视为 sync）
  factory SyncFailure.from(Object error, {String? deviceId}) {
    if (error is SyncFailure) return error;
    final message = '$error';
    return SyncFailure(SyncFailureKind.sync, message, deviceId: deviceId);
  }

  @override
  String toString() => message;
}
