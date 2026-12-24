import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/thumbnail_scale_provider.dart';
import 'ui_popover_style.dart';

/// A mouse-only enlargement. The preview is built on demand, and its caller
/// chooses exactly which image or saved crop to display.
class ImageHoverPreview extends StatefulWidget {
  const ImageHoverPreview({
    super.key,
    required this.aspectRatio,
    required this.contentIdentity,
    required this.previewBuilder,
    required this.child,
    this.previewKey,
    this.showsWholeImage = false,
    this.enabled = true,
  }) : assert(aspectRatio > 0);

  final double aspectRatio;
  final Object contentIdentity;
  final Widget Function(BuildContext, Size logicalSize) previewBuilder;
  final Widget child;
  final Key? previewKey;
  final bool showsWholeImage;
  final bool enabled;

  static bool isLong(double? aspectRatio) =>
      aspectRatio != null &&
      aspectRatio.isFinite &&
      aspectRatio > 0 &&
      (aspectRatio <= .4 || aspectRatio >= 2.5);

  @override
  State<ImageHoverPreview> createState() => _ImageHoverPreviewState();
}

class _ImageHoverPreviewState extends State<ImageHoverPreview> {
  // Scrolling can synthesize an enter for a different card under a stationary
  // cursor. A fresh enter on an asynchronously loaded thumbnail is valid.
  static final _scrolledAt = Expando<Offset>();
  final _portal = OverlayPortalController();
  Timer? _delay;
  ScrollPosition? _scroll;
  Offset? _point;

  void _cancel() {
    _delay?.cancel();
    _delay = null;
    _scroll?.removeListener(_onScroll);
    _scroll = null;
  }

  void _dismiss() {
    _cancel();
    if (!_portal.isShowing) return;
    // Route, thumbnail and scroll changes may arrive while the sliver is
    // building or laying out. A portal can only be hidden outside that phase.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _portal.isShowing) _portal.hide();
      });
    } else {
      _portal.hide();
    }
  }

  void _onScroll() {
    final position = _scroll;
    if (position != null) _scrolledAt[position] = _point;
    _dismiss();
  }

  void _hover(PointerEvent event) {
    if (!widget.enabled ||
        event.kind != PointerDeviceKind.mouse ||
        event.buttons != 0) {
      return;
    }
    _point = event.position;
    final position = Scrollable.maybeOf(context)?.position;
    if (position != null) {
      if (position.isScrollingNotifier.value) {
        _scrolledAt[position] = _point;
        return;
      }
      final moved = event is PointerHoverEvent && event.delta != Offset.zero;
      if (_scrolledAt[position] == _point && !moved) return;
      _scrolledAt[position] = null;
    }
    if (_delay != null || _portal.isShowing) return;
    if (ModalRoute.isCurrentOf(context) == false) return;
    _scroll = position;
    position?.addListener(_onScroll);
    final delay = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(hoverDelayProvider);
    _delay = Timer(Duration(milliseconds: delay), () {
      _delay = null;
      if (!mounted || ModalRoute.isCurrentOf(context) == false) {
        _cancel();
        return;
      }
      _portal.show();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Only a pending or open overlay needs route notifications. The delay
    // starts after the first hover has subscribed to the current route.
    if ((_delay != null || _portal.isShowing) &&
        ModalRoute.isCurrentOf(context) == false) {
      _dismiss();
    }
  }

  @override
  void didUpdateWidget(ImageHoverPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contentIdentity != widget.contentIdentity ||
        oldWidget.showsWholeImage != widget.showsWholeImage ||
        oldWidget.enabled != widget.enabled) {
      _dismiss();
    }
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  Widget _overlay(BuildContext context, OverlayChildLayoutInfo info) {
    const gap = 10.0;
    const frame = 5.0;
    final padding = MediaQuery.paddingOf(context);
    final safe = Rect.fromLTRB(
      padding.left + gap,
      padding.top + gap,
      info.overlaySize.width - padding.right - gap,
      info.overlaySize.height - padding.bottom - gap,
    );
    if (safe.shortestSide <= 2 * frame) return const SizedBox.shrink();
    final anchor = MatrixUtils.transformRect(
      info.childPaintTransform,
      Offset.zero & info.childSize,
    );
    final source = Size(widget.aspectRatio, 1);
    final imageSize = applyBoxFit(
      BoxFit.contain,
      source,
      safe.deflate(frame).size,
    ).destination;
    if (widget.showsWholeImage) {
      final current = applyBoxFit(
        BoxFit.contain,
        source,
        anchor.size,
      ).destination;
      if (current.width <= safe.width &&
          current.height <= safe.height &&
          imageSize.longestSide < current.longestSide * 1.25) {
        return const SizedBox.shrink();
      }
    }
    final width = imageSize.width + 2 * frame;
    final height = imageSize.height + 2 * frame;
    final right = safe.right - anchor.right;
    final left = anchor.left - safe.left;
    final below = safe.bottom - anchor.bottom;
    final above = anchor.top - safe.top;
    var x = anchor.center.dx - width / 2;
    var y = anchor.center.dy - height / 2;
    if (right >= width + gap || left >= width + gap) {
      x = right >= width + gap ? anchor.right + gap : anchor.left - width - gap;
    } else if (below >= height + gap || above >= height + gap) {
      y = below >= height + gap
          ? anchor.bottom + gap
          : anchor.top - height - gap;
    } else {
      x = right > left ? safe.right - width : safe.left;
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          children: [
            Positioned(
              left: x.clamp(safe.left, math.max(safe.left, safe.right - width)),
              top: y.clamp(safe.top, math.max(safe.top, safe.bottom - height)),
              width: width,
              height: height,
              child: UiPopoverSurface(
                key: widget.previewKey,
                child: Padding(
                  padding: const EdgeInsets.all(frame),
                  child: widget.previewBuilder(context, imageSize),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    overlayChildBuilder: _overlay,
    child: MouseRegion(
      onEnter: _hover,
      onHover: _hover,
      onExit: (_) => _dismiss(),
      child: Listener(
        onPointerDown: (_) => _dismiss(),
        onPointerSignal: (_) => _onScroll(),
        onPointerPanZoomStart: (_) => _onScroll(),
        child: widget.child,
      ),
    ),
  );
}
