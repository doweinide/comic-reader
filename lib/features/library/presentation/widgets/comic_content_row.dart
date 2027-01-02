import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/reader_navigation.dart';
import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_heart_icon.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../files/domain/utils/path_display_utils.dart';
import '../../domain/entities/comic_list_item.dart';
import '../providers/library_providers.dart';
import 'add_to_collection_dialog.dart';
import 'comic_cover.dart';
import 'comic_favorite_action.dart';
import 'comic_reading_progress_bar.dart';

/// 列表模式共享的列头。列宽随内容区宽度变化，与漫画行一致。
class ComicContentListHeader extends StatelessWidget {
  const ComicContentListHeader({super.key});

  static const height = 32.0;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w400,
    );
    return LayoutBuilder(
      builder: (context, constraints) => Container(
        height: height,
        padding: _ComicMetadata.insets(constraints.maxWidth),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: Theme.of(context).dividerColor,
              width: .5,
            ),
          ),
        ),
        child: DefaultTextStyle.merge(
          style: style,
          child: Row(
            children: [
              const SizedBox(
                width: AppContentRow.ordinalWidth,
                child: Center(child: Text('#')),
              ),
              const SizedBox(width: AppContentRow.columnGap),
              const Expanded(child: Text('漫画')),
              _ComicMetadata(width: constraints.maxWidth),
            ],
          ),
        ),
      ),
    );
  }
}

/// 行身打开详情；首列可直接开始或继续阅读。操作和元数据占用独立列。
class ComicContentRow extends ConsumerWidget {
  const ComicContentRow({
    super.key,
    required this.item,
    required this.index,
    this.onOpen,
    this.focusNode,
    this.onRead,
    this.subtitle,
    this.showActions = true,
    this.showProgress = true,
    this.titleMaxLines = 1,
    this.titleSpan,
    this.thumbnailScale = 1,
  });

  final ComicListItem item;
  final FocusNode? focusNode;
  final int index;
  final int titleMaxLines;
  final TextSpan? titleSpan;
  final VoidCallback? onOpen, onRead;
  final String? subtitle;
  final bool showActions;
  final bool showProgress;
  final double thumbnailScale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comic = item.comic;
    final open = onOpen ?? () => openComicDetail(context, comic.id);
    final read = onRead ?? () => openComicReader(context, comic.id);
    void addToCollection() => showAddToCollectionDialog(context, ref, comic.id);
    final readLabel = item.hasRead ? '继续阅读' : '开始阅读';
    final source = PathDisplayUtils.displayPath(comic.sourcePath);
    final sourceSegments = source
        .replaceAll('\\', '/')
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
    final sourceFolder = sourceSegments.length > 1
        ? sourceSegments[sourceSegments.length - 2]
        : source;
    final author = comic.author?.trim();
    final missing = ref.watch(
      missingComicSourcesProvider.select(
        (sources) => sources.valueOrNull?.contains(comic.id) ?? false,
      ),
    );
    final status = item.hasRead ? '在读' : '未读';
    final colors = Theme.of(context).colorScheme;
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final wide = _ComicMetadata.hasColumns(constraints.maxWidth);
        final showSource =
            subtitle == null && wide && (author == null || author.isEmpty);
        final caption =
            subtitle ??
            (wide
                ? (showSource ? sourceFolder : author!)
                : [
                    if (author?.isNotEmpty == true) author,
                    '${item.chapterCount} 章',
                    status,
                  ].join(' · '));
        final captionText = Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
        );
        return AppContentRow(
          focusNode: focusNode,
          ordinal: index + 1,
          primaryActionIcon: showActions ? AppIcons.play : AppIcons.bookOpen,
          primaryActionLabel: showActions ? readLabel : '打开详情',
          onPrimaryAction: showActions ? read : open,
          borderRadius: BorderRadius.circular(7),
          contentPadding: _ComicMetadata.insets(
            constraints.maxWidth,
            vertical: 6,
          ),
          leadingThumbnailScale: thumbnailScale,
          leading: ComicCover(
            comicId: comic.id,
            coverPath: comic.coverPath,
            borderRadius: BorderRadius.circular(5),
            showMissingSourceBadge: false,
          ),
          title: Row(
            children: [
              if (missing) ...[
                const Tooltip(
                  message: '漫画来源缺失',
                  child: Icon(
                    AppIcons.imageOff,
                    size: 13,
                    semanticLabel: '漫画来源缺失',
                  ),
                ),
                const SizedBox(width: 4),
              ],
              if (comic.isPrivate) ...[
                const Icon(AppIcons.lock, size: 12, semanticLabel: '隐私漫画'),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text.rich(
                  titleSpan ?? TextSpan(text: comic.displayTitle),
                  maxLines: titleMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showSource)
                Tooltip(
                  message: source,
                  triggerMode: TooltipTriggerMode.manual,
                  waitDuration: const Duration(milliseconds: 900),
                  child: captionText,
                )
              else
                captionText,
              if (showProgress) ...[
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 136),
                  child: ComicReadingProgressBar(item: item),
                ),
              ],
            ],
          ),
          hoverActions: showActions && wide
              ? Tooltip(
                  message: '加入收藏夹',
                  child: UiIconButton.ghost(
                    width: 32,
                    height: 32,
                    padding: EdgeInsets.zero,
                    onPressed: addToCollection,
                    icon: const Icon(AppIcons.folderPlus, size: 16),
                  ),
                )
              : null,
          trailing: _ComicMetadata(
            width: constraints.maxWidth,
            item: item,
            favorite: showActions
                ? Tooltip(
                    message: comic.favorite ? '取消收藏' : '收藏',
                    child: UiIconButton.ghost(
                      padding: EdgeInsets.zero,
                      onPressed: () => toggleComicFavorite(context, ref, comic),
                      icon: AppHeartIcon(
                        filled: comic.favorite,
                        size: 17,
                        color: comic.favorite
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  )
                : null,
          ),
          onTap: open,
        );
      },
    );
    return showActions
        ? ComicContextMenuArea(
            comicId: comic.id,
            onAddToCollection: addToCollection,
            child: content,
          )
        : content;
  }
}

class _ComicMetadata extends StatelessWidget {
  const _ComicMetadata({required this.width, this.item, this.favorite});

  final double width;
  final ComicListItem? item;
  final Widget? favorite;

  static bool hasColumns(double width) => width >= 590;

  // 窄列表两端各留一个触控按钮的位置，序号和收藏图标分别居中。
  static EdgeInsetsGeometry insets(double width, {double vertical = 0}) {
    if (hasColumns(width)) {
      return EdgeInsets.symmetric(
        horizontal: AppContentRow.horizontalInset,
        vertical: vertical,
      );
    }
    return EdgeInsetsDirectional.fromSTEB(
      (UiControlSize.prominent.extent - AppContentRow.ordinalWidth) / 2,
      vertical,
      (UiControlSize.prominent.extent - UiControlSize.regular.extent) / 2,
      vertical,
    );
  }

  @override
  Widget build(BuildContext context) {
    final book = item;
    final columns = hasColumns(width);
    final date = book?.comic.lastReadAt?.toLocal();
    Widget cell(String label) => Expanded(
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return DefaultTextStyle.merge(
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 11,
      ),
      child: SizedBox(
        width: columns ? width * .44 : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (columns) ...[
              cell(book == null ? '章节' : '${book.chapterCount} 章'),
              cell(
                book == null
                    ? '阅读状态'
                    : book.hasRead
                    ? '在读'
                    : '未读',
              ),
            ],
            if (book == null || favorite != null)
              SizedBox(width: UiControlSize.regular.extent, child: favorite),
            if (width >= 780)
              SizedBox(
                width: 88,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    book == null
                        ? '最近阅读'
                        : date == null
                        ? '—'
                        : '${date.year}.${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
