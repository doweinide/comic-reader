import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/presentation/models/sync_views.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/platform/sync_background_bridge.dart';
import 'package:flutter_starter/shared/extensions/context_extension.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../providers/sync_progress_provider.dart';

class CancelSyncButton extends ConsumerStatefulWidget {
  const CancelSyncButton({super.key, this.deviceId, this.expands = false});

  final String? deviceId;
  final bool expands;

  @override
  ConsumerState<CancelSyncButton> createState() => _CancelSyncButtonState();
}

class _CancelSyncButtonState extends ConsumerState<CancelSyncButton> {
  bool _canceling = false;

  Future<void> _cancel() async {
    if (_canceling) return;
    setState(() => _canceling = true);
    try {
      await ref.read(cancelSynchronizationProvider)(deviceId: widget.deviceId);
      if (mounted) context.showSnackBar('已取消本轮同步，已完成的数据保留');
    } catch (error) {
      if (mounted) AppToast.error(context, '取消同步失败：$error');
    } finally {
      if (mounted) setState(() => _canceling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canceling =
        _canceling || ref.watch(syncCancellationInProgressProvider);
    return UiButton.secondary(
      key: ValueKey('sync-cancel-${widget.deviceId ?? 'all'}'),
      expands: widget.expands,
      size: widget.expands ? UiControlSize.prominent : UiControlSize.regular,
      enabled: !canceling,
      onPressed: canceling ? null : _cancel,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (canceling)
            const SyncBusyIndicator()
          else
            const Icon(AppIcons.stopCircle, size: 16),
          const SizedBox(width: 8),
          Text(canceling ? '取消中' : '取消同步'),
        ],
      ),
    );
  }
}

IconData syncPeerIcon(DevicePlatform platform) => switch (platform) {
  DevicePlatform.android || DevicePlatform.iOS => AppIcons.smartphone,
  DevicePlatform.macOS => AppIcons.laptop,
  _ => AppIcons.monitor,
};

/// 与在线设备交换已选数据，双方各自下载缺少的公开漫画。
class StartSyncButton extends ConsumerStatefulWidget {
  const StartSyncButton({super.key, this.compact = false, this.mobile = false});
  final bool compact;
  final bool mobile;

  @override
  ConsumerState<StartSyncButton> createState() => _StartSyncButtonState();
}

class _StartSyncButtonState extends ConsumerState<StartSyncButton> {
  bool _merging = false;

  Future<void> _continueFiles(Set<String> peers) async {
    if (_merging || peers.isEmpty) return;
    setState(() => _merging = true);
    try {
      final files = ref.read(fileSyncServiceProvider);
      final scheduler = ref.read(syncSchedulerProvider);
      for (final peer in peers) {
        scheduler.resumeSync(peer);
      }
      final counts = await Future.wait([
        for (final peer in peers)
          files.resumePeerTransfers(
            peer,
            includePaused: true,
            notifyPeer: true,
          ),
      ]);
      final count = counts.fold<int>(0, (a, b) => a + b);
      _showSnack(count > 0 ? '已接续 $count 个文件任务' : '没有可续传的公开文件任务，可选择同步新内容');
    } catch (error) {
      _showSnack('继续文件传输失败：$error');
    } finally {
      if (mounted) setState(() => _merging = false);
    }
  }

  Future<void> _sync() async {
    if (_merging) return;
    final selection = ref.read(syncSelectionProvider);
    if (selection.isEmpty) return;
    final state = ref.read(devicesControllerProvider);
    final devices = state.paired
        .where((d) => state.isOnline(d.deviceId))
        .toList();
    if (devices.isEmpty) {
      _showSnack('暂无在线设备，请先连接设备');
      return;
    }

    setState(() => _merging = true);
    try {
      if (widget.mobile) {
        unawaited(
          ref
              .read(syncBackgroundBridgeProvider)
              .requestNotificationPermission(),
        );
      }
      final scheduler = ref.read(syncSchedulerProvider);
      for (final device in devices) {
        scheduler.resumeSync(device.deviceId);
      }
      // Provider creation can fail too; always release the local busy state.
      final result = await ref.read(libraryMergeServiceProvider).merge(devices);
      if (!mounted) return;
      final suffix = result.failedDevices.isEmpty
          ? ''
          : '（${result.failedDevices.join('、')}同步失败，可重试）';
      if (result.fileSyncStopped) {
        _showSnack('漫画文件同步已停止，已创建的任务保留$suffix');
      } else if (result.createdTasks > 0) {
        _showSnack('漫画文件开始同步，设备共新建 ${result.createdTasks} 个下载任务$suffix');
      } else if (result.resumedTasks > 0) {
        _showSnack('已接续 ${result.resumedTasks} 个文件任务$suffix');
      } else if (result.failedDevices.isEmpty) {
        _showSnack(
          selection.comicFiles
              ? (selection.hasMetadata ? '所选阅读数据已同步，漫画文件已是最新' : '漫画文件已是最新')
              : '所选阅读数据已同步',
        );
      } else {
        _showSnack('部分内容未能同步，请查看同步记录$suffix');
      }
    } on SyncCancelledException {
      // Cancellation is recorded as its own terminal state.
    } catch (error) {
      _showSnack('同步失败：$error');
    } finally {
      if (mounted) setState(() => _merging = false);
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    context.showSnackBar(message);
  }

  @override
  Widget build(BuildContext context) {
    final selection = ref.watch(syncSelectionProvider);
    final active = ref.watch(
      syncActivityRowsProvider.select(
        (activities) => activities
            .where(
              (activity) =>
                  activity.kind == SyncActivityKind.merge && activity.isActive,
            )
            .firstOrNull,
      ),
    );
    final busy = _merging || active != null;
    final mobileRunning =
        widget.mobile &&
        ref.watch(
          syncProgressProvider.select(
            (progress) => progress?.phase == 'running',
          ),
        );
    final peerMerge = active != null && !active.userInitiated;
    if (widget.mobile &&
        !peerMerge &&
        (busy ||
            mobileRunning ||
            ref.watch(syncCancellationInProgressProvider))) {
      return const CancelSyncButton(expands: true);
    }
    final label = !busy
        ? '同步'
        : switch (active?.phase) {
            SyncActivityPhase.planningFiles => '比对漫画文件…',
            SyncActivityPhase.connecting => '连接设备…',
            _ => '同步阅读数据…',
          };
    final devices = ref.watch(devicesControllerProvider);
    final online = devices.paired.any((d) => devices.isOnline(d.deviceId));
    final enabled =
        !busy &&
        !ref.watch(syncCancellationInProgressProvider) &&
        !selection.isEmpty &&
        online;
    bool needsResume(TransferTaskView task) =>
        selection.comicFiles &&
        task.state == 'paused' &&
        devices.isOnline(task.deviceId);
    final canResume = ref.watch(
      transferTasksProvider.select(
        (rows) => rows.valueOrNull?.any(needsResume) ?? false,
      ),
    );
    final action = canResume
        ? () => _continueFiles({
            for (final task
                in ref.read(transferTasksProvider).valueOrNull ??
                    const <TransferTaskView>[])
              if (needsResume(task)) task.deviceId,
          })
        : _sync;
    final mainButton = widget.mobile
        ? UiButton(
            key: const ValueKey('sync-merge-button'),
            expands: true,
            size: UiControlSize.prominent,
            enabled: enabled,
            onPressed: enabled ? action : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(AppIcons.sync, size: 18),
                const SizedBox(width: 8),
                Text(
                  peerMerge
                      ? '对端正在同步'
                      : canResume
                      ? '继续文件传输'
                      : '同步',
                ),
              ],
            ),
          )
        : UiButton.secondary(
            key: const ValueKey('sync-merge-button'),
            expands: widget.compact,
            onPressed: enabled ? action : null,
            size: widget.compact
                ? UiControlSize.prominent
                : UiControlSize.regular,
            enabled: enabled,
            leading: busy
                ? const SyncBusyIndicator()
                : const Icon(AppIcons.sync, size: 16),
            child: Text(
              canResume && !busy ? '继续文件传输' : label,
              style: const TextStyle(fontSize: 12),
            ),
          );
    if (!canResume || busy) return mainButton;
    return Row(
      mainAxisSize: widget.compact || widget.mobile
          ? MainAxisSize.max
          : MainAxisSize.min,
      children: [
        if (widget.mobile || widget.compact)
          Expanded(child: mainButton)
        else
          mainButton,
        const SizedBox(width: 6),
        Tooltip(
          message: '同步新内容',
          child: UiIconButton.ghost(
            key: const ValueKey('sync-start-new-merge'),
            icon: const Icon(AppIcons.sync, size: 18),
            enabled: enabled,
            onPressed: _sync,
          ),
        ),
      ],
    );
  }
}

/// Keeps execution feedback visible even when Android disables UI transitions.
/// Only this small indicator opts into motion; navigation and focus preferences
/// elsewhere continue to follow the system accessibility settings.
class SyncBusyIndicator extends StatelessWidget {
  const SyncBusyIndicator({super.key});

  @override
  Widget build(BuildContext context) => const UiLoading(
    size: UiLoadingSize.small,
    animateWhenReduced: true,
    semanticsLabel: null,
  );
}
