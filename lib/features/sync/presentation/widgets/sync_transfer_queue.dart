import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/sync_activity.dart';
import '../models/sync_views.dart';
import '../providers/sync_providers.dart';
import '../providers/sync_progress_provider.dart';
import '../providers/sync_report_provider.dart';
import '../../domain/entities/sync_task.dart';
import 'sync_activity_tile.dart';
import 'sync_status_badge.dart';
import 'sync_transfer_panel.dart';

/// 传输进度独立更新，避免每次字节变化重建同步页及设备面板。
class SyncTransferQueue extends ConsumerWidget {
  const SyncTransferQueue({
    super.key,
    required this.compact,
    required this.deviceNames,
    this.cancelButton,
  });

  final bool compact;
  final Map<String, String> deviceNames;
  final Widget? cancelButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(transferTasksProvider);
    final taskList = tasks.valueOrNull ?? const <TransferTaskView>[];
    final activities = ref.watch(syncActivityRowsProvider);
    final local = taskList.where((task) => !task.isRemote);
    final canceling = ref.watch(syncCancellationInProgressProvider);
    final streamPeer = ref.watch(
      syncProgressProvider.select((progress) => progress?.deviceId),
    );
    return SyncTransferPanel(
      compact: compact,
      activities: activities,
      tasks: taskList,
      loading: tasks.isLoading,
      error: tasks.hasError ? tasks.error.toString() : null,
      headerActions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _ReportActions(),
          _QueueActions(
            local: local,
            canClearSteps: activities.any((activity) => !activity.isActive),
          ),
        ],
      ),
      peerStatus: _PeerTaskStatus(deviceNames, {
        ?streamPeer,
        ...ref.read(syncActivityStoreProvider).displayedRounds.keys,
        for (final row in activities)
          if (row.deviceId case final String id) id,
        for (final task in taskList) task.deviceId,
      }),
      actions:
          cancelButton != null &&
              (canceling ||
                  activities.any(
                    (activity) =>
                        activity.isActive &&
                        (activity.kind != SyncActivityKind.merge ||
                            activity.userInitiated),
                  ) ||
                  local.any((task) => task.isBusy || task.state == 'pending'))
          ? cancelButton
          : null,
      itemBuilder: (entry) => entry is SyncActivity
          ? SyncActivityTile(
              key: ValueKey(entry.id),
              activity: entry.deviceName == null
                  ? entry.copyWith(deviceName: deviceNames[entry.deviceId])
                  : entry,
            )
          : _TransferTaskTile(
              task: entry as TransferTaskView,
              deviceName: deviceNames[entry.deviceId],
            ),
    );
  }
}

class _PeerTaskStatus extends ConsumerWidget {
  const _PeerTaskStatus(this.names, this.peers);
  final Map<String, String> names;
  final Set<String> peers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshots = ref.watch(peerTransferSnapshotsProvider);
    final statuses = <String>[];
    for (final entry in snapshots.entries) {
      if (!peers.contains(entry.key)) continue;
      final snapshot = entry.value;
      final peer = names[entry.key] ?? '对端';
      final message = switch (snapshot.status) {
        'loading' => '正在读取 $peer 的文件任务',
        'unavailable' || 'offline' when snapshot.receivedAt != null =>
          '$peer 已断开，显示 ${DateFormat('MM-dd HH:mm:ss').format(snapshot.receivedAt!.toLocal())} 收到的任务状态',
        'serving' => '$peer 正在与本机传输，暂时无法读取对端任务总数',
        'unavailable' => '暂时无法读取 $peer 的任务状态',
        'offline' => '$peer 离线，无法查看对端任务',
        'unsupported' => '$peer 的版本不支持显示对端任务',
        _ => null,
      };
      if (message != null) statuses.add(message);
    }
    if (statuses.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        statuses.join('\n'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}

class _ReportActions extends ConsumerStatefulWidget {
  const _ReportActions();

  @override
  ConsumerState<_ReportActions> createState() => _ReportActionsState();
}

class _ReportActionsState extends ConsumerState<_ReportActions> {
  bool exporting = false;

  Future<void> _copy() async {
    try {
      await ref.read(syncReportProvider).copy();
      if (mounted) AppToast.success(context, '已复制本轮同步报告');
    } catch (error) {
      if (mounted) AppToast.error(context, '复制报告失败：$error');
    }
  }

  Future<void> _export() async {
    if (exporting) return;
    setState(() => exporting = true);
    try {
      final saved = await ref.read(syncReportProvider).export();
      if (saved && mounted) AppToast.success(context, '已导出本轮同步报告');
    } catch (error) {
      if (mounted) AppToast.error(context, '导出报告失败：$error');
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Tooltip(
        message: '复制本轮同步报告',
        child: UiIconButton.ghost(
          key: const ValueKey('sync-copy-report'),
          icon: const Icon(AppIcons.copy, size: 17),
          onPressed: _copy,
        ),
      ),
      Tooltip(
        message: '导出本轮同步报告',
        child: UiIconButton.ghost(
          key: const ValueKey('sync-export-report'),
          icon: const Icon(AppIcons.upload, size: 17),
          enabled: !exporting,
          onPressed: _export,
        ),
      ),
    ],
  );
}

class _QueueActions extends ConsumerWidget {
  const _QueueActions({required this.local, required this.canClearSteps});
  final Iterable<TransferTaskView> local;
  final bool canClearSteps;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (local.isEmpty && !canClearSteps) return const SizedBox.shrink();
    final filesEnabled =
        ref.watch(
          syncSelectionProvider.select((selection) => selection.comicFiles),
        ) &&
        !ref.watch(syncCancellationInProgressProvider);
    return UiMenu(
      menuAnchor: Alignment.topRight,
      childAnchor: Alignment.bottomRight,
      items: [
        if (local.any(
          (task) => task.state == 'paused' || task.state == 'failed',
        ))
          UiMenuItem(
            enabled: filesEnabled,
            leading: const Icon(AppIcons.play),
            child: const Text('继续本机文件'),
            onPressed: () async {
              try {
                await ref.read(fileSyncServiceProvider).resumeAll();
              } catch (error) {
                if (context.mounted) AppToast.error(context, '$error');
              }
            },
          ),
        if (local.any((task) => task.isInFlight || task.state == 'pending'))
          UiMenuItem(
            leading: const Icon(AppIcons.pause),
            child: const Text('暂停本机文件'),
            onPressed: () => ref.read(fileSyncServiceProvider).pauseAll(),
          ),
        if (canClearSteps)
          UiMenuItem(
            leading: const Icon(AppIcons.history),
            child: const Text('清除同步记录'),
            onPressed: () =>
                ref.read(syncActivityStoreProvider).clearCompleted(),
          ),
        if (local.isNotEmpty)
          UiMenuItem(
            leading: const Icon(AppIcons.trash),
            child: const Text('清理文件任务'),
            onPressed: () async {
              final confirmed = await AppDialog.confirm(
                context,
                title: '清除全部文件任务？',
                content: '将取消本机传输，清理任务记录和未入库的下载文件。已入库的漫画、章节和书签会保留。',
                confirmText: '清除',
                isDestructive: true,
              );
              if (!confirmed) return;
              try {
                await ref.read(fileSyncServiceProvider).clearAllTasks();
              } catch (error) {
                if (context.mounted) AppToast.error(context, '清理文件任务失败：$error');
              }
            },
          ),
      ],
      builder: (_, controller) => Tooltip(
        message: '更多任务操作',
        child: UiIconButton.ghost(
          key: const ValueKey('sync-task-options'),
          icon: const Icon(AppIcons.more, size: 17),
          onPressed: controller.toggle,
        ),
      ),
    );
  }
}

class _TransferTaskTile extends ConsumerWidget {
  const _TransferTaskTile({required this.task, this.deviceName});

  final String? deviceName;

  final TransferTaskView task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final peer = deviceName ?? '对端';
    final direction = task.sending ? '发送至 $peer' : '接收自 $peer';
    final filesEnabled = ref.watch(
      syncSelectionProvider.select((selection) => selection.comicFiles),
    );

    final stale =
        task.isRemote &&
        ref.watch(
          peerTransferSnapshotsProvider.select(
            (snapshots) => snapshots[task.deviceId]?.status != 'live',
          ),
        );
    final stateLabel = switch (task.state) {
      'pending' => '等待',
      'running' => '传输中',
      'verifying' => '校验中',
      'merging' => '合并入库中',
      'paused' when task.error == SyncTask.waitingForConnection => '等待重连',
      'paused' => '已暂停',
      'completed' => '已完成',
      'failed' => '失败',
      'canceled' => '已取消',
      _ => task.state,
    };
    final progress = task.totalBytes <= 0
        ? 0.0
        : (task.transferredBytes / task.totalBytes).clamp(0.0, 1.0);
    final stateTone = switch (task.state) {
      'running' || 'verifying' || 'merging' => SyncStatusTone.active,
      'completed' => SyncStatusTone.positive,
      'failed' => SyncStatusTone.failed,
      _ => SyncStatusTone.neutral,
    };
    return AppContentRow(
      dense: true,
      leading: MediaQuery.sizeOf(context).width < 540
          ? null
          : const AppIconBadge(icon: AppIcons.book, size: 32),
      title: Text(
        task.fileName.isEmpty ? task.comicTitle : task.fileName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(direction),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(switch (task.state) {
                'verifying' || 'completed' => formatSyncBytes(task.totalBytes),
                'merging' when !stale => task.sending ? '正在加入对端书架' : '正在加入本机书架',
                'failed' => formatSyncBytes(task.transferredBytes),
                _ =>
                  '${formatSyncBytes(task.transferredBytes)} / ${formatSyncBytes(task.totalBytes)}',
              }),
              SyncStatusBadge(
                stale ? '上次 · $stateLabel' : stateLabel,
                tone: stale ? SyncStatusTone.neutral : stateTone,
              ),
            ],
          ),
          if (task.state == 'failed' && task.error != null)
            Text(task.error!, style: TextStyle(color: theme.colorScheme.error)),
          if (task.state == 'running' ||
              task.state == 'paused' ||
              task.state == 'verifying' ||
              task.state == 'pending') ...[
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: task.state == 'verifying' ? 1 : progress,
                minHeight: 3,
                color: task.state == 'paused'
                    ? theme.colorScheme.outline
                    : FTheme.of(context).colors.primary,
                backgroundColor: FTheme.of(context).colors.border,
              ),
            ),
          ],
        ],
      ),
      hoverActions:
          !task.isRemote &&
              task.state != 'completed' &&
              task.state != 'merging' &&
              task.state != 'canceled'
          ? FTooltip(
              tipBuilder: (_, _) => const Text('取消'),
              child: UiIconButton.ghost(
                icon: const Icon(AppIcons.close, size: 16),
                onPressed: () =>
                    ref.read(transferServiceProvider).cancel(task.id),
              ),
            )
          : null,
      trailing: task.isRemote
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (task.state == 'completed')
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Icon(
                      AppIcons.circleCheck,
                      size: 17,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (task.state == 'running' ||
                    task.state == 'pending' ||
                    task.state == 'verifying')
                  FTooltip(
                    tipBuilder: (_, _) => Text('暂停'),
                    child: UiIconButton.ghost(
                      icon: const Icon(AppIcons.pause, size: 16),
                      onPressed: () =>
                          ref.read(transferServiceProvider).pause(task.id),
                    ),
                  ),
                if (task.state == 'paused' || task.state == 'failed')
                  FTooltip(
                    tipBuilder: (_, _) =>
                        Text(task.state == 'paused' ? '恢复' : '重试'),
                    child: UiIconButton.ghost(
                      key: ValueKey(
                        'sync-${task.state == 'paused' ? 'resume' : 'retry'}-${task.id}',
                      ),
                      enabled: filesEnabled,
                      icon: Icon(
                        task.state == 'paused'
                            ? AppIcons.play
                            : AppIcons.refresh,
                        size: 16,
                      ),
                      onPressed: () async {
                        try {
                          await ref
                              .read(fileSyncServiceProvider)
                              .resumeTask(task.id);
                        } catch (error) {
                          if (context.mounted) {
                            AppToast.error(context, '恢复文件传输失败：$error');
                          }
                        }
                      },
                    ),
                  ),
              ],
            ),
    );
  }
}
