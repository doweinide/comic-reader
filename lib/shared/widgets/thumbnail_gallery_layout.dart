import 'dart:math' as math;

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollCacheExtent;
import 'package:flutter/widgets.dart';

import 'app_icons.dart';

enum ThumbnailGalleryLayout {
  masonry('瀑布流', AppIcons.masonry),
  grid('网格', AppIcons.grid),
  list('列表', AppIcons.list),
  full('整页', AppIcons.maximize);

  static const gallery = [masonry, grid];
  static const listAndGrid = [list, grid];
  static const pages = values;

  // 旧版 adaptive、fullPage 和未知值都沿用瀑布流。
  static ThumbnailGalleryLayout fromGalleryPreference(String? value) =>
      value == grid.name ? grid : masonry;

  const ThumbnailGalleryLayout(this.label, this.icon);

  final String label;
  final IconData icon;
}

const thumbnailGalleryGap = 12.0;

/// Build nearby thumbnail cards before they enter from either scroll direction.
const thumbnailGalleryCacheExtent = ScrollCacheExtent.viewport(1.0);

/// A jump can report a large implied velocity even though it has stopped.
bool deferThumbnailLoading(BuildContext context) {
  final position = Scrollable.maybeOf(context)?.position;
  return position != null &&
      position.isScrollingNotifier.value &&
      position.recommendDeferredLoading(context);
}

bool thumbnailInViewport(RenderBox? box) {
  if (box == null || !box.attached || !box.hasSize) return false;
  final viewport = RenderAbstractViewport.maybeOf(box);
  if (viewport == null) return true;
  return MatrixUtils.transformRect(
    box.getTransformTo(viewport),
    box.paintBounds,
  ).overlaps(viewport.paintBounds);
}

/// Let the scroll physics defer work for newly mounted thumbnails during a
/// fast fling. Recheck after layout, when recycled children have been removed.
void onThumbnailReady(
  BuildContext context,
  VoidCallback activate, {
  bool visibleFirst = false,
}) {
  var yielded = false;
  void check(Duration _) {
    if (!context.mounted) return;
    if (deferThumbnailLoading(context)) {
      WidgetsBinding.instance.addPostFrameCallback(check);
      return;
    }
    // A jump builds from the leading cache edge. Let the visible rows
    // subscribe first, then admit both neighboring screens on the next frame.
    if (visibleFirst &&
        !yielded &&
        !thumbnailInViewport(context.findRenderObject() as RenderBox?)) {
      yielded = true;
      WidgetsBinding.instance.addPostFrameCallback(check);
      WidgetsBinding.instance.scheduleFrame();
      return;
    }
    activate();
  }

  WidgetsBinding.instance.addPostFrameCallback(check);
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

/// The requested scale determines the number of columns in either width mode.
({int columns, double tileWidth}) scaleThumbnailGrid({
  required double width,
  required double defaultTileWidth,
  required double gap,
  required double scale,
  bool fitWidth = false,
}) {
  final tileWidth = math.min(width, defaultTileWidth * scale);
  final columns = tileWidth > 0
      ? ((width + gap + precisionErrorTolerance) / (tileWidth + gap)).floor()
      : 1;
  return (
    columns: columns,
    tileWidth: fitWidth ? (width - (columns - 1) * gap) / columns : tileWidth,
  );
}

({int columns, double tileWidth}) thumbnailGallerySizing(
  double width,
  int itemCount,
  double scale, {
  bool fitWidth = false,
}) {
  const gap = thumbnailGalleryGap;
  if (itemCount == 0) return (columns: 1, tileWidth: 0.0);
  final availableColumns = math.max(1, ((width + gap) / (144 + gap)).floor());
  // Fitted cards in a small group get the same width as in a full row.
  final defaultColumns = fitWidth
      ? availableColumns
      : math.min(availableColumns, itemCount);
  final defaultTileWidth = math.min(
    224.0,
    (width - (defaultColumns - 1) * gap) / defaultColumns,
  );
  final size = scaleThumbnailGrid(
    width: width,
    defaultTileWidth: defaultTileWidth,
    gap: gap,
    scale: scale,
    fitWidth: fitWidth,
  );
  return (
    columns: math.min(size.columns, itemCount),
    tileWidth: size.tileWidth,
  );
}

int shortestThumbnailColumn(List<double> heights) {
  var shortest = 0;
  for (var column = 1; column < heights.length; column++) {
    if (heights[column] < heights[shortest]) shortest = column;
  }
  return shortest;
}
