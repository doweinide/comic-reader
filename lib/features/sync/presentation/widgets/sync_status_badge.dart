import 'package:flutter/material.dart';

enum SyncStatusTone { neutral, positive, active, failed }

/// Status color supplements the label, keeping connectivity separate from
/// discovery and from the current state of a file transfer.
class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge(
    this.label, {
    super.key,
    this.tone = SyncStatusTone.neutral,
  });

  final String label;
  final SyncStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = switch (tone) {
      SyncStatusTone.neutral => colors.onSurfaceVariant,
      SyncStatusTone.positive =>
        theme.brightness == Brightness.dark
            ? const Color(0xff77c6a6)
            : const Color(0xff267051),
      SyncStatusTone.active => colors.primary,
      SyncStatusTone.failed => colors.error,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Text(
          label,
          maxLines: 1,
          style: theme.textTheme.labelSmall?.copyWith(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w500,
            height: 1.15,
          ),
        ),
      ),
    );
  }
}
