import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/sync_activity.dart';
import '../../domain/entities/sync_task.dart';
import 'sync_progress_provider.dart';
import 'sync_providers.dart';

/// The sync center can show the actual planning error and the receiver's
/// verification/import state. System notifications only use the safe summary.
final syncCenterProgressProvider = Provider.autoDispose<SyncProgressSnapshot?>((
  ref,
) {
  final rows = ref.watch(syncActivityRowsProvider);
  final activeRows = rows.where(
    (row) =>
        row.isActive &&
        (row.kind != SyncActivityKind.metadata ||
            row.userInitiated ||
            row.pulledCount > 0 ||
            row.pushedCount > 0),
  );
  final progress = _summarizeActivity(
    ref.watch(syncProgressProvider),
    activeRows,
  );
  final files = ref.watch(transferTasksProvider).valueOrNull ?? const [];
  final peersState = ref.watch(peerTransferSnapshotsProvider);
  final currentFiles = files.where(
    (file) => !file.isRemote || peersState[file.deviceId]?.status == 'live',
  );
  final stale = files.where(
    (file) =>
        file.isRemote &&
        peersState[file.deviceId]?.status != 'live' &&
        file.state != 'completed' &&
        file.state != 'canceled',
  );
  final failed = rows.where((row) => row.phase == SyncActivityPhase.failed);
  final problem =
      failed.where((row) => row.kind != SyncActivityKind.merge).firstOrNull ??
      failed.firstOrNull;
  final active = activeRows.isNotEmpty;
  final live = currentFiles.where(
    (file) => file.isBusy || file.state == 'pending',
  );
  final serving = ref.watch(
    syncServerRequestsByPeerProvider.select(
      (requests) => requests.valueOrNull?.isNotEmpty ?? false,
    ),
  );
  if (serving &&
      progress?.phase == 'running' &&
      !live.any((file) => file.isBusy)) {
    return progress;
  }
  final failedFile = currentFiles
      .where((file) => file.state == 'failed')
      .firstOrNull;
  if (!active && live.isEmpty && (problem != null || failedFile != null)) {
    return (
      id: problem?.id ?? failedFile!.id,
      phase: 'failed',
      title: switch (problem?.kind) {
        SyncActivityKind.filePlanning => '漫画文件比对失败',
        SyncActivityKind.metadata => '阅读数据同步失败',
        SyncActivityKind.merge
            when problem?.failedDuring == SyncActivityPhase.planningFiles =>
          '漫画文件比对失败',
        SyncActivityKind.merge
            when problem?.failedDuring == SyncActivityPhase.pulling =>
          '阅读数据同步失败',
        SyncActivityKind.merge => '同步失败',
        null => '漫画文件传输失败',
      },
      detail: problem?.error ?? failedFile?.error ?? '请在本轮任务中查看失败步骤',
      deviceId: problem?.deviceId ?? failedFile?.deviceId,
      userInitiated: progress?.userInitiated ?? false,
      transferredBytes: 0,
      totalBytes: 0,
      receivedCount: 0,
      sentCount: 0,
    );
  }
  // An active metadata phase takes precedence over work that hasn't started.
  if (files.isEmpty || (active && !live.any((file) => file.isBusy))) {
    return progress;
  }
  final running = live.where((file) => file.state == 'running');
  final sending = running.any((file) => file.sending);
  final receiving = running.any((file) => !file.sending);
  final paused = files.where((file) => file.state == 'paused').length;
  final completed = files.where((file) => file.state == 'completed').length;
  final verifying = live.any((file) => file.state == 'verifying');
  final merging = live.any((file) => file.state == 'merging');
  final peers = files.map((file) => file.deviceId).toSet();
  final phase = live.isEmpty && stale.isNotEmpty
      ? 'offline'
      : live.isNotEmpty
      ? 'running'
      : paused > 0
      ? 'paused'
      : completed == files.length
      ? 'completed'
      : 'canceled';
  final waiting = currentFiles
      .where(
        (file) =>
            file.state == 'paused' &&
            file.error == SyncTask.waitingForConnection,
      )
      .length;
  final title = switch (phase) {
    'offline' => '等待更新对端文件状态',
    'paused' when waiting > 0 => '等待设备重新连接后自动续传',
    'paused' => '漫画文件传输已暂停',
    'completed' => '漫画文件传输完成',
    'canceled' => '漫画文件传输已结束',
    _ when sending && receiving => '正在收发漫画文件',
    _ when sending => '正在发送漫画文件',
    _ when receiving => '正在接收漫画文件',
    _ when verifying => '正在校验漫画文件',
    _ when merging => '正在将漫画加入书架',
    _ => '等待传输漫画文件',
  };
  return (
    id: 'queue/${ref.read(syncActivityStoreProvider).latestRoundStartedAt}',
    phase: phase,
    title: title,
    detail: '已完成 $completed / ${files.length} 个文件',
    deviceId: peers.length == 1 ? peers.single : null,
    userInitiated: progress?.userInitiated ?? false,
    transferredBytes: files.fold<int>(
      0,
      (sum, file) => sum + file.transferredBytes,
    ),
    totalBytes: files.any((file) => file.totalBytes <= 0)
        ? 0
        : files.fold<int>(0, (sum, file) => sum + file.totalBytes),
    receivedCount: progress?.receivedCount ?? 0,
    sentCount: progress?.sentCount ?? 0,
  );
});

SyncProgressSnapshot? _summarizeActivity(
  SyncProgressSnapshot? progress,
  Iterable<SyncActivity> activeRows,
) {
  if (progress == null || progress.phase != 'running') return progress;
  final current = activeRows.where((row) => row.id == progress.id).firstOrNull;
  if (current == null) return progress;
  final batch = activeRows.where((row) => row.roundId == current.roundId);
  final peers = batch.map((row) => row.deviceId).nonNulls.toSet();
  final connecting = batch.every(
    (row) =>
        row.phase == SyncActivityPhase.queued ||
        row.phase == SyncActivityPhase.connecting,
  );
  final title = batch.any((row) => row.phase == SyncActivityPhase.planningFiles)
      ? '正在比对漫画文件'
      : connecting
      ? '正在连接同步设备'
      : '正在同步阅读数据';
  return (
    id: current.roundId ?? progress.id,
    phase: progress.phase,
    title: title,
    detail: progress.detail,
    deviceId: peers.length == 1 ? peers.single : null,
    userInitiated: progress.userInitiated,
    transferredBytes: progress.transferredBytes,
    totalBytes: progress.totalBytes,
    receivedCount: progress.receivedCount,
    sentCount: progress.sentCount,
  );
}
