import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/thumbnail_layout_provider.dart';
import '../../../../shared/providers/thumbnail_scale_provider.dart';
import '../../../../shared/utils/image_header_size.dart';
import '../../../../shared/widgets/app_artwork_button.dart';
import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/image_region_picker.dart';
import '../../../../shared/widgets/image_region_preview.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/thumbnail_hover_preview.dart';
import '../../../../shared/widgets/thumbnail_layout_control.dart';
import '../../../../shared/widgets/thumbnail_resize_region.dart';
import '../../../../shared/widgets/thumbnail_size_control.dart';
import '../../../library/domain/entities/bookmark.dart';
import '../../../library/presentation/providers/library_providers.dart';
import '../../../library/presentation/widgets/bookmark_editor.dart';
import '../../../library/presentation/widgets/bookmark_metadata.dart';
import '../../data/local/keys/reader_bookmark_display_keys.dart';
import '../../domain/entities/reader_config.dart';
import '../bars/reader_chrome.dart';
import '../providers/reader_controller.dart';
import '../reader_image_utils.dart';
import '../reader_viewport_position.dart';

final _choosingBookmarkCover = Expando<bool>();

Axis _coverAxis(BookmarkCoverCrop crop) =>
    crop.layout == BookmarkCoverLayout.horizontal
    ? Axis.horizontal
    : Axis.vertical;

Rect _coverRect(BookmarkCoverCrop crop) =>
    Rect.fromLTWH(crop.left, crop.top, crop.width, crop.height);

/// Open the physical page hit by a completed drag, retaining its reading anchor.
Future<void> openReaderBookmarkSelection(
  WidgetRef ref,
  BuildContext context, {
  required ImageRegionSelection selection,
  required int page,
  required ReaderViewportPosition? startViewport,
}) async {
  if (!context.mounted) return;
  final session = ref.read(readerControllerProvider);
  final comic = session.comic;
  final chapter = session.currentChapter;
  final first = selection.firstPage;
  final second = selection.secondPage;
  final count = session.pages.length;
  final rect = selection.rect;
  if (comic == null ||
      chapter == null ||
      session.loading ||
      session.isPreviewing ||
      first < 0 ||
      first >= count ||
      (second == null
          ? page != first
          : second < 0 ||
                second >= count ||
                second == first ||
                (page < first && page < second) ||
                (page > first && page > second)) ||
      !rect.isFinite ||
      rect.isEmpty ||
      rect != rect.intersect(const Rect.fromLTWH(0, 0, 1, 1))) {
    return;
  }
  await setReaderBookmarkWithUndo(
    context,
    ref,
    comicId: comic.id,
    chapterId: chapter.id,
    page: page,
    marked: true,
    dragSelection: (cover: selection, viewport: startViewport),
  );
}

/// New bookmarks are saved after choosing a cover. Undo uses the original page.
Future<void> setReaderBookmarkWithUndo(
  BuildContext context,
  WidgetRef ref, {
  required int comicId,
  required int chapterId,
  required int page,
  required bool marked,
  Bookmark? undoingAdd,
  Bookmark? selected,
  ({ImageRegionSelection cover, ReaderViewportPosition? viewport})?
  dragSelection,
}) async {
  if (!context.mounted) return;
  final controller = ref.read(readerControllerProvider.notifier);
  Bookmark? addition;
  Bookmark? previous;
  try {
    if (marked) {
      if (_choosingBookmarkCover[controller] == true) return;
      final session = ref.read(readerControllerProvider);
      final chapter = session.chapters
          .where((c) => c.id == chapterId && c.comicId == comicId)
          .firstOrNull;
      if (chapter == null ||
          page < 0 ||
          session.loading ||
          (session.comic != null && session.comic!.id != comicId)) {
        return;
      }
      final draft = controller.draftBookmarkAt(
        comicId: comicId,
        chapterId: chapterId,
        pageIndex: page,
        entryId: Bookmark.newEntryId(),
        viewport: dragSelection == null
            ? controller.currentViewportPosition
            : dragSelection.viewport,
      );
      final pageCount = session.currentChapter?.id == chapterId
          ? session.pages.length
          : chapter.pageCount;
      _choosingBookmarkCover[controller] = true;
      try {
        await showBookmarkEditor(
          context,
          bookmark: draft,
          initialSelection: dragSelection?.cover,
          creating: true,
          hasPrevious: page > 0,
          hasNext: page + 1 < pageCount,
          pageCount: pageCount > 0 ? pageCount : null,
          reverseHorizontal: session.config.direction == ReadingDirection.rtl,
          readPageSize: (page) {
            if (!context.mounted) throw StateError('阅读器已关闭');
            return ref.read(
              pageDimensionsProvider((chapter.path, page)).future,
            );
          },
          readPage: (sourcePage) {
            if (!context.mounted) throw StateError('阅读器已关闭');
            return ref.read(
              pageBytesProvider((chapter.path, sourcePage)).future,
            );
          },
          onSave: (bookmark) async {
            if (!context.mounted) return null;
            final current = ref.read(readerControllerProvider);
            if (current.comic?.id != session.comic?.id ||
                !current.chapters.any(
                  (c) => c.id == chapterId && c.path == chapter.path,
                )) {
              return '阅读位置已失效，请关闭后重新选择。';
            }
            await controller.setFavoritePageAt(
              comicId: comicId,
              chapterId: chapterId,
              pageIndex: page,
              favorite: true,
              restoreBookmark: bookmark,
            );
            addition = bookmark;
            return null;
          },
        );
        if (addition == null) return;
      } finally {
        _choosingBookmarkCover[controller] = null;
      }
    } else {
      previous = await _selectPageBookmark(
        context,
        ref,
        comicId: comicId,
        chapterId: chapterId,
        page: page,
        action: '移除',
        selected: undoingAdd ?? selected,
      );
      if (!context.mounted || previous == null) return;
      final cropEdited =
          previous.coverCrop != null &&
          previous.coverCrop != undoingAdd?.coverCrop;
      final tagEdited = previous.category != undoingAdd?.category;
      final noteEdited =
          previous.note?.isNotEmpty == true &&
          previous.note != undoingAdd?.note;
      final snapshotEdited =
          previous.snapshot != null &&
          !listEquals(previous.snapshot, undoingAdd?.snapshot);
      if (selected != null ||
          noteEdited ||
          snapshotEdited ||
          cropEdited ||
          tagEdited) {
        final verb = selected == null ? '移除' : '删除';
        final confirmed = await AppDialog.confirm(
          context,
          title: '$verb书签',
          content: '移除此书签会同时清除封面选区、注释、书签标签和页面快照。',
          confirmText: verb,
        );
        if (!confirmed || !context.mounted) return;
      }
      await controller.setFavoritePageAt(
        comicId: comicId,
        chapterId: chapterId,
        pageIndex: page,
        favorite: false,
        restoreBookmark: previous,
      );
    }
  } catch (error) {
    if (context.mounted) AppToast.error(context, '保存书签失败：$error');
    return;
  }
  if (!context.mounted) return;
  AppToast.show(
    context,
    marked ? '已添加第 ${page + 1} 页书签' : '已移除第 ${page + 1} 页书签',
    duration: const Duration(milliseconds: 2400),
    actionLabel: '撤销',
    onAction: () => unawaited(() async {
      if (marked) {
        await setReaderBookmarkWithUndo(
          context,
          ref,
          comicId: comicId,
          chapterId: chapterId,
          page: page,
          marked: false,
          undoingAdd: addition,
        );
        return;
      }
      try {
        await controller.setFavoritePageAt(
          comicId: comicId,
          chapterId: chapterId,
          pageIndex: page,
          favorite: !marked,
          restoreBookmark: previous,
        );
      } catch (error) {
        if (context.mounted) AppToast.error(context, '恢复书签失败：$error');
      }
    }()),
  );
}

/// A page action asks which record to use only when the page has siblings.
Future<Bookmark?> _selectPageBookmark(
  BuildContext context,
  WidgetRef ref, {
  required int comicId,
  required int chapterId,
  required int page,
  required String action,
  Bookmark? selected,
}) async {
  final session = ref.read(readerControllerProvider);
  final chapter = session.chapters
      .where((c) => c.id == chapterId && c.comicId == comicId)
      .firstOrNull;
  if (chapter == null) return null;
  final bookmarks = await ref
      .read(readerControllerProvider.notifier)
      .bookmarksAt(comicId, chapterId, page);
  if (!context.mounted || bookmarks.isEmpty) return null;
  if (selected != null) {
    return bookmarks.where((b) => b.identity == selected.identity).firstOrNull;
  }
  if (bookmarks.length == 1) return bookmarks.single;
  return showUiDialog<Bookmark>(
    context: context,
    builder: (dialog) => Material(
      type: MaterialType.transparency,
      child: UiDialog(
        title: Text('选择要$action的书签'),
        actions: [
          UiButton.outline(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
        ],
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(dialog).height * .55,
          ),
          child: Consumer(
            builder: (context, ref, _) {
              const scaleKey = ReaderBookmarkDisplayKeys.thumbnailScale;
              final scale = ref.watch(thumbnailScaleProvider(scaleKey));
              return PersistentThumbnailResizeRegion(
                storageKey: scaleKey,
                child: ListView.builder(
                  scrollCacheExtent: thumbnailGalleryCacheExtent,
                  shrinkWrap: true,
                  itemCount: bookmarks.length,
                  itemBuilder: (_, index) {
                    final bookmark = bookmarks[index];
                    return BookmarkRow(
                      key: ValueKey(bookmark.identity),
                      bookmark: bookmark,
                      title: chapter.title,
                      ordinal: index + 1,
                      primaryActionIcon: AppIcons.check,
                      chapterPath: chapter.path,
                      thumbnailScale: scale,
                      onJump: () => Navigator.pop(dialog, bookmark),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

Future<void> showReaderBookmarkEditor(
  BuildContext context,
  WidgetRef ref, {
  required int comicId,
  required int chapterId,
  required int page,
  Bookmark? selected,
}) async {
  final session = ref.read(readerControllerProvider);
  if (session.comic?.id != comicId || session.loading || page < 0) return;
  final chapter = session.chapters.where((c) => c.id == chapterId).firstOrNull;
  if (chapter == null) return;
  final Bookmark? bookmark;
  try {
    bookmark = await _selectPageBookmark(
      context,
      ref,
      comicId: comicId,
      chapterId: chapterId,
      page: page,
      action: '编辑',
      selected: selected,
    );
  } on StateError catch (error) {
    if (context.mounted) AppToast.error(context, error.message);
    return;
  }
  if (!context.mounted || bookmark == null) return;
  final pageCount = session.currentChapter?.id == chapterId
      ? session.pages.length
      : chapter.pageCount;
  await showBookmarkEditor(
    context,
    bookmark: bookmark,
    readPageSize: (page) {
      if (!context.mounted) throw StateError('阅读器已关闭');
      return ref.read(pageDimensionsProvider((chapter.path, page)).future);
    },
    readPage: (sourcePage) {
      if (!context.mounted) throw StateError('阅读器已关闭');
      return ref.read(pageBytesProvider((chapter.path, sourcePage)).future);
    },
    hasPrevious: page > 0,
    hasNext: page + 1 < pageCount,
    pageCount: pageCount > 0 ? pageCount : null,
    reverseHorizontal: session.config.direction == ReadingDirection.rtl,
  );
}

class ReaderBookmarksButton extends ConsumerWidget {
  const ReaderBookmarksButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Tooltip(
    message: '书签',
    child: ReaderControlButton(
      label: '书签',
      icon: const Icon(AppIcons.bookMarked, size: 17),
      onPressed: () {
        final session = ref.read(readerControllerProvider);
        if (session.comic == null ||
            session.currentChapter == null ||
            session.loading) {
          return;
        }
        showUiDialog<void>(
          context: context,
          builder: (_) => _ReaderBookmarksPanel(
            comicId: session.comic!.id,
            onDelete: (bookmark) => setReaderBookmarkWithUndo(
              context,
              ref,
              comicId: bookmark.comicId,
              chapterId: bookmark.chapterId,
              page: bookmark.page,
              marked: false,
              selected: bookmark,
            ),
            onAdd: (chapterId, page) => setReaderBookmarkWithUndo(
              context,
              ref,
              comicId: session.comic!.id,
              chapterId: chapterId,
              page: page,
              marked: true,
            ),
          ),
        );
      },
    ),
  );
}

class _ReaderBookmarksPanel extends ConsumerWidget {
  const _ReaderBookmarksPanel({
    required this.comicId,
    required this.onAdd,
    required this.onDelete,
  });
  final ValueChanged<Bookmark> onDelete;
  final int comicId;
  final void Function(int chapterId, int page) onAdd;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookmarks = ref.watch(comicBookmarksProvider(comicId));
    const layoutKey = ReaderBookmarkDisplayKeys.layout;
    const scaleKey = ReaderBookmarkDisplayKeys.thumbnailScale;
    final grid = ref.watch(thumbnailLayoutProvider(layoutKey)) == 'grid';
    final scale = ref.watch(thumbnailScaleProvider(scaleKey));
    final fitWidth = grid && ref.watch(thumbnailFitWidthProvider(scaleKey));
    final session = ref.watch(readerControllerProvider);
    final chapter = session.currentChapter;
    final canAdd =
        session.comic?.id == comicId &&
        chapter != null &&
        session.pageIndex >= 0 &&
        !session.loading &&
        !session.isPreviewing;
    final dialog = Material(
      type: MaterialType.transparency,
      child: UiDialog(
        title: Row(
          children: [
            const Expanded(child: Text('书签')),
            if (bookmarks.valueOrNull?.isNotEmpty == true)
              ThumbnailLayoutControl(
                keyPrefix: 'reader-bookmarks',
                hoverPreviewStorageKey: scaleKey,
                fitWidthStorageKey: grid ? scaleKey : null,
                layouts: storedThumbnailLayoutOptions(
                  context,
                  ref,
                  storageKey: layoutKey,
                  selected: grid
                      ? ThumbnailGalleryLayout.grid
                      : ThumbnailGalleryLayout.list,
                  modes: ThumbnailGalleryLayout.listAndGrid,
                ),
                thumbnailSize: const PersistentThumbnailSizeControl(
                  storageKey: scaleKey,
                ),
              ),
          ],
        ),
        constraints: const BoxConstraints(maxWidth: 640),
        actions: [
          UiButton.outline(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
        child: SizedBox(
          height: (MediaQuery.sizeOf(context).height * .55).clamp(180.0, 520.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (canAdd) ...[
                UiButton.secondary(
                  leading: const Icon(AppIcons.plus, size: 16),
                  onPressed: () => onAdd(chapter.id, session.pageIndex),
                  child: const Text('添加本页书签'),
                ),
                const SizedBox(height: 12),
              ],
              Expanded(
                child: bookmarks.when(
                  loading: () => const Center(child: UiLoading()),
                  error: (_, _) => Center(
                    child: UiButton.outline(
                      onPressed: () =>
                          ref.invalidate(comicBookmarksProvider(comicId)),
                      child: const Text('加载失败，重试'),
                    ),
                  ),
                  data: (items) => items.isEmpty
                      ? const Center(child: Text('暂无书签'))
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            const gap = 10.0;
                            final sizing = scaleThumbnailGrid(
                              width: constraints.maxWidth,
                              defaultTileWidth: 136,
                              gap: gap,
                              scale: scale,
                              fitWidth: fitWidth,
                            );
                            final columns = grid ? sizing.columns : 1;
                            final chapters = {
                              for (final chapter in session.chapters)
                                chapter.id: chapter,
                            };
                            Widget item(BuildContext context, int index) {
                              final bookmark = items[index];
                              final chapter = chapters[bookmark.chapterId];
                              final title = chapter?.title ?? '章节已失效';
                              final selected =
                                  bookmark.chapterId ==
                                      session.currentChapter?.id &&
                                  bookmark.page == session.pageIndex;
                              void jump() {
                                Navigator.pop(context);
                                unawaited(
                                  ref
                                      .read(readerControllerProvider.notifier)
                                      .navigateToBookmark(bookmark),
                                );
                              }

                              void edit() => showReaderBookmarkEditor(
                                context,
                                ref,
                                comicId: comicId,
                                chapterId: bookmark.chapterId,
                                page: bookmark.page,
                                selected: bookmark,
                              );

                              if (grid) {
                                return SizedBox(
                                  key: ValueKey(bookmark.identity),
                                  width: sizing.tileWidth,
                                  child: _ReaderBookmarkCard(
                                    bookmark: bookmark,
                                    chapterPath: chapter?.path,
                                    title: title,
                                    selected: selected,
                                    onJump: jump,
                                    onEdit: edit,
                                    onDelete: () => onDelete(bookmark),
                                  ),
                                );
                              }
                              return BookmarkRow(
                                key: ValueKey(bookmark.identity),
                                bookmark: bookmark,
                                chapterPath: chapter?.path,
                                title: title,
                                ordinal: index + 1,
                                selected: selected,
                                thumbnailScale: scale,
                                onJump: jump,
                                onEdit: edit,
                                onDelete: () => onDelete(bookmark),
                              );
                            }

                            return ListView.builder(
                              scrollCacheExtent: thumbnailGalleryCacheExtent,
                              itemCount: (items.length / columns).ceil(),
                              itemBuilder: (context, row) => grid
                                  ? Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: gap,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        spacing: gap,
                                        children: [
                                          for (
                                            var index = row * columns;
                                            index <
                                                math.min(
                                                  (row + 1) * columns,
                                                  items.length,
                                                );
                                            index++
                                          )
                                            item(context, index),
                                        ],
                                      ),
                                    )
                                  : item(context, row),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return PersistentThumbnailResizeRegion(storageKey: scaleKey, child: dialog);
  }
}

class _ReaderBookmarkCard extends StatelessWidget {
  const _ReaderBookmarkCard({
    required this.bookmark,
    required this.chapterPath,
    required this.title,
    required this.selected,
    required this.onJump,
    required this.onEdit,
    required this.onDelete,
  });

  final Bookmark bookmark;
  final String? chapterPath;
  final String title;
  final bool selected;
  final VoidCallback onJump, onEdit, onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final page = bookmark.page + 1;
    final note = bookmark.note?.trim() ?? '';
    const radius = BorderRadius.all(Radius.circular(8));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          selected: selected,
          child: AppArtworkButton(
            label: '$title，第 $page 页${note.isEmpty ? '' : '，$note'}',
            radius: radius,
            onPressed: onJump,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      color: selected
                          ? colors.primaryContainer
                          : colors.surfaceContainerLow,
                    ),
                    child: ClipRRect(
                      borderRadius: radius,
                      child: _BookmarkThumbnail(
                        bookmark: bookmark,
                        chapterPath: chapterPath,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium,
                ),
                if (bookmark.category case final category?)
                  BookmarkMetadataLabel(category: category),
                if (note.isNotEmpty)
                  Text(
                    note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'P$page',
                semanticsLabel: '第 $page 页',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall,
              ),
            ),
            UiMenu(
              menuAnchor: Alignment.topRight,
              childAnchor: Alignment.bottomRight,
              items: [
                UiMenuItem(
                  child: const Text('编辑书签'),
                  leading: const Icon(AppIcons.edit),
                  onPressed: onEdit,
                ),
                UiMenuItem(
                  child: const Text('删除书签'),
                  leading: const Icon(AppIcons.trash),
                  onPressed: onDelete,
                ),
              ],
              builder: (_, controller) => Tooltip(
                message: '更多书签操作',
                child: UiIconButton.ghost(
                  icon: const Icon(AppIcons.more, size: 16),
                  onPressed: controller.toggle,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 阅读器内的书签条目；优先展示本地快照，否则按章页读取本机缩略图。
class BookmarkRow extends ConsumerWidget {
  const BookmarkRow({
    super.key,
    required this.bookmark,
    required this.title,
    required this.onJump,
    this.onEdit,
    this.onDelete,
    this.chapterPath,
    this.ordinal,
    this.primaryActionIcon = AppIcons.play,
    this.selected = false,
    this.thumbnailScale = 1,
  });
  final Bookmark bookmark;
  final String? chapterPath;
  final String title;
  final int? ordinal;
  final IconData primaryActionIcon;
  final bool selected;
  final double thumbnailScale;
  final VoidCallback onJump;
  final VoidCallback? onEdit, onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = bookmark.note?.trim() ?? '';
    final category = bookmark.category;
    final pageLabel = Text(
      'P${bookmark.page + 1}',
      semanticsLabel: '第 ${bookmark.page + 1} 页',
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth <
            240 + MediaQuery.textScalerOf(context).scale(80);
        final scale = math.min(thumbnailScale, constraints.maxWidth * .32 / 42);
        return AppContentRow(
          ordinal: compact ? null : ordinal,
          primaryActionIcon: primaryActionIcon,
          selected: selected,
          onTap: onJump,
          leading: SizedBox(
            width: 42 * scale,
            height: (bookmark.coverCrop == null ? 58 : 42) * scale,
            child: _BookmarkThumbnail(
              bookmark: bookmark,
              chapterPath: chapterPath,
            ),
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: !compact && note.isEmpty && category == null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    if (compact) pageLabel,
                    if (note.isNotEmpty)
                      Text(note, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (category != null)
                      BookmarkMetadataLabel(category: category),
                  ],
                ),
          trailing: compact ? null : pageLabel,
          hoverActions: onEdit == null && onDelete == null
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onEdit != null)
                      Tooltip(
                        message: '编辑书签',
                        child: UiIconButton.ghost(
                          icon: const Icon(AppIcons.edit, size: 16),
                          onPressed: onEdit,
                        ),
                      ),
                    if (onDelete != null)
                      Tooltip(
                        message: '删除书签',
                        child: UiIconButton.ghost(
                          icon: const Icon(AppIcons.trash, size: 16),
                          onPressed: onDelete,
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

class _BookmarkThumbnail extends ConsumerStatefulWidget {
  const _BookmarkThumbnail({
    required this.bookmark,
    required this.chapterPath,
    this.enlarged = false,
  });

  final Bookmark bookmark;
  final String? chapterPath;
  final bool enlarged;

  @override
  ConsumerState<_BookmarkThumbnail> createState() => _BookmarkThumbnailState();
}

class _BookmarkThumbnailState extends ConsumerState<_BookmarkThumbnail> {
  bool _laidOut = false;

  @override
  void initState() {
    super.initState();
    // Variable-height lists may build distant rows only to measure and discard
    // them. Start reading after layout for the rows that remain mounted.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _laidOut = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bookmark = widget.bookmark;
    final image = _buildImage(context);
    if (widget.enlarged ||
        (bookmark.snapshot == null && widget.chapterPath == null)) {
      return image;
    }
    final snapshot = bookmark.snapshot;
    final dimensions = snapshot == null ? null : readImageHeaderSize(snapshot);
    final cropAspect = bookmark.coverCrop?.aspectRatio;
    return ThumbnailHoverPreview(
      aspectRatio: cropAspect != null && cropAspect.isFinite && cropAspect > 0
          ? cropAspect
          : (dimensions == null ? 2 / 3 : dimensions.width / dimensions.height),
      contentIdentity: (
        bookmark.identity,
        bookmark.snapshot,
        bookmark.coverCrop,
        widget.chapterPath,
      ),
      previewBuilder: (_, _) => _BookmarkThumbnail(
        bookmark: bookmark,
        chapterPath: widget.chapterPath,
        enlarged: true,
      ),
      child: image,
    );
  }

  Widget _buildImage(BuildContext context) {
    final bookmark = widget.bookmark;
    final snapshot = bookmark.snapshot;
    final crop = bookmark.coverCrop;
    final path = widget.chapterPath;
    const placeholder = Icon(AppIcons.bookMarked, size: 28);
    const unavailable = Icon(AppIcons.imageOff, size: 28);
    final decodeLimit = widget.enlarged ? 2048 : 768;

    Widget pageImage(Uint8List bytes) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      return LayoutBuilder(
        builder: (context, constraints) => Image(
          image: readerImageProvider(
            bytes,
            cacheWidth: (constraints.maxWidth * dpr).ceil().clamp(
              1,
              decodeLimit,
            ),
            cacheHeight: (constraints.maxHeight * dpr).ceil().clamp(
              1,
              decodeLimit,
            ),
          ),
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => unavailable,
        ),
      );
    }

    final first =
        !_laidOut || path == null || (snapshot != null && crop == null)
        ? null
        : ref.watch(
            pageBytesProvider((path, crop?.firstPage ?? bookmark.page)),
          );
    final firstPage = first?.valueOrNull;
    if (crop == null) {
      final data = firstPage ?? snapshot;
      return data == null
          ? (first?.hasError == true ? unavailable : placeholder)
          : pageImage(data);
    }

    final axis = _coverAxis(crop);
    final rect = _coverRect(crop);
    // The preview now sizes the selected region from its actual layout/DPR.
    final secondPage = crop.secondPage;
    if (secondPage == null) {
      final fallback = snapshot == null || identical(firstPage, snapshot)
          ? unavailable
          : ImageRegionPreview(
              pages: [snapshot],
              axis: axis,
              crop: rect,
              maxDimension: decodeLimit,
              fallback: unavailable,
            );
      if (firstPage == null) {
        return snapshot != null || first?.hasError == true
            ? fallback
            : placeholder;
      }
      return ImageRegionPreview(
        pages: [firstPage],
        axis: axis,
        crop: rect,
        maxDimension: decodeLimit,
        fallback: placeholder,
        errorFallback: fallback,
      );
    }

    final fallback = snapshot == null ? unavailable : pageImage(snapshot);
    if (crop.pageCount > 2) {
      if (firstPage == null || path == null) {
        return first?.hasError == true || snapshot != null
            ? fallback
            : placeholder;
      }
      final container = ProviderScope.containerOf(context, listen: false);
      return ImageRegionPreview.source(
        source: ImageRegionPageSource(
          identity: (path, crop.firstPage, secondPage, firstPage),
          pageCount: crop.pageCount,
          readPage: (index) => index == 0
              ? Future.value(firstPage)
              : container.read(
                  pageBytesProvider((
                    path,
                    crop.pageAt(index, bookmark.page),
                  )).future,
                ),
        ),
        axis: axis,
        crop: rect,
        maxDimension: decodeLimit,
        fallback: placeholder,
        errorFallback: fallback,
      );
    }

    final second = !_laidOut || path == null
        ? null
        : ref.watch(pageBytesProvider((path, secondPage)));
    final secondBytes = second?.valueOrNull;
    if (firstPage == null || secondBytes == null) {
      return first?.hasError == true ||
              second?.hasError == true ||
              snapshot != null
          ? fallback
          : placeholder;
    }
    return ImageRegionPreview(
      pages: [firstPage, secondBytes],
      axis: axis,
      crop: rect,
      maxDimension: decodeLimit,
      fallback: placeholder,
      errorFallback: fallback,
    );
  }
}
