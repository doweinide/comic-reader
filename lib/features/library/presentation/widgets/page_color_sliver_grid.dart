import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../../shared/widgets/thumbnail_gallery_layout.dart';

class PageColorSliverGrid extends SliverGrid {
  PageColorSliverGrid({
    super.key,
    required super.gridDelegate,
    required NullableIndexedWidgetBuilder itemBuilder,
    required this.itemCount,
    required this.anchorIdentity,
    Object? cardIdentity,
  }) : super(delegate: _GalleryChildren(cardIdentity, itemCount, itemBuilder));

  final int itemCount;

  /// Changes when the contents or display mode changes. Measurements within
  /// the same gallery retain the current page or the bottom of the gallery.
  final Object anchorIdentity;

  @override
  RenderSliverGrid createRenderObject(BuildContext context) =>
      _RenderPageColorSliverGrid(
        childManager: context as SliverMultiBoxAdaptorElement,
        gridDelegate: gridDelegate,
        itemCount: itemCount,
        anchorIdentity: anchorIdentity,
      );

  @override
  void updateRenderObject(BuildContext context, RenderSliverGrid renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderPageColorSliverGrid)
      ..itemCount = itemCount
      ..anchorIdentity = anchorIdentity;
  }
}

// Geometry changes as image sizes arrive. SliverGrid can relayout existing
// children without rebuilding every caption, popup, palette and subscription.
class _GalleryChildren extends SliverChildBuilderDelegate {
  _GalleryChildren(
    this.identity,
    int count,
    NullableIndexedWidgetBuilder buildCard,
  ) : super(
        (context, index) {
          final child = buildCard(context, index);
          if (child == null) return null;
          final grid =
              (context as SliverMultiBoxAdaptorElement).renderObject
                  as _RenderPageColorSliverGrid;
          return GalleryLoadGate(
            key: child.key == null ? null : ValueKey(child.key),
            painted: grid.isInPaintRange(index),
            child: child,
          );
        },
        childCount: count,
        addAutomaticKeepAlives: false,
      );

  final Object? identity;

  @override
  bool shouldRebuild(_GalleryChildren oldDelegate) =>
      identity == null ||
      identity != oldDelegate.identity ||
      childCount != oldDelegate.childCount;
}

/// The grid builds from its leading cache edge. On a jump, let the on-screen
/// cards subscribe before either set of neighboring cards enters the I/O queue.
class GalleryLoadGate extends StatefulWidget {
  const GalleryLoadGate({
    super.key,
    required this.painted,
    required this.child,
  });
  final bool painted;
  final Widget child;

  @override
  State<GalleryLoadGate> createState() => _GalleryLoadGateState();
}

class _GalleryLoadGateState extends State<GalleryLoadGate> {
  // The physics checks View.of(context), so evaluate during the first build.
  late bool _ready = _initiallyReady();

  bool _initiallyReady() {
    if (widget.painted && !deferThumbnailLoading(context)) {
      return true;
    }
    onThumbnailReady(
      context,
      () => setState(() => _ready = true),
      visibleFirst: true,
    );
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      _ready ? widget.child : const SizedBox.shrink();
}

class _RenderPageColorSliverGrid extends RenderSliverGrid {
  _RenderPageColorSliverGrid({
    required super.childManager,
    required super.gridDelegate,
    required this.itemCount,
    required this.anchorIdentity,
  });

  int itemCount;
  Object anchorIdentity;
  SliverGridLayout? _previousLayout;
  Object? _previousIdentity;
  (double, AxisDirection)? _previousCrossAxis;
  int? _previousCount;
  var _paintStart = 0.0;
  var _paintEnd = 0.0;

  bool isInPaintRange(int index) {
    final tile = _previousLayout?.getGeometryForChildIndex(index);
    return tile == null ||
        (tile.trailingScrollOffset > _paintStart &&
            tile.scrollOffset < _paintEnd);
  }

  @override
  void performLayout() {
    final layout = gridDelegate.getLayout(constraints);
    final crossAxis = (
      constraints.crossAxisExtent,
      constraints.crossAxisDirection,
    );
    final previous = _previousLayout;
    final preserveAnchor =
        previous != null &&
        previous != layout &&
        _previousIdentity == anchorIdentity &&
        _previousCrossAxis == crossAxis &&
        _previousCount == itemCount &&
        itemCount > 0;
    _previousLayout = layout;
    _previousIdentity = anchorIdentity;
    _previousCrossAxis = crossAxis;
    _previousCount = itemCount;

    final offset = constraints.scrollOffset;
    _paintStart = offset;
    _paintEnd = offset + constraints.remainingPaintExtent;
    if (preserveAnchor && offset > 0 && constraints.remainingPaintExtent > 0) {
      final oldEnd = previous.computeMaxScrollOffset(itemCount);
      final atBottom =
          offset + constraints.remainingPaintExtent >=
          oldEnd - precisionErrorTolerance;
      final double delta;
      if (atBottom) {
        delta = layout.computeMaxScrollOffset(itemCount) - oldEnd;
      } else {
        final anchor = previous.getMaxChildIndexForScrollOffset(
          offset + precisionErrorTolerance,
        );
        delta =
            layout.getGeometryForChildIndex(anchor).scrollOffset -
            previous.getGeometryForChildIndex(anchor).scrollOffset;
      }
      final correction = math.max(-offset, delta);
      if (correction.abs() > precisionErrorTolerance) {
        // Apply before painting without interrupting the current drag or fling.
        geometry = SliverGeometry(scrollOffsetCorrection: correction);
        return;
      }
    }
    super.performLayout();
  }
}

class GalleryGridLayout extends SliverGridLayout {
  const GalleryGridLayout(this.tiles, this.ends);
  final List<SliverGridGeometry> tiles;
  final List<double> ends;

  // Both the start offsets and the maximum trailing offsets are monotonic,
  // including at section boundaries. A tall card may span several later ones.
  int _lowerBound(double offset, {required bool useEnds}) {
    var low = 0, high = tiles.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      final value = useEnds ? ends[mid] : tiles[mid].scrollOffset;
      if (value < offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      _lowerBound(scrollOffset, useEnds: true).clamp(0, tiles.length - 1);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) =>
      (_lowerBound(scrollOffset, useEnds: false) - 1).clamp(
        0,
        tiles.length - 1,
      );

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    if (index < tiles.length) return tiles[index];
    // An unbounded/shrink-wrapped viewport probes one item past the delegate.
    return SliverGridGeometry(
      scrollOffset: ends.last,
      crossAxisOffset: 0,
      mainAxisExtent: 0,
      crossAxisExtent: 0,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) =>
      childCount == 0 ? 0 : ends[childCount - 1];
}
