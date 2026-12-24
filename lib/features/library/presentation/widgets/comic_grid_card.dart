import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/reader_navigation.dart';
import '../../../../shared/widgets/app_heart_icon.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/comic.dart';
import '../../domain/entities/comic_list_item.dart';
import '../providers/scan_controller.dart' show comicByIdProvider;
import 'add_to_collection_dialog.dart';
import 'comic_cover.dart';
import 'comic_favorite_action.dart';
import 'comic_reading_progress_bar.dart';
import 'reader_cover_button.dart';

/// 封面保留阅读和收藏操作，阅读状态与进度统一排在书名下。
class ComicGridCard extends ConsumerStatefulWidget {
  const ComicGridCard({
    super.key,
    required this.item,
    this.onOpen,
    this.focusNode,
    this.titleSpan,
    this.titleMaxLines = 1,
    this.showActions = true,
    this.showProgress = true,
  });

  final ComicListItem item;
  final VoidCallback? onOpen;
  final FocusNode? focusNode;
  final TextSpan? titleSpan;
  final int titleMaxLines;
  final bool showActions;
  final bool showProgress;

  @override
  ConsumerState<ComicGridCard> createState() => _ComicGridCardState();
}

class _ComicGridCardState extends ConsumerState<ComicGridCard> {
  final _coverTag = Object();
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = widget.item;
    final comic = item.comic;
    final showCoverActions =
        _hovered ||
        _focused ||
        context.platformVariant.touch ||
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final cover = ComicCover(comicId: comic.id, coverPath: comic.coverPath);

    final corners = BorderRadius.circular(11);
    final content = UiButton.ghost(
      width: double.infinity,
      height: 0,
      expands: true,
      padding: EdgeInsets.zero,
      hoverBackgroundColor: Colors.transparent,
      focusNode: widget.focusNode,
      onPressed: widget.onOpen ?? () => openComicDetail(context, comic.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: corners,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: corners,
                      border: Border.all(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: .07,
                        ),
                      ),
                    ),
                    child: widget.showActions
                        ? Hero(tag: _coverTag, child: cover)
                        : cover,
                  ),
                ),
                if (widget.showActions)
                  Center(
                    child: ReaderCoverButton(
                      visible: showCoverActions,
                      onPressed: () => openReaderFromCover(
                        context,
                        comic.id,
                        coverTag: _coverTag,
                      ),
                    ),
                  ),
                if (widget.showActions)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: _FavoriteBadgeButton(
                      comic: comic,
                      visible: showCoverActions,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text.rich(
            widget.titleSpan ?? TextSpan(text: comic.displayTitle),
            textAlign: TextAlign.start,
            maxLines: widget.titleMaxLines,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: MediaQuery.sizeOf(context).width < 540 ? 13 : 14,
              fontWeight: FontWeight.w500,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${item.chapterCount} 章 · ${item.hasRead ? '在读' : '未读'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.start,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11,
              height: 1.3,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          // Keep neighbouring covers aligned when only some have progress.
          Visibility(
            visible: widget.showProgress,
            maintainState: true,
            maintainAnimation: true,
            maintainSize: true,
            child: ComicReadingProgressBar(item: item),
          ),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: widget.showActions
            ? ComicContextMenuArea(
                comicId: comic.id,
                onAddToCollection: () =>
                    showAddToCollectionDialog(context, ref, comic.id),
                child: content,
              )
            : content,
      ),
    );
  }
}

/// 封面收藏按钮：未收藏空心爱心，已收藏实心爱心；
/// 未收藏时点击弹出分类选择（默认「喜欢」），已收藏时点击取消。
class _FavoriteBadgeButton extends ConsumerWidget {
  const _FavoriteBadgeButton({required this.comic, required this.visible});

  final Comic comic;
  final bool visible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // watch 单本漫画：收藏状态即时刷新，不依赖列表流重建
    final favorite = ref.watch(
      comicByIdProvider(
        comic.id,
      ).select((c) => c.value?.favorite ?? comic.favorite),
    );

    return IgnorePointer(
      ignoring: !visible && !favorite,
      child: AnimatedOpacity(
        opacity: visible || favorite ? 1 : 0,
        duration: const Duration(milliseconds: 160),
        child: FTooltip(
          tipBuilder: (_, _) => Text(favorite ? '取消收藏' : '收藏'),
          child: UiButton.ghost(
            width: UiControlSize.compact.extent,
            size: UiControlSize.compact,
            borderRadius: BorderRadius.circular(
              UiControlSize.compact.extent / 2,
            ),
            padding: EdgeInsets.zero,
            hoverBackgroundColor: theme.cardColor.withValues(alpha: .44),
            onPressed: favorite
                ? () => removeComicFavorite(context, ref, comic.id)
                : () => _favorite(context, ref),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: favorite
                    ? theme.cardColor
                    : Colors.black.withValues(alpha: .42),
              ),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: AppHeartIcon(
                  filled: favorite,
                  size: 16,
                  color: favorite ? theme.colorScheme.primary : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _favorite(BuildContext context, WidgetRef ref) async {
    final current = ref.read(comicByIdProvider(comic.id)).valueOrNull ?? comic;
    await toggleComicFavorite(context, ref, current);
  }
}
