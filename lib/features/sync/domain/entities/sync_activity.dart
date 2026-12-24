enum SyncActivityKind { merge, metadata, filePlanning }

enum SyncActivityPhase {
  queued,
  connecting,
  readingProgress,
  pulling,
  applying,
  pushing,
  planningFiles,
  completed,
  failed,
  canceled,
}

/// A real synchronization operation, independent of byte-based file transfers.
class SyncActivity {
  const SyncActivity({
    required this.id,
    required this.kind,
    required this.phase,
    required this.startedAt,
    required this.updatedAt,
    this.deviceId,
    this.roundId,
    this.deviceName,
    this.userInitiated = false,
    this.pulledCount = 0,
    this.pushedCount = 0,
    this.entityCounts = const {},
    this.fileCount = 0,
    this.detail,
    this.error,
    this.failedDuring,
  });

  final String id;
  final SyncActivityKind kind;
  final SyncActivityPhase phase;
  final DateTime startedAt;
  final DateTime updatedAt;
  final String? deviceId;
  final String? roundId;
  final String? deviceName;
  final bool userInitiated;
  final int pulledCount;
  final int pushedCount;
  final Map<String, int> entityCounts;
  final int fileCount;
  final String? detail;
  final String? error;
  final SyncActivityPhase? failedDuring;

  bool get isActive =>
      phase != SyncActivityPhase.completed &&
      phase != SyncActivityPhase.failed &&
      phase != SyncActivityPhase.canceled;

  SyncActivity copyWith({
    SyncActivityPhase? phase,
    DateTime? updatedAt,
    String? deviceName,
    int? pulledCount,
    int? pushedCount,
    Map<String, int>? entityCounts,
    int? fileCount,
    String? detail,
    String? error,
  }) => SyncActivity(
    id: id,
    kind: kind,
    phase: phase ?? this.phase,
    startedAt: startedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deviceId: deviceId,
    roundId: roundId,
    deviceName: deviceName ?? this.deviceName,
    userInitiated: userInitiated,
    pulledCount: pulledCount ?? this.pulledCount,
    pushedCount: pushedCount ?? this.pushedCount,
    entityCounts: entityCounts ?? this.entityCounts,
    fileCount: fileCount ?? this.fileCount,
    detail: detail ?? this.detail,
    error: error ?? this.error,
    failedDuring: phase == SyncActivityPhase.failed && isActive
        ? this.phase
        : failedDuring,
  );
}
