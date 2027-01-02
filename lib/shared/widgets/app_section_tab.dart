import 'package:flutter/material.dart';

import 'app_layout_breakpoints.dart';
import 'app_ui.dart';

/// 分区入口。数字使用次级字号，短线标记当前页面。
class AppSectionTab extends StatelessWidget {
  const AppSectionTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.buttonKey,
    this.count,
    this.expanded = false,
  });

  static double horizontalInset(bool compact) => compact ? 4 : 6;

  final String label;
  final int? count;
  final Key? buttonKey;
  final bool selected, expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final fontSize = compact ? 14.0 : 17.0;
    final largeText = MediaQuery.textScalerOf(context).scale(fontSize) > 22;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    return Semantics(
      selected: selected,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          UiButton.ghost(
            key: buttonKey,
            expands: expanded,
            size: expanded ? UiControlSize.prominent : UiControlSize.regular,
            padding: EdgeInsets.fromLTRB(
              horizontalInset(compact),
              largeText ? 2 : 4,
              horizontalInset(compact),
              largeText ? 8 : 4,
            ),
            foregroundColor: selected
                ? colors.onSurface
                : colors.onSurfaceVariant,
            onPressed: onPressed,
            child: Text.rich(
              TextSpan(
                text: label,
                children: [
                  if (count != null)
                    TextSpan(
                      text: ' $count',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                height: 1.2,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          IgnorePointer(
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: selected ? (compact ? 18 : 24) : 0,
              height: 3,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
