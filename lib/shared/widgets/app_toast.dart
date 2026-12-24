import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

/// Toast / Snackbar 类型
enum ToastType { info, success, warning, error }

/// 通用提示；统一使用组件库 Toast。
class AppToast {
  AppToast._();

  static IconData _icon(ToastType type) => switch (type) {
    ToastType.info => AppIcons.info,
    ToastType.success => AppIcons.circleCheck,
    ToastType.warning => AppIcons.triangleAlert,
    ToastType.error => AppIcons.circleAlert,
  };

  /// 显示 Toast
  static void show(
    BuildContext context,
    String message, {
    ToastType type = ToastType.info,
    Duration duration = const Duration(seconds: 2),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    showFToast(
      context: context,
      title: Text(message),
      icon: Icon(_icon(type), size: 18),
      alignment: useUiBottomSheet(context)
          ? FToastAlignment.topCenter
          : FToastAlignment.bottomRight,
      // Forui's entrance slides by the toast's full height. Keep the first
      // frame inside the safe area, including when another toast is visible.
      style: const FToastStyleDelta.delta(
        motion: FToastMotionDelta.delta(
          entranceDuration: Duration.zero,
          transitionDuration: Duration.zero,
        ),
      ),
      duration: duration,
      suffixBuilder: onAction == null
          ? null
          : (context, entry) => UiButton.outline(
              size: UiControlSize.compact,
              onPressed: () {
                entry.dismiss();
                onAction();
              },
              child: Text(actionLabel ?? '确定'),
            ),
    );
  }

  static void info(BuildContext context, String message) =>
      show(context, message, type: ToastType.info);

  static void success(BuildContext context, String message) =>
      show(context, message, type: ToastType.success);

  static void warning(BuildContext context, String message) =>
      show(context, message, type: ToastType.warning);

  static void error(BuildContext context, String message) =>
      show(context, message, type: ToastType.error);
}
