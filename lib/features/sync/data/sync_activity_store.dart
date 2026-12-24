import 'dart:async';

import '../../../core/utils/uuid.dart';
import '../domain/entities/sync_activity.dart';
import '../domain/entities/sync_round.dart';
import '../protocol/sync_round_protocol.dart';
import '../domain/sync_exception.dart';
import '../domain/sync_failure.dart';
import '../domain/entities/sync_event.dart';
import '../domain/sync_activity_reporter.dart';
import '../domain/sync_cancellation.dart';

/// Session history only: cursors and file tasks retain their existing storage.
class SyncActivityStore implements SyncActivityReporter {
  SyncActivityStore({this.historyLimit = 40});

  final int historyLimit;
  final Map<String, SyncActivity> _activities = {};
  final Map<(String, String), String> _metadataSessions = {};
  final Map<String, int> _metadataRequests = {};
  final _changes = StreamController<List<SyncActivity>>.broadcast();
  bool _disposed = false;

  final _rounds = <String, String>{};
  Map<String, String> get roundByDevice => Map.unmodifiable(_rounds);
  String? _latestRound;
  DateTime? _latestRoundStartedAt;
  DateTime? get latestRoundStartedAt => _latestRoundStartedAt;

  /// Display the latest operation and other manual operations still running.
  /// Keep each peer's last round separately for authenticating snapshot reads.
  Map<String, String> get displayedRounds {
    final visible = {
      _latestRound,
      for (final row in _activities.values)
        if (row.isActive &&
            (row.kind == SyncActivityKind.merge || row.userInitiated))
          row.roundId,
    };
    return Map.fromEntries(
      _rounds.entries.where((pair) => visible.contains(pair.value)),
    );
  }

  void beginRound(String peer, String id) {
    if (_disposed || _rounds[peer] == id) return;
    if (_latestRound != id) {
      _latestRound = id;
      _latestRoundStartedAt = DateTime.now();
    }
    _rounds[peer] = id;
    _activities.removeWhere(
      (_, activity) =>
          activity.roundId != id &&
          (activity.deviceId == peer ||
              activity.deviceId == null && !activity.isActive),
    );
    _emit();
  }

  void showPeerRound(String id, SyncRoundNotice notice) {
    final previous = _activities[id];
    if (_disposed || previous == null) return;
    final (phase, detail) = switch (notice.phase) {
      SyncRoundPhase.metadata => (SyncActivityPhase.pulling, '正在与对端交换阅读数据'),
      SyncRoundPhase.files => (SyncActivityPhase.planningFiles, '正在比对两端漫画文件'),
      SyncRoundPhase.completed => (
        SyncActivityPhase.completed,
        notice.files == 0 ? '对端同步已完成' : '两端已创建 ${notice.files} 个文件任务',
      ),
      SyncRoundPhase.metadataFailed => (SyncActivityPhase.failed, '对端同步阅读数据失败'),
      SyncRoundPhase.filesFailed => (SyncActivityPhase.failed, '对端规划漫画文件失败'),
      SyncRoundPhase.canceled => (SyncActivityPhase.canceled, '对端已取消同步'),
    };
    // A delayed but valid heartbeat can recover a disconnected receiver.
    _activities[id] = SyncActivity(
      id: id,
      kind: previous.kind,
      deviceId: previous.deviceId,
      roundId: notice.id,
      startedAt: previous.startedAt,
      updatedAt: DateTime.now(),
      phase: phase,
      fileCount: notice.files,
      detail: detail,
      failedDuring: switch (notice.phase) {
        SyncRoundPhase.metadataFailed => SyncActivityPhase.pulling,
        SyncRoundPhase.filesFailed => SyncActivityPhase.planningFiles,
        _ => null,
      },
      error: phase == SyncActivityPhase.failed
          ? '${notice.reason ?? detail}${notice.httpStatus == 0 ? '' : '（HTTP ${notice.httpStatus}）'}'
          : null,
    );
    _emit();
  }

  void interruptPeerRound(String id) => fail(id, '与发起设备的连接中断，未收到本轮最终状态');

  List<SyncActivity> get activities =>
      _activities.values.toList().reversed.toList();

  // Raw worker activity still drives system/lock screen feedback. The center
  // and its exported report only include the last explicit round for a peer.
  List<SyncActivity> currentRows(List<SyncActivity> rows) {
    if (_rounds.isEmpty) return rows;
    final rounds = displayedRounds;
    return rows.where((row) {
      if (row.roundId == null) return false;
      return row.deviceId == null
          ? rounds.containsValue(row.roundId)
          : rounds[row.deviceId] == row.roundId;
    }).toList();
  }

  Stream<List<SyncActivity>> watch() => Stream.multi((controller) {
    final subscription = _changes.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.add(activities);
    controller.onCancel = subscription.cancel;
  });

  @override
  String start({
    required SyncActivityKind kind,
    bool userInitiated = false,
    bool passive = false,
    String? roundId,
    String? deviceId,
    String? deviceName,
    SyncActivityPhase phase = SyncActivityPhase.queued,
    String? detail,
  }) {
    final id = generateUuidV4();
    if (_disposed) return id;
    final now = DateTime.now();
    _activities[id] = SyncActivity(
      id: id,
      kind: kind,
      roundId: roundId ?? (passive ? null : SyncRoundRun.currentId),
      userInitiated:
          userInitiated || kind == SyncActivityKind.merge && !passive,
      phase: phase,
      startedAt: now,
      updatedAt: now,
      deviceId: deviceId,
      deviceName: deviceName,
      detail: detail,
    );
    _emit();
    return id;
  }

  /// HTTP pages belonging to one peer operation share a row. Requests still
  /// finish individually, so a disconnected peer cannot leave a running task.
  String startMetadataRequest({
    required String deviceId,
    String? sessionId,
    String? roundId,
    required SyncActivityPhase phase,
    required String detail,
  }) {
    if (_disposed) return generateUuidV4();
    final correlation = roundId != null
        ? 'round/$roundId'
        : sessionId == null
        ? null
        : 'session/$sessionId';
    final key = correlation == null ? null : (deviceId, correlation);
    final previous = _activities[_metadataSessions[key]];
    if (previous != null &&
        previous.phase != SyncActivityPhase.failed &&
        previous.phase != SyncActivityPhase.canceled) {
      _activities[previous.id] = previous.copyWith(
        phase: phase,
        detail: detail,
        updatedAt: DateTime.now(),
      );
      _metadataRequests.update(
        previous.id,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      _emit();
      return previous.id;
    }
    final id = start(
      kind: SyncActivityKind.metadata,
      deviceId: deviceId,
      passive: true,
      roundId: roundId,
      phase: phase,
      detail: detail,
    );
    if (!_disposed) {
      if (key != null) _metadataSessions[key] = id;
      _metadataRequests[id] = 1;
    }
    return id;
  }

  void finishMetadataRequest(String id, {Object? error}) {
    if (error is SyncCancelledException) {
      cancel(id);
    } else if (error != null) {
      fail(id, error);
    }
    final remaining = (_metadataRequests[id] ?? 1) - 1;
    if (remaining > 0) {
      _metadataRequests[id] = remaining;
    } else {
      _metadataRequests.remove(id);
      if (error == null) complete(id, discardIfEmpty: true);
    }
  }

  @override
  void update(
    String id, {
    SyncActivityPhase? phase,
    String? detail,
    String? deviceName,
    int? fileCount,
  }) {
    final previous = _activities[id];
    if (previous == null || !previous.isActive || _disposed) return;
    _activities[id] = previous.copyWith(
      phase: phase,
      detail: detail,
      deviceName: deviceName,
      fileCount: fileCount,
      updatedAt: DateTime.now(),
    );
    _emit();
  }

  @override
  void recordEvents(
    String id,
    Iterable<SyncEvent> events, {
    required bool sent,
  }) {
    final additions = <String, int>{};
    for (final event in events) {
      additions.update(event.entityType, (n) => n + 1, ifAbsent: () => 1);
    }
    _recordCounts(id, additions, sent: sent);
  }

  void recordColorPages(String id, int count, {required bool sent}) =>
      _recordCounts(id, {'page_color_index': count}, sent: sent);

  void recordOcrPages(String id, int count, {required bool sent}) =>
      _recordCounts(id, {'page_ocr_index': count}, sent: sent);

  void _recordCounts(
    String id,
    Map<String, int> additions, {
    required bool sent,
  }) {
    final previous = _activities[id];
    if (previous == null || !previous.isActive || _disposed) return;
    final counts = Map<String, int>.of(previous.entityCounts);
    var count = 0;
    for (final entry in additions.entries) {
      counts.update(
        entry.key,
        (n) => n + entry.value,
        ifAbsent: () => entry.value,
      );
      count += entry.value;
    }
    if (count == 0) return;
    _activities[id] = previous.copyWith(
      entityCounts: Map.unmodifiable(counts),
      pulledCount: previous.pulledCount + (sent ? 0 : count),
      pushedCount: previous.pushedCount + (sent ? count : 0),
      updatedAt: DateTime.now(),
    );
    _emit();
  }

  @override
  void complete(
    String id, {
    String? detail,
    int? fileCount,
    bool discardIfEmpty = false,
  }) {
    final previous = _activities[id];
    if (previous == null || !previous.isActive || _disposed) return;
    if (discardIfEmpty &&
        previous.roundId == null &&
        !previous.userInitiated &&
        previous.kind == SyncActivityKind.metadata &&
        previous.pulledCount == 0 &&
        previous.pushedCount == 0 &&
        (fileCount ?? previous.fileCount) == 0) {
      _activities.remove(id);
      _emit();
      return;
    }
    update(
      id,
      phase: SyncActivityPhase.completed,
      detail: detail,
      fileCount: fileCount,
    );
  }

  @override
  void fail(String id, Object error) {
    final previous = _activities[id];
    if (previous == null || !previous.isActive || _disposed) return;
    final code = switch (error) {
      SyncHttpException e => e.statusCode,
      SyncFailure e => e.statusCode,
      _ => 0,
    };
    final message = error.toString();
    _activities[id] = previous.copyWith(
      phase: SyncActivityPhase.failed,
      error: code >= 400 && code <= 599 && !message.contains('$code')
          ? '$message（HTTP $code）'
          : message,
      updatedAt: DateTime.now(),
    );
    _emit();
  }

  @override
  void cancel(String id, {String? detail}) {
    update(id, phase: SyncActivityPhase.canceled, detail: detail ?? '同步已取消');
  }

  void clearCompleted() {
    _activities.removeWhere((_, activity) => !activity.isActive);
    _emit();
  }

  void _emit() {
    if (_disposed) return;
    final completed = _activities.values
        .where(
          (value) =>
              !value.isActive &&
              (value.roundId == null || !_rounds.containsValue(value.roundId)),
        )
        .toList();
    for (final activity in completed.take(
      (completed.length - historyLimit).clamp(0, completed.length),
    )) {
      _activities.remove(activity.id);
    }
    _metadataSessions.removeWhere((_, id) => !_activities.containsKey(id));
    _metadataRequests.removeWhere((id, _) => !_activities.containsKey(id));
    _changes.add(activities);
  }

  Future<void> dispose() async {
    _disposed = true;
    await _changes.close();
  }
}
