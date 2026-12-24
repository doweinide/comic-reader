import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../../../../shared/widgets/thumbnail_gallery_layout.dart';

typedef _Tile = ({int column, double top, double height, double furthest});

/// Page indices stay in reading order, with direct offset lookups for jumps.
class ReaderOverviewGridLayout extends SliverGridLayout {
  ReaderOverviewGridLayout({
    required this.columns,
    required this.tileWidth,
    required this.tileHeight,
    required this.pageCount,
    required this.reverseCrossAxis,
    required this.crossAxisInset,
    Map<int, double> masonryHeights = const {},
  }) : _tiles = _placeTiles(columns, pageCount, tileHeight, masonryHeights);

  final int columns, pageCount;
  final double tileWidth, tileHeight, crossAxisInset;
  final bool reverseCrossAxis;
  final List<_Tile> _tiles;

  double get _stride => tileHeight + thumbnailGalleryGap;

  static List<_Tile> _placeTiles(
    int columns,
    int count,
    double tileHeight,
    Map<int, double> heights,
  ) {
    if (heights.isEmpty) return const [];
    final bottoms = List<double>.filled(columns, 0);
    var furthest = 0.0;
    return List.generate(count, (page) {
      final column = shortestThumbnailColumn(bottoms);
      final top = bottoms[column];
      final height = heights[page] ?? tileHeight;
      final end = top + height;
      furthest = math.max(furthest, end);
      bottoms[column] = end + thumbnailGalleryGap;
      return (column: column, top: top, height: height, furthest: furthest);
    }, growable: false);
  }

  int _firstPageWhere(bool Function(_Tile) matches) {
    var start = 0;
    var end = _tiles.length;
    while (start < end) {
      final middle = (start + end) ~/ 2;
      if (matches(_tiles[middle])) {
        end = middle;
      } else {
        start = middle + 1;
      }
    }
    return start;
  }

  int firstVisiblePage(double offset) =>
      getMinChildIndexForScrollOffset(offset);

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    if (scrollOffset <= 0 || pageCount == 0) return 0;
    if (_tiles.isEmpty) {
      final lastRow = (pageCount - 1) ~/ columns;
      final row = (scrollOffset / _stride).floor().clamp(0, lastRow);
      return row * columns;
    }
    // An earlier tall tile can still intersect the viewport after later
    // short tiles have scrolled away. The prefix end keeps this search ordered.
    return math.min(
      _firstPageWhere((tile) => tile.furthest > scrollOffset),
      pageCount - 1,
    );
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    if (scrollOffset <= 0 || pageCount == 0) return 0;
    if (_tiles.isEmpty) {
      final end = (scrollOffset / _stride).ceil() * columns;
      return math.min(end, pageCount) - 1;
    }
    return math.max(0, _firstPageWhere((tile) => tile.top >= scrollOffset) - 1);
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final tile = _tiles.isEmpty ? null : _tiles[index];
    final column = tile?.column ?? index % columns;
    final visualColumn = reverseCrossAxis ? columns - 1 - column : column;
    return SliverGridGeometry(
      scrollOffset: tile?.top ?? (index ~/ columns) * _stride,
      crossAxisOffset:
          crossAxisInset + visualColumn * (tileWidth + thumbnailGalleryGap),
      mainAxisExtent: tile?.height ?? tileHeight,
      crossAxisExtent: tileWidth,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount == 0) return 0;
    if (_tiles.isNotEmpty) return _tiles[childCount - 1].furthest;
    return ((childCount - 1) ~/ columns) * _stride + tileHeight;
  }
}

class ReaderOverviewGridDelegate extends SliverGridDelegate {
  const ReaderOverviewGridDelegate(this.layout);

  final ReaderOverviewGridLayout layout;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) => layout;

  @override
  bool shouldRelayout(covariant ReaderOverviewGridDelegate oldDelegate) =>
      oldDelegate.layout != layout;
}
