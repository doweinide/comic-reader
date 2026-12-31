import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../../../shared/providers/thumbnail_layout_provider.dart';
import '../../../../shared/providers/thumbnail_scale_provider.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/image_hover_preview.dart';
import '../../../../shared/widgets/page_thumbnail_display.dart';
import '../../../../shared/widgets/page_thumbnail_image.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/thumbnail_layout_control.dart';
import '../../../../shared/widgets/thumbnail_resize_region.dart';
import '../../../../shared/widgets/thumbnail_size_control.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../library/presentation/providers/bookmark_thumb_bytes.dart';
import '../../../library/presentation/providers/scan_controller.dart'
    show comicByIdProvider;
import '../../data/local/keys/reader_navigation_keys.dart';
import '../../domain/contracts/comic_source.dart';
import '../providers/reader_cache_providers.dart';
import '../providers/reader_controller.dart';
import 'reader_overview_grid_layout.dart';

const _thumbnailBorderWidth = 1.0;

final _chapterPagesProvider = FutureProvider.autoDispose
    .family<({List<PageEntry> pages, String? revision}), String>((
      ref,
      path,
    ) async {
      final source = ref.watch(readerEngineProvider).sourceFor(path);
      final revision = await ref.watch(
        readerSourceRevisionProvider(path).future,
      );
      return (pages: await source.getPages(path), revision: revision);
    });

Future<void> showReaderNavigation(
  BuildContext context,
  WidgetRef ref, {
  bool pageOnly = false,
}) async {
  final session = ref.read(readerControllerProvider);
  final comicId = session.comic?.id;
  if (comicId == null ||
      session.currentChapter == null ||
      session.loading ||
      session.pages.isEmpty) {
    return;
  }
  final target = await showUiDialog<(int chapterId, int page)>(
    context: context,
    builder: (_) => Theme(
      data: AppTheme.dark(),
      child: AppUiTheme(child: ReaderNavigationPanel(pageOnly: pageOnly)),
    ),
  );
  if (!context.mounted ||
      target == null ||
      ref.read(readerControllerProvider).comic?.id != comicId) {
    return;
  }
  await ref
      .read(readerControllerProvider.notifier)
      .navigateToPage(chapterId: target.$1, page: target.$2);
}

/// 章节选择和整章缩略图只在弹窗内部浏览，确认后才改变正式位置。
class ReaderNavigationPanel extends ConsumerStatefulWidget {
  const ReaderNavigationPanel({super.key, this.pageOnly = false});

  final bool pageOnly;

  @override
  ConsumerState<ReaderNavigationPanel> createState() =>
      _ReaderNavigationPanelState();
}

class _ReaderNavigationPanelState extends ConsumerState<ReaderNavigationPanel> {
  late int _chapterId;
  late final TextEditingController _page;
  late bool _limitMasonryHeight;
  late bool _showHoverPreview;
  String? _error;

  @override
  void initState() {
    super.initState();
    final session = ref.read(readerControllerProvider);
    _chapterId = session.currentChapter!.id;
    _page = TextEditingController(text: '${session.pageIndex + 1}');
    final storage = ref.read(localStorageProvider);
    _limitMasonryHeight =
        storage.getBool(ReaderNavigationKeys.pageOverviewLimitMasonryHeight) ??
        (storage.getString(ReaderNavigationKeys.pageOverviewLayout) ==
            'adaptive');
    _showHoverPreview =
        storage.getBool(ReaderNavigationKeys.pageOverviewShowHoverPreview) ??
        true;
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _jump(int pageCount) {
    final page = int.tryParse(_page.text.trim());
    if (page == null || page < 1 || page > pageCount) {
      setState(() => _error = '请输入 1–$pageCount 的页码');
      return;
    }
    Navigator.pop(context, (_chapterId, page - 1));
  }

  Future<void> _saveDisplayOption(
    String key,
    bool value,
    VoidCallback apply,
  ) async {
    try {
      final saved = await ref.read(localStorageProvider).setBool(key, value);
      if (saved) {
        if (mounted) setState(apply);
        return;
      }
    } catch (_) {
      // Keep the previous setting if the preference could not be written.
    }
    if (mounted) AppToast.error(context, '保存漫画页显示设置失败');
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(readerControllerProvider);
    final chapter = session.chapters
        .where((c) => c.id == _chapterId)
        .firstOrNull;
    if (chapter == null) return const SizedBox.shrink();
    if (widget.pageOnly) {
      final count = session.currentChapter?.id == _chapterId
          ? session.pages.length
          : 0;
      return Material(
        type: MaterialType.transparency,
        child: UiDialog(
          title: const Text('跳转页码'),
          description: Text(chapter.title),
          constraints: const BoxConstraints(maxWidth: 350),
          actions: [
            UiButton.ghost(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            UiButton(
              onPressed: count > 0 ? () => _jump(count) : null,
              child: const Text('跳转'),
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              _pageField(count),
              if (_error != null) _errorLabel(context),
            ],
          ),
        ),
      );
    }

    const layoutKey = ReaderNavigationKeys.pageOverviewLayout;
    final layout = ThumbnailGalleryLayout.fromGalleryPreference(
      ref.watch(thumbnailLayoutProvider(layoutKey)),
    );
    final thumbnails = PageThumbnailDisplay(
      layout: layout == ThumbnailGalleryLayout.grid
          ? PageThumbnailLayout.grid
          : PageThumbnailLayout.masonry,
      limitMasonryHeight: _limitMasonryHeight,
      showHoverPreview: _showHoverPreview,
      cropOnlyLongPagesInGrid: true,
    );
    final display = ThumbnailLayoutControl(
      keyPrefix: 'reader-page-overview',
      fitWidthStorageKey: ReaderNavigationKeys.pageOverviewThumbnailScale,
      layouts: storedThumbnailLayoutOptions(
        context,
        ref,
        storageKey: layoutKey,
        selected: layout,
        modes: ThumbnailGalleryLayout.gallery,
      ),
      thumbnailSize: const PersistentThumbnailSizeControl(
        storageKey: ReaderNavigationKeys.pageOverviewThumbnailScale,
      ),
      layoutSetting: PageThumbnailDisplayOptions(
        keyPrefix: 'reader-page-overview',
        display: thumbnails,
        onLimitHeightChanged: (value) => _saveDisplayOption(
          ReaderNavigationKeys.pageOverviewLimitMasonryHeight,
          value,
          () => _limitMasonryHeight = value,
        ),
      ),
      hoverPreview: (
        value: _showHoverPreview,
        onChanged: (bool value) => _saveDisplayOption(
          ReaderNavigationKeys.pageOverviewShowHoverPreview,
          value,
          () => _showHoverPreview = value,
        ),
      ),
    );
    final pages = ref.watch(_chapterPagesProvider(chapter.path));
    final comicId = session.comic?.id;
    // Wait for current visibility before giving verified pages a cache key.
    // Starting with a temporary key would read the same visible rows twice.
    final publicBook = pages.valueOrNull?.revision != null && comicId != null
        ? ref.watch(
            comicByIdProvider(comicId).select(
              (comic) => comic.when(
                data: (value) => value?.isPrivate == false,
                error: (_, _) => false,
                loading: () => null,
              ),
            ),
          )
        : false;
    final chapterPicker = UiSelect<int>(
      initialValue: _chapterId,
      options: [
        for (final c in session.chapters)
          UiOption(value: c.id, child: Text(c.title)),
      ],
      selectedOptionBuilder: (_, id) =>
          Text(session.chapters.firstWhere((c) => c.id == id).title),
      onChanged: (id) {
        if (id == null) return;
        setState(() {
          _chapterId = id;
          _page.text = id == session.currentChapter?.id
              ? '${session.pageIndex + 1}'
              : '1';
          _error = null;
        });
      },
    );
    final pageCount = pages.asData?.value.pages.length ?? 0;
    final overview = pages.when(
      loading: () => const Center(child: UiLoading()),
      error: (error, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('无法读取章节页面'),
            UiButton.outline(
              onPressed: () =>
                  ref.invalidate(_chapterPagesProvider(chapter.path)),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
      data: (catalog) {
        if (catalog.pages.isEmpty) {
          return const Center(child: Text('本章没有可读页面'));
        }
        if (publicBook == null) return const Center(child: UiLoading());
        return _PageGrid(
          key: ValueKey((chapter.path, catalog.revision)),
          path: chapter.path,
          revision: publicBook ? catalog.revision : null,
          count: catalog.pages.length,
          display: thumbnails,
          currentPage: chapter.id == session.currentChapter?.id
              ? session.pageIndex
              : -1,
          onSelected: (page) => Navigator.pop(context, (_chapterId, page)),
        );
      },
    );
    final viewport = MediaQuery.sizeOf(context);
    return SafeArea(
      child: Material(
        type: MaterialType.transparency,
        child: UiDialog.custom(
          constraints: BoxConstraints.tightFor(
            width: (viewport.width * .88).clamp(540.0, double.infinity),
            height: (viewport.height * .88).clamp(600.0, double.infinity),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 460;
              final jump = Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 8,
                children: [
                  Expanded(child: _pageField(pageCount)),
                  UiButton(
                    onPressed: () => _jump(pageCount),
                    child: const Text('跳转'),
                  ),
                ],
              );
              final controls = pageCount == 0
                  ? chapterPicker
                  : compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: [chapterPicker, jump],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: 12,
                      children: [
                        Expanded(child: chapterPicker),
                        SizedBox(width: 208, child: jump),
                      ],
                    );
              final minimumHeight =
                  (compact ? 225.0 : 185.0) +
                  (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
                        0.0,
                        double.infinity,
                      ) *
                      5;
              // Allow the controls to scroll into reach if the keyboard or
              // window leaves too little room for them and the grid together.
              return SingleChildScrollView(
                primary: false,
                physics: constraints.maxHeight >= minimumHeight
                    ? const NeverScrollableScrollPhysics()
                    : null,
                child: SizedBox(
                  height: constraints.maxHeight.clamp(
                    minimumHeight,
                    double.infinity,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: Text(
                              '目录与页面总览',
                              style: compact
                                  ? context.theme.typography.display.md
                                  : context.theme.typography.display.lg,
                            ),
                          ),
                          display,
                          UiButton.outline(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('关闭'),
                          ),
                        ],
                      ),
                      controls,
                      if (_error != null) _errorLabel(context),
                      Expanded(
                        child: PersistentThumbnailResizeRegion(
                          storageKey:
                              ReaderNavigationKeys.pageOverviewThumbnailScale,
                          child: overview,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _pageField(int count) => UiInput(
    key: const ValueKey('reader-page-number'),
    controller: _page,
    controlSize: UiControlSize.regular,
    label: Text('页码 · 共 $count 页'),
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    onSubmitted: count > 0 ? (_) => _jump(count) : null,
  );

  Widget _errorLabel(BuildContext context) =>
      Text(_error!, style: TextStyle(color: context.theme.colors.destructive));
}

class _PageGrid extends ConsumerStatefulWidget {
  const _PageGrid({
    super.key,
    required this.path,
    required this.revision,
    required this.count,
    required this.display,
    required this.currentPage,
    required this.onSelected,
  });
  final String path;
  final String? revision;
  final int count;
  final PageThumbnailDisplay display;
  final int currentPage;
  final ValueChanged<int> onSelected;

  @override
  ConsumerState<_PageGrid> createState() => _PageGridState();
}

class _PageGridState extends ConsumerState<_PageGrid> {
  ScrollController? _scroll;
  ReaderOverviewGridLayout? _layout;
  Object? _layoutShape;
  final _pageAspects = <int, double>{};
  static const _defaultAspect = .75;
  int _aspectRevision = 0;
  bool _layoutUpdateScheduled = false;

  bool _preloadNeighbors = false;

  @override
  void initState() {
    super.initState();
    // A deep jump builds children from the beginning of the cache window.
    // Enqueue the visible rows before extending that window on either side.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _preloadNeighbors = true);
    });
  }

  void _recordAspect(int page, double aspect) {
    if (!aspect.isFinite ||
        aspect <= 0 ||
        (_pageAspects[page] ?? _defaultAspect) == aspect) {
      return;
    }
    _pageAspects[page] = aspect;
    if (_layoutUpdateScheduled ||
        widget.display.layout != PageThumbnailLayout.masonry) {
      return;
    }
    _layoutUpdateScheduled = true;
    // Tiles learn their shape as they load. Apply a batch outside child layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _layoutUpdateScheduled = false;
        _aspectRevision++;
      });
    });
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const scaleKey = ReaderNavigationKeys.pageOverviewThumbnailScale;
    final scale = ref.watch(thumbnailScaleProvider(scaleKey));
    final fitWidth = ref.watch(thumbnailFitWidthProvider(scaleKey));
    final captionHeight = MediaQuery.textScalerOf(context).scale(11) * 1.35 + 8;
    final reverse = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final (columns: columns, tileWidth: width) = thumbnailGallerySizing(
          availableWidth,
          widget.count,
          scale,
          fitWidth: fitWidth,
        );
        final display = widget.display;
        final masonry = display.layout == PageThumbnailLayout.masonry;
        final border = 2 * _thumbnailBorderWidth;
        final imageWidth = math.max(0.0, width - border);
        double tileHeight(double aspect) =>
            display.imageHeight(imageWidth, aspect) + captionHeight + border;

        final remainingWidth = math.max(
          0.0,
          availableWidth -
              columns * width -
              (columns - 1) * thumbnailGalleryGap,
        );
        final inset = fitWidth
            ? (reverse ? remainingWidth : 0.0)
            : remainingWidth / 2;
        final shape = (
          inset,
          columns,
          width,
          captionHeight,
          reverse,
          widget.count,
          masonry,
          masonry && display.limitMasonryHeight,
          _aspectRevision,
        );
        final previous = _layout;
        if (_layoutShape != shape) {
          _layoutShape = shape;
          _layout = ReaderOverviewGridLayout(
            columns: columns,
            tileWidth: width,
            tileHeight: tileHeight(_defaultAspect),
            pageCount: widget.count,
            masonryHeights: masonry
                ? {
                    for (final entry in _pageAspects.entries)
                      entry.key: tileHeight(entry.value),
                  }
                : const {},
            reverseCrossAxis: reverse,
            crossAxisInset: inset,
          );
        }
        final layout = _layout!;
        final maxOffset = math.max(
          0.0,
          layout.computeMaxScrollOffset(widget.count) - constraints.maxHeight,
        );
        final currentPage = widget.currentPage.clamp(0, widget.count - 1);
        final scroll = _scroll ??= ScrollController(
          initialScrollOffset: layout
              .getGeometryForChildIndex(currentPage)
              .scrollOffset
              .clamp(0.0, maxOffset),
        );
        if (previous != null &&
            !identical(previous, layout) &&
            scroll.hasClients &&
            scroll.position.hasContentDimensions) {
          final position = scroll.position;
          final offset = position.pixels.clamp(0.0, position.maxScrollExtent);
          final previousPage = previous.firstVisiblePage(offset);
          final previousTile = previous.getGeometryForChildIndex(previousPage);
          final page = math.min(previousPage, widget.count - 1);
          final tile = layout.getGeometryForChildIndex(page);
          final withinTile = math.max(0, offset - previousTile.scrollOffset);
          final scale = math.min(
            1.0,
            tile.mainAxisExtent / previousTile.mainAxisExtent,
          );
          final target = (tile.scrollOffset + withinTile * scale).clamp(
            0.0,
            maxOffset,
          );
          // Correct during layout, before the grid builds tiles at the old offset.
          if ((target - offset).abs() > .01) {
            position.correctBy(target - position.pixels);
          }
        }
        return GridView.builder(
          controller: scroll,
          padding: EdgeInsets.zero,
          scrollCacheExtent: _preloadNeighbors
              ? thumbnailGalleryCacheExtent
              : const ScrollCacheExtent.pixels(0),
          itemCount: widget.count,
          gridDelegate: ReaderOverviewGridDelegate(layout),
          itemBuilder: (context, page) {
            final tile = _PageThumbnail(
              path: widget.path,
              revision: widget.revision,
              page: page,
              display: display,
              captionHeight: captionHeight,
              selected: page == widget.currentPage,
              onPressed: () => widget.onSelected(page),
              onAspect: (aspect) => _recordAspect(page, aspect),
            );
            return ComicFileRules.isPdfPath(widget.path)
                ? GalleryLoadGate(painted: !_preloadNeighbors, child: tile)
                : tile;
          },
        );
      },
    );
  }
}

class _PageThumbnail extends ConsumerWidget {
  const _PageThumbnail({
    required this.path,
    required this.revision,
    required this.page,
    required this.display,
    required this.captionHeight,
    required this.selected,
    required this.onPressed,
    required this.onAspect,
  });
  final String path;
  final String? revision;
  final int page;
  final PageThumbnailDisplay display;
  final bool selected;
  final double captionHeight;
  final VoidCallback onPressed;
  final ValueChanged<double> onAspect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pagePreviewBytesProvider((path, page, revision));
    final thumbnail = ref.watch(provider);
    final aspect = watchPageThumbnailAspect(ref, thumbnail.valueOrNull);
    final isLong = ImageHoverPreview.isLong(aspect);
    if (aspect != null) onAspect(aspect);
    final colors = context.theme.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: '第 ${page + 1} 页${isLong ? '，长图' : ''}',
      child: Container(
        decoration: BoxDecoration(
          color: selected
              ? colors.primary.withValues(alpha: .13)
              : colors.background,
          border: Border.all(
            width: _thumbnailBorderWidth,
            color: selected ? colors.primary : colors.border,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: UiButton.ghost(
          key: ValueKey('reader-thumbnail-$page'),
          borderRadius: BorderRadius.circular(12),
          onPressed: onPressed,
          padding: EdgeInsets.zero,
          expands: true,
          foregroundColor: selected ? colors.primary : colors.mutedForeground,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: PageThumbnailImage(
                  thumbnail: thumbnail,
                  hoverSource: pdfHoverSource(context, (path, page, revision)),
                  display: display,
                  aspectRatio: aspect,
                  hoverPreviewKey: const ValueKey(
                    'reader-overview-hover-preview',
                  ),
                  loading: const Center(child: UiLoading()),
                  readError: Center(
                    child: UiIconButton.ghost(
                      icon: const Icon(AppIcons.refresh),
                      onPressed: () => ref.invalidate(provider),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: captionHeight,
                child: Center(
                  child: ExcludeSemantics(
                    child: Text(
                      '${page + 1}${isLong ? ' · 长图' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
