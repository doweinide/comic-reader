import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';

/// 圆形续读入口。手机使用较大的点击区，内圈留白与相邻操作对齐。
class ContinueReadingButton extends StatelessWidget {
  const ContinueReadingButton({
    super.key,
    required this.onPressed,
    this.compact = false,
  });

  final VoidCallback onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.readingAccent(Theme.of(context).brightness);
    final extent = compact ? 44.0 : 40.0;
    final play = Transform.translate(
      offset: const Offset(1, 0),
      child: Icon(AppIcons.playFill, size: compact ? 16 : 20),
    );
    return Tooltip(
      message: '继续阅读',
      child: UiButton(
        width: extent,
        height: extent,
        padding: EdgeInsets.zero,
        borderRadius: BorderRadius.circular(extent / 2),
        backgroundColor: compact ? Colors.transparent : accent,
        hoverBackgroundColor: compact
            ? accent.withValues(alpha: .10)
            : Color.alphaBlend(Colors.black.withValues(alpha: .08), accent),
        foregroundColor: Colors.white,
        onPressed: onPressed,
        child: compact
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 30,
                  child: Center(child: play),
                ),
              )
            : play,
      ),
    );
  }
}
