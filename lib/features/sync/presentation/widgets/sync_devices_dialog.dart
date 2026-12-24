import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart'
    show AppIconBadge;
import 'package:flutter_starter/shared/widgets/settings_layout.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart'
    show
        syncServerTransferringWithDeviceProvider,
        syncTransferActiveProvider,
        syncTransferWithDeviceProvider;
import 'package:flutter_starter/shared/widgets/app_dialog.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';

import '../../../../platform/sync_background_bridge.dart';
import 'sync_status_badge.dart';
import 'pairing_code_input.dart';

/// 局域网设备发现与配对。
Future<void> showSyncDevicesDialog(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final closePairing = container
      .read(devicesControllerProvider.notifier)
      .showPairingCode();
  try {
    await showUiDialog<void>(
      context: context,
      enableDrag: false,
      builder: (_) => UncontrolledProviderScope(
        container: container,
        child: const _DeviceManagementDialog(),
      ),
    );
  } finally {
    closePairing();
  }
}

class _DeviceManagementDialog extends ConsumerStatefulWidget {
  const _DeviceManagementDialog();

  @override
  ConsumerState<_DeviceManagementDialog> createState() =>
      _DeviceManagementDialogState();
}

class _DeviceManagementDialogState
    extends ConsumerState<_DeviceManagementDialog> {
  final _code = PairingCodeInput.createController();
  String? _selectedDeviceId;
  String? _pairingError;
  bool _submitting = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Device? _target(List<Device> devices) {
    final id = _selectedDeviceId;
    if (id == null) return devices.length == 1 ? devices.single : null;
    return devices.where((device) => device.deviceId == id).firstOrNull;
  }

  Future<void> _submit() async {
    if (_submitting || _code.text.length != 6) return;
    final state = ref.read(devicesControllerProvider);
    final device = _target(state.nearbyUnpaired);
    if (!state.serviceRunning || device == null) return;
    final controller = ref.read(devicesControllerProvider.notifier);
    final code = _code.text;
    setState(() {
      _submitting = true;
      _pairingError = null;
    });
    controller.clearError();
    unawaited(
      ref.read(syncBackgroundBridgeProvider).requestNotificationPermission(),
    );
    String? error;
    try {
      final paired = await controller.pairWith(device, code);
      if (!mounted) return;
      error = paired
          ? null
          : ref.read(devicesControllerProvider).error ?? '配对失败，请重试';
      if (!paired) controller.clearError();
    } catch (_) {
      error = '连接失败，请检查两台设备的网络后重试';
    }
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _pairingError = error;
      if (error == null) {
        _selectedDeviceId = null;
        _code.clear();
      }
    });
    if (error == null) {
      FocusScope.of(context).unfocus();
      AppToast.success(context, '已与「${device.name}」配对成功');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(devicesControllerProvider);
    final controller = ref.read(devicesControllerProvider.notifier);
    final theme = Theme.of(context);
    final bottomSheet = useUiBottomSheet(context);
    final nearby = state.nearbyUnpaired;
    final target = _target(nearby);
    final localDevice = _LocalDeviceCard(state: state, locked: _submitting);
    final form = _pairingForm(state, nearby, target);
    return PopScope(
      canPop: !_submitting,
      child: UiDialog.custom(
        key: const ValueKey('sync-devices-dialog'),
        constraints: BoxConstraints(
          maxWidth: 760,
          maxHeight:
              MediaQuery.sizeOf(context).height * (bottomSheet ? .92 : .85),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('设备管理', style: theme.textTheme.titleLarge),
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: _submitting
                      ? null
                      : () => Navigator.of(context).pop(),
                  icon: const Icon(AppIcons.close, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                key: const ValueKey('sync-devices-dialog-scroll'),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final twoColumns =
                            !bottomSheet &&
                            constraints.maxWidth >= 640 &&
                            MediaQuery.textScalerOf(context).scale(14) <= 18;
                        if (twoColumns) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 5, child: localDevice),
                              const SizedBox(width: 24),
                              Expanded(flex: 6, child: form),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            localDevice,
                            const SizedBox(height: 20),
                            form,
                          ],
                        );
                      },
                    ),
                    if (state.error != null && !_submitting)
                      SettingsGroup(
                        margin: const EdgeInsets.only(top: 12),
                        padding: const EdgeInsets.all(10),
                        color: theme.colorScheme.errorContainer,
                        child: Row(
                          children: [
                            Icon(
                              AppIcons.circleAlert,
                              color: theme.colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                state.error!,
                                style: TextStyle(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                            UiIconButton.ghost(
                              size: UiControlSize.compact,
                              icon: const Icon(AppIcons.close, size: 18),
                              onPressed: controller.clearError,
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 20),
                    const Divider(height: 1),
                    const SizedBox(height: 16),
                    _SectionHeader(
                      title: '已配对设备',
                      trailing: Text(
                        '${state.paired.length} 台',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (state.paired.isEmpty)
                      const _HintTile(
                        icon: AppIcons.devices,
                        message: '还没有配对设备',
                      )
                    else
                      for (final device in state.paired)
                        _PairedDeviceTile(
                          device: device,
                          online: state.isOnline(device.deviceId),
                        ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pairingForm(DevicesState state, List<Device> nearby, Device? target) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w500,
    );
    final enabled = state.serviceRunning && !_submitting;
    final input = PairingCodeInput(
      controller: _code,
      autofocus: false,
      enabled: enabled,
      hasError: _pairingError != null,
      onChanged: (value) {
        final lockTarget =
            value.isNotEmpty && _selectedDeviceId == null && target != null;
        if (_pairingError == null && !lockTarget) return;
        setState(() {
          if (lockTarget) _selectedDeviceId = target.deviceId;
          _pairingError = null;
        });
      },
      onSubmitted: (_) => _submit(),
    );
    final submit = ValueListenableBuilder<TextEditingValue>(
      valueListenable: _code,
      builder: (context, value, _) {
        final ready = enabled && target != null && value.text.length == 6;
        return UiButton(
          key: const ValueKey('sync-pair-submit'),
          enabled: ready,
          expands: true,
          size: UiControlSize.prominent,
          backgroundColor: ready ? null : theme.colorScheme.secondaryContainer,
          foregroundColor: ready ? null : theme.colorScheme.onSurfaceVariant,
          onPressed: _submit,
          child: Text(_submitting ? '正在配对' : '配对'),
        );
      },
    );
    final error = _pairingError == null
        ? null
        : Semantics(
            liveRegion: true,
            child: Text(
              _pairingError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeader(title: '配对新设备'),
        const SizedBox(height: 12),
        if (nearby.isEmpty)
          _HintTile(
            icon: state.serviceRunning ? AppIcons.wifi : AppIcons.wifiOff,
            message: !state.serviceRunning
                ? '开启连接后查找附近设备'
                : state.discovering
                ? '正在查找附近设备…'
                : '未找到同一局域网内的设备',
          )
        else ...[
          Text('附近设备', style: labelStyle),
          const SizedBox(height: 8),
          if (_submitting)
            Text(target?.name ?? '正在连接设备')
          else
            LayoutBuilder(
              builder: (context, constraints) => UiSelect<String>(
                key: ValueKey(target?.deviceId),
                minWidth: constraints.maxWidth,
                initialValue: target?.deviceId,
                placeholder: const Text('选择附近设备'),
                selectedOptionBuilder: (_, id) => Text(
                  _pairingDeviceLabel(
                    nearby.firstWhere((device) => device.deviceId == id),
                  ),
                ),
                options: [
                  for (final device in nearby)
                    UiOption(
                      value: device.deviceId,
                      child: Text(
                        _pairingDeviceLabel(device),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (id) {
                  if (id == null || id == target?.deviceId) return;
                  setState(() {
                    _selectedDeviceId = id;
                    _pairingError = null;
                    if (target != null) _code.clear();
                  });
                },
              ),
            ),
        ],
        const SizedBox(height: 18),
        Text('输入对方配对码', style: labelStyle),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            // Leave enough room for the longer in-progress button label.
            final buttonWidth =
                MediaQuery.textScalerOf(context).scale(14) * 4 + 36;
            const gap = 12.0;
            if (constraints.maxWidth >=
                PairingCodeInput.preferredWidth + gap + buttonWidth) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: PairingCodeInput.preferredWidth,
                        child: input,
                      ),
                      const SizedBox(width: gap),
                      SizedBox(
                        width: buttonWidth,
                        height: PairingCodeInput.slotHeight(context),
                        child: submit,
                      ),
                    ],
                  ),
                  ?error,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                input,
                if (error != null) ...[const SizedBox(height: 8), error],
                const SizedBox(height: 12),
                submit,
              ],
            );
          },
        ),
      ],
    );
  }
}

class _LocalDeviceCard extends ConsumerWidget {
  const _LocalDeviceCard({required this.state, required this.locked});

  final DevicesState state;
  final bool locked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final self = state.self;
    final transferring = ref.watch(syncTransferActiveProvider);
    final controller = ref.read(devicesControllerProvider.notifier);
    final invite = state.invite;
    return SettingsGroup(
      padding: const EdgeInsets.all(16),
      color: Color.alphaBlend(
        theme.colorScheme.onSurface.withValues(alpha: .045),
        theme.cardColor,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppIconBadge(icon: _platformIcon(self?.platform), size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          self?.name ?? '本机',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        SyncStatusBadge(
                          transferring
                              ? '传输中'
                              : (state.serviceRunning ? '可连接' : '已暂停'),
                          tone: transferring
                              ? SyncStatusTone.active
                              : state.serviceRunning
                              ? SyncStatusTone.positive
                              : SyncStatusTone.neutral,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_platformLabel(self?.platform)} · ${state.localAddress ?? '未获取地址'}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: state.serviceRunning ? '暂停连接' : '开启连接',
                onPressed: locked
                    ? null
                    : (state.serviceRunning
                          ? controller.stop
                          : controller.start),
                icon: Icon(
                  state.serviceRunning ? AppIcons.pause : AppIcons.wifi,
                  size: 17,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          _SectionHeader(
            title: '本机配对码',
            trailing: state.serviceRunning
                ? UiButton.ghost(
                    size: UiControlSize.compact,
                    onPressed: controller.enablePairingMode,
                    leading: const Icon(AppIcons.refresh, size: 14),
                    child: const Text('刷新'),
                  )
                : null,
          ),
          const SizedBox(height: 6),
          if (invite == null)
            Text(
              state.serviceRunning ? '配对码已失效，点击刷新生成新码。' : '开启连接后显示本机配对码。',
              style: theme.textTheme.bodySmall,
            )
          else ...[
            UiSelectionArea(
              child: Text(
                invite.code,
                maxLines: 1,
                style: theme.textTheme.headlineLarge?.copyWith(
                  fontSize: 28,
                  height: 1.15,
                  letterSpacing: 4,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '在对方设备输入 · 有效至 ${TimeOfDay.fromDateTime(invite.expiresAt).format(context)}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// 已配对设备条目
class _PairedDeviceTile extends ConsumerWidget {
  const _PairedDeviceTile({required this.device, required this.online});

  final Device device;
  final bool online;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(devicesControllerProvider.notifier);
    final clientTransferring = ref.watch(
      syncTransferWithDeviceProvider(device.deviceId),
    );
    final serverTransferring = ref.watch(
      syncServerTransferringWithDeviceProvider(device.deviceId),
    );
    final transferring = clientTransferring || serverTransferring;
    return AppContentRow(
      contentPadding: const EdgeInsets.symmetric(vertical: 10),
      leading: transferring
          ? const SizedBox.square(
              dimension: 30,
              child: Center(child: UiLoading(size: UiLoadingSize.small)),
            )
          : AppIconBadge(icon: _platformIcon(device.platform)),
      title: Row(
        children: [
          Flexible(
            child: Text(
              device.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 7),
          SyncStatusBadge(
            online ? '在线' : '离线',
            tone: online ? SyncStatusTone.positive : SyncStatusTone.neutral,
          ),
        ],
      ),
      subtitle: Text(
        transferring
            ? '正在传输 · ${_platformLabel(device.platform)}'
            : '${_platformLabel(device.platform)} · ${device.lastSeenAt != null ? _formatTime(device.lastSeenAt!) : '从未'}在线',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      hoverActions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FTooltip(
            tipBuilder: (_, _) => const Text('测试连接'),
            child: UiIconButton.ghost(
              icon: const Icon(AppIcons.wifi, size: 17),
              onPressed: () async {
                final ok = await controller.testConnection(device);
                if (!context.mounted) return;
                if (ok) {
                  AppToast.success(context, '「${device.name}」连接正常');
                } else {
                  AppToast.error(context, '「${device.name}」无法连接');
                }
              },
            ),
          ),
          FTooltip(
            tipBuilder: (_, _) => const Text('解除配对'),
            child: UiIconButton.ghost(
              icon: const Icon(AppIcons.unlink, size: 17),
              onPressed: () async {
                final confirmed = await AppDialog.confirm(
                  context,
                  title: '解除与「${device.name}」的配对？',
                  content: '解除后将无法与之同步；可随时重新配对。',
                  confirmText: '解除配对',
                  isDestructive: true,
                );
                if (!confirmed) return;
                try {
                  await controller.unpair(device.deviceId);
                } catch (_) {
                  if (!context.mounted) return;
                  AppToast.error(context, '解除配对失败，请重试');
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 分区标题
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

/// 提示条目（空状态）
class _HintTile extends StatelessWidget {
  const _HintTile({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

// ---------------- 工具 ----------------

String _pairingDeviceLabel(Device device) =>
    '${device.name} · ${device.address ?? _platformLabel(device.platform)}';

String _platformLabel(DevicePlatform? platform) => switch (platform) {
  DevicePlatform.windows => 'Windows',
  DevicePlatform.macOS => 'macOS',
  DevicePlatform.iOS => 'iOS',
  DevicePlatform.android => 'Android',
  DevicePlatform.linux => 'Linux',
  null => '未知平台',
};

IconData _platformIcon(DevicePlatform? platform) => switch (platform) {
  DevicePlatform.windows => AppIcons.monitor,
  DevicePlatform.macOS => AppIcons.laptop,
  DevicePlatform.iOS => AppIcons.smartphone,
  DevicePlatform.android => AppIcons.smartphone,
  DevicePlatform.linux => AppIcons.monitor,
  null => AppIcons.monitorOff,
};

String _formatTime(DateTime time) {
  final local = time.toLocal();
  final now = DateTime.now();
  final diff = now.difference(local);
  if (diff.inMinutes < 1) return '刚刚';
  if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
  if (diff.inDays < 1) return '${diff.inHours} 小时前';
  return '${local.month}/${local.day} '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}
