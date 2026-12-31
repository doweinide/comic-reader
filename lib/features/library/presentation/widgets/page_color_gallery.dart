import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/router/reader_search_cover.dart';
import 'reader_cover_button.dart';

import '../../../../shared/providers/thumbnail_scale_provider.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/thumbnail_layout_control.dart';
import '../../../../shared/widgets/thumbnail_size_control.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/image_region_preview.dart';
import '../../../../shared/widgets/page_thumbnail_display.dart';
import '../../../../shared/widgets/page_thumbnail_image.dart';
import '../../../../shared/widgets/search_match_span.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../../data/services/comic_hash_service.dart';
import '../../domain/entities/page_color_index.dart';
import '../../domain/entities/page_ocr.dart' show findPageOcrMatches;
import '../providers/bookmark_thumb_bytes.dart';
import '../providers/page_color_display.dart';
import 'bookmark_palette_strip.dart';
import 'gallery_image_card.dart';
import 'page_color_gallery_metrics.dart';
import 'page_color_sliver_grid.dart';
import 'page_ocr_result_hover.dart';

class PageColorDisplayControls extends ConsumerWidget {
  const PageColorDisplayControls({
    super.key,
    this.compact = false,
    this.layoutPreference = PageLayoutPreference.gallery,
    this.triggerSize,
    this.footer,
    this.keyPrefix = 'page-color',
    this.groupId,
    this.thumbnailScaleKey = LibraryStorageKeys.pageColorThumbnailScale,
  });

  final bool compact;
  final PageLayoutPreference layoutPreference;
  final UiControlSize? triggerSize;
  final Widget? footer;
  final String keyPrefix;
  final Object? groupId;
  final String thumbnailScaleKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final display = layoutPreference.watch(ref);
    final imageSettings = display.layout != PageColorLayout.list;
    final notifier = ref.read(pageColorDisplayProvider.notifier);
    Future<void> save(Future<void> Function() update) async {
      try {
        await update();
      } catch (_) {
        if (context.mounted) AppToast.error(context, '未能保存搜页视图');
      }
    }

    final thumbnailSize = PersistentThumbnailSizeControl(
      key: ValueKey('$keyPrefix-thumbnail-size'),
      storageKey: thumbnailScaleKey,
    );
    final controls = ThumbnailLayoutControl(
      keyPrefix: keyPrefix,
      fitWidthStorageKey: imageSettings ? thumbnailScaleKey : null,
      groupId: groupId,
      triggerSize: triggerSize,
      footer: footer,
      grouped: display.grouped,
      thumbnailSize: compact ? thumbnailSize : null,
      hoverPreview: (
        value: display.showHoverPreview,
        onChanged: (bool value) =>
            save(() => notifier.update(showHoverPreview: value)),
      ),
      layoutSetting: imageSettings
          ? PageThumbnailDisplayOptions(
              keyPrefix: keyPrefix,
              display: display.thumbnails,
              onLimitHeightChanged: (value) =>
                  save(() => notifier.update(limitMasonryHeight: value)),
            )
          : null,
      onGroupingChanged: (grouped) =>
          save(() => notifier.update(grouped: grouped)),
      layouts: thumbnailLayoutOptions(
        modes: ThumbnailGalleryLayout.pages,
        selectedId: display.layout.name,
        onSelected: (id) => save(
          () => layoutPreference.save(ref, PageColorLayout.values.byName(id)),
        ),
      ),
    );
    if (compact) return controls;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [thumbnailSize, controls],
    );
  }
}

typedef _SourcePage = (String path, String revision, int page);
typedef _Group = ({int comicId, String title, int count});

class PageColorComicHeader extends StatelessWidget {
  const PageColorComicHeader({
    super.key,
    required this.comicId,
    required this.title,
    required this.count,
  });
  final int comicId;
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: ValueKey(('page-color-comic-group', comicId)),
      header: true,
      child: Row(
        children: [
          Icon(
            AppIcons.bookOpen,
            size: 17,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          Text('$count 页', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class PageColorGallery extends ConsumerStatefulWidget {
  const PageColorGallery({
    super.key,
    required this.hits,
    required this.onOpen,
    this.layoutPreference = PageLayoutPreference.gallery,
    this.onImageColorSelected,
    this.textMatch,
    this.showDialogueComicTitle = true,
    this.firstResultFocusNode,
    this.thumbnailScaleKey = LibraryStorageKeys.pageColorThumbnailScale,
  });
  final List<PageColorHit> hits;
  final OpenPageSearchHit<PageColorHit> onOpen;
  final PageLayoutPreference layoutPreference;
  final ValueChanged<int>? onImageColorSelected;
  final RegExp? textMatch;
  final bool showDialogueComicTitle;
  final FocusNode? firstResultFocusNode;
  final String thumbnailScaleKey;

  @override
  ConsumerState<PageColorGallery> createState() => _PageColorGalleryState();
}

class _PageColorGalleryState extends ConsumerState<PageColorGallery> {
  final _ratios = <_SourcePage, double>{};
  bool _scheduled = false;
  Object _resultIdentity = Object();
  List<Object>? _grouped;

  @override
  void didUpdateWidget(PageColorGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.hits, widget.hits)) {
      _resultIdentity = Object();
      _grouped = null;
    }
  }

  List<Object> _groupHits() {
    final groups = <int, List<PageColorHit>>{};
    for (final hit in widget.hits) {
      (groups[hit.comicId] ??= []).add(hit);
    }
    return [
      for (final group in groups.values) ...[
        (
          comicId: group.first.comicId,
          title: group.first.comicTitle,
          count: group.length,
        ),
        ...group,
      ],
    ];
  }

  void _measure(PageColorHit hit, double ratio) {
    final key = (hit.path, hit.revision, hit.page);
    if (_ratios[key] == ratio) return;
    _ratios[key] = ratio;
    // One layout update for all thumbnails arriving in the same frame.
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hits.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final display = widget.layoutPreference.watch(ref);
    final thumbnailScale = ref.watch(
      thumbnailScaleProvider(widget.thumbnailScaleKey),
    );
    final fitWidth = ref.watch(
      thumbnailFitWidthProvider(widget.thumbnailScaleKey),
    );
    final entries = display.grouped ? (_grouped ??= _groupHits()) : widget.hits;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final showDialogue = widget.textMatch != null;
    Widget card(int index) {
      final entry = entries[index];
      if (entry is _Group) {
        return PageColorComicHeader(
          comicId: entry.comicId,
          title: entry.title,
          count: entry.count,
        );
      }
      final hit = entry as PageColorHit;
      return PageColorPageCard(
        key: ValueKey((
          showDialogue ? 'page-ocr-hit' : 'page-color-hit',
          hit.chapterId,
          hit.page,
        )),
        hit: hit,
        display: display,
        thumbnailScale: thumbnailScale,
        onMeasure: _measure,
        onOpen: widget.onOpen,
        onImageColorSelected: widget.onImageColorSelected,
        textMatch: widget.textMatch,
        showDialogueComicTitle: widget.showDialogueComicTitle,
        focusNode: identical(hit, widget.hits.first)
            ? widget.firstResultFocusNode
            : null,
      );
    }

    if (display.layout == PageColorLayout.list) {
      return SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (_, index) => card(index),
      );
    }

    final delegate = _GalleryDelegate(
      entries,
      display,
      _ratios,
      scale,
      thumbnailScale,
      fitWidth: fitWidth,
      showDialogue: showDialogue,
    );
    // Unlimited long pages can span several rows. The visible subset of
    // their neighbors changes during scrolling, but surviving cards keep
    // their image subscriptions, captions, menus and palette widgets.
    final mountedCards = <int, Widget>{};
    Widget grid([SliverConstraints? viewport]) {
      final layout = viewport == null ? null : delegate.getLayout(viewport);
      final cacheStart = viewport == null
          ? 0.0
          : viewport.scrollOffset + viewport.cacheOrigin;
      final cacheEnd = cacheStart + (viewport?.remainingCacheExtent ?? 0.0);
      bool outside(SliverGridLayout layout, int index) {
        final tile = layout.getGeometryForChildIndex(index);
        return tile.trailingScrollOffset <= cacheStart ||
            tile.scrollOffset >= cacheEnd;
      }

      if (layout != null) {
        mountedCards.removeWhere((index, _) => outside(layout, index));
      }
      return PageColorSliverGrid(
        gridDelegate: delegate,
        // Unlimited masonry also changes placeholders at the cache edges.
        cardIdentity: viewport == null
            ? (widget, display, thumbnailScale)
            : null,
        itemCount: entries.length,
        anchorIdentity: (
          _resultIdentity,
          display,
          scale,
          thumbnailScale,
          fitWidth,
          showDialogue,
        ),
        itemBuilder: (context, index) {
          if (layout != null && outside(layout, index)) {
            return const SizedBox.shrink();
          }
          return layout == null
              ? card(index)
              : mountedCards.putIfAbsent(index, () => card(index));
        },
      );
    }

    return display.layout == PageColorLayout.masonry &&
            !display.limitMasonryHeight
        ? SliverLayoutBuilder(builder: (_, constraints) => grid(constraints))
        : grid();
  }
}

// A single sliver virtualizes both full-width comic headings and cards. In a
// library with one hit per comic, scrolling past a heading must not open the
// first archive of every other comic just to estimate each section's height.
class _GalleryDelegate extends SliverGridDelegate {
  _GalleryDelegate(
    this.entries,
    this.display,
    this.ratios,
    this.textScale,
    this.thumbnailScale, {
    required this.fitWidth,
    required this.showDialogue,
  });
  final List<Object> entries;
  final PageColorDisplay display;
  final Map<_SourcePage, double> ratios;
  final double textScale;
  final double thumbnailScale;
  final bool fitWidth;
  final bool showDialogue;
  (double, AxisDirection)? _size;
  GalleryGridLayout? _cached;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    final size = (width, constraints.crossAxisDirection);
    if (_size == size) return _cached!;
    _size = size;
    final metrics = PageColorGalleryMetrics(
      width: width,
      textScale: textScale,
      thumbnailScale: thumbnailScale,
      fitWidth: fitWidth,
      reverse: axisDirectionIsReversed(constraints.crossAxisDirection),
      display: display,
      showDialogue: showDialogue,
    );
    final columns = metrics.columns;
    final columnBottoms = List.filled(columns, 0.0);
    final tiles = <SliverGridGeometry>[];
    final ends = <double>[];
    var furthest = 0.0;
    for (final entry in entries) {
      late final SliverGridGeometry tile;
      if (entry is _Group) {
        final top = tiles.isEmpty ? 0.0 : furthest + 12;
        tile = SliverGridGeometry(
          scrollOffset: top,
          crossAxisOffset: 0,
          mainAxisExtent: metrics.headerHeight,
          crossAxisExtent: width,
        );
        columnBottoms.fillRange(
          0,
          columns,
          tile.trailingScrollOffset + PageColorGalleryMetrics.headerGap,
        );
      } else {
        final hit = entry as PageColorHit;
        final ratio =
            ratios[(hit.path, hit.revision, hit.page)] ??
            PageColorGalleryMetrics.defaultAspectRatio;
        var column = 0;
        for (var c = 1; c < columns; c++) {
          if (columnBottoms[c] < columnBottoms[column]) column = c;
        }
        tile = SliverGridGeometry(
          scrollOffset: columnBottoms[column],
          crossAxisOffset: metrics.left(column),
          mainAxisExtent: metrics.tileHeight(ratio),
          crossAxisExtent: metrics.tileWidth,
        );
        columnBottoms[column] =
            tile.trailingScrollOffset + PageColorGalleryMetrics.gap;
      }
      furthest = math.max(furthest, tile.trailingScrollOffset);
      tiles.add(tile);
      ends.add(furthest);
    }
    return _cached = GalleryGridLayout(tiles, ends);
  }

  @override
  bool shouldRelayout(_GalleryDelegate oldDelegate) => true;
}

class PageColorPageCard extends StatelessWidget {
  const PageColorPageCard({
    super.key,
    required this.hit,
    required this.display,
    required this.onMeasure,
    required this.thumbnailScale,
    required this.onOpen,
    this.onImageColorSelected,
    this.textMatch,
    this.showDialogueComicTitle = true,
    this.focusNode,
    this.palette,
  });

  final ValueChanged<int>? onImageColorSelected;
  final PageColorHit hit;
  final PageColorDisplay display;
  final void Function(PageColorHit, double) onMeasure;
  final double thumbnailScale;
  final OpenPageSearchHit<PageColorHit> onOpen;
  final RegExp? textMatch;
  final bool showDialogueComicTitle;
  final FocusNode? focusNode;
  final Widget? palette;

  Widget _thumbnail(BuildContext context, WidgetRef ref, Widget? child) {
    final key = (hit.path, hit.page, hit.revision);
    final cache =
        hit.path.isNotEmpty &&
            ComicHashService.isContentFingerprint(hit.revision)
        ? ref.watch(galleryPreviewCacheProvider)
        : null;
    final knownAspect = cache?.aspectOf(key);
    final thumb = hit.path.isEmpty || knownAspect != null
        ? null
        : ref.watch(pagePreviewBytesProvider(key));
    final thumbnails = display.thumbnails;
    final bytes = thumb?.valueOrNull;
    final ratio = knownAspect ?? watchPageThumbnailAspect(ref, bytes);
    ImageRegionPageSource? source;
    if (cache != null && ratio != null) {
      cache.rememberAspect(key, ratio);
      final container = ProviderScope.containerOf(context, listen: false);
      source = ImageRegionPageSource(
        identity: key,
        pageCount: 1,
        readPage: (_) => bytes != null
            ? Future.value(bytes)
            : readThumbnailPage(
                container,
                key.$1,
                key.$2,
                key.$3,
                wholePagePreview: true,
              ),
      );
    }
    if (thumbnails.layout == PageThumbnailLayout.masonry && ratio != null) {
      onMeasure(hit, ratio);
    }
    return PageThumbnailImage(
      thumbnail: thumb,
      hoverSource: pdfHoverSource(context, key),
      source: source,
      cache: cache,
      display: thumbnails,
      aspectRatio: ratio,
      previewRegularPages: true,
      hoverPreviewKey: const ValueKey('page-color-hover-preview'),
      hoverImageKey: const ValueKey('page-color-hover-image'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final page = '第 ${hit.page + 1} 页';
    final chapter = hit.chapterTitle.trim();
    final showChapter = chapter.isNotEmpty && chapter != hit.comicTitle.trim();
    final title = display.grouped
        ? (showChapter ? chapter : page)
        : hit.comicTitle;
    // Keep the physical page visible even on narrow cards with long titles.
    final detail = !display.grouped && showChapter ? '$page · $chapter' : page;
    final match = textMatch;
    final showDialogue = match != null;
    final list = display.layout == PageColorLayout.list;
    final snippet = hit.textSnippet ?? '';
    final Widget caption;
    if (match != null) {
      final location = [if (showChapter) chapter, page];
      final source = [
        if (!display.grouped && showDialogueComicTitle) hit.comicTitle,
        ...location,
      ].join(' · ');
      caption = PageOcrResultHover(
        comicId: hit.comicId,
        chapterId: hit.chapterId,
        page: hit.page,
        source: [hit.comicTitle, ...location].join(' · '),
        snippet: snippet,
        match: match,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 3,
          children: [
            Text(
              source,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: list
                  ? TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w400,
                      color: context.theme.colors.mutedForeground,
                    )
                  : theme.textTheme.bodySmall,
            ),
            Flexible(
              child: Text.rich(
                searchMatchSpan(
                  context,
                  snippet,
                  findPageOcrMatches(snippet, match),
                ),
                maxLines: list ? 3 : 2,
                overflow: TextOverflow.ellipsis,
                style: list ? null : theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      );
    } else {
      caption = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall,
          ),
          if (title != detail)
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
        ],
      );
    }
    return ReaderSearchSource(
      key: ValueKey((hit.chapterId, hit.page, hit.revision)),
      // SliverList also builds rows for measurement while crossing a long
      // distance. Their captions determine height without reading any image.
      thumbnail: list
          ? GalleryLoadGate(
              painted: false,
              child: Consumer(builder: _thumbnail),
            )
          : Consumer(builder: _thumbnail),
      builder: (capture, thumbnail) => GalleryImageCard(
        publicComicId: hit.comicId,
        onOpen: () => onOpen(hit, capture),
        focusNode: focusNode,
        image: thumbnail,
        listThumbnailScale: list ? thumbnailScale : null,
        palette: showDialogue
            ? null
            : palette ??
                  ImagePaletteStrip(
                    swatches: hit.swatches,
                    onSelected: onImageColorSelected,
                  ),
        footer: list
            ? caption
            : SizedBox(
                height: PageColorGalleryMetrics.captionHeight(
                  scale,
                  showDialogue: showDialogue,
                ),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: caption,
                ),
              ),
      ),
    );
  }
}
