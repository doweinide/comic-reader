import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/router/reader_search_cover.dart';
import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/loading_view.dart';
import '../../../../shared/widgets/sliver_auto_append.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../../domain/entities/page_color_index.dart';
import '../providers/page_color_display.dart';
import '../providers/page_ocr_provider.dart';
import 'page_color_gallery.dart';

class PageOcrResultsSliver extends ConsumerStatefulWidget {
  const PageOcrResultsSliver({
    super.key,
    required this.query,
    required this.onOpenDialogue,
    this.thumbnailScaleKey = LibraryStorageKeys.pageColorThumbnailScale,
    this.firstResultFocusNode,
    this.layoutPreference = PageLayoutPreference.search,
    this.comicId,
    this.emptyMessage = '已识别的页面中没有匹配的台词',
    this.fillInitialLoading = false,
    this.deferQuery = false,
  });

  final String query;
  final OpenPageSearchHit<PageOcrHit> onOpenDialogue;
  final String thumbnailScaleKey;
  final FocusNode? firstResultFocusNode;
  final PageLayoutPreference layoutPreference;
  final int? comicId;
  final String emptyMessage;

  final bool fillInitialLoading;

  /// Keep the initial loading view mounted until the gallery entrance finishes.
  final bool deferQuery;

  @override
  ConsumerState<PageOcrResultsSliver> createState() =>
      _PageOcrResultsSliverState();
}

class _PageOcrResultsSliverState extends ConsumerState<PageOcrResultsSliver> {
  int _dialoguePages = 1;

  @override
  void didUpdateWidget(PageOcrResultsSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query ||
        widget.comicId != oldWidget.comicId) {
      _dialoguePages = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.deferQuery) return _initialLoading(context);
    final query = widget.query;
    final comicId = widget.comicId;
    final requestedPages = _dialoguePages;
    final pattern = pageOcrMatchPattern(query);
    final seenPages = <(int, int), PageOcrHit>{};
    var hasMore = false;
    Widget? status;
    for (var index = 0; index < requestedPages; index++) {
      final offset = index * pageOcrSearchPageSize;
      final provider = comicId == null
          ? pageOcrSearchProvider((query: query, offset: offset))
          : pageOcrBookSearchProvider((
              comicId: comicId,
              query: query,
              offset: offset,
            ));
      final page = ref.watch(provider);
      final rows = page.valueOrNull;
      if (page.hasError || rows == null) {
        if (!page.hasError && index == 0) return _initialLoading(context);
        status = page.hasError
            ? UiButton.ghost(
                onPressed: () => ref.invalidate(provider),
                child: const Text('台词搜索失败，重试'),
              )
            : const UiLoading(
                size: UiLoadingSize.small,
                semanticsLabel: '正在加载更多台词',
              );
        break;
      }
      for (final hit in rows.take(pageOcrSearchPageSize)) {
        seenPages.putIfAbsent((hit.chapterId, hit.page), () => hit);
      }
      hasMore = rows.length > pageOcrSearchPageSize;
      if (!hasMore) break;
    }
    if (status == null && seenPages.isEmpty) {
      status = Text(widget.emptyMessage);
    }
    return SliverMainAxisGroup(
      slivers: [
        if (seenPages.isNotEmpty)
          PageColorGallery(
            key: ValueKey((query, comicId)),
            thumbnailScaleKey: widget.thumbnailScaleKey,
            layoutPreference: widget.layoutPreference,
            hits: [
              for (final hit in seenPages.values)
                PageColorHit(
                  comicId: hit.comicId,
                  chapterId: hit.chapterId,
                  page: hit.page,
                  comicTitle: hit.comicTitle,
                  chapterTitle: hit.chapterTitle,
                  path: hit.path,
                  revision: hit.revision,
                  textSnippet: hit.snippet,
                ),
            ],
            textMatch: pattern,
            showDialogueComicTitle: comicId == null,
            firstResultFocusNode: widget.firstResultFocusNode,
            onOpen: (hit, capture) => widget.onOpenDialogue(
              seenPages[(hit.chapterId, hit.page)]!,
              capture,
            ),
          ),
        if (status != null) _status(context, status),
        if (status == null && hasMore)
          SliverAutoAppend(
            prefetch: true,
            key: ValueKey((query, comicId, requestedPages)),
            onVisible: () {
              if (!mounted ||
                  query != widget.query ||
                  comicId != widget.comicId ||
                  requestedPages != _dialoguePages) {
                return;
              }
              setState(() => _dialoguePages++);
            },
          ),
      ],
    );
  }

  Widget _initialLoading(BuildContext context) => widget.fillInitialLoading
      ? const SliverFillRemaining(
          hasScrollBody: false,
          child: LoadingView(message: '正在搜索台词'),
        )
      : _status(
          context,
          const UiLoading(size: UiLoadingSize.small, semanticsLabel: '正在搜索台词'),
        );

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
