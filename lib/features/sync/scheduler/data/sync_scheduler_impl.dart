import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import '../../../../core/utils/logger.dart';
import '../../domain/sync_constants.dart';
import '../../domain/sync_cancellation.dart';
import '../../domain/sync_failure.dart';
import '../../domain/entities/device.dart';
import '../../connectivity/domain/device_connectivity.dart';
import '../../domain/repositories/device_repository.dart';
import '../../metadata/domain/sync_service.dart';
import '../domain/sync_scheduler.dart';

/// 每台设备独立冷却、退避。取消或停止时让旧请求失效，直到它退出才允许下一轮。
class _DeviceSchedule {
  int revision = 0;
  DateTime? lastSuccess;
  int _attempts = 0;
  DateTime? _retryAt;

  void resetRetry() {
    _attempts = 0;
    _retryAt = null;
  }

  Duration? waitTime(Duration minInterval) {
    final now = DateTime.now();
    final retry = _retryAt;
    if (retry != null && retry.isAfter(now)) return retry.difference(now);
    final next = lastSuccess?.add(minInterval);
    if (next != null && next.isAfter(now)) return next.difference(now);
    return null;
  }

  Duration? retry(Duration initialDelay) {
    if (_attempts >= SyncConstants.syncMaxRetries) return null;
    final delay = initialDelay * (1 << _attempts);
    _attempts++;
    _retryAt = DateTime.now().add(delay);
    return delay;
  }
}

/// [SyncScheduler] 实现（P0：可靠自动同步）
///
/// 触发源：
/// 1. Outbox 有新本地事件（[notifyOutboxActivity]）
/// 2. 设备连通性变为 reachable（Connectivity 流）
/// 3. 系统网络恢复（connectivity_plus）
///
/// 行为：
/// - 触发经 debounce 合并，避免抖动
/// - 每设备独立队列 / 最小间隔，互不阻塞
/// - 定期拉取远端变更，连接异常按有限退避重试
/// - 单设备失败只记该设备状态，不污染全局
class SyncSchedulerImpl implements SyncScheduler {
  SyncSchedulerImpl({
    required this._syncService,
    required this._deviceRepository,
    required this._connectivity,
    this._systemConnectivity,
    Duration? debounce,
    Duration? minInterval,
    Duration? pollInterval,
    Duration? retryDelay,
    this._transferBusy,
    this._resumeTransfers,
  }) : _debounce = debounce ?? SyncConstants.syncTriggerDebounce,
       _minInterval = minInterval ?? SyncConstants.syncMinIntervalPerDevice,
       _pollInterval = pollInterval ?? SyncConstants.syncPollInterval,
       _retryDelay = retryDelay ?? SyncConstants.syncRetryDelay;

  final SyncService _syncService;
  final DeviceRepository _deviceRepository;
  final DeviceConnectivity _connectivity;

  /// 文件传输是否进行中（进行中时跳过自动元数据同步，避免假超时）
  final bool Function()? _transferBusy;

  final Future<void> Function(String deviceId)? _resumeTransfers;

  /// 系统网络监听（可为 null：测试环境 / 桌面无插件）
  final Connectivity? _systemConnectivity;
  final Duration _debounce;
  final Duration _minInterval;
  final Duration _pollInterval;
  final Duration _retryDelay;

  final Map<String, DeviceSyncState> _deviceStates = {};
  final Map<String, _DeviceSchedule> _schedules = {};
  final Set<String> _syncing = {};
  final Set<String> _dirty = {};
  final Set<String> _online = {};
  final Set<String> _canceled = {};
  StreamSubscription<Map<String, DeviceReachability>>? _reachSub;
  StreamSubscription<List<ConnectivityResult>>? _netSub;
  Timer? _debounceTimer;
  Timer? _deferredTimer;
  Timer? _pollTimer;
  Timer? _networkTimer;
  DateTime? _deferredAt;

  bool _running = false;
  final StreamController<Map<String, DeviceSyncState>> _stateController =
      StreamController<Map<String, DeviceSyncState>>.broadcast();

  _DeviceSchedule _scheduleFor(String id) =>
      _schedules.putIfAbsent(id, _DeviceSchedule.new);

  @override
  Stream<Map<String, DeviceSyncState>> watchDeviceStates() =>
      _stateController.stream;

  @override
  Map<String, DeviceSyncState> get deviceStates =>
      Map.unmodifiable(_deviceStates);

  @override
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _online.addAll(_connectivity.onlineIds);
    _reachSub = _connectivity.watchAll().listen(_onReachability);
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      _wakeFileQueues(_connectivity.onlineIds);
      _queueOnline();
    });
    final system = _systemConnectivity;
    if (system != null) {
      try {
        _netSub = system.onConnectivityChanged.listen(
          _onNetwork,
          onError: (Object e) => AppLogger.w('自动同步网络状态未知，等待后续恢复事件', e),
        );
      } catch (e) {
        AppLogger.w('网络状态监听不可用（桌面端 / 测试环境可忽略）', e);
        _netSub = null;
      }
    }
    _wakeFileQueues(_online);
    // 停止前的请求可能尚未退出，仍为当前在线设备保留一次启动任务。
    _dirty.addAll(_online.difference(_canceled));
    if (_dirty.isNotEmpty) _schedule();
    AppLogger.i('自动同步调度器已启动');
  }

  @override
  Future<void> stop() async {
    _running = false;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _deferredTimer?.cancel();
    _deferredTimer = null;
    _deferredAt = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _dirty.clear();
    _online.clear();
    _networkTimer?.cancel();
    _networkTimer = null;
    for (final schedule in _schedules.values) {
      schedule.revision++;
      schedule.resetRetry();
    }
    final reach = _reachSub;
    final network = _netSub;
    _reachSub = null;
    _netSub = null;
    await reach?.cancel();
    try {
      await network?.cancel();
    } catch (_) {
      // 测试环境 / 插件未就绪时 cancel 可能触碰 platform channel
    }
  }

  @override
  void notifyOutboxActivity() {
    if (!_running) return;
    _canceled.clear();
    // 保留同步期间新产生的本地变更；轮询和传输完成本身不是新变更。
    _queueOnline(includeSyncing: true);
  }

  @override
  void notifyIndexAvailability() => _queueOnline(includeSyncing: true);

  @override
  Future<void> requestSync(String deviceId, {bool force = false}) async {
    if (!_running) return;
    resumeSync(deviceId);
    if (force) _scheduleFor(deviceId).lastSuccess = null;
    await _runDevice(deviceId);
  }

  @override
  void resumeSync(String deviceId) {
    _canceled.remove(deviceId);
    _scheduleFor(deviceId).resetRetry();
  }

  @override
  Future<void> cancelSync({String? deviceId}) async {
    final targets = deviceId == null
        ? {
            ..._connectivity.onlineIds,
            ..._online,
            ..._dirty,
            ..._syncing,
            ..._deviceStates.keys,
          }
        : {deviceId};
    for (final id in targets) {
      _canceled.add(id);
      _dirty.remove(id);
      final schedule = _scheduleFor(id);
      schedule.resetRetry();
      schedule.revision++;
      _setState(id, DeviceSyncRunStatus.canceled, clearError: true);
    }
    await _syncService.cancelSync(deviceId: deviceId);
  }

  void _onReachability(Map<String, DeviceReachability> snapshot) {
    if (!_running) return;
    final online = {
      for (final entry in snapshot.entries)
        if (entry.value.isOnline) entry.key,
    };
    final newlyOnline = online.difference(_online);
    _online
      ..clear()
      ..addAll(online);
    if (newlyOnline.isEmpty) return;
    _wakeFileQueues(newlyOnline);
    _dirty.addAll(
      newlyOnline.where(
        (id) => !_syncing.contains(id) && !_canceled.contains(id),
      ),
    );
    for (final id in newlyOnline) {
      _scheduleFor(id).resetRetry();
    }
    _schedule();
  }

  void _onNetwork(List<ConnectivityResult> results) {
    if (!_running) return;
    final online = results.any((r) => r != ConnectivityResult.none);
    _networkTimer?.cancel();
    if (!online) return;
    // 网络恢复需等待 DHCP / mDNS。独立计时，避免本地编辑取消文件队列唤醒。
    _networkTimer = Timer(SyncConstants.syncNetworkRestoreDelay, () {
      if (!_running) return;
      _wakeFileQueues(_connectivity.onlineIds);
      _queueOnline();
    });
  }

  void _wakeFileQueues(Set<String> peers) {
    final resume = _resumeTransfers;
    if (!_running || resume == null) return;
    for (final peer in peers.difference(_canceled)) {
      unawaited(resume(peer));
    }
  }

  void _queueOnline({bool includeSyncing = false}) {
    if (!_running) return;
    _dirty.addAll(
      _connectivity.onlineIds.where(
        (id) =>
            !_canceled.contains(id) &&
            (includeSyncing || !_syncing.contains(id)),
      ),
    );
    if (includeSyncing) {
      _dirty.addAll(_syncing.where((id) => !_canceled.contains(id)));
    }
    if (_dirty.isNotEmpty) _schedule();
  }

  void _schedule() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounce, () {
      if (!_running) return;
      _drain();
    });
  }

  // 忙碌或最小间隔不能吃掉触发；保留最近一次待执行时间。
  void _defer(Duration delay) {
    if (!_running) return;
    final at = DateTime.now().add(delay);
    if (_deferredAt != null && !_deferredAt!.isAfter(at)) return;
    _deferredTimer?.cancel();
    _deferredAt = at;
    _deferredTimer = Timer(delay, () {
      _deferredAt = null;
      _deferredTimer = null;
      if (_running) _drain();
    });
  }

  void _drain() {
    if (!_running || _dirty.isEmpty) return;
    // 先取走本批任务。冷却、传输占用和执行期间的新变更都留给下一批。
    // 真正开始前按 ID 复核配对，无需在每次延迟唤醒时读取全部设备。
    final targets = _dirty.toList(growable: false);
    _dirty.clear();
    for (final id in targets) {
      unawaited(_runDevice(id));
    }
  }

  Future<void> _runDevice(String deviceId) async {
    if (!_running || _canceled.contains(deviceId)) return;
    if (_syncing.contains(deviceId)) {
      _dirty.add(deviceId); // 跑完后再看
      return;
    }
    final schedule = _scheduleFor(deviceId);
    final wait = schedule.waitTime(_minInterval);
    if (wait != null) {
      _dirty.add(deviceId);
      _defer(wait);
      return;
    }
    // 文件传输占用局域网时不做自动元数据同步：
    // 探测/同步会与传输抢带宽，表现为假「连接超时」。
    if (_transferBusy?.call() == true) {
      _dirty.add(deviceId);
      _defer(
        _debounce > Duration.zero
            ? _debounce
            : const Duration(milliseconds: 25),
      );
      return;
    }

    _dirty.remove(deviceId);
    _syncing.add(deviceId);
    final revision = schedule.revision;
    bool isCurrent() => _running && schedule.revision == revision;
    try {
      final peer = await _deviceRepository.getDevice(deviceId);
      if (!isCurrent()) return;
      if (peer == null || peer.pairStatus != PairStatus.paired) {
        _setState(deviceId, DeviceSyncRunStatus.skipped, clearError: true);
        return;
      }
      _setState(deviceId, DeviceSyncRunStatus.syncing);
      await _syncService.syncWithDevice(deviceId);
      if (!isCurrent()) return;
      schedule.lastSuccess = DateTime.now();
      schedule.resetRetry();
      _setState(deviceId, DeviceSyncRunStatus.synced, clearError: true);
    } catch (e) {
      if (!isCurrent()) return;
      if (e is SyncCancelledException) {
        _canceled.add(deviceId);
        _dirty.remove(deviceId);
        _setState(deviceId, DeviceSyncRunStatus.canceled, clearError: true);
        return;
      }
      AppLogger.d('调度同步失败（$deviceId）：$e');
      final transient =
          e is SyncFailure &&
          (e.kind == SyncFailureKind.connection ||
              e.kind == SyncFailureKind.network);
      // 仅连接类失败可能由传输占用引起；协议、鉴权或应用失败必须正常
      // 收尾，不能因为此时恰有文件流就隐藏错误并无限重新入队。
      if (transient && _transferBusy?.call() == true) {
        _setState(deviceId, DeviceSyncRunStatus.idle, clearError: true);
        _dirty.add(deviceId);
      } else {
        _setState(deviceId, DeviceSyncRunStatus.failed, error: '$e');
        if (transient) {
          final delay = schedule.retry(_retryDelay);
          if (delay != null) {
            _dirty.add(deviceId);
            _defer(delay);
          }
        }
      }
    } finally {
      _syncing.remove(deviceId);
      // 期间又有变更 → 再排一轮
      if (_running && _dirty.contains(deviceId)) {
        _schedule();
      }
    }
  }

  void _setState(
    String deviceId,
    DeviceSyncRunStatus status, {
    String? error,
    bool clearError = false,
  }) {
    final existing = _deviceStates[deviceId];
    _deviceStates[deviceId] = DeviceSyncState(
      deviceId: deviceId,
      status: status,
      error: clearError ? null : (error ?? existing?.error),
      lastRunAt: DateTime.now(),
    );
    if (!_stateController.isClosed) {
      _stateController.add(Map.unmodifiable(_deviceStates));
    }
  }

  Future<void> dispose() async {
    await stop();
    await _stateController.close();
  }
}
