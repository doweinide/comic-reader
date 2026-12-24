import 'package:flutter/material.dart';

import 'ui_loading.dart';

/// Centered loading feedback for pages and overlays.
class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.message, this.size = 32, this.color});

  final String? message;
  final double size;
  final Color? color;

  UiLoadingSize get _uiSize => switch (size) {
    <= 20 => UiLoadingSize.small,
    <= 28 => UiLoadingSize.medium,
    <= 40 => UiLoadingSize.large,
    _ => UiLoadingSize.extraLarge,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = message?.trim();
    final hasMessage = label != null && label.isNotEmpty;
    return Center(
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            UiLoading(
              size: _uiSize,
              color: color,
              semanticsLabel: hasMessage ? label : '正在加载',
            ),
            if (hasMessage) ...[
              const SizedBox(height: 6),
              ExcludeSemantics(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: color ?? theme.colorScheme.onSurfaceVariant,
                    letterSpacing: .5,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class UiLoadingOverlay extends StatelessWidget {
  const UiLoadingOverlay({
    super.key,
    required this.isLoading,
    required this.child,
    this.message,
  });

  final bool isLoading;
  final Widget child;
  final String? message;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      if (isLoading)
        Positioned.fill(
          child: ColoredBox(
            color: Colors.black54,
            child: LoadingView(message: message, size: 24, color: Colors.white),
          ),
        ),
    ],
  );
}

class LoadingOverlay extends UiLoadingOverlay {
  const LoadingOverlay({
    super.key,
    required super.isLoading,
    required super.child,
    super.message,
  });
}
