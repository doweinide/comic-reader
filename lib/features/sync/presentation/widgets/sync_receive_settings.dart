import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/shells/shell_canvas.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../pages/remote_library_picker_page.dart';

final _canReceiveProvider = Provider.autoDispose<bool>((ref) {
  final enabled = ref.watch(syncSelectionProvider.select((s) => s.comicFiles));
  final online = ref.watch(
    devicesControllerProvider.select(
      (state) => state.paired.any((d) => state.isOnline(d.deviceId)),
    ),
  );
  return enabled && online && !ref.watch(syncCancellationInProgressProvider);
});

class _ReceiveButton extends ConsumerWidget {
  const _ReceiveButton({this.expands = false});
  final bool expands;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(_canReceiveProvider);
    return UiButton.secondary(
      key: const ValueKey('sync-receive-button'),
      expands: expands,
      enabled: enabled,
      size: expands ? UiControlSize.prominent : UiControlSize.regular,
      onPressed: enabled
          ? () => FileSyncSettingsCard._pickDeviceAndPull(context, ref)
          : null,
      leading: const Icon(AppIcons.download, size: 16),
      child: const Text('接收漫画'),
    );
  }
}

class FileSyncSettingsCard extends ConsumerWidget {
  const FileSyncSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final filesEnabled = ref.watch(
      syncSelectionProvider.select((s) => s.comicFiles),
    );
    return Column(
      key: const ValueKey('sync-receive-settings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final title = Text(
              '漫画文件接收',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            );
            if (constraints.maxWidth <
                250 * MediaQuery.textScalerOf(context).scale(1)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title,
                  const SizedBox(height: 10),
                  const _ReceiveButton(expands: true),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: title),
                const _ReceiveButton(),
              ],
            );
          },
        ),
        if (!filesEnabled)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('在同步内容中勾选漫画文件后启用', style: theme.textTheme.bodySmall),
          ),
        const Divider(height: 24),
        const PrivacyReceiveRow(),
      ],
    );
  }

  /// 同步隐私文件夹：选设备 → 验证传输者隐私密码 → 拉取（含隐私）→ 多选同步
  static Future<void> _pullPrivacy(BuildContext context, WidgetRef ref) async {
    if (!ref.read(syncSelectionProvider).comicFiles) return;
    final state = ref.read(devicesControllerProvider);
    final devices = state.paired
        .where((d) => state.isOnline(d.deviceId))
        .toList();
    if (devices.isEmpty) {
      AppToast.warning(context, '暂无在线设备，请先连接设备');
      return;
    }
    final device = await _pickDevice(context, devices);
    if (device == null || !context.mounted) return;

    // 验证传输者隐私密码：对端校验通过才允许拉取隐私内容
    final password = await _showPrivacyPasswordDialog(context);
    if (password == null || !context.mounted) return;
    try {
      await ref
          .read(fileSyncServiceProvider)
          .verifyPrivacyPassword(device, password);
    } on SyncHttpException catch (e) {
      if (context.mounted) {
        AppToast.error(context, '隐私密码验证失败：${e.message}');
      }
      return;
    } catch (e) {
      if (context.mounted) AppToast.error(context, '验证失败：$e');
      return;
    }
    if (!context.mounted) return;

    await _pickDeviceAndPull(
      context,
      ref,
      device: device,
      includePrivate: true,
      privacyPassword: password,
    );
  }

  /// 从设备拉取漫画：选设备 → 多选漫画 → 批量拉取
  ///
  /// [includePrivate] 为 true 时携带 [privacyPassword] 请求隐私范围，
  /// 选择器内隐私漫画以锁图标标识。
  static Future<void> _pickDeviceAndPull(
    BuildContext context,
    WidgetRef ref, {
    bool includePrivate = false,
    String? privacyPassword,
    Device? device,
  }) async {
    if (!ref.read(syncSelectionProvider).comicFiles) return;
    final state = ref.read(devicesControllerProvider);
    final devices = state.paired
        .where((d) => state.isOnline(d.deviceId))
        .toList();
    if (devices.isEmpty) {
      AppToast.warning(context, '暂无在线设备，请先连接设备');
      return;
    }
    final peer = device ?? await _pickDevice(context, devices);
    if (peer == null || !context.mounted) return;

    try {
      final comics = await ref
          .read(fileSyncServiceProvider)
          .fetchRemoteLibrary(
            peer,
            includePrivate: includePrivate,
            privacyPassword: privacyPassword,
          );
      if (!context.mounted) return;
      if (comics.isEmpty) {
        AppToast.warning(context, '对端漫画库为空');
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ShellPageSurface(
            child: RemoteLibraryPickerPage(
              device: peer,
              comics: comics,
              privacyPassword: privacyPassword,
            ),
          ),
        ),
      );
    } catch (e) {
      if (context.mounted) AppToast.error(context, '拉取失败：$e');
    }
  }

  /// 选择对端设备
  static Future<Device?> _pickDevice(
    BuildContext context,
    List<Device> devices,
  ) {
    return showUiDialog<Device>(
      context: context,
      builder: (dialogContext) => UiDialog(
        title: const Text('选择设备'),
        child: UiSelect<Device>(
          placeholder: const Text('请选择设备'),
          selectedOptionBuilder: (_, device) => Text(device.name),
          options: [
            for (final device in devices)
              UiOption(
                value: device,
                child: Text('${device.name} · ${device.address ?? '地址未知'}'),
              ),
          ],
          onChanged: (device) {
            if (device != null) Navigator.pop(dialogContext, device);
          },
        ),
      ),
    );
  }

  /// 输入传输者隐私密码对话框
  static Future<String?> _showPrivacyPasswordDialog(BuildContext context) {
    final controller = TextEditingController();
    return showUiDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (_) => Material(
        type: MaterialType.transparency,
        child: UiDialog(
          title: Text('传输者隐私密码'),
          constraints: const BoxConstraints(maxWidth: 400),
          actions: [
            Builder(
              builder: (dialogContext) => UiButton.secondary(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
            ),
            Builder(
              builder: (dialogContext) => UiButton(
                onPressed: () {
                  if (controller.text.isEmpty) return;
                  Navigator.pop(dialogContext, controller.text);
                },
                child: const Text('验证并同步'),
              ),
            ),
          ],
          child: Builder(
            builder: (dialogContext) => UiInput(
              controller: controller,
              obscureText: true,
              autofocus: true,
              onSubmitted: (v) => Navigator.pop(dialogContext, v),
              label: Text('输入传输者设置的隐私密码'),
              placeholder: Text('用于验证同步隐私文件夹'),
            ),
          ),
        ),
      ),
    );
  }
}

class PrivacyReceiveRow extends ConsumerWidget {
  const PrivacyReceiveRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canReceive = ref.watch(_canReceiveProvider);
    return AppContentRow(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      leading: const Icon(AppIcons.lock, size: 24),
      title: const Text(
        '接收隐私漫画',
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
      ),
      subtitle: const Text('需验证对方密码', style: TextStyle(fontSize: 12)),
      trailing: const Icon(AppIcons.chevronRight, size: 16),
      enabled: canReceive,
      onTap: canReceive
          ? () => FileSyncSettingsCard._pullPrivacy(context, ref)
          : null,
    );
  }
}
