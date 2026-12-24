import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/reader_navigation.dart';
import '../../../../app/router/reader_search_cover.dart';
import '../../../../app/router/route_names.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/empty_view.dart';
import '../../../../shared/widgets/error_view.dart';
import '../../../../shared/widgets/gallery_entry_transition.dart';
import '../../../../shared/widgets/loading_view.dart';
import '../../../../shared/widgets/sliver_auto_append.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/thumbnail_resize_region.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../../domain/entities/page_color_index.dart';
import '../providers/page_color_display.dart';
import '../providers/page_ocr_provider.dart';
import '../providers/page_search_providers.dart';
import '../widgets/bookmark_image_color_picker.dart';
import '../widgets/gallery_display_controls.dart';
import '../widgets/page_color_browse_gallery.dart';
import '../widgets/page_color_gallery.dart';
import '../widgets/page_ocr_results_sliver.dart';
import '../widgets/page_search_filter_bar.dart';
import '../widgets/page_search_index_status.dart';

class PageSearchPage extends StatelessWidget {
  const PageSearchPage({
    super.key,
    this.initialRgb,
    this.openedFromMobileTab = false,
  });

  final int? initialRgb;
  final bool openedFromMobileTab;

  @override
  Widget build(BuildContext context) {
    final pending = _PageSearchContent(
      initialRgb: initialRgb,
      openedFromMobileTab: openedFromMobileTab,
      ready: false,
    );
    final loaded = _PageSearchContent(
      initialRgb: initialRgb,
      openedFromMobileTab: openedFromMobileTab,
      ready: true,
    );
    return GalleryEntryTransition(
      builder: (_, ready) => ready ? loaded : pending,
    );
  }
}

class _PageSearchContent extends ConsumerStatefulWidget {
  const _PageSearchContent({
    required this.initialRgb,
    required this.openedFromMobileTab,
    required this.ready,
  });

  final int? initialRgb;
  final bool openedFromMobileTab;
  final bool ready;

  @override
  ConsumerState<_PageSearchContent> createState() => _PageSearchContentState();
}

class _PageSearchContentState extends ConsumerState<_PageSearchContent> {
  BookmarkImageColorFilter? _filter;
  final _search = TextEditingController();
  String _query = '';
  int _pages = 1;
  bool _newResults = false;
  bool _verifyBrowseCatalog = false;
  bool _refreshHits = false;
  bool _opening = false;
  Timer? _refreshTimer;
  final _scroll = ScrollController();
  final _queries = <PageSearchRequest>{};
  final _strictRefresh = <PageSearchRequest>{};

  @override
  void initState() {
    super.initState();
    _readRouteColor();
  }

  @override
  void didUpdateWidget(_PageSearchContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialRgb != oldWidget.initialRgb) {
      _readRouteColor();
      _query = '';
      final previousInput = _search.value;
      if (previousInput.text.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _query.isEmpty && _search.value == previousInput) {
            _search.clear();
          }
        });
      }
      _resetResults();
    }
  }

  void _readRouteColor() {
    final rgb = widget.initialRgb;
    _filter = rgb != null && rgb >= 0 && rgb <= 0xffffff
        ? (rgb: rgb, accuracy: .6)
        : null;
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _resetResults() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _strictRefresh.clear();
    _pages = 1;
    _newResults = false;
  }

  void _setFilter(BookmarkImageColorFilter? value) {
    if (_filter == value) return;
    setState(() {
      _filter = value;
      if (value != null) {
        _query = '';
        if (_search.text.isNotEmpty) _search.clear();
      }
      _resetResults();
    });
  }

  void _setSearch(TextEditingValue value) {
    final query = normalizePageOcrText(value.text);
    if (query == _query) return;
    setState(() {
      _query = query;
      if (query.isNotEmpty) _filter = null;
      _resetResults();
    });
  }

  void _selectImageColor(int rgb) =>
      _setFilter((rgb: rgb, accuracy: _filter?.accuracy ?? .6));

  void _invalidateResults({bool firstPage = true, bool discard = false}) {
    if (discard) _strictRefresh.addAll(_queries);
    for (final query in _queries) {
      ref.invalidate(pageSearchHitsProvider(query));
    }
    if (firstPage && _scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      if (firstPage) _pages = 1;
      _newResults = false;
    });
  }

  void _scheduleIndexUpdate({required bool affectsHits}) {
    _refreshHits |= affectsHits;
    if (_refreshTimer?.isActive ?? false) return;
    _refreshTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      ref.invalidate(pageColorCoverageProvider);
      ref.invalidate(pageColorBrowsePalettesProvider);
      final refresh = _refreshHits;
      _refreshHits = false;
      if (!refresh || _queries.isEmpty) return;
      if (_pages == 1 && (!_scroll.hasClients || _scroll.offset < 1)) {
        _invalidateResults(firstPage: false);
      } else {
        setState(() => _newResults = true);
      }
    });
  }

  Future<void> _openHit(
    PageColorHit hit,
    ReaderSearchCoverCapture capture,
  ) async {
    if (_opening) return;
    _opening = true;
    final color = _filter;
    try {
      final current = await ref.read(pageColorHitCurrentProvider)(hit);
      if (!mounted ||
          color != _filter ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      if (!current) {
        _verifyBrowseCatalog = true;
        ref.invalidate(pageColorBrowseChaptersProvider);
        _invalidateResults(discard: true);
        AppToast.error(context, '此页已移除或内容已变更');
        return;
      }
      await _openReader(hit.comicId, hit.chapterId, hit.page, capture());
    } catch (_) {
      if (mounted) AppToast.error(context, '无法打开原页，请重试');
    } finally {
      _opening = false;
    }
  }

  Future<void> _openDialogue(
    PageOcrHit hit,
    ReaderSearchCoverCapture capture,
  ) async {
    if (_opening) return;
    _opening = true;
    final query = _query;
    bool isCurrent() =>
        _query == query &&
        useMobileGalleryToolbar(context) &&
        ModalRoute.isCurrentOf(context) != false;
    try {
      final current = await ref.read(pageOcrHitCurrentProvider)(hit);
      if (!mounted || !isCurrent()) return;
      if (!current) {
        ref.invalidate(pageOcrSearchProvider);
        AppToast.error(context, '此页已移除或内容已变更');
        return;
      }
      final cover = capture();
      FocusScope.of(context).unfocus();
      await _openReader(hit.comicId, hit.chapterId, hit.page, cover);
    } catch (_) {
      if (mounted && isCurrent()) AppToast.error(context, '无法打开原页，请重试');
    } finally {
      _opening = false;
    }
  }

  Future<void> _openReader(
    int comicId,
    int chapterId,
    int page,
    ReaderSearchCover? cover,
  ) => openReaderFromSearch(
    GoRouter.of(context),
    comicId,
    location: AppRoutes.readerLocation(chapterId: chapterId, page: page),
    cover: cover,
  );

  void _listenToIndexChanges() {
    ref.listen(pageColorCatalogEventsProvider, (previous, next) {
      if (next.hasValue && previous?.valueOrNull != next.valueOrNull) {
        ref.invalidate(pageColorCoverageProvider);
        _verifyBrowseCatalog = true;
        ref.invalidate(pageColorBrowseChaptersProvider);
        ref.invalidate(pageColorBrowsePalettesProvider);
        if (_queries.isNotEmpty) _invalidateResults(discard: true);
      }
    });
    ref.listen(pageColorIndexEventsProvider, (previous, next) {
      if (next.hasValue && previous?.valueOrNull != next.valueOrNull) {
        _scheduleIndexUpdate(affectsHits: _filter != null);
      }
    });
    ref.listen(
      pageColorCoverageProvider.select(
        (value) => value.valueOrNull?.totalPages,
      ),
      (before, after) {
        if (before != null && after != null && before != after) {
          // Discovering more physical pages only extends the existing catalog.
          // A separate catalog event always fences changes to visibility/revision.
          if (after < before) _verifyBrowseCatalog = true;
          ref.invalidate(pageColorBrowseChaptersProvider);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.ready;
    if (ready) _listenToIndexChanges();
    final gutter = appPageHorizontalGutter(context);
    final mobile = useMobileGalleryToolbar(context);
    final query = mobile ? _query : '';
    final color = _filter;
    final pages = _pages;
    final catalog = ready && color == null && query.isEmpty
        ? ref.watch(pageColorBrowseChaptersProvider)
        : null;
    if (catalog != null && !catalog.isLoading) _verifyBrowseCatalog = false;
    final hits = <PageColorHit>[];
    _queries.clear();
    var hasMore = false;
    var loading = !ready;
    var failed = false;
    if (ready && color != null) {
      for (var index = 0; index < pages; index++) {
        final query = (color: color, offset: index * pageSearchPageSize);
        _queries.add(query);
        final page = ref.watch(pageSearchHitsProvider(query));
        if (!page.isLoading) _strictRefresh.remove(query);
        final stale = !page.hasValue || _strictRefresh.contains(query);
        if ((page.isLoading && stale) || page.hasError) {
          loading = page.isLoading;
          failed = page.hasError;
          hasMore = false;
          break;
        }
        final rows = page.requireValue;
        hits.addAll(rows.take(pageSearchPageSize));
        hasMore = rows.length > pageSearchPageSize;
        if (!hasMore) break;
      }
    }
    // The index can grow between requests. Keep one card per physical page.
    final known = <(int, int)>{};
    final visible = [
      for (final hit in hits)
        if (known.add((hit.chapterId, hit.page))) hit,
    ];
    final navigation = AppNavigationScope.maybeOf(context);
    final standalone = navigation == null;
    final standaloneBack =
        standalone &&
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final Widget? backButton;
    if (standaloneBack) {
      backButton = MobileGalleryBackButton(
        tooltip: '返回书架',
        onPressed: () =>
            context.canPop() ? context.pop() : context.go(AppRoutes.library),
      );
    } else if (navigation == AppNavigationLayout.mobile &&
        !widget.openedFromMobileTab &&
        context.canPop()) {
      backButton = MobileGalleryBackButton(onPressed: () => context.pop());
    } else {
      backButton = null;
    }

    final page = Scaffold(
      body: AppPageBody(
        horizontalPadding: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (mobile)
              GallerySearchToolbar(
                gutter: gutter,
                hint: '搜索台词',
                compactHint: '台词',
                searchKey: const ValueKey('page-search-text-filter'),
                control: FTextFieldControl.managed(
                  controller: _search,
                  onChange: _setSearch,
                ),
                leading: backButton,
                actions: [
                  BookmarkImageColorPicker(
                    iconOnly: true,
                    value: color,
                    onChanged: _setFilter,
                  ),
                  PageColorDisplayControls(
                    compact: true,
                    triggerSize: mobileGalleryControlSize,
                    footer: const PageSearchIndexStatus(),
                  ),
                ],
              )
            else
              PageSearchFilterBar(
                gutter: gutter,
                standalone: standalone,
                backButton: backButton,
                color: color,
                onColorChanged: _setFilter,
                visibleCount: ready && color != null ? visible.length : null,
                catalogPageCount: catalog?.valueOrNull?.fold<int>(
                  0,
                  (sum, chapter) => sum + chapter.pageCount,
                ),
                onRefresh: _newResults ? _invalidateResults : null,
              ),
            Expanded(
              child: CustomScrollView(
                scrollCacheExtent: thumbnailGalleryCacheExtent,
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (query.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      sliver: PageOcrResultsSliver(
                        query: query,
                        layoutPreference: PageLayoutPreference.gallery,
                        onOpenDialogue: _openDialogue,
                        fillInitialLoading: true,
                        deferQuery: !ready,
                      ),
                    )
                  else if (color == null)
                    if (catalog == null ||
                        (catalog.isLoading &&
                            (catalog.valueOrNull?.isEmpty ?? true)))
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: LoadingView(message: '正在读取漫画页'),
                      )
                    else if (catalog.hasError)
                      SliverToBoxAdapter(
                        child: ErrorView(
                          message: '无法读取漫画页',
                          onRetry: () =>
                              ref.invalidate(pageColorBrowseChaptersProvider),
                        ),
                      )
                    else if (catalog.requireValue.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyView(
                          icon: AppIcons.image,
                          message: '暂无可浏览的漫画页',
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: gutter),
                        sliver: PageColorBrowseGallery(
                          chapters: catalog.requireValue,
                          verifyingCatalog:
                              catalog.isLoading && _verifyBrowseCatalog,
                          onOpen: _openHit,
                          onImageColorSelected: _selectImageColor,
                        ),
                      )
                  else if (visible.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      sliver: PageColorGallery(
                        hits: visible,
                        onOpen: _openHit,
                        onImageColorSelected: _selectImageColor,
                      ),
                    ),
                  if (color != null && visible.isEmpty && !failed && !loading)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: const EmptyView(
                        icon: AppIcons.image,
                        message: '已索引的页面中没有匹配结果',
                      ),
                    )
                  else if (failed)
                    SliverToBoxAdapter(
                      child: ErrorView(
                        message: '搜页失败',
                        onRetry: () => _invalidateResults(firstPage: false),
                      ),
                    )
                  else if (color != null && loading)
                    if (visible.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: LoadingView(message: '正在按颜色查找漫画页'),
                      )
                    else
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Center(
                            child: UiLoading(
                              size: UiLoadingSize.small,
                              semanticsLabel: '正在加载更多漫画页',
                            ),
                          ),
                        ),
                      )
                  else if (mobile && _newResults)
                    SliverToBoxAdapter(
                      child: Center(
                        child: UiButton.ghost(
                          onPressed: _invalidateResults,
                          child: const Text('刷新结果'),
                        ),
                      ),
                    ),
                  if (color != null && hasMore && !_newResults && !loading)
                    SliverAutoAppend(
                      prefetch: true,
                      key: ValueKey((color, pages)),
                      onVisible: () {
                        if (_filter == color &&
                            !_newResults &&
                            _pages == pages) {
                          setState(() => _pages++);
                        }
                      },
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return PersistentThumbnailResizeRegion(
      storageKey: LibraryStorageKeys.pageColorThumbnailScale,
      child: page,
    );
  }
}
