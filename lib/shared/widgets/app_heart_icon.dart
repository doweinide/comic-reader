import 'package:flutter/material.dart';

import 'app_icons.dart';

/// 收藏前后使用同一套图标中的空心/实心爱心。
class AppHeartIcon extends StatelessWidget {
  const AppHeartIcon({
    super.key,
    this.filled = false,
    this.size = 18,
    this.color,
  });

  final bool filled;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(
    filled ? AppIcons.heartFill : AppIcons.heart,
    size: size,
    color: color,
  );
}
