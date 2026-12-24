import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/presentation/models/sync_views.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/settings_layout.dart';
import 'package:intl/intl.dart';

import '../providers/sync_center_progress_provider.dart';
import '../providers/sync_progress_provider.dart';
import '../sync_layout.dart';
import '../widgets/sync_action_buttons.dart';
import '../widgets/sync_device_swipe_action.dart';
import '../widgets/sync_devices_dialog.dart';
import '../widgets/sync_receive_settings.dart';
import '../widgets/sync_selection_card.dart';
import '../widgets/sync_status_badge.dart';
import '../widgets/sync_transfer_queue.dart';

part 'sync_mobile_panel.dart';

/// 同步中心：宽屏设备/任务与设置双栏，窄屏按执行顺序排列。
class SyncPage extends ConsumerWidget {
  const SyncPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (usesMobileSyncLayout(
      context,
      ref.watch(platformCapabilitiesProvider),
    )) {
      return const _MobileSyncPage();
    }
    final cursors = ref.watch(syncCursorsProvider);
    final devices = ref.watch(
      devicesControllerProvider.select(
        (state) => (paired: state.paired, reachable: state.reachable),
      ),
    );

    final deviceNames = {
      for (final device in devices.paired) device.deviceId: device.name,
    };
    final deviceList = _DeviceSyncList(
      cursors: cursors.valueOrNull ?? const [],
      pairedDevices: devices.paired,
      onlineIds: devices.reachable,
      error: cursors.hasError ? '无法读取同步状态：${cursors.error}' : null,
    );
    return SettingsScaffold(
      title: '同步中心',
      backRoute: AppRoutes.settings,
      actions: const [_ManageDevicesButton()],
      body: AppPageList(
        topPadding: 8,
        scrollKey: const ValueKey('sync-page-scroll'),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wide =
                  constraints.maxWidth >=
                  860 * MediaQuery.textScalerOf(context).scale(1);
              final overview = _SyncOverview(
                pairedCount: devices.paired.length,
                onlineCount: devices.paired
                    .where((d) => devices.reachable.contains(d.deviceId))
                    .length,
                compact: !wide,
                deviceList: deviceList,
              );
              final transfers = SyncTransferQueue(
                compact: !wide,
                deviceNames: deviceNames,
                cancelButton: const CancelSyncButton(),
              );
              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    overview,
                    const SizedBox(height: 12),
                    transfers,
                    const SizedBox(height: 12),
                    const SyncSelectionCard(),
                    const SizedBox(height: 12),
                    const SettingsGroup(
                      padding: EdgeInsets.all(16),
                      child: FileSyncSettingsCard(),
                    ),
                    const Padding(
                      padding: EdgeInsets.only(top: 14, left: 8),
                      child: _NetworkHint(),
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  overview,
                  const SizedBox(height: 18),
                  _DesktopSyncPanels(
                    devices: SettingsGroup(
                      key: const ValueKey('sync-devices-panel'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                            child: Row(
                              children: [
                                Text(
                                  '阅读数据',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  '${devices.paired.length} 台设备',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          deviceList,
                          const Padding(
                            padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
                            child: Column(
                              children: [Divider(height: 20), _NetworkHint()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    tasks: transfers,
                    settings: const SettingsGroup(
                      key: ValueKey('sync-settings-panel'),
                      padding: EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SyncSelectionCard(embedded: true),
                          Divider(height: 32),
                          FileSyncSettingsCard(),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DesktopSyncPanels extends MultiChildRenderObjectWidget {
  _DesktopSyncPanels({
    required Widget devices,
    required Widget tasks,
    required Widget settings,
  }) : super(children: [devices, tasks, settings]);

  @override
  _RenderDesktopSyncPanels createRenderObject(BuildContext context) =>
      _RenderDesktopSyncPanels();
}

class _SyncPanelParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderDesktopSyncPanels extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SyncPanelParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SyncPanelParentData> {
  static const _gap = 16.0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SyncPanelParentData) {
      child.parentData = _SyncPanelParentData();
    }
  }

  @override
  void performLayout() {
    final devices = firstChild!;
    final tasks = childAfter(devices)!;
    final settings = childAfter(tasks)!;
    final width = constraints.maxWidth;
    final leftWidth = (width - _gap) * 8 / 13;
    final left = BoxConstraints.tightFor(width: leftWidth);
    final right = BoxConstraints.tightFor(width: width - leftWidth - _gap);

    devices.layout(left, parentUsesSize: true);
    tasks.layout(left, parentUsesSize: true);
    settings.layout(right, parentUsesSize: true);

    final tasksTop = devices.size.height + _gap;
    final height = math.max(tasksTop + tasks.size.height, settings.size.height);
    // Measure the real panels so the task viewport and width-aware controls
    // can keep their existing layout and update independently.
    if (tasksTop + tasks.size.height < height) {
      tasks.layout(
        left.copyWith(minHeight: height - tasksTop),
        parentUsesSize: true,
      );
    }
    if (settings.size.height < height) {
      settings.layout(right.copyWith(minHeight: height), parentUsesSize: true);
    }

    (tasks.parentData! as _SyncPanelParentData).offset = Offset(0, tasksTop);
    (settings.parentData! as _SyncPanelParentData).offset = Offset(
      leftWidth + _gap,
      0,
    );
    size = constraints.constrain(Size(width, height));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

class _ManageDevicesButton extends StatelessWidget {
  const _ManageDevicesButton();

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('sync-manage-devices'),
    tooltip: '设备管理',
    icon: const Icon(AppIcons.devices, size: 21),
    onPressed: () => showSyncDevicesDialog(context),
  );
}

final _taskCountsProvider = Provider.autoDispose((ref) {
  final snapshot = ref.watch(transferTasksProvider);
  final peers = ref.watch(peerTransferSnapshotsProvider);
  final serverRequests =
      ref.watch(syncServerRequestsByPeerProvider).valueOrNull ?? const {};
  final mirroredRunning = <String, int>{};
  var pending = 0;
  var running = 0;
  var verifying = 0;
  var merging = 0;
  for (final task in snapshot.valueOrNull ?? const <TransferTaskView>[]) {
    if (task.isRemote && peers[task.deviceId]?.status != 'live') continue;
    switch (task.state) {
      case 'pending':
        pending++;
      case 'running':
        running++;
        if (task.isRemote) {
          mirroredRunning.update(
            task.deviceId,
            (count) => count + 1,
            ifAbsent: () => 1,
          );
        }
      case 'verifying':
        verifying++;
      case 'merging':
        merging++;
    }
  }
  for (final entry in serverRequests.entries) {
    running += math.max(0, entry.value - (mirroredRunning[entry.key] ?? 0));
  }
  return (
    pending: pending,
    running: running,
    verifying: verifying,
    merging: merging,
    servingPeers: serverRequests.length,
  );
});

class _SyncOverview extends ConsumerWidget {
  const _SyncOverview({
    required this.pairedCount,
    required this.onlineCount,
    required this.compact,
    required this.deviceList,
  });

  final int pairedCount, onlineCount;
  final bool compact;
  final Widget deviceList;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(_taskCountsProvider.select((counts) => counts));
    final metadataCount = ref.watch(
      syncActivityRowsProvider.select(
        (activities) => activities
            .where((a) => a.kind == SyncActivityKind.metadata && a.isActive)
            .length,
      ),
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final onlineLabel = onlineCount == 0 && tasks.servingPeers > 0
        ? '${tasks.servingPeers} 台设备正在传输 · $pairedCount 台已配对'
        : '在线 $onlineCount / $pairedCount';
    final summary = Row(
      children: [
        Container(
          width: compact ? 36 : 48,
          height: compact ? 36 : 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: .08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            AppIcons.wifi,
            size: compact ? 22 : 25,
            color: colors.primary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '局域网同步',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (!compact)
                Text(
                  onlineCount == 0 && tasks.servingPeers == 0
                      ? '暂无在线设备 · $onlineCount / $pairedCount'
                      : onlineLabel,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
        if (compact) Text(onlineLabel, style: theme.textTheme.bodySmall),
      ],
    );
    final counts = _SyncSummaryText(
      [
        '传输中 ${tasks.running}',
        '校验中 ${tasks.verifying}',
        if (metadataCount > 0) '阅读数据同步 $metadataCount',
        if (tasks.pending > 0) '待传输 ${tasks.pending}',
        if (tasks.merging > 0) '合并入库中 ${tasks.merging}',
      ].join('    |    '),
      lines: 1,
      style: theme.textTheme.bodySmall!,
    );
    return SettingsGroup(
      key: const ValueKey('sync-overview'),
      padding: EdgeInsets.all(compact ? 14 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (compact) ...[
            summary,
            const SizedBox(height: 10),
            counts,
            const Divider(height: 24),
            deviceList,
            const SizedBox(height: 12),
            const StartSyncButton(compact: true),
          ] else
            Row(
              children: [
                Expanded(child: summary),
                const SizedBox(width: 12),
                Expanded(child: counts),
                const SizedBox(width: 24),
                const StartSyncButton(),
              ],
            ),
          const _DesktopSyncProgress(),
        ],
      ),
    );
  }
}

/// Keep progress updates independent of the rest of the desktop overview.
class _DesktopSyncProgress extends ConsumerWidget {
  const _DesktopSyncProgress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(syncCenterProgressProvider);
    if (progress == null) {
      return const SizedBox.shrink();
    }
    final styles = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _SyncSummaryText(
                  progress.title,
                  lines: 2,
                  style: styles.labelLarge!,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: _SyncSummaryText(
                  progress.totalBytes > 0 || progress.transferredBytes > 0
                      ? _transferByteLabel(progress)
                      : progress.detail,
                  lines: 2,
                  style: styles.bodySmall!,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (progress.phase == 'running')
            _SyncProgressBar(progress: progress)
          else
            const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// Reserve the same text height for each state visible in the summary.
class _SyncSummaryText extends StatelessWidget {
  const _SyncSummaryText(
    this.text, {
    required this.lines,
    required this.style,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final int lines;
  final TextStyle style;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    const lineHeight = 1.4;
    final textStyle = style.copyWith(height: lineHeight);
    return SizedBox(
      height:
          MediaQuery.textScalerOf(context).scale(textStyle.fontSize!) *
          lineHeight *
          lines,
      child: Tooltip(
        message: text,
        excludeFromSemantics: true,
        child: Text(
          text,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: textStyle,
          strutStyle: StrutStyle.fromTextStyle(
            textStyle,
            forceStrutHeight: true,
          ),
        ),
      ),
    );
  }
}

String _transferByteLabel(SyncProgressSnapshot progress) {
  final transferred = formatSyncBytes(progress.transferredBytes);
  return progress.totalBytes > 0
      ? '$transferred / ${formatSyncBytes(progress.totalBytes)}'
      : transferred;
}

class _SyncProgressBar extends StatelessWidget {
  const _SyncProgressBar({super.key, required this.progress});
  final SyncProgressSnapshot progress;

  @override
  Widget build(BuildContext context) {
    Widget indicator(double? value) => LinearProgressIndicator(
      value: value,
      minHeight: 4,
      borderRadius: BorderRadius.circular(4),
      semanticsLabel: progress.title,
    );
    if (progress.totalBytes <= 0) return indicator(null);
    final fraction = (progress.transferredBytes / progress.totalBytes).clamp(
      0.0,
      1.0,
    );
    return TweenAnimationBuilder<double>(
      key: ValueKey(progress.id),
      tween: Tween(end: fraction),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      builder: (_, value, _) => indicator(value),
    );
  }
}

class _NetworkHint extends StatelessWidget {
  const _NetworkHint();
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        AppIcons.wifi,
        size: 16,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          '两台设备需打开应用并连接同一局域网。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );
}

class _DeviceSyncList extends StatelessWidget {
  const _DeviceSyncList({
    required this.cursors,
    required this.pairedDevices,
    required this.onlineIds,
    this.error,
  });
  final List<SyncCursorRowView> cursors;
  final List<Device> pairedDevices;
  final Set<String> onlineIds;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final cursorByDevice = {for (final c in cursors) c.deviceId: c};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (pairedDevices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
            child: Text(
              '先连接一台设备，阅读进度就能在设备间同步。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          for (var i = 0; i < pairedDevices.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14),
            _DeviceSyncTile(
              key: ValueKey(pairedDevices[i].deviceId),
              device: pairedDevices[i],
              cursor: cursorByDevice[pairedDevices[i].deviceId],
              online: onlineIds.contains(pairedDevices[i].deviceId),
            ),
          ],
      ],
    );
  }
}

/// 单设备状态与重连操作。
class _DeviceSyncTile extends ConsumerStatefulWidget {
  const _DeviceSyncTile({
    super.key,
    required this.device,
    this.cursor,
    required this.online,
  });

  final Device device;
  final SyncCursorRowView? cursor;
  final bool online;

  @override
  ConsumerState<_DeviceSyncTile> createState() => _DeviceSyncTileState();
}

class _DeviceSyncTileState extends ConsumerState<_DeviceSyncTile> {
  bool _reconnecting = false;

  Future<void> _reconnect() async {
    if (_reconnecting) return;
    setState(() => _reconnecting = true);
    try {
      final connected = await ref
          .read(devicesControllerProvider.notifier)
          .testConnection(widget.device);
      if (!mounted) return;
      if (connected) {
        AppToast.success(context, '设备已连接');
      } else {
        AppToast.error(
          context,
          ref.read(devicesControllerProvider).error ??
              '连接失败，请确认设备已打开应用并连接同一局域网',
        );
      }
    } catch (error) {
      if (mounted) AppToast.error(context, '连接失败：$error');
    } finally {
      if (mounted) setState(() => _reconnecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lastSync = widget.cursor?.lastSyncAt;
    final error = widget.cursor?.lastError;
    final deviceId = widget.device.deviceId;
    final (dataBusy, merging) = ref.watch(
      syncActivitiesProvider.select((data) {
        final activities = data.valueOrNull ?? const <SyncActivity>[];
        return (
          activities.any(
            (a) =>
                a.deviceId == deviceId &&
                a.kind == SyncActivityKind.metadata &&
                a.isActive,
          ),
          activities.any((a) => a.kind == SyncActivityKind.merge && a.isActive),
        );
      }),
    );

    // 传输活跃时优先显示「传输中」，避免把瞬时超时误报成离线/息屏
    final transferringWithPeer = ref.watch(
      syncTransferWithDeviceProvider(widget.device.deviceId),
    );
    final servingTransfer = ref.watch(
      syncServerTransferringWithDeviceProvider(widget.device.deviceId),
    );
    final localBusy = transferringWithPeer || servingTransfer;

    final String subtitle;
    if (dataBusy) {
      subtitle = '正在同步阅读进度、收藏与书签';
    } else if (localBusy) {
      subtitle = transferringWithPeer
          ? '与「${widget.device.name}」同步文件'
          : '正在与对端传输文件';
    } else if (widget.online) {
      // 在线时不展示陈旧超时文案（传输结束后会被 clearError 清掉）
      final showStaleError =
          error != null && !error.contains('超时') && !error.contains('忙碌');
      subtitle = showStaleError
          ? '上次同步失败：$error'
          : (lastSync == null
                ? '从未同步'
                : '上次同步 ${DateFormat('MM-dd HH:mm').format(lastSync)}');
    } else if (error != null) {
      subtitle = error;
    } else {
      subtitle = lastSync == null
          ? '请确认设备已打开应用'
          : '上次同步 ${DateFormat('MM-dd HH:mm').format(lastSync)}';
    }

    final busy = _reconnecting || dataBusy;
    final canceling = ref.watch(syncCancellationInProgressProvider);
    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final action = dataBusy && !_reconnecting && !merging
        ? CancelSyncButton(deviceId: widget.device.deviceId)
        : widget.online || localBusy
        ? null
        : UiButton(
            key: ValueKey('sync-device-${widget.device.deviceId}'),
            enabled: !busy && !canceling,
            onPressed: busy || canceling ? null : _reconnect,
            leading: busy
                ? const SyncBusyIndicator()
                : const Icon(AppIcons.refresh, size: 15),
            child: Text(
              _reconnecting
                  ? '连接中'
                  : compact
                  ? '重连'
                  : '重新连接',
              style: const TextStyle(fontSize: 12),
            ),
          );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 8),
      child: SyncDeviceSwipeAction(
        deviceName: widget.device.name,
        showMore: !compact,
        onDelete: () => ref
            .read(devicesControllerProvider.notifier)
            .unpair(widget.device.deviceId),
        leading: AppIconBadge(icon: syncPeerIcon(widget.device.platform)),
        title: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              widget.device.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            SyncStatusBadge(
              _reconnecting
                  ? '连接中'
                  : dataBusy
                  ? '同步中'
                  : localBusy
                  ? '传输中'
                  : widget.online
                  ? '在线'
                  : '离线',
              tone: busy || localBusy
                  ? SyncStatusTone.active
                  : widget.online
                  ? SyncStatusTone.positive
                  : SyncStatusTone.neutral,
            ),
          ],
        ),
        subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
        action: action,
      ),
    );
  }
}
