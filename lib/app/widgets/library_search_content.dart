import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/library/data/local/keys/library_storage_keys.dart';
import '../../features/library/domain/entities/comic_list_item.dart';
import '../../features/library/presentation/providers/library_providers.dart';
import '../../features/library/presentation/providers/library_settings.dart';
import '../../features/library/presentation/providers/page_color_display.dart';
import '../../features/library/presentation/providers/page_ocr_provider.dart';
import '../../features/library/presentation/widgets/comic_browse_sliver.dart';
import '../../features/library/presentation/widgets/comic_content_row.dart';
import '../../features/library/presentation/widgets/comic_grid_card.dart';
import '../../features/library/presentation/widgets/page_color_gallery.dart';
import '../../features/library/presentation/widgets/page_ocr_results_sliver.dart';
import '../../shared/providers/thumbnail_layout_provider.dart';
import '../../shared/providers/thumbnail_scale_provider.dart';
import '../../shared/shortcuts/app_shortcuts.dart';
import '../../shared/widgets/app_content_row.dart';
import '../../shared/widgets/app_icons.dart';
import '../../shared/widgets/app_tag.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/app_ui.dart';
import '../../shared/widgets/search_match_span.dart';
import '../../shared/widgets/sliver_auto_append.dart';
import '../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../shared/widgets/thumbnail_layout_control.dart';
import '../../shared/widgets/thumbnail_size_control.dart';
import '../router/reader_search_cover.dart';

final _publicSearchProvider = StreamProvider.autoDispose
    .family<List<ComicListItem>, ({String query, int limit})>(
      (ref, request) => ref
          .watch(comicRepositoryProvider)
          .watchPublicSearch(request.query, resultLimit: request.limit + 1),
    );

/// 手机搜索页与桌面浮层共用的历史、书名和台词结果。
class LibrarySearchContent extends ConsumerStatefulWidget {
  const LibrarySearchContent({
    super.key,
    required this.query,
    required this.onQuerySelected,
    required this.onOpenComic,
    required this.onOpenDialogue,
    this.popoverGroupId,
    this.onOnline,
  });

  final String query;
  final ValueChanged<String> onQuerySelected;
  final ValueChanged<int> onOpenComic;
  final OpenPageSearchHit<PageOcrHit> onOpenDialogue;
  final Object? popoverGroupId;
  final VoidCallback? onOnline;

  @override
  ConsumerState<LibrarySearchContent> createState() =>
      LibrarySearchContentState();
}

class LibrarySearchContentState extends ConsumerState<LibrarySearchContent> {
  static const _initialBookLimit = 5;
  static const _bookBatchSize = 15;

  // Grow the database window geometrically so deep scrolling doesn't remap
  // the entire live prefix for every small group revealed in the viewport.
  static int _queryLimitFor(int visibleLimit) {
    if (visibleLimit <= _initialBookLimit) return _initialBookLimit;
    var limit = _initialBookLimit + _bookBatchSize;
    while (limit < visibleLimit) {
      limit *= 2;
    }
    return limit;
  }

  final _firstHistory = FocusNode(debugLabel: '首个搜索历史');
  final _firstBook = FocusNode(debugLabel: '首个漫画书名');
  final _firstDialogue = FocusNode(debugLabel: '首个台词命中');
  final _scroll = ScrollController();
  int _bookLimit = _initialBookLimit;
  bool get _inPanel => widget.popoverGroupId != null;

  void focusFirstResult() {
    void requestFocus() {
      if (!mounted) return;
      for (final node in [_firstHistory, _firstBook, _firstDialogue]) {
        if (node.context?.mounted == true && node.parent != null) {
          node.requestFocus();
          return;
        }
      }
    }

    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) => requestFocus());
    } else {
      requestFocus();
    }
  }

  @override
  void didUpdateWidget(LibrarySearchContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query.trim() != widget.query.trim()) {
      _bookLimit = _initialBookLimit;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _firstHistory.dispose();
    _firstBook.dispose();
    _firstDialogue.dispose();
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _handleArrow(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final settings = AppShortcutScope.of(context);
    final platform = Theme.of(context).platform;
    const directions = {
      AppShortcut.searchMoveDown: TraversalDirection.down,
      AppShortcut.searchMoveUp: TraversalDirection.up,
      AppShortcut.searchMoveLeft: TraversalDirection.left,
      AppShortcut.searchMoveRight: TraversalDirection.right,
    };
    for (final entry in directions.entries) {
      if (settings.matchesKey(entry.key, event, platform)) {
        FocusManager.instance.primaryFocus?.focusInDirection(entry.value);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final query = widget.query.trim();
    final history = query.isEmpty
        ? ref.watch(searchHistoryProvider)
        : const <String>[];
    final bookLimit = _bookLimit;
    final provider = _publicSearchProvider((
      query: query,
      limit: _queryLimitFor(bookLimit),
    ));
    final matches = ref.watch(provider);
    // Keep the previous live prefix in place until the larger query emits.
    final expanding = bookLimit > _initialBookLimit && !matches.hasValue;
    final displayLimit = expanding ? bookLimit - _bookBatchSize : bookLimit;
    final displayed = expanding
        ? ref.watch(
            _publicSearchProvider((
              query: query,
              limit: _queryLimitFor(displayLimit),
            )),
          )
        : matches;
    final books = displayed.valueOrNull ?? const <ComicListItem>[];
    final visibleBooks = query.isEmpty
        ? books.length
        : books.length.clamp(0, displayLimit);
    final layout = ref.watch(
      thumbnailLayoutProvider(LibraryStorageKeys.searchBookView),
    );
    final view = layout == LibraryViewMode.grid.name
        ? LibraryViewMode.grid
        : LibraryViewMode.list;
    final thumbnailScale = ref.watch(
      thumbnailScaleProvider(LibraryStorageKeys.searchBookThumbnailScale),
    );
    final fitWidth = ref.watch(
      thumbnailFitWidthProvider(LibraryStorageKeys.searchBookThumbnailScale),
    );
    final colors = context.theme.colors;
    final caption = context.theme.typography.body.sm.copyWith(
      color: _inPanel ? colors.foreground : colors.mutedForeground,
      fontSize: _inPanel ? 15 : null,
      fontWeight: FontWeight.w600,
    );
    final bookMatch = query.isEmpty
        ? null
        : RegExp(RegExp.escape(query), caseSensitive: false, unicode: true);
    final normalized = normalizePageOcrText(query);
    final results = FocusTraversalGroup(
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: _handleArrow,
        child: Padding(
          padding: _inPanel
              ? const EdgeInsets.fromLTRB(8, 6, 8, 0)
              : const EdgeInsets.all(6),
          child: CustomScrollView(
            scrollCacheExtent: thumbnailGalleryCacheExtent,
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            shrinkWrap: true,
            slivers: [
              if (widget.onOnline != null && query.isNotEmpty)
                SliverToBoxAdapter(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: UiButton.ghost(
                      size: UiControlSize.compact,
                      leading: const Icon(AppIcons.cloud),
                      onPressed: widget.onOnline,
                      child: const Text('去在线漫画搜索'),
                    ),
                  ),
                ),
              if (history.isNotEmpty)
                SliverToBoxAdapter(
                  child: _SearchHistory(
                    history: history,
                    heading: _sectionTitle('搜索历史', caption, AppIcons.history),
                    inPanel: _inPanel,
                    focusNode: _firstHistory,
                    onSelected: widget.onQuerySelected,
                  ),
                ),
              if (_inPanel && history.isNotEmpty && books.isNotEmpty)
                _divider(),
              if (query.isNotEmpty || books.isNotEmpty)
                _heading(
                  query.isEmpty ? '最近加入' : '漫画书名',
                  caption,
                  AppIcons.library,
                  trailing: books.isEmpty ? null : _bookDisplayControl(view),
                ),
              if (books.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                    horizontal: _inPanel && view == LibraryViewMode.grid
                        ? AppContentRow.horizontalInset
                        : 0,
                  ),
                  sliver: ComicBrowseSliver(
                    items: visibleBooks == books.length
                        ? books
                        : books.sublist(0, visibleBooks),
                    view: view,
                    thumbnailScale: thumbnailScale,
                    fitWidth: fitWidth,
                    itemBuilder: (item, index) {
                      final title = item.comic.displayTitle;
                      final span = bookMatch == null
                          ? null
                          : searchMatchSpan(
                              context,
                              title,
                              bookMatch
                                  .allMatches(title)
                                  .map(
                                    (match) =>
                                        (start: match.start, end: match.end),
                                  ),
                            );
                      final focus = index == 0 ? _firstBook : null;
                      void open() => widget.onOpenComic(item.comic.id);

                      return Tooltip(
                        richMessage: span ?? TextSpan(text: title),
                        triggerMode: TooltipTriggerMode.manual,
                        waitDuration: const Duration(milliseconds: 500),
                        constraints: const BoxConstraints(maxWidth: 360),
                        decoration: BoxDecoration(
                          color: colors.card,
                          border: Border.all(color: colors.border),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        textStyle: context.theme.typography.body.sm,
                        excludeFromSemantics: true,
                        ignorePointer: true,
                        child: view == LibraryViewMode.grid
                            ? ComicGridCard(
                                item: item,
                                showActions: false,
                                showProgress: !_inPanel || item.hasRead,
                                titleMaxLines: 2,
                                titleSpan: span,
                                focusNode: focus,
                                onOpen: open,
                              )
                            : ComicContentRow(
                                item: item,
                                index: index,
                                showActions: false,
                                showProgress: !_inPanel || item.hasRead,
                                thumbnailScale: thumbnailScale,
                                titleMaxLines: 2,
                                titleSpan: span,
                                focusNode: focus,
                                onOpen: open,
                              ),
                      );
                    },
                  ),
                )
              else
                _status(
                  context,
                  matches.when(
                    data: (_) => Text(query.isEmpty ? '书架里还没有公开漫画' : '没有匹配的漫画'),
                    loading: () => const UiLoading(size: UiLoadingSize.small),
                    error: (_, _) => UiButton.ghost(
                      onPressed: () => ref.invalidate(provider),
                      child: const Text('书名搜索失败，重试'),
                    ),
                  ),
                ),
              if (expanding && matches.hasError && books.isNotEmpty)
                _status(
                  context,
                  UiButton.ghost(
                    onPressed: () => ref.invalidate(provider),
                    child: const Text('书名搜索失败，重试'),
                  ),
                ),
              if (!expanding && visibleBooks < books.length)
                SliverAutoAppend(
                  key: ValueKey((query, bookLimit)),
                  onVisible: () {
                    if (mounted &&
                        widget.query.trim() == query &&
                        _bookLimit == bookLimit) {
                      setState(() => _bookLimit += _bookBatchSize);
                    }
                  },
                ),
              if (normalized.isNotEmpty) ...[
                _divider(),
                _heading(
                  '台词',
                  caption,
                  AppIcons.pageText,
                  trailing: PageColorDisplayControls(
                    compact: true,
                    layoutPreference: PageLayoutPreference.search,
                    keyPrefix: 'page-ocr',
                    thumbnailScaleKey:
                        LibraryStorageKeys.searchBookThumbnailScale,
                    groupId: widget.popoverGroupId,
                  ),
                ),
                PageOcrResultsSliver(
                  query: normalized,
                  onOpenDialogue: widget.onOpenDialogue,
                  firstResultFocusNode: _firstDialogue,
                  thumbnailScaleKey:
                      LibraryStorageKeys.searchBookThumbnailScale,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Actions(
      // The configured keys drive result traversal before the app's default
      // arrow action. Other shortcuts higher in the focus tree still run.
      actions: {DirectionalFocusIntent: DoNothingAction()},
      child: results,
    );
  }

  Widget _bookDisplayControl(LibraryViewMode current) {
    Future<void> save(LibraryViewMode view) async {
      try {
        await ref
            .read(
              thumbnailLayoutProvider(
                LibraryStorageKeys.searchBookView,
              ).notifier,
            )
            .save(view.name);
      } catch (_) {
        if (mounted) AppToast.error(context, '未能保存缩略图布局');
      }
    }

    return ThumbnailLayoutControl(
      keyPrefix: 'search-book',
      hoverPreviewStorageKey: LibraryStorageKeys.searchBookThumbnailScale,
      fitWidthStorageKey: current == LibraryViewMode.grid
          ? LibraryStorageKeys.searchBookThumbnailScale
          : null,
      groupId: widget.popoverGroupId,
      thumbnailSize: const PersistentThumbnailSizeControl(
        storageKey: LibraryStorageKeys.searchBookThumbnailScale,
      ),
      layouts: [
        for (final (view, label, icon) in const [
          (LibraryViewMode.grid, '封面网格', AppIcons.grid),
          (LibraryViewMode.list, '列表', AppIcons.list),
        ])
          (
            id: view.name,
            label: label,
            icon: icon,
            selected: view == current,
            onPressed: () => save(view),
          ),
      ],
    );
  }

  SliverToBoxAdapter _divider() {
    if (!_inPanel) return const SliverToBoxAdapter(child: Divider(height: 1));
    final colors = context.theme.colors;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppContentRow.horizontalInset,
          14,
          AppContentRow.horizontalInset,
          0,
        ),
        child: Divider(
          height: 1,
          thickness: 1,
          color: colors.foreground.withValues(
            alpha: colors.brightness == Brightness.dark ? .10 : .075,
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, TextStyle style, IconData icon) {
    final text = Text(title, style: style);
    return Semantics(
      header: true,
      child: _inPanel
          ? Row(
              spacing: 8,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: context.theme.colors.mutedForeground,
                ),
                Flexible(child: text),
              ],
            )
          : text,
    );
  }

  SliverToBoxAdapter _heading(
    String title,
    TextStyle style,
    IconData icon, {
    Widget? trailing,
  }) {
    final heading = _sectionTitle(title, style, icon);
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppContentRow.horizontalInset,
          _inPanel ? 10 : 9,
          AppContentRow.horizontalInset,
          _inPanel ? 8 : 5,
        ),
        child: trailing == null
            ? heading
            : Row(
                children: [
                  Expanded(child: heading),
                  trailing,
                ],
              ),
      ),
    );
  }

  SliverToBoxAdapter _status(BuildContext context, Widget child) =>
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppContentRow.horizontalInset,
            4,
            AppContentRow.horizontalInset,
            9,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: DefaultTextStyle(
              style: context.theme.typography.body.sm.copyWith(
                color: context.theme.colors.mutedForeground,
              ),
              child: child,
            ),
          ),
        ),
      );
}

class _SearchHistory extends ConsumerWidget {
  const _SearchHistory({
    required this.history,
    required this.heading,
    required this.inPanel,
    required this.focusNode,
    required this.onSelected,
  });

  final List<String> history;
  final Widget heading;
  final bool inPanel;
  final FocusNode focusNode;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(librarySettingsProvider.notifier);
    final colors = context.theme.colors;
    final hoverDelete =
        inPanel &&
        !context.platformVariant.touch &&
        !context.accessibility.accessibleNavigation;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppContentRow.horizontalInset,
        inPanel ? 8 : 2,
        AppContentRow.horizontalInset,
        5,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: heading),
              FTooltip(
                tipBuilder: (_, _) => const Text('清空搜索历史'),
                child: UiIconButton.ghost(
                  foregroundColor: inPanel ? colors.mutedForeground : null,
                  icon: const Icon(
                    AppIcons.trash,
                    size: 16,
                    semanticLabel: '清空搜索历史',
                  ),
                  size: UiControlSize.compact,
                  onPressed: settings.clearSearchHistory,
                ),
              ),
            ],
          ),
          SizedBox(height: inPanel ? 8 : 5),
          Wrap(
            spacing: hoverDelete ? 6 : 8,
            runSpacing: inPanel ? 8 : 6,
            children: [
              for (final (index, term) in history.indexed)
                AppTag(
                  key: ValueKey(term),
                  revealDeleteOnHover: hoverDelete,
                  label: Text(
                    term,
                    style: inPanel
                        ? TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: colors.foreground.withValues(alpha: .84),
                          )
                        : null,
                  ),
                  borderRadius: const BorderRadius.all(Radius.circular(16)),
                  focusNode: index == 0 ? focusNode : null,
                  onPressed: () => onSelected(term),
                  onDeleted: () => settings.removeSearchHistory(term),
                  deleteLabel: '移除搜索历史 $term',
                ),
            ],
          ),
        ],
      ),
    );
  }
}
