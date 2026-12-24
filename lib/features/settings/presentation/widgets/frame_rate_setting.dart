import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_switch_row.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../providers/performance_settings_provider.dart';

class FrameRateSetting extends ConsumerStatefulWidget {
  const FrameRateSetting({super.key});

  @override
  ConsumerState<FrameRateSetting> createState() => _FrameRateSettingState();
}

class _FrameRateSettingState extends ConsumerState<FrameRateSetting> {
  bool _saving = false;

  Future<void> _setEnabled(bool enabled) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(frameRateOverlayEnabledProvider.notifier)
          .setEnabled(enabled);
    } catch (_) {
      if (mounted) AppToast.error(context, '帧率显示设置保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(frameRateOverlayEnabledProvider);
    return AppSwitchRow(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      borderRadius: BorderRadius.zero,
      title: Text(
        '显示帧率',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 15),
      ),
      enabled: !_saving,
      value: enabled,
      onChanged: _setEnabled,
      switchKey: const ValueKey('frame-rate-overlay-switch'),
    );
  }
}
