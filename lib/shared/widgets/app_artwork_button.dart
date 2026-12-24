import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

/// 图片与说明共用一个点击区，交互反馈绘制在封面上方。
class AppArtworkButton extends StatelessWidget {
  const AppArtworkButton({
    super.key,
    required this.label,
    required this.radius,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final BorderRadius radius;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FTappable(
      semanticsLabel: label,
      behavior: HitTestBehavior.opaque,
      onPress: onPressed,
      builder: (context, states, child) {
        final pressed = states.contains(FTappableVariant.pressed);
        final hovered = states.contains(FTappableVariant.hovered);
        final focused = states.contains(FTappableVariant.primaryFocused);
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: pressed || hovered
                ? colors.onSurface.withValues(alpha: pressed ? .12 : .065)
                : null,
            border: focused
                ? Border.all(color: colors.primary, width: 2)
                : null,
          ),
          child: child,
        );
      },
      child: ExcludeSemantics(child: child),
    );
  }
}
