import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 数字嵌在图标右上角，缺口透出当前页面、图片或悬停背景。
class AppCountedIcon extends StatelessWidget {
  const AppCountedIcon({
    super.key,
    required this.child,
    required this.size,
    this.count,
    this.countColor,
  }) : assert(size > 0),
       assert(count == null || count >= 0);

  final Widget child;
  final double size;
  final int? count;
  final Color? countColor;

  @override
  Widget build(BuildContext context) {
    final glyph = SizedBox.square(dimension: size, child: child);
    final value = count;
    if (value == null) return glyph;

    final labelLeft = size * .68;
    final labelDepth = math.min(size * .18, 4.5);
    final gap = math.min(size * .06, 1.25);
    return Stack(
      alignment: Alignment.bottomLeft,
      children: [
        ClipPath(
          clipper: _CountNotch(labelLeft - gap, labelDepth + gap),
          child: glyph,
        ),
        Padding(
          padding: EdgeInsets.only(left: labelLeft, bottom: size - labelDepth),
          child: Text(
            value > 999 ? '999+' : '$value',
            semanticsLabel: '$value',
            maxLines: 1,
            softWrap: false,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: (size * .38).clamp(7.0, 9.0),
              height: 1,
              fontWeight: FontWeight.w500,
              letterSpacing: 0,
              fontFeatures: const [FontFeature.tabularFigures()],
              color:
                  countColor ?? Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _CountNotch extends CustomClipper<Path> {
  const _CountNotch(this.left, this.bottom);

  final double left;
  final double bottom;

  @override
  Path getClip(Size size) {
    final radius = math.min(2.5, bottom / 2);
    return Path()
      ..moveTo(0, 0)
      ..lineTo(left, 0)
      ..lineTo(left, bottom - radius)
      ..quadraticBezierTo(left, bottom, left + radius, bottom)
      ..lineTo(size.width, bottom)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_CountNotch oldClipper) =>
      left != oldClipper.left || bottom != oldClipper.bottom;
}
