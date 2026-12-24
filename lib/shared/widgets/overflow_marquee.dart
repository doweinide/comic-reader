import 'dart:async';

import 'package:flutter/material.dart';

/// 书名可以完整显示时保持静止。溢出时，两份文字首尾相接匀速滚动。
class OverflowMarquee extends StatelessWidget {
  const OverflowMarquee(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final effective = DefaultTextStyle.of(context).style.merge(style);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final label = Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: effective,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth ||
            MediaQuery.disableAnimationsOf(context) ||
            !TickerMode.valuesOf(context).enabled) {
          return label;
        }
        final painter = TextPainter(
          text: TextSpan(text: text, style: effective),
          textScaler: scaler,
          textDirection: direction,
          locale: Localizations.maybeLocaleOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width.ceilToDouble();
        final height = painter.height.ceilToDouble();
        painter.dispose();
        if (width <= constraints.maxWidth || constraints.maxWidth <= 0) {
          return label;
        }
        return Semantics(
          label: text,
          excludeSemantics: true,
          child: SizedBox(
            height: height,
            child: ClipRect(
              child: OverflowBox(
                minWidth: 0,
                maxWidth: double.infinity,
                alignment: AlignmentDirectional.centerStart,
                child: _ScrollingTitle(
                  key: ValueKey((text, width, constraints.maxWidth, direction)),
                  width: width,
                  child: label,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ScrollingTitle extends StatefulWidget {
  const _ScrollingTitle({super.key, required this.width, required this.child});
  final double width;
  final Widget child;
  @override
  State<_ScrollingTitle> createState() => _ScrollingTitleState();
}

class _ScrollingTitleState extends State<_ScrollingTitle>
    with SingleTickerProviderStateMixin {
  static const _gap = 32.0;
  late final AnimationController _animation;
  Timer? _pause;

  @override
  void initState() {
    super.initState();
    _animation =
        AnimationController(
          vsync: this,
          duration: Duration(
            milliseconds: ((widget.width + _gap) / 34 * 1000).round(),
          ),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed) {
            _animation.reset();
            _schedule();
          }
        });
    _schedule();
  }

  void _schedule() {
    _pause = Timer(
      const Duration(milliseconds: 1400),
      () => _animation.forward(),
    );
  }

  @override
  void dispose() {
    _pause?.cancel();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sign = Directionality.of(context) == TextDirection.ltr ? -1 : 1;
    return AnimatedBuilder(
      animation: _animation,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: widget.width, child: widget.child),
          const SizedBox(width: _gap),
          SizedBox(width: widget.width, child: widget.child),
        ],
      ),
      builder: (_, child) => Transform.translate(
        offset: Offset(sign * (widget.width + _gap) * _animation.value, 0),
        child: child,
      ),
    );
  }
}
