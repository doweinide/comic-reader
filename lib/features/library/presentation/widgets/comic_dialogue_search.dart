import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/reader_navigation.dart';
import '../../../../app/router/reader_search_cover.dart';
import '../../../../app/router/route_names.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/thumbnail_resize_region.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../providers/page_color_display.dart';
import '../providers/page_ocr_provider.dart';
import 'gallery_display_controls.dart';
import 'page_color_gallery.dart';
import 'page_ocr_results_sliver.dart';

typedef _DialogueSelection = ({PageOcrHit hit, ReaderSearchCover? cover});

Future<void> showComicDialogueSearch(BuildContext context, int comicId) async {
  final selection = await showUiDialog<_DialogueSelection>(
    context: context,
    useRootNavigator: true,
    builder: (_) => _ComicDialogueSearch(comicId: comicId),
  );
  if (selection == null) return;
  final (:hit, :cover) = selection;
  if (!context.mounted || ModalRoute.isCurrentOf(context) != true) {
    cover?.dispose();
    return;
  }
  await openReaderFromSearch(
    GoRouter.of(context),
    comicId,
    location: AppRoutes.readerLocation(
      chapterId: hit.chapterId,
      page: hit.page,
    ),
    cover: cover,
  );
}

class _ComicDialogueSearch extends ConsumerStatefulWidget {
  const _ComicDialogueSearch({required this.comicId});
  final int comicId;

  @override
  ConsumerState<_ComicDialogueSearch> createState() =>
      _ComicDialogueSearchState();
}

class _ComicDialogueSearchState extends ConsumerState<_ComicDialogueSearch> {
  String _query = '';
  bool _opening = false;

  Future<void> _select(PageOcrHit hit, ReaderSearchCoverCapture capture) async {
    if (_opening || hit.comicId != widget.comicId) return;
    _opening = true;
    final query = _query;
    bool active() => _query == query && ModalRoute.isCurrentOf(context) == true;
    try {
      final current = await ref.read(pageOcrHitCurrentProvider)(hit);
      if (!mounted || !active()) return;
      if (current) {
        Navigator.of(
          context,
        ).pop<_DialogueSelection>((hit: hit, cover: capture()));
      } else {
        ref.invalidate(pageOcrBookSearchProvider);
        AppToast.error(context, '此页已移除或内容已变更');
      }
    } catch (_) {
      if (mounted && active()) AppToast.error(context, '无法打开原页，请重试');
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final coverage = ref
        .watch(pageOcrBookCoverageProvider(widget.comicId))
        .valueOrNull;
    const noRecords = '本书尚无文字识别记录';
    final hasNoRecords = coverage?.hasSavedPages == false;
    return Material(
      type: MaterialType.transparency,
      child: UiDialog.custom(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 440),
        child: PersistentThumbnailResizeRegion(
          storageKey: LibraryStorageKeys.pageColorThumbnailScale,
          enabled: _query.isNotEmpty,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GallerySearchToolbar(
                inline: true,
                gutter: 0,
                hint: '搜索本书台词',
                searchKey: const ValueKey('comic-dialogue-search-field'),
                autofocus: true,
                control: FTextFieldControl.managed(
                  onChange: (value) {
                    final query = normalizePageOcrText(value.text);
                    if (_query != query) setState(() => _query = query);
                  },
                ),
                actions: [
                  const PageColorDisplayControls(
                    compact: true,
                    layoutPreference: PageLayoutPreference.search,
                    keyPrefix: 'page-ocr',
                    triggerSize: UiControlSize.prominent,
                  ),
                  Tooltip(
                    message: '关闭',
                    child: UiIconButton.ghost(
                      icon: const Icon(AppIcons.close, semanticLabel: '关闭'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
              if (_query.isEmpty && coverage != null)
                Text(
                  hasNoRecords
                      ? noRecords
                      : '本版已处理 ${coverage.indexedPages} / ${coverage.totalPages} 页',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (_query.isNotEmpty)
                Flexible(
                  child: CustomScrollView(
                    scrollCacheExtent: thumbnailGalleryCacheExtent,
                    key: ValueKey(_query),
                    shrinkWrap: true,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      PageOcrResultsSliver(
                        query: _query,
                        comicId: widget.comicId,
                        emptyMessage: hasNoRecords
                            ? noRecords
                            : '本书已识别的页面中没有匹配的台词',
                        onOpenDialogue: _select,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
