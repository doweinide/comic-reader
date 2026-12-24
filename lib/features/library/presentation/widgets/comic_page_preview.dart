import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/reader_navigation.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/gallery_entry_transition.dart';
import '../../../../shared/widgets/page_thumbnail_image.dart';
import '../../domain/entities/chapter.dart';
import '../providers/bookmark_thumb_bytes.dart';
import 'comic_detail_heading.dart';
import 'gallery_image_card.dart';
import 'reader_cover_button.dart';

/// Single-volume mobile directory. Keep bookmarks within reach on first open.
class ComicPagePreview extends StatefulWidget {
  const ComicPagePreview({
    super.key,
    required this.chapter,
    required this.currentPage,
    required this.hasBookmarks,
  });

  final Chapter chapter;
  final int? currentPage;
  final bool hasBookmarks;

  @override
  State<ComicPagePreview> createState() => _ComicPagePreviewState();
}

class _ComicPagePreviewState extends State<ComicPagePreview> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final chapter = widget.chapter;
    final count = chapter.pageCount;
    final colors = Theme.of(context).colorScheme;
    final captionSize = MediaQuery.textScalerOf(context).scale(12);
    return GalleryEntryTransition(
      builder: (_, ready) => SliverLayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0;
          final width = constraints.crossAxisExtent;
          final columns = ((width + gap) / (66 + captionSize)).floor().clamp(
            2,
            6,
          );
          final previewCount = columns * (widget.hasBookmarks ? 1 : 2);
          final showAll = _expanded || count <= previewCount;
          final itemWidth = (width - gap * (columns - 1)) / columns;
          return SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ComicDetailHeading(
                    label: '页面预览',
                    count: count,
                    action: count <= previewCount
                        ? null
                        : UiButton.ghost(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            foregroundColor: colors.onSurfaceVariant,
                            trailing: Icon(
                              _expanded
                                  ? AppIcons.chevronUp
                                  : AppIcons.chevronDown,
                              size: 14,
                            ),
                            onPressed: () =>
                                setState(() => _expanded = !_expanded),
                            child: Text(
                              _expanded ? '收起' : '展开全部',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                  ),
                ),
              ),
              SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: gap,
                  mainAxisSpacing: 14,
                  mainAxisExtent: itemWidth * 1.4 + 6 + captionSize * 1.4,
                ),
                itemCount: showAll ? count : previewCount,
                itemBuilder: (context, page) {
                  final current = page == widget.currentPage;
                  return ReaderSearchSource(
                    thumbnail: !ready
                        ? const SizedBox.expand()
                        : Consumer(
                            builder: (_, ref, _) => PageThumbnailImage(
                              thumbnail: ref.watch(
                                bookmarkThumbBytesProvider((
                                  chapter.path,
                                  page,
                                  null,
                                )),
                              ),
                            ),
                          ),
                    builder: (capture, image) => GalleryImageCard(
                      image: image,
                      footer: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          page == 0 ? '从头阅读' : '第 ${page + 1} 页',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: current
                                ? colors.primary
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      onOpen: () => openReaderFromSearch(
                        GoRouter.of(context),
                        chapter.comicId,
                        location: (chapterId: chapter.id, page: page),
                        cover: capture(),
                      ),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
