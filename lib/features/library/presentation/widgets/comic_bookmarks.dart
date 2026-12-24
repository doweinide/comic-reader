import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/reader_navigation.dart';
import '../../../../shared/providers/thumbnail_layout_provider.dart';
import '../../../../shared/providers/thumbnail_scale_provider.dart';
import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/image_hover_preview.dart';
import '../../../../shared/widgets/image_region_preview.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/thumbnail_layout_control.dart';
import '../../../../shared/widgets/thumbnail_size_control.dart';
import '../../../reader/domain/entities/reader_config.dart';
import '../../../../shared/utils/image_header_size.dart';
import '../../../reader/presentation/providers/reader_controller.dart'
    show readerConfigLocalProvider, readerEngineProvider;
import '../../../reader/presentation/reader_image_utils.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../../data/services/comic_hash_service.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/entities/chapter.dart';
import '../providers/bookmark_cover_export_provider.dart';
import '../providers/bookmark_thumb_bytes.dart';
import '../providers/library_providers.dart';
import 'bookmark_editor.dart';
import 'comic_detail_heading.dart';
import 'bookmark_metadata.dart';
import 'bookmark_palette_strip.dart';
import 'gallery_image_card.dart';
import 'page_color_sliver_grid.dart';
import 'reader_cover_button.dart';
import '../providers/bookmark_image_color_index.dart';

export '../providers/bookmark_thumb_bytes.dart' show bookmarkThumbBytesProvider;

part 'grouped_bookmarks.dart';

class ComicBookmarksSliver extends ConsumerWidget {
  const ComicBookmarksSliver({
    super.key,
    required this.comicId,
    required this.chapters,
    required this.viewportWidth,
  });
  final int comicId;
  final List<Chapter> chapters;
  final double viewportWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookmarks = ref.watch(comicBookmarksProvider(comicId));
    return bookmarks.when(
      loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
      error: (_, _) => SliverToBoxAdapter(
        child: UiButton.outline(
          onPressed: () => ref.invalidate(comicBookmarksProvider(comicId)),
          child: const Text('书签加载失败，重试'),
        ),
      ),
      data: (items) {
        if (items.isEmpty) {
          return const SliverToBoxAdapter(child: SizedBox.shrink());
        }
        const layoutKey = LibraryStorageKeys.detailBookmarkLayout;
        const scaleKey = LibraryStorageKeys.detailBookmarkThumbnailScale;
        final layout = ThumbnailGalleryLayout.fromGalleryPreference(
          ref.watch(thumbnailLayoutProvider(layoutKey)),
        );
        final scale = ref.watch(thumbnailScaleProvider(scaleKey));
        final fitWidth = ref.watch(thumbnailFitWidthProvider(scaleKey));
        final showHoverPreview = ref.watch(
          thumbnailHoverPreviewProvider(scaleKey),
        );
        final chaptersById = {
          for (final chapter in chapters) chapter.id: chapter,
        };
        final tiles = [
          for (final bookmark in items)
            (
              bookmark: bookmark,
              chapter: chaptersById[bookmark.chapterId],
              sourceRevision: null,
              comicTitle: null,
            ),
        ];
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ComicDetailHeading(
                  label: '书签',
                  count: items.length,
                  action: ThumbnailLayoutControl(
                    keyPrefix: 'comic-detail-bookmarks',
                    hoverPreviewStorageKey: scaleKey,
                    fitWidthStorageKey: scaleKey,
                    layouts: storedThumbnailLayoutOptions(
                      context,
                      ref,
                      storageKey: layoutKey,
                      selected: layout,
                      modes: ThumbnailGalleryLayout.gallery,
                    ),
                    thumbnailSize: const PersistentThumbnailSizeControl(
                      storageKey: scaleKey,
                    ),
                  ),
                ),
              ),
            ),
            buildBookmarkGallery(
              grid: layout == ThumbnailGalleryLayout.grid,
              items: tiles,
              viewportWidth: viewportWidth,
              thumbnailScale: scale,
              fitWidth: fitWidth,
              showHoverPreview: showHoverPreview,
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        );
      },
    );
  }
}

typedef BookmarkMasonryItem = ({
  Bookmark bookmark,
  Chapter? chapter,
  String? sourceRevision,
  String? comicTitle,
});

/// 详情与总览共用卡片参数，切换布局时保留颜色筛选、悬停和缩放配置。
Widget buildBookmarkGallery({
  required bool grid,
  required List<BookmarkMasonryItem> items,
  required double viewportWidth,
  required double thumbnailScale,
  required bool fitWidth,
  required bool showHoverPreview,
  bool showComicDetails = false,
  ValueChanged<int>? onImageColorSelected,
}) {
  final build = grid ? BookmarkGrid.new : BookmarkMasonry.new;
  return build(
    items: items,
    viewportWidth: viewportWidth,
    thumbnailScale: thumbnailScale,
    fitWidth: fitWidth,
    showHoverPreview: showHoverPreview,
    showComicDetails: showComicDetails,
    onImageColorSelected: onImageColorSelected,
  );
}

/// Each column is a real lazy sliver, so a tall selection cannot reserve blank
/// space beneath its shorter neighbour or mount all source images at once.
class BookmarkMasonry extends StatefulWidget {
  const BookmarkMasonry({
    super.key,
    required this.items,
    required this.viewportWidth,
    this.onImageColorSelected,
    this.showComicDetails = false,
    this.showHoverPreview = false,
    this.thumbnailScale = 1,
    this.fitWidth = false,
  });

  final List<BookmarkMasonryItem> items;
  final double viewportWidth;
  final ValueChanged<int>? onImageColorSelected;
  final double thumbnailScale;
  final bool fitWidth;
  final bool showComicDetails;
  final bool showHoverPreview;

  @override
  State<BookmarkMasonry> createState() => _BookmarkMasonryState();
}

typedef _BookmarkTextMetrics = ({
  double width,
  double intrinsicWidth,
  double height,
});

/// Columns share a shortest-column plan that grows as their slivers request
/// rows. Scrolling can use a finite estimate before the last row is measured.
class _BookmarkColumnDelegate extends SliverChildBuilderDelegate {
  _BookmarkColumnDelegate(super.builder, this.rowCount)
    : super(addAutomaticKeepAlives: false, addSemanticIndexes: false);

  final int Function() rowCount;

  @override
  int get estimatedChildCount => rowCount();
}

/// Preserves the scroll correction from lazy columns inside bookmark layouts.
class BookmarkColumnGroup extends SliverCrossAxisGroup {
  const BookmarkColumnGroup({super.key, required super.slivers});

  @override
  RenderSliverCrossAxisGroup createRenderObject(BuildContext context) =>
      _RenderBookmarkColumns();
}

class _RenderBookmarkColumns extends RenderSliverCrossAxisGroup {
  @override
  void performLayout() {
    super.performLayout();
    if (geometry?.scrollOffsetCorrection != null) return;
    for (var column = firstChild; column != null; column = childAfter(column)) {
      // The cross-axis constraint's geometry copy loses the inner correction.
      final child = column is RenderSliverConstrainedCrossAxis
          ? column.child
          : column;
      final correction = child?.geometry?.scrollOffsetCorrection;
      if (correction != null) {
        // SliverList yields before laying out every row when its anchor needs
        // correcting. The viewport must retry before visiting those rows.
        geometry = SliverGeometry(scrollOffsetCorrection: correction);
        return;
      }
    }
  }
}

class _BookmarkMasonryState extends State<BookmarkMasonry> {
  static const _gap = thumbnailGalleryGap;
  Object? _layoutKey;
  SliverCrossAxisGroup? _sliver;
  Object? _textEnvironment;
  List<BookmarkMasonryItem>? _measuredItems;
  final Map<(String, int), _BookmarkTextMetrics> _textMetrics = {};

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_systemFontsChanged);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_systemFontsChanged);
    super.dispose();
  }

  void _systemFontsChanged() => setState(() {
    _layoutKey = null;
    _textMetrics.clear();
  });

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty || widget.viewportWidth <= 0) {
      _layoutKey = null;
      _sliver = null;
      _measuredItems = null;
      _textMetrics.clear();
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final textTheme = Theme.of(context).textTheme;
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final textEnvironment = (
      textTheme.labelMedium,
      textTheme.bodySmall,
      textScaler,
      textDirection,
      locale,
    );
    final (columns: count, :tileWidth) = thumbnailGallerySizing(
      widget.viewportWidth,
      items.length,
      widget.thumbnailScale,
      fitWidth: widget.fitWidth,
    );
    final key = (
      items,
      widget.onImageColorSelected,
      widget.showComicDetails,
      count,
      tileWidth,
      textEnvironment,
    );
    // Reuse column delegates when only surrounding controls change.
    if (_layoutKey == key) {
      return _BookmarkPreviewRegion(
        showHoverPreview: widget.showHoverPreview,
        child: _sliver!,
      );
    }

    if (_textEnvironment != textEnvironment ||
        !identical(_measuredItems, items)) {
      _textEnvironment = textEnvironment;
      _measuredItems = items;
      _textMetrics.clear();
    }
    final columns = List.generate(count, (_) => <int>[]);
    final heights = List<double>.filled(count, 0);
    double textHeight(String text, TextStyle? style, int lines) {
      final textKey = (text, lines);
      var metrics = _textMetrics[textKey];
      // If both widths can fit the longest line, resizing doesn't
      // change line breaks. Wrapped text still uses the live width.
      if (metrics == null ||
          (metrics.width != tileWidth &&
              math.min(metrics.width, tileWidth) < metrics.intrinsicWidth)) {
        final textPainter = TextPainter(
          textDirection: textDirection,
          textScaler: textScaler,
          locale: locale,
          ellipsis: '…',
          text: TextSpan(text: text, style: style),
          maxLines: lines,
        )..layout(maxWidth: tileWidth);
        metrics = (
          width: tileWidth,
          intrinsicWidth: textPainter.maxIntrinsicWidth,
          height: textPainter.height,
        );
        textPainter.dispose();
        _textMetrics[textKey] = metrics;
      }
      return metrics.height;
    }

    late final titleLineHeight = textHeight('书签 Ag', textTheme.labelMedium, 1);
    late final metadataHeight = math.max(
      11.0,
      textHeight('标签 Ag', textTheme.bodySmall, 1),
    );
    // For one column or one row, positions are independent of caption heights.
    final fixedOrder = count == 1 || count == items.length;
    var next = 0;
    int? indexFor(int targetColumn, int row) {
      if (fixedOrder) {
        final index = row * count + targetColumn;
        return index < items.length ? index : null;
      }
      final requested = columns[targetColumn];
      while (requested.length <= row && next < items.length) {
        final index = next++;
        final column = shortestThumbnailColumn(heights);
        final item = items[index];
        final bookmark = item.bookmark;
        final note = bookmark.note?.trim();
        final titleHeight = math.max(
          34.0,
          item.comicTitle == null ? titleLineHeight : 6 + 2 * titleLineHeight,
        );
        columns[column].add(index);
        heights[column] +=
            _bookmarkPreviewHeight(bookmark, tileWidth) +
            (widget.onImageColorSelected == null
                ? 0
                : BookmarkPaletteStrip.height) +
            titleHeight +
            (bookmark.category == null ? 0 : 3 + metadataHeight) +
            (note == null || note.isEmpty
                ? 0
                : 3 + textHeight(note, textTheme.bodySmall, 2)) +
            _gap;
      }
      return row < requested.length ? requested[row] : null;
    }

    int rowsInColumn(int column) => fixedOrder
        ? (items.length + count - 1) ~/ count
        : columns[column].length + ((items.length - next) / count).ceil();
    _layoutKey = key;
    _sliver = BookmarkColumnGroup(
      slivers: [
        for (var column = 0; column < count; column++) ...[
          if (column > 0)
            const SliverConstrainedCrossAxis(
              maxExtent: _gap,
              sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
            ),
          SliverConstrainedCrossAxis(
            key: ValueKey(('bookmark-column', column)),
            maxExtent: tileWidth,
            sliver: SliverList(
              delegate: _BookmarkColumnDelegate((context, row) {
                final index = indexFor(column, row);
                if (index == null) return null;
                final item = items[index];
                final bookmark = item.bookmark;
                return IndexedSemantics(
                  index: index,
                  child: Padding(
                    padding: EdgeInsets.only(top: row == 0 ? 0 : _gap),
                    child: _BookmarkTile(
                      key: ValueKey(bookmark.identity),
                      width: tileWidth,
                      bookmark: bookmark,
                      chapter: item.chapter,
                      sourceRevision: item.sourceRevision,
                      comicTitle: item.comicTitle,
                      onImageColorSelected: widget.onImageColorSelected,
                      showComicDetails: widget.showComicDetails,
                    ),
                  ),
                );
              }, () => rowsInColumn(column)),
            ),
          ),
        ],
      ],
    );
    return _BookmarkPreviewRegion(
      showHoverPreview: widget.showHoverPreview,
      child: _sliver!,
    );
  }
}

/// Square previews stay aligned within each row while captions keep their
/// natural height. Only rows near the viewport build and read source pages.
class BookmarkGrid extends StatefulWidget {
  const BookmarkGrid({
    super.key,
    required this.items,
    required this.viewportWidth,
    this.onImageColorSelected,
    this.showComicDetails = false,
    this.showHoverPreview = false,
    this.thumbnailScale = 1,
    this.fitWidth = false,
  });

  final List<BookmarkMasonryItem> items;
  final double viewportWidth;
  final ValueChanged<int>? onImageColorSelected;
  final double thumbnailScale;
  final bool fitWidth;
  final bool showComicDetails;
  final bool showHoverPreview;

  @override
  State<BookmarkGrid> createState() => _BookmarkGridState();
}

class _BookmarkGridState extends State<BookmarkGrid> {
  static const _gap = thumbnailGalleryGap;
  Object? _layoutKey;
  SliverList? _sliver;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty || widget.viewportWidth <= 0) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final (columns: count, :tileWidth) = thumbnailGallerySizing(
      widget.viewportWidth,
      items.length,
      widget.thumbnailScale,
      fitWidth: widget.fitWidth,
    );
    final key = (
      items,
      count,
      tileWidth,
      widget.onImageColorSelected,
      widget.showComicDetails,
    );
    if (_layoutKey == key) {
      return _BookmarkPreviewRegion(
        showHoverPreview: widget.showHoverPreview,
        child: _sliver!,
      );
    }
    _layoutKey = key;
    final rows = (items.length / count).ceil();
    _sliver = SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, row) => Padding(
          padding: EdgeInsets.only(bottom: row + 1 < rows ? _gap : 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: _gap,
            children: [
              for (
                var index = row * count;
                index < math.min((row + 1) * count, items.length);
                index++
              )
                IndexedSemantics(
                  index: index,
                  child: _BookmarkTile(
                    key: ValueKey(items[index].bookmark.identity),
                    width: tileWidth,
                    previewHeight: tileWidth,
                    previewFit: BoxFit.contain,
                    bookmark: items[index].bookmark,
                    chapter: items[index].chapter,
                    sourceRevision: items[index].sourceRevision,
                    comicTitle: items[index].comicTitle,
                    onImageColorSelected: widget.onImageColorSelected,
                    showComicDetails: widget.showComicDetails,
                  ),
                ),
            ],
          ),
        ),
        childCount: rows,
        addAutomaticKeepAlives: false,
        addSemanticIndexes: false,
      ),
    );
    return _BookmarkPreviewRegion(
      showHoverPreview: widget.showHoverPreview,
      child: _sliver!,
    );
  }
}

/// Each off-screen sliver can retain a measurement row. Its images must not
/// subscribe to source pages until the sliver intersects the real cache range.
class _BookmarkPreviewRegion extends StatefulWidget {
  const _BookmarkPreviewRegion({
    required this.showHoverPreview,
    required this.child,
  });

  final bool showHoverPreview;
  final Widget child;

  @override
  State<_BookmarkPreviewRegion> createState() => _BookmarkPreviewRegionState();
}

class _BookmarkPreviewRegionState extends State<_BookmarkPreviewRegion> {
  final _active = ValueNotifier(false);

  @override
  void dispose() {
    _active.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _BookmarkPreviewScope(
    notifier: _active,
    showHoverPreview: widget.showHoverPreview,
    child: _BookmarkPreviewSliver(active: _active, child: widget.child),
  );
}

class _BookmarkPreviewScope extends InheritedNotifier<ValueNotifier<bool>> {
  const _BookmarkPreviewScope({
    required this.showHoverPreview,
    required super.notifier,
    required super.child,
  });

  final bool showHoverPreview;

  static _BookmarkPreviewScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BookmarkPreviewScope>()!;

  @override
  bool updateShouldNotify(_BookmarkPreviewScope oldWidget) =>
      super.updateShouldNotify(oldWidget) ||
      showHoverPreview != oldWidget.showHoverPreview;
}

class _BookmarkPreviewSliver extends SingleChildRenderObjectWidget {
  const _BookmarkPreviewSliver({required this.active, required super.child});
  final ValueNotifier<bool> active;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBookmarkPreviewSliver(active);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderBookmarkPreviewSliver renderObject,
  ) {
    renderObject.active = active;
  }
}

class _RenderBookmarkPreviewSliver extends RenderProxySliver {
  _RenderBookmarkPreviewSliver(this.active);
  ValueNotifier<bool> active;
  bool _nextActive = false;
  bool _scheduled = false;

  @override
  void performLayout() {
    super.performLayout();
    _nextActive = geometry!.cacheExtent > 0;
    if (_scheduled || _nextActive == active.value) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (attached && active.value != _nextActive) active.value = _nextActive;
    });
  }
}

double _bookmarkPreviewHeight(Bookmark bookmark, double width) =>
    width / (bookmark.coverCrop?.aspectRatio ?? 1.0).clamp(1 / 16, 16);

class _BookmarkTile extends ConsumerWidget {
  const _BookmarkTile({
    super.key,
    required this.width,
    required this.bookmark,
    required this.chapter,
    required this.sourceRevision,
    required this.comicTitle,
    this.onImageColorSelected,
    required this.showComicDetails,
    this.previewHeight,
    this.previewFit = BoxFit.cover,
  });

  final double width;
  final Bookmark bookmark;
  final Chapter? chapter;
  final String? sourceRevision;
  final String? comicTitle;
  final ValueChanged<int>? onImageColorSelected;
  final bool showComicDetails;
  final double? previewHeight;
  final BoxFit previewFit;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await AppDialog.confirm(
      context,
      title: '删除书签',
      content: '书签的注释、标签、封面选区和页面快照会一并删除。',
      confirmText: '删除',
    );
    if (!confirmed || !context.mounted) return;
    final result = await ref
        .read(bookmarkRepositoryProvider)
        .remove(
          bookmark.comicId,
          bookmark.chapterId,
          bookmark.page,
          entryId: bookmark.entryId,
        );
    if (context.mounted && result.isFailure) {
      AppToast.error(context, result.failureOrNull!.displayMessage);
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final chapter = this.chapter;
    final revision = sourceRevision;
    if (chapter == null) {
      await showBookmarkEditor(context, bookmark: bookmark);
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final config = await ref
        .read(readerConfigLocalProvider)
        .load(comicId: bookmark.comicId)
        .onError((_, _) => const ReaderConfig());
    if (!context.mounted) return;
    var pageCount = chapter.pageCount;
    if (pageCount <= 0) {
      try {
        final source = ref.read(readerEngineProvider).sourceFor(chapter.path);
        pageCount = (await source.getPages(chapter.path)).length;
      } catch (_) {
        pageCount = 0;
      }
    }
    if (!context.mounted || ModalRoute.isCurrentOf(context) == false) return;
    await showBookmarkEditor(
      context,
      bookmark: bookmark,
      hasPrevious: bookmark.page > 0,
      hasNext: bookmark.page + 1 < pageCount,
      pageCount: pageCount > 0 ? pageCount : null,
      reverseHorizontal: config.direction == ReadingDirection.rtl,
      readPage: (page) =>
          readThumbnailPage(container, chapter.path, page, revision),
    );
  }

  Future<void> _exportCover(BuildContext context, WidgetRef ref) async {
    final chapter = this.chapter;
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final saved = await ref
          .read(bookmarkCoverExporterProvider)
          .save(
            bookmark,
            readPage: (page) => chapter == null
                ? throw const FormatException('章节不可用')
                : readThumbnailPage(
                    container,
                    chapter.path,
                    page,
                    sourceRevision,
                  ),
            isCancelled: () =>
                !context.mounted || ModalRoute.isCurrentOf(context) == false,
          );
      if (saved && context.mounted) {
        AppToast.success(context, '已导出书签封面');
      }
    } on FormatException catch (error) {
      if (context.mounted) AppToast.error(context, error.message);
    } catch (_) {
      if (context.mounted) AppToast.error(context, '导出书签封面失败，请重试');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ReaderCoverSource(
    builder: (context, tag) => _buildCard(context, ref, tag),
  );

  Widget _buildCard(BuildContext context, WidgetRef ref, Object coverTag) {
    final chapter = this.chapter;
    final comicTitle = this.comicTitle;
    final onColor = onImageColorSelected;
    const actionSize = 30.0;
    final note = bookmark.note?.trim();
    final colors = context.theme.colors;
    final textTheme = Theme.of(context).textTheme;
    // Each tooltip overlay needs its own traversal parent on the card.
    Widget action(String message, IconData icon, VoidCallback onPressed) =>
        MergeSemantics(
          child: Tooltip(
            message: message,
            child: UiIconButton.ghost(
              icon: Icon(icon, size: 16),
              width: actionSize,
              height: actionSize,
              foregroundColor: colors.mutedForeground,
              onPressed: onPressed,
            ),
          ),
        );
    // Preserve the saved aspect for ordinary selections. A pathological
    // aspect still shows the whole region within a bounded preview.
    final previewHeight =
        this.previewHeight ?? _bookmarkPreviewHeight(bookmark, width);
    final openReader = chapter == null
        ? null
        : () => openReaderFromCover(
            context,
            bookmark.comicId,
            coverTag: coverTag,
            bookmark: bookmark,
          );
    Widget palette(BuildContext context) {
      // The overview pauses the shared queue when covered. Keep mounted
      // strips intact instead of tearing down every swatch on navigation.
      if (!_BookmarkMediaReady.of(context)) {
        return const SizedBox.shrink();
      }
      final index = ref.read(bookmarkImageColorIndexProvider);
      final signal = index.signalForBookmark(bookmark);
      if (signal == null) return const SizedBox.shrink();
      return ValueListenableBuilder(
        valueListenable: signal,
        builder: (context, result, _) => BookmarkPaletteStrip(
          result: result,
          onSelected: onColor!,
          onRetry: () => index.retryBookmark(bookmark),
        ),
      );
    }

    return SizedBox(
      width: width,
      child: _BookmarkMediaGate(
        child: GalleryImageCard(
          publicComicId: showComicDetails ? bookmark.comicId : null,
          extraMenuItems: [
            if (showComicDetails)
              UiMenuItem(
                leading: const Icon(AppIcons.download, size: 16),
                onPressed: () => _exportCover(context, ref),
                child: const Text('导出书签封面'),
              ),
          ],
          onOpen: openReader,
          imageHeight: previewHeight,
          image: Builder(
            builder: (context) {
              if (!_BookmarkMediaReady.of(context)) {
                return const SizedBox.shrink();
              }
              return _BookmarkThumbnail(
                bookmark: bookmark,
                chapterPath: chapter?.path,
                sourceRevision: sourceRevision,
                reusePreview: showComicDetails,
                size: Size(width, previewHeight),
                fit: previewFit,
                coverTag: openReader == null ? null : coverTag,
                enableHoverPreview: _BookmarkPreviewScope.of(
                  context,
                ).showHoverPreview,
              );
            },
          ),
          palette: onColor == null
              ? null
              : SizedBox(
                  height: BookmarkPaletteStrip.height,
                  child: Builder(builder: palette),
                ),
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: actionSize + 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (comicTitle != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              comicTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          Text(
                            '${chapter?.title ?? '章节不可用'} · P${bookmark.page + 1}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelMedium,
                          ),
                        ],
                      ),
                    ),
                    Builder(
                      builder: (context) {
                        // Rows crossed during a jump only need the action slot
                        // for layout, not focus nodes and tooltip overlays.
                        if (!_BookmarkMediaReady.of(context)) {
                          return const SizedBox(width: actionSize * 2 + 4);
                        }
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: [
                            action(
                              '编辑书签',
                              AppIcons.edit,
                              () => _edit(context, ref),
                            ),
                            action(
                              '删除书签',
                              AppIcons.trash,
                              () => _delete(context, ref),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (bookmark.category case final category?) ...[
                const SizedBox(height: 3),
                DefaultTextStyle.merge(
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.mutedForeground,
                  ),
                  child: BookmarkMetadataLabel(category: category),
                ),
              ],
              if (note != null && note.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.mutedForeground,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A far scroll jump also builds transient rows for measurement. Only activate
/// media and actions after a row survives layout. Its geometry stays put.
class _BookmarkMediaGate extends StatefulWidget {
  const _BookmarkMediaGate({required this.child});
  final GalleryImageCard child;

  @override
  State<_BookmarkMediaGate> createState() => _BookmarkMediaGateState();
}

class _BookmarkMediaGateState extends State<_BookmarkMediaGate> {
  var _laidOut = false;

  @override
  void initState() {
    super.initState();
    onThumbnailReady(
      context,
      () => setState(() => _laidOut = true),
      visibleFirst: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _laidOut && _BookmarkPreviewScope.of(context).notifier!.value;
    final card = widget.child;
    // A fast fling can lay out many transient rows. Preserve the exact footer
    // and image geometry without mounting ink, menus or gesture recognizers.
    final measuring = !_laidOut && deferThumbnailLoading(context);
    return _BookmarkMediaReady(
      ready: ready,
      child: measuring
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: card.imageHeight,
                  child: ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                  ),
                ),
                ?card.palette,
                card.footer,
              ],
            )
          : card,
    );
  }
}

class _BookmarkMediaReady extends InheritedWidget {
  const _BookmarkMediaReady({required this.ready, required super.child});
  final bool ready;
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BookmarkMediaReady>()!.ready;

  @override
  bool updateShouldNotify(_BookmarkMediaReady oldWidget) =>
      ready != oldWidget.ready;
}

Rect _cropRect(BookmarkCoverCrop crop) =>
    Rect.fromLTWH(crop.left, crop.top, crop.width, crop.height);

Axis _cropAxis(BookmarkCoverCrop crop) =>
    crop.layout == BookmarkCoverLayout.horizontal
    ? Axis.horizontal
    : Axis.vertical;

/// Read source pages only for mounted tiles that need them. A custom cover
/// uses the page's coordinates even when the bookmark has a saved snapshot.
class _BookmarkThumbnail extends ConsumerWidget {
  const _BookmarkThumbnail({
    required this.bookmark,
    required this.chapterPath,
    required this.sourceRevision,
    required this.reusePreview,
    required this.size,
    required this.fit,
    required this.coverTag,
    required this.enableHoverPreview,
  });
  final Bookmark bookmark;
  final String? chapterPath;
  final String? sourceRevision;
  final bool reusePreview;
  final Size size;
  final BoxFit fit;
  final Object? coverTag;
  final bool enableHoverPreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = bookmark.snapshot;
    final crop = bookmark.coverCrop;
    final path = chapterPath;
    final firstPage = crop?.firstPage ?? bookmark.page;
    final secondPage = crop?.secondPage;
    final decodeSize = previewDecodePixelBucket(
      size.longestSide * MediaQuery.devicePixelRatioOf(context),
    );

    Widget cover(Widget image) {
      final tag = coverTag;
      if (tag == null) return image;
      return Hero(
        tag: tag,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: image,
        ),
      );
    }

    Widget defaultPreview(
      Uint8List? data, {
      bool unavailable = false,
      BoxFit fit = BoxFit.cover,
      int? previewPixels,
    }) {
      if (data == null) {
        return Icon(
          unavailable ? AppIcons.imageOff : AppIcons.bookMarked,
          color: context.theme.colors.mutedForeground,
          size: 26,
        );
      }
      return Image(
        image: readerImageProvider(
          data,
          cacheWidth: previewPixels ?? decodeSize,
          cacheHeight: previewPixels ?? decodeSize,
        ),
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const Icon(AppIcons.imageOff),
      );
    }

    Widget withHover(
      Widget child,
      double? aspect,
      Widget Function(BuildContext, Size) preview,
      Object imageIdentity,
    ) {
      if (!enableHoverPreview) return cover(child);
      return ImageHoverPreview(
        contentIdentity: (bookmark.identity, crop, imageIdentity),
        aspectRatio: aspect != null && aspect.isFinite && aspect > 0
            ? aspect
            : size.aspectRatio,
        previewKey: const ValueKey('bookmark-hover-preview'),
        previewBuilder: preview,
        child: cover(child),
      );
    }

    Widget withImageHover(Widget thumbnail, Uint8List data) {
      if (!enableHoverPreview) return cover(thumbnail);
      final dimensions = readImageHeaderSize(data);
      return withHover(
        thumbnail,
        dimensions == null ? null : dimensions.width / dimensions.height,
        (context, size) => defaultPreview(
          data,
          fit: BoxFit.contain,
          previewPixels:
              (size.longestSide * MediaQuery.devicePixelRatioOf(context))
                  .ceil()
                  .clamp(1, 2048),
        ),
        data,
      );
    }

    final revision = sourceRevision;
    final cacheRegion =
        reusePreview &&
        crop != null &&
        path != null &&
        revision != null &&
        ComicHashService.isContentFingerprint(revision);
    final readSource =
        !cacheRegion && path != null && (crop != null || snapshot == null);
    final first = readSource
        ? ref.watch(
            bookmarkThumbBytesProvider((path, firstPage, sourceRevision)),
          )
        : null;
    final second = readSource && secondPage != null && crop!.pageCount == 2
        ? ref.watch(
            bookmarkThumbBytesProvider((path, secondPage, sourceRevision)),
          )
        : null;
    final firstBytes = first?.valueOrNull;
    final secondBytes = second?.valueOrNull;

    if (crop != null) {
      final unavailable = defaultPreview(null, unavailable: true);
      final canCropSnapshot =
          snapshot != null && secondPage == null && firstPage == bookmark.page;
      Widget region(List<Uint8List> pages, {Widget? errorFallback}) =>
          ImageRegionPreview(
            pages: pages,
            axis: _cropAxis(crop),
            crop: _cropRect(crop),
            maxDimension: 4096,
            fallback: defaultPreview(null),
            errorFallback: errorFallback ?? unavailable,
          );
      final fallback = snapshot == null
          ? unavailable
          : canCropSnapshot
          ? region([snapshot])
          : defaultPreview(snapshot, fit: BoxFit.contain);
      if (path != null &&
          (cacheRegion || (crop.pageCount > 2 && firstBytes != null))) {
        final container = ProviderScope.containerOf(context, listen: false);
        final cache = cacheRegion
            ? ref.watch(galleryPreviewCacheProvider)
            : null;
        final source = ImageRegionPageSource(
          identity: (path, revision, firstPage, secondPage, firstBytes),
          pageCount: crop.pageCount,
          readPage: (index) => index == 0 && firstBytes != null
              ? Future.value(firstBytes)
              : readThumbnailPage(
                  container,
                  path,
                  crop.pageAt(index, bookmark.page),
                  revision,
                ),
        );
        Widget preview() => ImageRegionPreview.source(
          source: source,
          cache: cache,
          axis: _cropAxis(crop),
          crop: _cropRect(crop),
          fallback: defaultPreview(null),
          errorFallback: fallback,
        );
        return withHover(
          preview(),
          crop.aspectRatio ?? 1,
          (_, _) => preview(),
          (source.identity, snapshot),
        );
      }
      final pages =
          firstBytes != null && (secondPage == null || secondBytes != null)
          ? [firstBytes, ?secondBytes]
          : null;
      if (pages != null) {
        return withHover(
          region(pages, errorFallback: fallback),
          crop.aspectRatio ?? 1,
          (_, _) => region(pages, errorFallback: fallback),
          (firstBytes, secondBytes, snapshot),
        );
      }
      if (path != null &&
          (first?.isLoading == true || second?.isLoading == true)) {
        return cover(defaultPreview(null));
      }
      // A bookmark's single stored page cannot reproduce a missing spread.
      if (snapshot == null) return cover(fallback);
      return canCropSnapshot
          ? withHover(
              fallback,
              crop.aspectRatio ?? 1,
              (_, _) => region([snapshot]),
              snapshot,
            )
          : withImageHover(fallback, snapshot);
    }
    final data = snapshot ?? firstBytes;
    final thumbnail = defaultPreview(
      data,
      unavailable: first?.hasError == true,
      fit: fit,
    );
    return data == null ? cover(thumbnail) : withImageHover(thumbnail, data);
  }
}
