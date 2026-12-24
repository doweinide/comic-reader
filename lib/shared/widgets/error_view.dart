import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import '../../core/error/failures.dart';

/// 错误视图（Ui UI，带重试按钮）
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, this.failure, this.message, this.onRetry});

  final Failure? failure;
  final String? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final text = message ?? failure?.displayMessage ?? '发生未知错误';
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              AppIcons.circleAlert,
              size: 32,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              UiButton.outline(
                onPressed: onRetry,
                height: 32,
                expands: false,
                leading: Icon(AppIcons.refresh, size: 18),
                child: const Text('重试'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
