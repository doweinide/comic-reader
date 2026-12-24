/// 单设备调度状态
enum DeviceSyncRunStatus { idle, syncing, synced, failed, skipped, canceled }

/// 调度器视角的单设备同步状态（与全局 SyncStatus 解耦）
class DeviceSyncState {
  const DeviceSyncState({
    required this.deviceId,
    required this.status,
    this.error,
    this.lastRunAt,
  });

  final String deviceId;
  final DeviceSyncRunStatus status;
  final String? error;
  final DateTime? lastRunAt;
}

/// 自动同步调度器契约（P0）
///
/// 由启动、Outbox 变更、设备在线、系统网络恢复或策略开启触发；
/// 元数据成功后可按收藏/最近阅读规划文件，每设备独立执行。
abstract class SyncScheduler {
  /// 启动监听（幂等）
  Future<void> start();

  /// 停止监听
  Future<void> stop();

  /// 本地 Outbox 有新事件时调用（防抖合并后触发同步）
  void notifyOutboxActivity();

  /// Newly indexed pages or verified chapters can exchange indexes with peers.
  /// Indexing in the background does not resume a user-cancelled sync.
  void notifyIndexAvailability();

  /// 手动请求与某设备同步
  Future<void> requestSync(String deviceId, {bool force = false});

  /// 取消当前与排队的元数据同步，停止轮询/重试，直到新本地变更或手动同步。
  Future<void> cancelSync({String? deviceId});

  /// 手动同步入口恢复该设备的自动调度，但本身不额外创建一次同步。
  void resumeSync(String deviceId);

  /// 各设备调度状态流
  Stream<Map<String, DeviceSyncState>> watchDeviceStates();

  /// 当前各设备状态快照
  Map<String, DeviceSyncState> get deviceStates;
}
