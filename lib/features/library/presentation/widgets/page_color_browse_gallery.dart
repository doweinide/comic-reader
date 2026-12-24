import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/router/reader_search_cover.dart';
import '../../../../shared/providers/thumbnail_scale_provider.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../../domain/entities/page_color_index.dart';
import '../providers/page_color_display.dart';
import '../providers/page_color_store_provider.dart';
import 'bookmark_palette_strip.dart';
import 'page_color_gallery.dart';
import 'page_color_gallery_metrics.dart';
import 'page_color_sliver_grid.dart';

export '../providers/page_color_store_provider.dart'
    show PageColorPaletteWindow, pageColorBrowsePalettesProvider;

final pageColorBrowseChaptersProvider =
    FutureProvider.autoDispose<List<PageColorChapter>>(
      (ref) => ref.watch(pageColorIndexStoreProvider).browseChapters(),
    );

class PageColorBrowseGallery extends ConsumerStatefulWidget {
  const PageColorBrowseGallery({
    super.key,
    required this.chapters,
    this.verifyingCatalog = false,
    required this.onOpen,
    required this.onImageColorSelected,
  });
  final List<PageColorChapter> chapters;
  final bool verifyingCatalog;
  final OpenPageSearchHit<PageColorHit> onOpen;
  final ValueChanged<int> onImageColorSelected;
  @override
  ConsumerState<PageColorBrowseGallery> createState() => _BrowseGalleryState();
}

class _BrowseGalleryState extends ConsumerState<PageColorBrowseGallery> {
  late _Catalog catalog;
  final _ratios = <int, double>{};
  final _dirtyPages = <int>{};
  bool _scheduled = false;
  _SectionMetrics? _metrics;
  _BrowseLayout? _layout;

  @override
  void initState() {
    super.initState();
    catalog = _Catalog(widget.chapters);
  }

  @override
  void didUpdateWidget(PageColorBrowseGallery old) {
    super.didUpdateWidget(old);
    if (old.chapters != widget.chapters && !catalog.matches(widget.chapters)) {
      catalog = _Catalog(widget.chapters);
      _ratios.clear();
      _dirtyPages.clear();
      _metrics = null;
      _layout = null;
    }
  }

  void _measure(int page, double ratio) {
    if (_ratios[page] == ratio) return;
    _ratios[page] = ratio;
    _dirtyPages.add(page);
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted && _dirtyPages.isNotEmpty) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final display = ref.watch(pageColorDisplayProvider);
    final thumbnailScale = ref.watch(
      thumbnailScaleProvider(LibraryStorageKeys.pageColorThumbnailScale),
    );
    final fitWidth = ref.watch(
      thumbnailFitWidthProvider(LibraryStorageKeys.pageColorThumbnailScale),
    );
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    // Scroll offset and the animated bottom bar change sliver constraints on
    // every frame. The same grid can lay out its children at the new offsets.
    PageColorSliverGrid? grid;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        final reverse = axisDirectionIsReversed(constraints.crossAxisDirection);
        final shape = (
          width: width,
          reverse: reverse,
          scale: scale,
          thumbnailScale: thumbnailScale,
          fitWidth: fitWidth,
          display: display,
        );
        if (_metrics?.shape != shape) {
          _metrics = _SectionMetrics(catalog, shape);
          _layout = null;
        }
        final metrics = _metrics!;
        if (_layout == null || _dirtyPages.isNotEmpty) {
          _layout = _BrowseLayout(metrics, _ratios, _dirtyPages, _layout);
          _dirtyPages.clear();
          grid = null;
        }
        final layout = _layout!;
        return grid ??= PageColorSliverGrid(
          gridDelegate: _BrowseDelegate(layout),
          itemCount: metrics.childCount,
          anchorIdentity: metrics,
          cardIdentity: (widget, metrics),
          itemBuilder: (context, index) {
            // Preserve the scroll extent during catalog revalidation while
            // immediately removing thumbnails, titles and gestures for stale pages.
            if (widget.verifyingCatalog) return const SizedBox.shrink();
            final section = metrics.sectionForChild(index);
            if (display.grouped && index == section.child) {
              return PageColorComicHeader(
                comicId: section.comicId,
                title: section.title,
                count: section.count,
              );
            }
            final page =
                section.page +
                index -
                section.child -
                (display.grouped ? 1 : 0);
            final ci = _floorIndex(
              catalog.chapters.length,
              (i) => catalog.starts[i] <= page,
            );
            final chapter = catalog.chapters[ci];
            final physical = page - catalog.starts[ci];
            final hit = chapter.browseHit(physical);
            final start = physical ~/ 32 * 32;
            final palettes = pageColorBrowsePalettesProvider((
              chapterId: chapter.id,
              revision: chapter.revision,
              start: start,
              end: math.min(start + 32, chapter.pageCount),
            ));
            return PageColorPageCard(
              key: ValueKey(('page-color-hit', hit.chapterId, physical)),
              hit: hit,
              display: display,
              thumbnailScale: thumbnailScale,
              onMeasure: (_, ratio) => _measure(page, ratio),
              onOpen: (hit, capture) {
                final palette = ref.read(palettes).valueOrNull?[hit.pageKey];
                widget.onOpen(
                  palette == null ? hit : hit.withSwatches(palette.swatches),
                  capture,
                );
              },
              palette: Consumer(
                builder: (_, ref, _) {
                  final palette = ref.watch(palettes).valueOrNull?[hit.pageKey];
                  return ImagePaletteStrip(
                    swatches: palette?.swatches ?? const [],
                    onSelected: widget.onImageColorSelected,
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

// A chapter start locates a physical page without expanding any page rows.
// In grouped mode a comic adds exactly one heading, even across chapter boundaries.
class _Catalog {
  _Catalog(this.chapters) {
    for (final chapter in chapters) {
      starts.add(count);
      if (groups.isEmpty || groups.last.comicId != chapter.comicId) {
        groups.add((
          page: count,
          comicId: chapter.comicId,
          title: chapter.comicTitle,
        ));
      }
      count += chapter.pageCount;
    }
  }
  final List<PageColorChapter> chapters;
  final starts = <int>[];
  final groups = <({int page, int comicId, String title})>[];
  int count = 0;

  bool matches(List<PageColorChapter> next) {
    if (next.length != chapters.length) return false;
    for (var i = 0; i < next.length; i++) {
      final a = chapters[i], b = next[i];
      if (a.id != b.id ||
          a.comicId != b.comicId ||
          a.path != b.path ||
          a.revision != b.revision ||
          a.pageCount != b.pageCount ||
          a.comicTitle != b.comicTitle ||
          a.chapterTitle != b.chapterTitle) {
        return false;
      }
    }
    return true;
  }
}

int _floorIndex(int length, bool Function(int) atOrBefore) {
  var low = 0, high = length;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    if (atOrBefore(mid)) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return math.max(0, low - 1);
}

typedef _Shape = ({
  double width,
  bool reverse,
  double scale,
  double thumbnailScale,
  bool fitWidth,
  PageColorDisplay display,
});
typedef _Section = ({
  int page,
  int child,
  int count,
  int comicId,
  String title,
  double top,
});

class _SectionMetrics {
  _SectionMetrics(_Catalog catalog, this.shape)
    : grid = PageColorGalleryMetrics(
        width: shape.width,
        textScale: shape.scale,
        thumbnailScale: shape.thumbnailScale,
        fitWidth: shape.fitWidth,
        reverse: shape.reverse,
        display: shape.display,
      ) {
    stride =
        grid.tileHeight(PageColorGalleryMetrics.defaultAspectRatio) +
        PageColorGalleryMetrics.gap;
    final grouped = shape.display.grouped;
    header = grouped
        ? grid.headerHeight + PageColorGalleryMetrics.headerGap
        : 0;
    final groups = grouped
        ? catalog.groups
        : [(comicId: 0, title: '', page: 0)];
    for (var index = 0; index < groups.length; index++) {
      final group = groups[index];
      final end = index + 1 < groups.length
          ? groups[index + 1].page
          : catalog.count;
      final count = end - group.page;
      sections.add((
        page: group.page,
        child: childCount,
        count: count,
        comicId: group.comicId,
        title: group.title,
        top: extent,
      ));
      childCount += count + (grouped ? 1 : 0);
      extent +=
          header +
          ((count + columns - 1) ~/ columns) * stride +
          (grouped ? 4 : 0);
    }
  }
  final _Shape shape;
  final PageColorGalleryMetrics grid;
  final sections = <_Section>[];
  late final double stride, header;
  double extent = 0;
  int childCount = 0;
  int get columns => grid.columns;
  int get bandSize => columns * 4;
  _Section sectionForChild(int index) =>
      sections[_floorIndex(sections.length, (i) => sections[i].child <= index)];
  _Section sectionForPage(int page) =>
      sections[_floorIndex(sections.length, (i) => sections[i].page <= page)];
}

typedef _Tile = ({double top, double height, double left, double furthest});
typedef _Band = ({
  List<_Tile> tiles,
  double extentCorrection,
  List<double> nextColumnOffsets,
  bool repeats,
});

// Unseen bands have a known row stride. Store exact shortest-column placement
// only near measured thumbnails. Sparse height corrections allow a scrollbar
// jump to locate a far page without laying out any intervening page or image.
class _BrowseLayout extends SliverGridLayout {
  _BrowseLayout(
    this.m,
    Map<int, double> ratios,
    Set<int> dirtyPages,
    _BrowseLayout? previous,
  ) {
    if (m.shape.display.layout != PageColorLayout.masonry) return;
    final starts = <int>{...?previous?.bands};
    final dirty = <int>{};
    for (final page in previous == null ? ratios.keys : dirtyPages) {
      final s = m.sectionForPage(page);
      final start = s.page + (page - s.page) ~/ m.bandSize * m.bandSize;
      if (!dirty.add(start)) continue;
      starts.add(start);
      // Continue the columns into the next placeholders before their images
      // arrive. A distant scrollbar jump still skips the intervening pages.
      final next = start + m.bandSize;
      if (next < s.page + s.count) starts.add(next);
    }
    bands.addAll(starts.toList()..sort());
    int? priorStart;
    var carryChanged = false;
    for (final start in bands) {
      final old = previous?.measured[start];
      final _Band band;
      if (old == null || dirty.contains(start) || carryChanged) {
        final s = m.sectionForPage(start);
        final prior = priorStart == null || priorStart < s.page
            ? null
            : measured[priorStart];
        final above = priorStart == start - m.bandSize || prior?.repeats == true
            ? prior
            : null;
        final count = math.min(m.bandSize, s.page + s.count - start);
        band = _placeBand(start, count, ratios, above);
        // Only relative column heights affect placement in the next band.
        // Uniform shifts are already accounted for by the prefix correction.
        carryChanged =
            old?.repeats != band.repeats ||
            !listEquals(old?.nextColumnOffsets, band.nextColumnOffsets);
      } else {
        band = old;
      }
      priorStart = start;
      measured[start] = band;
      corrections.add(corrections.last + band.extentCorrection);
    }
  }
  final _SectionMetrics m;
  final bands = <int>[];
  final corrections = <double>[0];
  final measured = <int, _Band>{};

  _Band _placeBand(
    int start,
    int count,
    Map<int, double> ratios,
    _Band? above,
  ) {
    // The band's origin follows the tallest preceding column. Other columns
    // start above that origin, including when a long page spans several bands.
    final bottoms =
        above?.nextColumnOffsets.toList() ?? List.filled(m.columns, 0.0);
    // With less than a row of stagger, equal-height placeholders add exactly
    // one tile to each column per row. Reuse that pattern across a fast jump.
    var repeats =
        count == m.bandSize && bottoms.every((offset) => offset > -m.stride);
    final tiles = <_Tile>[];
    var furthest = -PageColorGalleryMetrics.gap;
    for (var i = 0; i < count; i++) {
      var column = 0;
      for (var c = 1; c < bottoms.length; c++) {
        if (bottoms[c] < bottoms[column]) column = c;
      }
      final ratio = ratios[start + i];
      if (ratio != null) repeats = false;
      final height = m.grid.tileHeight(
        ratio ?? PageColorGalleryMetrics.defaultAspectRatio,
      );
      final top = bottoms[column];
      furthest = math.max(furthest, top + height);
      bottoms[column] = top + height + PageColorGalleryMetrics.gap;
      tiles.add((
        top: top,
        left: m.grid.left(column),
        height: height,
        furthest: furthest,
      ));
    }
    final extent = furthest + PageColorGalleryMetrics.gap;
    final base = ((count + m.columns - 1) ~/ m.columns) * m.stride;
    return (
      tiles: tiles,
      extentCorrection: repeats ? 0 : extent - base,
      nextColumnOffsets: repeats && above != null
          ? above.nextColumnOffsets
          : [for (final bottom in bottoms) bottom - extent],
      repeats: repeats,
    );
  }

  int _bandsBefore(int start) {
    if (bands.isEmpty || start <= bands.first) return 0;
    return 1 + _floorIndex(bands.length, (i) => bands[i] < start);
  }

  SliverGridGeometry _geometry(int index, {bool furthest = false}) {
    if (index >= m.childCount) {
      return SliverGridGeometry(
        scrollOffset: m.extent + corrections.last,
        crossAxisOffset: 0,
        mainAxisExtent: 0,
        crossAxisExtent: 0,
      );
    }
    final s = m.sectionForChild(index);
    var local = index - s.child;
    if (m.shape.display.grouped) {
      if (local == 0) {
        return SliverGridGeometry(
          scrollOffset: s.top + corrections[_bandsBefore(s.page)],
          crossAxisOffset: 0,
          mainAxisExtent: m.grid.headerHeight,
          crossAxisExtent: m.shape.width,
        );
      }
      local--;
    }
    final band = local ~/ m.bandSize;
    final start = s.page + band * m.bandSize;
    final before = _bandsBefore(start);
    final top = s.top + m.header + band * 4 * m.stride + corrections[before];
    final inside = local % m.bandSize;
    var placement = measured[start];
    if (placement == null && before > 0 && bands[before - 1] >= s.page) {
      final prior = measured[bands[before - 1]]!;
      if (prior.repeats) placement = prior;
    }
    final tile = placement?.tiles[inside];
    return SliverGridGeometry(
      scrollOffset: top + (tile?.top ?? inside ~/ m.columns * m.stride),
      crossAxisOffset: tile?.left ?? m.grid.left(inside % m.columns),
      mainAxisExtent: tile == null
          ? m.stride - PageColorGalleryMetrics.gap
          : (furthest ? tile.furthest - tile.top : tile.height),
      crossAxisExtent: m.grid.tileWidth,
    );
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) => _geometry(index);
  @override
  int getMinChildIndexForScrollOffset(double offset) {
    if (m.childCount == 0 || offset <= 0) return 0;
    final before = _floorIndex(
      m.childCount,
      (i) => _geometry(i, furthest: true).trailingScrollOffset < offset,
    );
    return _geometry(before, furthest: true).trailingScrollOffset < offset
        ? math.min(before + 1, m.childCount - 1)
        : before;
  }

  @override
  int getMaxChildIndexForScrollOffset(double offset) =>
      _floorIndex(m.childCount, (i) => _geometry(i).scrollOffset < offset);
  @override
  double computeMaxScrollOffset(int childCount) =>
      childCount == 0 ? 0 : m.extent + corrections.last;
}

class _BrowseDelegate extends SliverGridDelegate {
  const _BrowseDelegate(this.layout);
  final _BrowseLayout layout;
  @override
  SliverGridLayout getLayout(SliverConstraints constraints) => layout;
  @override
  bool shouldRelayout(_BrowseDelegate oldDelegate) =>
      oldDelegate.layout != layout;
}
