import 'package:flutter/material.dart';
import 'package:flutter_starter/app/theme/app_colors.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

/// Keep both detail columns aligned even when a single chapter needs no sort button.
class ComicDetailHeading extends StatelessWidget {
  const ComicDetailHeading({
    super.key,
    required this.label,
    required this.count,
    this.action,
  });

  final String label;
  final int count;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.only(bottom: 12),
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: UiControlSize.prominent.extent,
                      ),
                      child: Center(
                        widthFactor: 1,
                        child: Text(
                          label,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    Container(
                      height: 3,
                      width: 28,
                      decoration: BoxDecoration(
                        color: AppColors.readingAccent(theme.brightness),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 7),
              Text(
                '$count',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          ?action,
        ],
      ),
    );
  }
}
