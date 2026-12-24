import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart'
    show
        FAccessibilityMotion,
        FAccessibilityScope,
        FInheritedCircularProgressStyle;

enum UiLoadingSize {
  small(16),
  medium(24),
  large(32),
  extraLarge(48);

  const UiLoadingSize(this.dimension);
  final double dimension;
}

/// Four book spines passing a wave from left to right.
class UiLoading extends StatefulWidget {
  const UiLoading({
    super.key,
    this.size = UiLoadingSize.medium,
    this.color,
    this.semanticsLabel = '正在加载',
    this.animateWhenReduced = false,
  });

  final UiLoadingSize size;
  final Color? color;

  /// Set to null when an adjacent control already describes the operation.
  final String? semanticsLabel;
  final bool animateWhenReduced;

  @override
  State<UiLoading> createState() => _UiLoadingState();
}

class _UiLoadingState extends State<UiLoading>
    with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(UiLoading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animateWhenReduced != widget.animateWhenReduced) {
      _updateMotion();
    }
  }

  void _updateMotion() {
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    final disabled = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final motion =
        context.findAncestorWidgetOfExactType<FAccessibilityScope>() == null
        ? null
        : FAccessibilityScope.motionOf(context);
    // Android also sets disableAnimations when window transitions are off.
    // Forui mirrors that flag, even for an ongoing activity indicator.
    final windowScaleOff =
        !kIsWeb &&
        Theme.of(context).platform == TargetPlatform.android &&
        features.disableAnimations;
    final reduced =
        features.reduceMotion ||
        motion == FAccessibilityMotion.reduced ||
        (!windowScaleOff &&
            (disabled || motion == FAccessibilityMotion.disabled));
    if (!TickerMode.valuesOf(context).enabled) {
      _wave.stop();
    } else if (reduced && !widget.animateWhenReduced) {
      _wave.stop();
      _wave.value = 0;
    } else if (!_wave.isAnimating) {
      _wave.repeat();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ??
        FInheritedCircularProgressStyle.of(context)?.iconStyle.color ??
        Theme.of(context).colorScheme.primary;
    final icon = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size.dimension),
        painter: _ShelfLoadingPainter(_wave, color),
      ),
    );
    return widget.semanticsLabel == null
        ? icon
        : Semantics(
            label: widget.semanticsLabel,
            textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
            liveRegion: true,
            child: icon,
          );
  }
}

class _ShelfLoadingPainter extends CustomPainter {
  _ShelfLoadingPainter(this.wave, this.color) : super(repaint: wave);

  final Animation<double> wave;
  final Color color;

  // Keep the silhouette legible even when only the first frame is shown.
  // The bands are transparent so they work on gradients and tinted buttons.
  static Path _spine(double height, {double? band}) {
    final shape = Path()
      ..addRRect(
        RRect.fromLTRBR(-1.8, -height, 1.8, 0, const Radius.circular(1.1)),
      );
    if (band != null) {
      shape
        ..fillType = PathFillType.evenOdd
        ..addRRect(
          RRect.fromLTRBR(
            -1.2,
            -band,
            1.2,
            1 - band,
            const Radius.circular(.5),
          ),
        );
    }
    return shape;
  }

  static final _books = [
    _spine(12, band: 9.5),
    _spine(14.5),
    _spine(11),
    _spine(13, band: 3.5),
  ];
  static final _compactBooks = [_spine(12), _books[1], _books[2], _spine(13)];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final side = size.shortestSide;
    final books = side < 24 ? _compactBooks : _books;
    final paint = Paint();
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    canvas.scale(side / 24);
    for (var i = 0; i < books.length; i++) {
      // Squaring the cosine pulse softens the landing between lifts.
      final pulse = .5 + .5 * math.cos(2 * math.pi * (wave.value - i * .21));
      final lift = pulse * pulse;
      paint.color = color.withValues(alpha: color.a * (.48 + .52 * lift));
      canvas.save();
      canvas.translate(3.0 + 5 * i, 20.5 - 3.5 * lift);
      if (i == 3) canvas.rotate(.24 - .12 * lift);
      canvas.drawPath(books[i], paint);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShelfLoadingPainter old) =>
      old.wave != wave || old.color != color;
}
