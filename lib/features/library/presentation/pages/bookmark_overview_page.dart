import 'dart:collection';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../shared/providers/thumbnail_scale_provider.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/empty_view.dart';
import '../../../../shared/widgets/error_view.dart';
import '../../../../shared/widgets/gallery_entry_transition.dart';
import '../../../../shared/widgets/loading_view.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/thumbnail_layout_control.dart';
import '../../../../shared/widgets/thumbnail_resize_region.dart';
import '../../../../shared/widgets/thumbnail_size_control.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../../domain/entities/bookmark.dart';
import '../bookmark_overview_filter.dart';
import '../providers/bookmark_image_color_index.dart';
import '../providers/bookmark_overview_settings.dart';
import '../providers/library_providers.dart';
import '../widgets/bookmark_image_color_picker.dart';
import '../widgets/comic_bookmarks.dart';
import '../widgets/gallery_display_controls.dart';
import '../widgets/library_section_tabs.dart';

// The book library owns this subscription. Tabs can unmount the gallery while
// edits, sync and privacy changes still need to update its public result.
final bookmarkOverviewProvider = StreamProvider((ref) {
  return ref.watch(bookmarkRepositoryProvider).watchPublicOverview();
});

typedef _FilterSelection = ({
  BookmarkTagFilter category,
  BookmarkImageColorFilter? color,
  String query,
});

const BookmarkTagFilter _allCategories = (active: false, value: null);
const BookmarkTagFilter _uncategorized = (active: true, value: null);

class BookmarkOverviewPage extends StatelessWidget {
  const BookmarkOverviewPage({
    super.key,
    this.embedded = false,
    this.rememberFilters = false,
  });

  final bool embedded, rememberFilters;

  @override
  Widget build(BuildContext context) {
    final gutter = appPageHorizontalGutter(context);
    final content = GalleryEntryTransition(
      builder: (context, ready) => LayoutBuilder(
        builder: (context, constraints) => _BookmarkOverviewBody(
          ready: ready,
          embedded: embedded,
          rememberFilters: rememberFilters,
          mobile: useMobileGalleryToolbar(context),
          compact: useCompactGalleryToolbar(
            context,
            constraints.maxWidth - 2 * gutter,
          ),
          gutter: gutter,
          viewportWidth: constraints.maxWidth - 2 * gutter,
        ),
      ),
    );
    return embedded
        ? content
        : Scaffold(body: AppPageBody(horizontalPadding: 0, child: content));
  }
}

class _BookmarkOverviewBody extends ConsumerStatefulWidget {
  const _BookmarkOverviewBody({
    required this.ready,
    required this.embedded,
    required this.rememberFilters,
    required this.mobile,
    required this.compact,
    required this.gutter,
    required this.viewportWidth,
  });

  final bool ready, embedded, rememberFilters, mobile, compact;
  final double gutter, viewportWidth;

  @override
  ConsumerState<_BookmarkOverviewBody> createState() =>
      _BookmarkOverviewPageState();
}

class _BookmarkOverviewPageState extends ConsumerState<_BookmarkOverviewBody> {
  static const _filterStorageKey = 'bookmark-filters';
  final _scroll = ScrollController();
  final _filter = BookmarkOverviewFilter();
  BookmarkTagFilter _category = _allCategories;
  var _search = TextEditingValue.empty;
  BookmarkImageColorFilter? _imageColor;

  PageStorageBucket? get _collectionStorage =>
      widget.embedded || widget.rememberFilters
      ? ref.read(collectionSectionStorageProvider)
      : null;

  @override
  void initState() {
    super.initState();
    final saved = _collectionStorage?.readState(
      context,
      identifier: _filterStorageKey,
    );
    if (saved is _FilterSelection) {
      _category = saved.category;
      _imageColor = saved.color;
      _search = TextEditingValue(text: saved.query);
    }
  }

  void _setFilters(
    BookmarkTagFilter category,
    BookmarkImageColorFilter? color,
  ) {
    if (category == _category && color == _imageColor) return;
    setState(() {
      _category = category;
      _imageColor = color;
    });
    _saveFilters();
  }

  void _setSearch(TextEditingValue value) {
    if (value == _search) return;
    final textChanged = value.text != _search.text;
    setState(() => _search = value);
    if (!textChanged) return;
    _saveFilters();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _saveFilters() => _collectionStorage?.writeState(context, (
    category: _category,
    color: _imageColor,
    query: _search.text,
  ), identifier: _filterStorageKey);

  void _selectSwatch(int rgb) {
    _setFilters(_category, (rgb: rgb, accuracy: _imageColor?.accuracy ?? .6));
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _resetFilters() => _setFilters(_allCategories, null);

  @override
  Widget build(BuildContext context) {
    final provider = bookmarkOverviewProvider;
    final cached =
        !widget.ready && ref.exists(provider) && ref.read(provider).hasValue;
    final overview = widget.ready
        ? ref.watch(provider)
        : const AsyncLoading<List<BookmarkOverviewEntry>>();
    if (!overview.hasValue) _filter.clear();
    final storage = _collectionStorage;
    final navigation = AppNavigationScope.maybeOf(context);
    final standalone = !widget.embedded && navigation == null;
    final Widget? leading;
    if (standalone) {
      void goBack() =>
          context.canPop() ? context.pop() : context.go(AppRoutes.library);
      leading = widget.mobile
          ? MobileGalleryBackButton(tooltip: '返回书架', onPressed: goBack)
          : Tooltip(
              message: '返回书架',
              child: UiIconButton.ghost(
                icon: const Icon(AppIcons.chevronLeft),
                onPressed: goBack,
              ),
            );
    } else if (!widget.embedded &&
        navigation == AppNavigationLayout.mobile &&
        context.canPop() &&
        GoRouterState.of(context).extra != AppRouteOrigin.mobileTab) {
      leading = MobileGalleryBackButton(onPressed: () => context.pop());
    } else {
      leading = null;
    }

    Widget status(Widget child) => !widget.mobile
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: widget.gutter),
                child: _desktopToolbar(const [], leading, '', false),
              ),
              Expanded(child: child),
            ],
          )
        : child;
    final results = overview.when(
      loading: () => status(LoadingView(message: cached ? null : '正在读取书签')),
      error: (_, _) => status(
        ErrorView(
          message: '书签加载失败',
          onRetry: () => ref.invalidate(bookmarkOverviewProvider),
        ),
      ),
      data: (items) => _buildOverview(context, items, leading),
    );
    final content = widget.mobile
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildMobileToolbar(overview.valueOrNull ?? const [], leading),
              Expanded(child: results),
            ],
          )
        : results;
    final display = ref.read(bookmarkOverviewSettingsProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final gallery = ThumbnailResizeRegion(
      readScale: () =>
          container.read(bookmarkOverviewSettingsProvider).thumbnailScale,
      onPreview: display.previewThumbnailScale,
      onSave: display.saveThumbnailScale,
      child: storage == null
          ? content
          : PageStorage(bucket: storage, child: content),
    );
    if (widget.mobile || widget.embedded || widget.compact || leading == null) {
      return gallery;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (standalone)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.gutter),
            child: AppPageHeader(
              title: '书签总览',
              showSearch: false,
              leading: leading,
            ),
          )
        else
          Align(alignment: Alignment.centerLeft, child: leading),
        Expanded(child: gallery),
      ],
    );
  }

  Widget _buildMobileToolbar(
    List<BookmarkOverviewEntry> items,
    Widget? leading,
  ) => GallerySearchToolbar(
    gutter: widget.gutter,
    hint: '搜索书签',
    compactHint: '书签',
    searchKey: const ValueKey('bookmark-search'),
    control: FTextFieldControl.lifted(value: _search, onChange: _setSearch),
    leading: leading,
    actions: [
      BookmarkImageColorPicker(
        iconOnly: true,
        value: _imageColor,
        onChanged: (value) => _setFilters(_category, value),
      ),
      _BookmarkTagMenu(
        iconOnly: true,
        value: _category,
        categories: () => _categories(items),
        onChanged: (value) => _setFilters(value, _imageColor),
      ),
      const _BookmarkDisplayControls(
        showThumbnailSize: true,
        triggerSize: mobileGalleryControlSize,
      ),
    ],
  );

  List<String> _categories(List<BookmarkOverviewEntry> items) => {
    ?_category.value,
    for (final item in items) ?item.bookmark.category,
  }.toList()..sort();

  Widget _desktopToolbar(
    List<BookmarkOverviewEntry> items,
    Widget? leading,
    String count,
    bool filtered,
  ) => _OverviewToolbar(
    compact: widget.compact,
    leading: leading,
    filters: _BookmarkFilters(
      categories: () => _categories(items),
      imageColor: _imageColor,
      onImageColorChanged: (value) => _setFilters(_category, value),
      category: _category,
      onCategoryChanged: (value) => _setFilters(value, _imageColor),
    ),
    count: count,
    reset: filtered ? _resetFilters : null,
  );

  Widget _buildOverview(
    BuildContext context,
    List<BookmarkOverviewEntry> items,
    Widget? leading,
  ) {
    final gutter = widget.gutter;
    final settings = ref.watch(
      bookmarkOverviewSettingsProvider.select(
        (settings) => (layout: settings.layout, grouped: settings.grouped),
      ),
    );
    final index = ref.watch(bookmarkImageColorIndexProvider);
    final imageColor = _imageColor;
    index.update(
      items,
      active: imageColor != null,
      visible:
          (ModalRoute.isCurrentOf(context) ?? true) &&
          TickerMode.valuesOf(context).enabled,
    );
    final keyword = widget.mobile ? _search.text.trim().toLowerCase() : '';
    final filtered =
        _category.active || imageColor != null || keyword.isNotEmpty;
    if (!widget.mobile && !widget.compact && items.isEmpty && !filtered) {
      return const EmptyView(message: '还没有书签', icon: AppIcons.bookMarked);
    }

    final visible = _filter.select(
      items,
      tag: _category,
      keyword: keyword,
      ranked: imageColor == null
          ? null
          : index.ranked(imageColor.rgb, accuracy: imageColor.accuracy),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: widget.compact
              ? EdgeInsets.symmetric(horizontal: gutter)
              : EdgeInsets.fromLTRB(gutter, 2, gutter, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!widget.mobile)
                _desktopToolbar(
                  items,
                  leading,
                  filtered
                      ? '${visible.length} / ${items.length} 条书签'
                      : '${items.length} 条书签',
                  filtered,
                ),
              if (imageColor != null && index.loading)
                LinearProgressIndicator(
                  minHeight: 2,
                  value: index.total == 0
                      ? null
                      : index.completed / index.total,
                  semanticsLabel: '正在取色 ${index.completed} / ${index.total}',
                ),
              if (imageColor != null && index.failed > 0)
                Align(
                  alignment: Alignment.centerLeft,
                  child: UiButton.ghost(
                    onPressed: index.retryFailed,
                    leading: const Icon(AppIcons.refresh),
                    child: Text('${index.failed} 张封面未能取色，重试'),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _BookmarkScrollView(
            controller: _scroll,
            hasEntries: visible.isNotEmpty,
            slivers: [
              if (visible.isEmpty && !(imageColor != null && index.loading))
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyView(
                    message: items.isEmpty && !filtered ? '还没有书签' : '没有符合条件的书签',
                    icon: AppIcons.bookMarked,
                  ),
                )
              else if (visible.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 24),
                  sliver: _BookmarkCards(
                    visible,
                    settings.layout,
                    viewportWidth: widget.viewportWidth,
                    onSelect: _selectSwatch,
                    grouped: settings.grouped,
                    mobile: widget.mobile,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BookmarkScrollView extends StatefulWidget {
  const _BookmarkScrollView({
    required this.controller,
    required this.hasEntries,
    required this.slivers,
  });

  final ScrollController controller;
  final bool hasEntries;
  final List<Widget> slivers;

  @override
  State<_BookmarkScrollView> createState() => _BookmarkScrollViewState();
}

class _BookmarkScrollViewState extends State<_BookmarkScrollView> {
  var _preloadNeighbors = false;

  @override
  void initState() {
    super.initState();
    _showVisibleFirst();
  }

  @override
  void didUpdateWidget(_BookmarkScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hasEntries != oldWidget.hasEntries) _showVisibleFirst();
  }

  void _showVisibleFirst() {
    _preloadNeighbors = false;
    if (!widget.hasEntries) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.hasEntries) {
        setState(() => _preloadNeighbors = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    key: const PageStorageKey('bookmark-overview-scroll'),
    controller: widget.controller,
    scrollCacheExtent: _preloadNeighbors
        ? thumbnailGalleryCacheExtent
        : const ScrollCacheExtent.pixels(0),
    slivers: widget.slivers,
  );
}

/// Project only the items requested by the lazy grid or shortest-column plan.
class _OverviewTiles extends ListBase<BookmarkMasonryItem> {
  _OverviewTiles(this.entries);

  final List<BookmarkOverviewEntry> entries;

  @override
  int get length => entries.length;
  @override
  BookmarkMasonryItem operator [](int index) {
    final entry = entries[index];
    return (
      bookmark: entry.bookmark,
      chapter: entry.chapter,
      sourceRevision: entry.sourceRevision,
      comicTitle: entry.comicTitle,
    );
  }

  @override
  set length(int value) => throw UnsupportedError('Read-only overview');
  @override
  void operator []=(int index, BookmarkMasonryItem value) =>
      throw UnsupportedError('Read-only overview');
}

class _BookmarkCards extends ConsumerStatefulWidget {
  const _BookmarkCards(
    this.entries,
    this.layout, {
    required this.viewportWidth,
    required this.onSelect,
    required this.grouped,
    required this.mobile,
  });
  final List<BookmarkOverviewEntry> entries;
  final bool grouped, mobile;
  final BookmarkOverviewLayout layout;
  final double viewportWidth;
  final ValueChanged<int> onSelect;

  @override
  ConsumerState<_BookmarkCards> createState() => _BookmarkCardsState();
}

class _BookmarkCardsState extends ConsumerState<_BookmarkCards> {
  late List<BookmarkMasonryItem> _tiles = _OverviewTiles(widget.entries);
  List<List<BookmarkOverviewEntry>>? _groups;

  // Group after ranking so the best matching book appears first.
  List<List<BookmarkOverviewEntry>> _groupEntries() {
    final groups = <int, List<BookmarkOverviewEntry>>{};
    for (final entry in widget.entries) {
      (groups[entry.bookmark.comicId] ??= []).add(entry);
    }
    return groups.values.toList();
  }

  @override
  void didUpdateWidget(_BookmarkCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The count and color chip can update without changing gallery order.
    // Preserve the measured masonry columns on those drag/progress frames.
    if (!listEquals(widget.entries, oldWidget.entries)) {
      _tiles = _OverviewTiles(widget.entries);
      _groups = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final (scale, showHoverPreview) = ref.watch(
      bookmarkOverviewSettingsProvider.select(
        (settings) => (settings.thumbnailScale, settings.showHoverPreview),
      ),
    );
    final fitWidth = ref.watch(
      thumbnailFitWidthProvider(
        LibraryStorageKeys.bookmarkOverviewThumbnailScale,
      ),
    );
    if (widget.grouped) {
      return GroupedBookmarks(
        viewportWidth: widget.viewportWidth,
        groups: _groups ??= _groupEntries(),
        grid: widget.layout == BookmarkOverviewLayout.grid,
        mobile: widget.mobile,
        thumbnailScale: scale,
        fitWidth: fitWidth,
        showHoverPreview: showHoverPreview,
        onImageColorSelected: widget.onSelect,
      );
    }
    return buildBookmarkGallery(
      grid: widget.layout == BookmarkOverviewLayout.grid,
      items: _tiles,
      viewportWidth: widget.viewportWidth,
      onImageColorSelected: widget.onSelect,
      showComicDetails: true,
      showHoverPreview: showHoverPreview,
      thumbnailScale: scale,
      fitWidth: fitWidth,
    );
  }
}

class _BookmarkDisplayControls extends ConsumerWidget {
  const _BookmarkDisplayControls({
    this.showThumbnailSize = false,
    this.triggerSize,
  });

  final bool showThumbnailSize;
  final UiControlSize? triggerSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      bookmarkOverviewSettingsProvider.select(
        (settings) => (
          layout: settings.layout,
          grouped: settings.grouped,
          showHoverPreview: settings.showHoverPreview,
        ),
      ),
    );
    final controller = ref.read(bookmarkOverviewSettingsProvider.notifier);
    Future<void> save(Future<void> Function() update) async {
      try {
        await update();
      } catch (error) {
        if (context.mounted) {
          AppToast.error(context, '保存展示设置失败：$error');
        }
      }
    }

    return ThumbnailLayoutControl(
      keyPrefix: 'bookmark',
      fitWidthStorageKey: LibraryStorageKeys.bookmarkOverviewThumbnailScale,
      triggerSize: triggerSize,
      thumbnailSize: showThumbnailSize
          ? const _BookmarkThumbnailSizeControl()
          : null,
      grouped: settings.grouped,
      onGroupingChanged: (grouped) =>
          save(() => controller.setGrouped(grouped)),
      hoverPreview: (
        value: settings.showHoverPreview,
        onChanged: (bool show) =>
            save(() => controller.setShowHoverPreview(show)),
      ),
      layouts: thumbnailLayoutOptions(
        modes: ThumbnailGalleryLayout.gallery,
        selectedId: settings.layout.name,
        onSelected: (id) => save(
          () => controller.setLayout(BookmarkOverviewLayout.values.byName(id)),
        ),
      ),
    );
  }
}

class _BookmarkThumbnailSizeControl extends ConsumerWidget {
  const _BookmarkThumbnailSizeControl();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = ref.watch(
      bookmarkOverviewSettingsProvider.select(
        (settings) => settings.thumbnailScale,
      ),
    );
    final controller = ref.read(bookmarkOverviewSettingsProvider.notifier);
    return ThumbnailSizeControl(
      scale: scale,
      onChanged: controller.previewThumbnailScale,
      onChangeEnd: (value) async {
        try {
          await controller.saveThumbnailScale(value);
        } catch (error) {
          if (context.mounted) {
            AppToast.error(context, '保存缩略图大小失败：$error');
          }
        }
      },
    );
  }
}

class _OverviewToolbar extends StatelessWidget {
  const _OverviewToolbar({
    required this.compact,
    required this.leading,
    required this.filters,
    required this.count,
    required this.reset,
  });

  final bool compact;
  final Widget? leading;
  final Widget filters;
  final String count;
  final VoidCallback? reset;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return GalleryCompactToolbar(
        title: '书签',
        leading: leading,
        count: count,
        filters: filters,
        actions: const [_BookmarkDisplayControls(showThumbnailSize: true)],
        additionalAction: reset == null
            ? null
            : Tooltip(
                message: '清除筛选',
                child: UiIconButton.ghost(
                  size: thumbnailControlSize(context),
                  onPressed: reset,
                  icon: const Icon(AppIcons.circleClose),
                ),
              ),
      );
    }
    final summary = Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(count, style: Theme.of(context).textTheme.bodySmall),
        if (reset != null)
          UiButton.ghost(onPressed: reset, child: const Text('清除筛选')),
      ],
    );
    const controls = _BookmarkDisplayControls();
    const thumbnailSize = _BookmarkThumbnailSizeControl();
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (constraints.maxWidth >= 720 * scale) {
          return Row(
            children: [
              Expanded(child: filters),
              summary,
              const SizedBox(width: 12),
              thumbnailSize,
              const SizedBox(width: 8),
              controls,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [filters, summary],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [thumbnailSize, controls],
            ),
          ],
        );
      },
    );
  }
}

class _BookmarkFilters extends StatelessWidget {
  const _BookmarkFilters({
    required this.categories,
    required this.category,
    required this.imageColor,
    required this.onImageColorChanged,
    required this.onCategoryChanged,
  });

  final BookmarkImageColorFilter? imageColor;
  final ValueChanged<BookmarkImageColorFilter?> onImageColorChanged;
  final List<String> Function() categories;
  final BookmarkTagFilter category;
  final ValueChanged<BookmarkTagFilter> onCategoryChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        BookmarkImageColorPicker(
          value: imageColor,
          onChanged: onImageColorChanged,
        ),
        _BookmarkTagMenu(
          value: category,
          categories: categories,
          onChanged: onCategoryChanged,
        ),
      ],
    );
  }
}

class _BookmarkTagMenu extends StatelessWidget {
  const _BookmarkTagMenu({
    required this.value,
    required this.categories,
    required this.onChanged,
    this.iconOnly = false,
  });

  final BookmarkTagFilter value;
  final List<String> Function() categories;
  final ValueChanged<BookmarkTagFilter> onChanged;
  final bool iconOnly;

  static String _label(BookmarkTagFilter filter) =>
      filter.active ? filter.value ?? '无标签' : '全部标签';

  @override
  Widget build(BuildContext context) {
    final menu = UiMenu(
      menuAnchor: iconOnly ? Alignment.topRight : Alignment.topLeft,
      childAnchor: iconOnly ? Alignment.bottomRight : Alignment.bottomLeft,
      maxHeight: 320,
      itemsBuilder: () => [
        for (final option in [
          _allCategories,
          _uncategorized,
          for (final name in categories()) (active: true, value: name),
        ])
          UiMenuItem(
            child: Text(
              _label(option),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            selected: option == value,
            onPressed: () => onChanged(option),
          ),
      ],
      builder: (_, controller) => ListenableBuilder(
        listenable: controller,
        builder: (_, _) => GalleryFilterButton(
          buttonKey: const ValueKey('bookmark-filter-标签'),
          iconOnly: iconOnly,
          label: '标签',
          tooltip: iconOnly
              ? (value.active ? '标签 · ${_label(value)}' : '标签')
              : null,
          selected: value.active,
          expanded: controller.status.isForwardOrCompleted,
          onPressed: controller.toggle,
          leading: iconOnly
              ? const Icon(AppIcons.tag, size: 16)
              : const Icon(AppIcons.bookMarked, size: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 144),
            child: Text(
              value.active ? _label(value) : '标签',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
    return Semantics(explicitChildNodes: true, child: menu);
  }
}
