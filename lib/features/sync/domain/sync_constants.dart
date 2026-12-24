/// 局域网同步相关常量（Phase 8–10）
class SyncConstants {
  const SyncConstants._();

  /// mDNS 服务类型（RFC 6335：字母数字 + 连字符，≤15 字符）
  static const String mdnsServiceType = '_comicreader._tcp';

  /// 配对验证码有效期
  static const Duration pairingCodeTtl = Duration(minutes: 5);

  /// 配对验证码最大尝试次数（防暴力猜测）
  static const int pairingMaxAttempts = 5;

  /// 单次 Pull 返回的事件上限（增量分页保护）
  static const int syncEventPullLimit = 200;

  /// 流式传输本地读写缓冲（字节）
  ///
  /// 不参与 HTTP 分片：下载/上传都是单次请求 + 连续字节流，
  /// 此值只影响写盘 / 读盘粒度与进度上报频率。
  static const int transferIoBufferSize = 256 * 1024;

  /// 传输并发上限（动态调节的目标上限）
  static const int transferMaxConcurrency = 4;

  /// 传输并发下限
  static const int transferMinConcurrency = 1;

  /// 传输并发默认起点
  static const int transferDefaultConcurrency = 2;

  /// 传输失败重试上限（连接级：流中断后从 .part 偏移重连）
  static const int transferMaxRetries = 3;

  /// 传输重试退避起始间隔
  static const Duration transferRetryBackoff = Duration(milliseconds: 500);

  // ---- Connectivity（Discovery ≠ Online）----

  /// 确认记录有效期；超过后视为 stale，下次使用前重探
  static const Duration reachabilityTtl = Duration(seconds: 45);

  /// 后台周期探测间隔（仅对有 candidate / 曾确认过的设备）
  static const Duration connectivityProbeInterval = Duration(seconds: 30);

  /// 周期探测并发上限
  static const int connectivityProbeConcurrency = 4;

  // ---- Auto Sync Scheduler ----

  /// 触发合并窗口（Outbox / 在线 / 网络事件防抖）
  static const Duration syncTriggerDebounce = Duration(seconds: 2);

  /// 同一设备最小同步间隔（避免在线抖动反复触发）
  static const Duration syncMinIntervalPerDevice = Duration(seconds: 15);

  /// 网络恢复延迟再同步（给 DHCP / mDNS 留时间）
  static const Duration syncNetworkRestoreDelay = Duration(seconds: 3);

  /// 远端无本地变更通知时，仍需定期拉取其阅读数据。
  static const Duration syncPollInterval = Duration(seconds: 30);

  /// 短暂断网/连接重置后按退避间隔重试，避免等待下一次编辑或发现事件。
  static const Duration syncRetryDelay = Duration(seconds: 3);
  static const int syncMaxRetries = 3;

  // ---- Nearby devices（mDNS Lost 可能丢失，靠 TTL 兜底）----

  /// 附近设备条目存活时间：超过未再发现则从列表移除
  static const Duration nearbyDeviceTtl = Duration(seconds: 90);

  /// 附近设备过期清扫周期
  static const Duration nearbySweepInterval = Duration(seconds: 15);
}
