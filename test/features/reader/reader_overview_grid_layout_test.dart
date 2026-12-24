import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/reader/presentation/widgets/reader_overview_grid_layout.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_gallery_layout.dart';

void main() {
  test('瀑布流从最短列续排，保留仍可见的早期长图和远处的物理页索引', () {
    const columns = 3;
    const count = 6541;
    const defaultHeight = 100.0;
    const heights = {0: 240.0, 2: 72.0, 39: 185.6, 40: 280.0, 6452: 312.5};
    final layout = ReaderOverviewGridLayout(
      columns: columns,
      tileWidth: 50,
      tileHeight: defaultHeight,
      pageCount: count,
      masonryHeights: heights,
      reverseCrossAxis: true,
      crossAxisInset: 4,
    );
    final tiles = List.generate(count, layout.getGeometryForChildIndex);

    expect(tiles[0].crossAxisOffset, greaterThan(tiles[2].crossAxisOffset));
    expect(tiles[3].crossAxisOffset, tiles[2].crossAxisOffset);
    expect(tiles[3].scrollOffset, 72 + thumbnailGalleryGap);
    expect(tiles[3].scrollOffset, lessThan(tiles[0].trailingScrollOffset));
    expect(layout.firstVisiblePage(200), 0);
    expect(layout.getMaxChildIndexForScrollOffset(80), 2);

    var furthest = 0.0;
    for (var page = 0; page < count; page++) {
      final tile = tiles[page];
      expect(tile.mainAxisExtent, heights[page] ?? defaultHeight);
      furthest = math.max(furthest, tile.trailingScrollOffset);
      expect(layout.computeMaxScrollOffset(page + 1), furthest);
      if (page % 127 != 0) continue;
      final offset = tile.scrollOffset + .5;
      expect(
        layout.getMinChildIndexForScrollOffset(offset),
        tiles.indexWhere((tile) => tile.trailingScrollOffset > offset),
      );
      expect(
        layout.getMaxChildIndexForScrollOffset(offset),
        tiles.lastIndexWhere((tile) => tile.scrollOffset < offset),
      );
    }
  });

  test('网格保持等宽等高并按物理页直接定位', () {
    final layout = ReaderOverviewGridLayout(
      columns: 3,
      tileWidth: 50,
      tileHeight: 70,
      pageCount: 6541,
      reverseCrossAxis: false,
      crossAxisInset: 4,
    );
    final tile = layout.getGeometryForChildIndex(6452);
    expect(tile.mainAxisExtent, 70);
    expect(tile.scrollOffset, 2150 * 82);
    expect(tile.crossAxisOffset, 128);
    expect(layout.firstVisiblePage(tile.scrollOffset), 6450);
    expect(layout.getMaxChildIndexForScrollOffset(tile.scrollOffset), 6449);
    expect(layout.computeMaxScrollOffset(6541), 2180 * 82 + 70);
  });
}
