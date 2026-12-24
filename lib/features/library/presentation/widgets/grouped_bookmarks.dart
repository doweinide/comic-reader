part of 'comic_bookmarks.dart';

class _BookmarkComicHeader extends StatelessWidget {
  const _BookmarkComicHeader({
    super.key,
    required this.title,
    required this.count,
  });

  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Row(
        children: [
          Icon(AppIcons.bookOpen, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (count case final value?) ...[
            const SizedBox(width: 10),
            Text('$value 条书签', style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// One scrolling grid for the whole result. A separate SliverList per comic
/// would mount a measurement card (and its actions) for every book.
class GroupedBookmarks extends StatefulWidget {
  const GroupedBookmarks({
    super.key,
    required this.groups,
    required this.viewportWidth,
    required this.grid,
    required this.mobile,
    required this.thumbnailScale,
    required this.fitWidth,
    required this.showHoverPreview,
    required this.onImageColorSelected,
  });

  final List<List<BookmarkOverviewEntry>> groups;
  final bool grid, mobile, fitWidth, showHoverPreview;
  final double thumbnailScale, viewportWidth;
  final ValueChanged<int> onImageColorSelected;

  @override
  State<GroupedBookmarks> createState() => _GroupedBookmarksState();
}

class _GroupedBookmarksState extends State<GroupedBookmarks> {
  Object? _key;
  SliverGrid? _grid;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  void _fontsChanged() => setState(() => _key = null);

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    if (widget.viewportWidth <= 0) return const SliverToBoxAdapter();
    final key = (
      widget.viewportWidth,
      widget.groups,
      widget.grid,
      widget.mobile,
      widget.thumbnailScale,
      widget.fitWidth,
      theme,
      scaler,
      direction,
      locale,
    );
    if (_key != key) {
      _key = key;
      final delegate = _GroupedDelegate(
        widget,
        theme,
        scaler,
        direction,
        locale,
      );
      _grid = SliverGrid.builder(
        gridDelegate: delegate,
        itemCount: widget.groups.fold<int>(0, (n, g) => n + 1 + g.length),
        addAutomaticKeepAlives: false,
        itemBuilder: (context, index) {
          final geometry = delegate.layout.getGeometryForChildIndex(index);
          final (group, item) = delegate.layout.locations[index];
          final entries = widget.groups[group];
          if (item < 0) {
            final first = entries.first;
            return _BookmarkComicHeader(
              key: ValueKey(('bookmark-comic-group', first.bookmark.comicId)),
              title: first.comicTitle,
              count: widget.mobile ? null : entries.length,
            );
          }
          final entry = entries[item];
          final width = geometry.crossAxisExtent;
          return _BookmarkTile(
            key: ValueKey(entry.bookmark.identity),
            width: width,
            previewHeight: widget.grid ? width : null,
            previewFit: widget.grid ? BoxFit.contain : BoxFit.cover,
            bookmark: entry.bookmark,
            chapter: entry.chapter,
            sourceRevision: entry.sourceRevision,
            comicTitle: null,
            onImageColorSelected: widget.onImageColorSelected,
            showComicDetails: true,
          );
        },
      );
    }
    return _BookmarkPreviewRegion(
      showHoverPreview: widget.showHoverPreview,
      child: _grid!,
    );
  }
}

class _GroupedDelegate extends SliverGridDelegate {
  _GroupedDelegate(
    this.options,
    this.theme,
    this.scaler,
    this.direction,
    this.locale,
  );
  final GroupedBookmarks options;
  final TextTheme theme;
  final TextScaler scaler;
  final TextDirection direction;
  final Locale? locale;
  late final layout = _GroupedLayout(this, options.viewportWidth);

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) => layout;

  @override
  bool shouldRelayout(_GroupedDelegate oldDelegate) => true;
}

/// Grow the shortest-column plan only through the cache edge. Offsets and
/// running maximum ends stay sorted even when a selection spans many rows.
class _GroupedLayout extends GalleryGridLayout {
  _GroupedLayout(this.delegate, this.width) : super([], []);

  static const _groupGap = 24.0;
  final _GroupedDelegate delegate;
  final double width;
  final locations = <(int, int)>[];
  late final _plan = _positions().iterator;
  double get _bottom => ends.isEmpty ? 0 : ends.last;

  Size _measure(String text, TextStyle? style, int lines, double maxWidth) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: delegate.direction,
      textScaler: delegate.scaler,
      locale: delegate.locale,
      maxLines: lines,
      ellipsis: '…',
    )..layout(maxWidth: math.max(0, maxWidth));
    final size = painter.size;
    painter.dispose();
    return size;
  }

  Iterable<SliverGridGeometry> _positions() sync* {
    final options = delegate.options;
    final theme = delegate.theme;
    final titleStyle = theme.titleSmall?.copyWith(fontWeight: FontWeight.w700);
    final caption = math.max(
      34.0,
      _measure('章节 Ag', theme.labelMedium, 1, width).height,
    );
    final tag = math.max(
      12.0,
      _measure('标签 Ag', theme.bodySmall, 1, width).height,
    );
    final countSizes = <int, Size>{};
    for (final (group, entries) in options.groups.indexed) {
      final count = options.mobile
          ? Size.zero
          : countSizes.putIfAbsent(
              entries.length,
              () => _measure(
                '${entries.length} 条书签',
                theme.bodySmall,
                1,
                double.infinity,
              ),
            );
      final title = _measure(
        entries.first.comicTitle,
        titleStyle,
        2,
        width - 26 - (options.mobile ? 0 : count.width + 10),
      );
      final header =
          16.0 + math.max(18.0, math.max(title.height, count.height));
      final top = group == 0 ? 0.0 : _bottom + _groupGap;
      locations.add((group, -1));
      yield SliverGridGeometry(
        scrollOffset: top,
        crossAxisOffset: 0,
        mainAxisExtent: header,
        crossAxisExtent: width,
      );

      final (:columns, :tileWidth) = thumbnailGallerySizing(
        width,
        entries.length,
        options.thumbnailScale,
        fitWidth: options.fitWidth,
      );
      final heights = List.filled(columns, top + header);
      var rowTop = top + header;
      for (final (item, entry) in entries.indexed) {
        final column = options.grid
            ? item % columns
            : shortestThumbnailColumn(heights);
        if (options.grid && column == 0 && item > 0) {
          rowTop = _bottom + thumbnailGalleryGap;
        }
        final y = options.grid ? rowTop : heights[column];
        final x = column * (tileWidth + thumbnailGalleryGap);
        final mark = entry.bookmark;
        final note = mark.note?.trim();
        final height =
            (options.grid
                ? tileWidth
                : _bookmarkPreviewHeight(mark, tileWidth)) +
            BookmarkPaletteStrip.height +
            caption +
            (mark.category == null ? 0 : 3 + tag) +
            (note == null || note.isEmpty
                ? 0
                : 3 + _measure(note, theme.bodySmall, 2, tileWidth).height);
        heights[column] = y + height + thumbnailGalleryGap;
        locations.add((group, item));
        yield SliverGridGeometry(
          scrollOffset: y,
          crossAxisOffset: delegate.direction == TextDirection.rtl
              ? width - x - tileWidth
              : x,
          mainAxisExtent: height,
          crossAxisExtent: tileWidth,
        );
      }
    }
  }

  bool _append() {
    if (!_plan.moveNext()) return false;
    final tile = _plan.current;
    tiles.add(tile);
    ends.add(math.max(_bottom, tile.trailingScrollOffset));
    return true;
  }

  void _through(double offset) {
    while (tiles.isEmpty || tiles.last.scrollOffset < offset) {
      if (!_append()) break;
    }
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    _through(scrollOffset);
    return super.getMinChildIndexForScrollOffset(scrollOffset);
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    _through(scrollOffset);
    return super.getMaxChildIndexForScrollOffset(scrollOffset);
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    while (tiles.length <= index) {
      if (!_append()) break;
    }
    return super.getGeometryForChildIndex(index);
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount == 0) return 0;
    if (tiles.isEmpty) _append();
    if (tiles.length == childCount) return _bottom;
    // The lookahead frequently ends at a header. Count the complete group
    // strides in that case so the scrollbar doesn't shrink at every title.
    final (group, item) = locations.last;
    if (item == -1 && tiles.length > 1) {
      final stride = tiles.last.scrollOffset / (tiles.length - 1);
      return math.max(_bottom, stride * childCount - _groupGap);
    }
    if (item == delegate.options.groups[group].length - 1) {
      return (_bottom + _groupGap) * childCount / tiles.length - _groupGap;
    }
    return _bottom * childCount / tiles.length;
  }
}
