/// 连通性状态（与 mDNS 发现解耦）
enum Reachability {
  /// 从未探测
  unknown,

  /// 最近一次探测成功（真·在线）
  reachable,

  /// 最近一次探测失败（真·离线）
  unreachable,

  /// 曾在线，但确认记录已过期（需重探）
  stale,
}

/// 单设备连通性快照
class DeviceReachability {
  const DeviceReachability({
    required this.deviceId,
    required this.status,
    this.confirmedAddress,
    this.candidateAddress,
    this.confirmedAt,
    this.rtt,
    this.failure,
  });

  final String deviceId;
  final Reachability status;

  /// 最近一次探测成功的地址（同步/传输优先使用）
  final String? confirmedAddress;

  /// mDNS 等发现层给出的候选地址（可能已过期，仅作重探入口）
  final String? candidateAddress;

  /// 最近一次成功确认时间
  final DateTime? confirmedAt;

  /// 最近一次探测 RTT（毫秒；动态并发依据）
  final int? rtt;

  /// 最近一次失败原因（仅 unreachable）
  final String? failure;

  bool get isOnline => status == Reachability.reachable;

  DeviceReachability copyWith({
    Reachability? status,
    String? confirmedAddress,
    String? candidateAddress,
    bool clearCandidateAddress = false,
    DateTime? confirmedAt,
    int? rtt,
    String? failure,
    bool clearFailure = false,
  }) => DeviceReachability(
    deviceId: deviceId,
    status: status ?? this.status,
    confirmedAddress: confirmedAddress ?? this.confirmedAddress,
    candidateAddress: clearCandidateAddress
        ? null
        : (candidateAddress ?? this.candidateAddress),
    confirmedAt: confirmedAt ?? this.confirmedAt,
    rtt: rtt ?? this.rtt,
    failure: clearFailure ? null : (failure ?? this.failure),
  );
}

/// 设备连通性服务契约
///
/// 与 [DeviceDiscovery] 分离：
/// - Discovery 只提供地址 candidate（mDNS 可能给过期 IP）
/// - Connectivity 通过主动探测确认在线，并提供 confirmed 地址
abstract class DeviceConnectivity {
  /// 全设备连通性流（状态变化时推送完整快照）
  Stream<Map<String, DeviceReachability>> watchAll();

  /// 单设备快照
  DeviceReachability? of(String deviceId);

  /// 当前在线（reachable）的 deviceId 集合
  Set<String> get onlineIds;

  /// 更新候选地址（来自 mDNS 发现；不直接视为在线）
  void noteCandidate(String deviceId, String address);

  /// 候选消失（mDNS Lost）；不立即标离线，由探测决定
  void noteCandidateLost(String deviceId);

  /// 主动探测并确认；返回确认后的地址（失败返回 null）
  Future<String?> probe(String deviceId, {String? candidateAddress});

  /// 业务层刚用该地址成功通信 → 直接标为 reachable（跳过探测）
  ///
  /// 拉取漫画库 / 元数据同步成功后调用，避免传输前再走一轮 probe。
  void confirmReachable(String deviceId, String address);

  /// 取解析地址：优先 confirmed，其次 candidate 重探
  Future<String?> resolveAddress(String deviceId);

  /// 停止内部定时探测
  Future<void> dispose();
}
