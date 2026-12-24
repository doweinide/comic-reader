import 'package:flutter/material.dart';
import 'app_ui.dart';

/// 通用 forui 对话框工具。
class AppDialog {
  AppDialog._();

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String content,
    String confirmText = '确定',
    VoidCallback? onConfirm,
  }) => showUiDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => Material(
      type: MaterialType.transparency,
      child: UiDialog(
        title: Text(title),
        constraints: const BoxConstraints(maxWidth: 400),
        actions: [
          Builder(
            builder: (dialogContext) => UiButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                onConfirm?.call();
              },
              child: Text(confirmText),
            ),
          ),
        ],
        child: Text(content),
      ),
    ),
  );

  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String content,
    String confirmText = '确定',
    String cancelText = '取消',
    bool isDestructive = false,
  }) async =>
      await showUiDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (_) => Material(
          type: MaterialType.transparency,
          child: UiDialog(
            title: Text(title),
            constraints: const BoxConstraints(maxWidth: 400),
            actions: [
              Builder(
                builder: (dialogContext) => UiButton.outline(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(cancelText),
                ),
              ),
              Builder(
                builder: (dialogContext) => UiButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  backgroundColor: isDestructive
                      ? Theme.of(context).colorScheme.error
                      : null,
                  child: Text(confirmText),
                ),
              ),
            ],
            child: Text(content),
          ),
        ),
      ) ??
      false;
}
