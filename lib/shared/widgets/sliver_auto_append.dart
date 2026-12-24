import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Requests the next batch when the section end is visible, or within the
/// viewport cache when [prefetch] is enabled.
///
/// Use a new key for each batch. The callback runs once per key and only
/// after layout, so it can safely change the number of results.
class SliverAutoAppend extends LeafRenderObjectWidget {
  const SliverAutoAppend({
    super.key,
    required this.onVisible,
    this.prefetch = false,
  });

  /// Load the next image batch when its boundary enters the viewport cache.
  final bool prefetch;

  final VoidCallback onVisible;

  @override
  RenderSliver createRenderObject(BuildContext context) =>
      _RenderSliverAutoAppend(onVisible, prefetch);

  @override
  void updateRenderObject(BuildContext context, RenderSliver renderObject) {
    (renderObject as _RenderSliverAutoAppend)
      ..onVisible = onVisible
      ..prefetch = prefetch;
  }
}

class _RenderSliverAutoAppend extends RenderSliver {
  _RenderSliverAutoAppend(this.onVisible, this._prefetch);

  VoidCallback onVisible;
  bool _prefetch;
  set prefetch(bool value) {
    if (_prefetch == value) return;
    _prefetch = value;
    markNeedsLayout();
  }

  bool get _inRange =>
      (_prefetch ? geometry!.cacheExtent : geometry!.paintExtent) > 0;

  bool _scheduled = false;
  bool _reported = false;

  @override
  void performLayout() {
    const extent = 1.0;
    final paint = calculatePaintOffset(constraints, from: 0, to: extent);
    geometry = SliverGeometry(
      scrollExtent: extent,
      paintExtent: paint,
      maxPaintExtent: extent,
      cacheExtent: calculateCacheOffset(constraints, from: 0, to: extent),
    );
    if (!_inRange || _scheduled || _reported) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!attached || !_inRange || _reported) return;
      _reported = true;
      onVisible();
    });
  }
}
