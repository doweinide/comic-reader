import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/sync_activity.dart';
import '../../domain/entities/sync_progress.dart';
import 'sync_providers.dart';

export '../../domain/entities/sync_progress.dart';

final _fileUpdates = StreamProvider.autoDispose<SyncProgressSnapshot>((ref) {
  return ref.watch(syncFileProgressStoreProvider).changes;
});

/// Live work and its latest terminal result, safe to display on a lock screen.
/// Successful empty polls never open a system progress session.
final syncProgressProvider = Provider.autoDispose<SyncProgressSnapshot?>((ref) {
  ref.watch(_fileUpdates);
  final files = ref.watch(syncFileProgressStoreProvider);
  final rows = ref.watch(syncActivityRowsProvider);
  final history = ref.watch(syncActivityStoreProvider);
  final rounds = history.displayedRounds;
  final file = files.latest;
  final showFile =
      file != null &&
      (rounds.isEmpty ||
          file.phase == 'running' ||
          (file.deviceId == null || rounds.containsKey(file.deviceId)) &&
              files.updatedAt?.isBefore(history.latestRoundStartedAt!) ==
                  false);
  return currentSyncProgress(rows, showFile ? file : null, files.updatedAt);
});

SyncProgressSnapshot? currentSyncProgress(
  List<SyncActivity> rows,
  SyncProgressSnapshot? file,
  DateTime? fileUpdate,
) {
  // A merge's child planner has its own UI row. The parent already reports
  // that stage, and metadata requests only become visible after real work.
  final visible = rows
      .where(
        (row) =>
            row.kind == SyncActivityKind.merge ||
            row.userInitiated ||
            row.pulledCount > 0 ||
            row.pushedCount > 0,
      )
      .toList();
  final active = visible.where((row) => row.isActive).toList();
  final candidates = active.isNotEmpty ? active : visible;
  SyncActivity? newest;
  for (final row in candidates) {
    if (newest == null || row.updatedAt.isAfter(newest.updatedAt)) newest = row;
  }
  final working = active.isNotEmpty;
  final manual = active.any((row) => row.userInitiated);
  final metadata = active.where((row) => row.kind == SyncActivityKind.metadata);
  final sent = metadata.fold(0, (sum, row) => sum + row.pushedCount);
  final received = metadata.fold(0, (sum, row) => sum + row.pulledCount);
  if (file != null &&
      (file.phase == 'running' ||
          !working &&
              (newest == null ||
                  fileUpdate?.isAfter(newest.updatedAt) == true))) {
    return (
      id: file.id,
      phase: file.phase,
      title: file.title,
      detail: file.detail,
      transferredBytes: file.transferredBytes,
      totalBytes: file.totalBytes,
      receivedCount: received,
      sentCount: sent,
      deviceId: file.deviceId,
      userInitiated: manual || file.userInitiated,
    );
  }
  if (newest == null) return null;
  final row = newest;
  final phase = switch (row.phase) {
    SyncActivityPhase.failed => 'failed',
    SyncActivityPhase.canceled => 'canceled',
    SyncActivityPhase.completed => 'completed',
    _ => 'running',
  };
  final title = switch (row.phase) {
    SyncActivityPhase.queued || SyncActivityPhase.connecting => '正在连接同步设备',
    SyncActivityPhase.pulling => '正在接收阅读数据',
    SyncActivityPhase.pushing => '正在发送阅读数据',
    SyncActivityPhase.applying => '正在合并阅读数据',
    SyncActivityPhase.readingProgress => '正在同步阅读进度',
    SyncActivityPhase.planningFiles => '正在比对漫画文件',
    SyncActivityPhase.completed =>
      row.kind == SyncActivityKind.merge && row.fileCount > 0
          ? '文件同步任务已创建'
          : row.kind == SyncActivityKind.merge
          ? '同步完成'
          : '阅读数据同步完成',
    SyncActivityPhase.failed => '同步失败',
    SyncActivityPhase.canceled => '同步已取消',
  };
  final inCount = working ? received : row.pulledCount;
  final outCount = working ? sent : row.pushedCount;
  final detail = inCount + outCount > 0
      ? '接收 $inCount 条 · 发送 $outCount 条'
      : row.fileCount > 0
      ? '${row.fileCount} 个文件任务'
      : phase == 'failed'
      ? '可在同步中心查看详情'
      : '局域网同步';
  return (
    id: row.id,
    phase: phase,
    title: title,
    detail: detail,
    transferredBytes: 0,
    totalBytes: 0,
    receivedCount: inCount,
    sentCount: outCount,
    deviceId: row.deviceId,
    userInitiated: row.userInitiated || manual,
  );
}
