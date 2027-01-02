import 'package:flutter/material.dart';
import '../widgets/missing_source_notice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/reader_navigation.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/domain/utils/comic_file_rules.dart';
import 'package:flutter_starter/features/files/domain/utils/path_display_utils.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/domain/directory_move.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import '../widgets/add_to_collection_dialog.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/domain/entities/tag.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/app/theme/app_colors.dart';
import '../widgets/comic_favorite_action.dart' show copyComicTitleAction;
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_gallery_layout.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_resize_region.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../widgets/comic_bookmarks.dart';
import '../widgets/comic_info_panel.dart';
import '../widgets/comic_detail_columns.dart';
import '../widgets/comic_detail_heading.dart';
import '../widgets/comic_page_preview.dart';
import '../widgets/comic_dialogue_search.dart';
import 'package:flutter_starter/shared/widgets/app_dialog.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';

/// 漫画详情页（Phase 3）
///
/// 封面 / 收藏 / 标签 / 集合 / 继续阅读（进度恢复）/ 章节排序切换
class ComicDetailPage extends ConsumerStatefulWidget {
  const ComicDetailPage({
    super.key,
    required this.comicId,
    this.openReaderOnEntry = false,
  });

  final int? comicId;
  final bool openReaderOnEntry;

  @override
  ConsumerState<ComicDetailPage> createState() => _ComicDetailPageState();
}

class _ComicDetailPageState extends ConsumerState<ComicDetailPage> {
  bool _descending = false;

  @override
  void initState() {
    super.initState();
    final comicId = widget.comicId;
    if (widget.openReaderOnEntry && comicId != null) {
      // Commit the detail route before building the full-screen reader above it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
        pushComicReader(context, comicId);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final gutter = appPageHorizontalGutter(context);
    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final comicId = widget.comicId;
    final showHeader =
        AppNavigationScope.maybeOf(context) != AppNavigationLayout.desktop;
    final top = Theme.of(context).brightness == Brightness.dark
        ? AppColors.canvasTopDark
        : AppColors.canvasTop;
    return Scaffold(
      backgroundColor: compact ? top : null,
      body: AppPageBody(
        horizontalPadding: 0,
        child: Column(
          children: [
            if (showHeader && compact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    BackButton(onPressed: _goBack),
                    Expanded(
                      child: Text(
                        '漫画详情',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                      ),
                    ),
                    const AppHeaderControls(),
                  ],
                ),
              )
            else if (showHeader)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: AppPageHeader(
                  title: '漫画详情',
                  actions: context.canPop()
                      ? [
                          Tooltip(
                            message: MaterialLocalizations.of(
                              context,
                            ).backButtonTooltip,
                            child: UiIconButton.ghost(
                              icon: const BackButtonIcon(),
                              onPressed: _goBack,
                            ),
                          ),
                        ]
                      : null,
                ),
              ),
            Expanded(
              child: comicId == null
                  ? const Center(child: Text('无效的漫画 ID'))
                  : _buildContent(context, comicId, gutter, compact),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    int comicId,
    double gutter,
    bool compact,
  ) {
    final comicAsync = ref.watch(comicByIdProvider(comicId));
    final chaptersAsync = ref.watch(chaptersByComicProvider(comicId));
    final progressAsync = ref.watch(comicProgressProvider(comicId));
    final tagsAsync = ref.watch(comicTagsProvider(comicId));

    return comicAsync.when(
      loading: () => const Center(child: UiLoading()),
      error: (error, _) => Center(child: Text('读取失败：$error')),
      data: (comic) {
        if (comic == null) {
          return const Center(child: Text('漫画不存在（可能已被移除）'));
        }
        final chapters = chaptersAsync.valueOrNull ?? const <Chapter>[];
        final progress = progressAsync.valueOrNull?.dataOrNull;
        final tags = tagsAsync.valueOrNull ?? const <Tag>[];

        final canvas = Color.lerp(
          Theme.of(context).colorScheme.surface,
          context.theme.colors.card,
          .52,
        )!;
        final single = chapters.singleOrNull;
        final showPagePreview =
            compact &&
            !comic.isPrivate &&
            single != null &&
            single.pageCount > 1 &&
            single.path.isNotEmpty &&
            !ref.watch(
              missingComicSourcesProvider.select(
                (v) => v.valueOrNull?.contains(comicId) ?? false,
              ),
            ) &&
            !ref.watch(
              missingChapterSourcesProvider.select(
                (v) => v.valueOrNull?.contains(single.id) ?? false,
              ),
            );
        final chapterList = SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: _ChapterHeading(
                count: chapters.length,
                descending: _descending,
                onSort: () => setState(() => _descending = !_descending),
              ),
            ),
            if (chapters.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: Text('没有识别到章节')),
                ),
              )
            else
              SliverList.builder(
                itemCount: chapters.length,
                itemBuilder: (context, index) {
                  final chapterIndex = _descending
                      ? chapters.length - 1 - index
                      : index;
                  final chapter = chapters[chapterIndex];
                  return _ChapterTile(
                    key: ValueKey(chapter.id),
                    chapter: chapter,
                    number: chapterIndex + 1,
                    currentPage: chapter.id == progress?.chapterId
                        ? progress!.page + 1
                        : null,
                  );
                },
              ),
          ],
        );
        final hasBookmarks = ref.watch(
          comicBookmarksProvider(
            comic.id,
          ).select((value) => value.valueOrNull?.isNotEmpty ?? false),
        );
        final content = LayoutBuilder(
          builder: (context, constraints) => ColoredBox(
            color: canvas,
            child: CustomScrollView(
              scrollCacheExtent: thumbnailGalleryCacheExtent,
              slivers: [
                SliverToBoxAdapter(
                  child: _HeaderSection(
                    comic: comic,
                    progress: progress,
                    chapters: chapters,
                    tags: tags,
                    gutter: gutter,
                    canvas: canvas,
                    compact: compact,
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: ComicInfoPanel(
                          comic: comic,
                          firstChapter: chapters.firstOrNull?.path,
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: MissingSourceNotice(
                          comicId: comic.id,
                          chapters: chapters,
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.only(top: 8),
                        sliver: ComicDetailColumns(
                          sideBySide:
                              hasBookmarks &&
                              constraints.maxWidth - gutter * 2 >= 760,
                          viewportWidth: constraints.maxWidth - gutter * 2,
                          chapters: showPagePreview
                              ? ComicPagePreview(
                                  key: ValueKey(single.id),
                                  chapter: single,
                                  currentPage: progress?.chapterId == single.id
                                      ? progress?.page
                                      : null,
                                  hasBookmarks: hasBookmarks,
                                )
                              : chapterList,
                          bookmarks: (width) => ComicBookmarksSliver(
                            comicId: comic.id,
                            chapters: chapters,
                            viewportWidth: width,
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        return PersistentThumbnailResizeRegion(
          storageKey: LibraryStorageKeys.detailBookmarkThumbnailScale,
          enabled: hasBookmarks,
          child: content,
        );
      },
    );
  }

  void _goBack() =>
      context.canPop() ? context.pop() : context.go(AppRoutes.library);
}

/// 封面、阅读入口和归档信息集中在同一个响应式区域。
class _HeaderSection extends StatelessWidget {
  const _HeaderSection({
    required this.comic,
    required this.progress,
    required this.chapters,
    required this.tags,
    required this.gutter,
    required this.canvas,
    required this.compact,
  });

  final Comic comic;
  final ReadingProgress? progress;
  final List<Chapter> chapters;
  final List<Tag> tags;

  final double gutter;
  final Color canvas;
  final bool compact;

  // Only suppress edge labels already represented in the comic's tags.
  String get _title {
    final original = comic.displayTitle;
    if (tags.isEmpty) return original;
    final names = tags.map((tag) => tag.name).toSet();
    var title = original.trim();
    const group = r'(?:\[[^\[\]]+\]|【[^【】]+】)';
    // Keep attached volume markers such as 夏日【上】 in the title.
    final edges = RegExp(
      '^$group'
      r'(?=\s)|(?<=\s)'
      '$group'
      r'$',
    );
    while (title.isNotEmpty) {
      final shorter = title.replaceAllMapped(edges, (match) {
        final label = match[0]!;
        return names.contains(label.substring(1, label.length - 1).trim())
            ? ''
            : label;
      }).trim();
      if (shorter == title) break;
      title = shorter;
    }
    return title.isEmpty ? original : title;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chapterIndex = chapters.indexWhere(
      (c) => c.id == progress?.chapterId,
    );
    final pages = chapterIndex < 0 ? 0 : chapters[chapterIndex].pageCount;
    final page = (progress?.page ?? 0) + 1;
    final position = pages > 0 ? '$page / $pages 页' : '第 $page 页';
    final readingStatus = switch (chapterIndex) {
      0 when chapters.length == 1 => '已读至  $position',
      >= 0 => '第 ${chapterIndex + 1} 章  ·  $position',
      _ when progress != null => '有阅读记录',
      _ => '尚未阅读',
    };
    final single = chapters.singleOrNull;
    final description = [
      if (comic.author?.trim() case final author? when author.isNotEmpty)
        author,
      if (!compact || single == null || single.pageCount <= 0)
        '${chapters.length} 章',
      if (single != null && single.pageCount > 0) '${single.pageCount} 页',
      if (single != null && single.fileSize > 0) _formatBytes(single.fileSize),
      if (comic.isPrivate) '私密',
    ].join(compact ? '  ·  ' : '   ·   ');
    final title = _title;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 2 * gutter;
        final wide = width >= 700;
        final largeText = MediaQuery.textScalerOf(context).scale(14);
        final stackProgress = width < 100 + largeText * 10;
        final coverWidth = switch ((compact, wide)) {
          (true, _) => (width * .32).clamp(72.0, 128.0),
          (_, true) => (width * .15).clamp(144.0, 166.0),
          _ => (width * .28).clamp(72.0, 118.0),
        };
        final readButton = UiButton(
          borderRadius: BorderRadius.circular(24),
          backgroundColor: AppColors.primary,
          hoverBackgroundColor: AppColors.primaryDark,
          foregroundColor: Colors.white,
          padding: EdgeInsets.symmetric(
            horizontal: wide
                ? 20
                : compact
                ? 14
                : 12,
            vertical: 6,
          ),
          size: compact ? UiControlSize.prominent : UiControlSize.regular,
          width: compact && stackProgress ? double.infinity : null,
          onPressed: () => pushComicReader(context, comic.id),
          leading: const Icon(AppIcons.playFill, size: 16),
          child: Text(
            progress == null ? '开始阅读' : '继续阅读',
            style: compact
                ? const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)
                : null,
          ),
        );
        final actions = _ActionSection(
          comic: comic,
          readButton: compact
              ? null
              : progress == null
              ? readButton
              : FTooltip(
                  tipBuilder: (_, _) => Text(
                    [
                      if (chapterIndex >= 0)
                        chapters[chapterIndex].displayTitle,
                      '第 $page 页',
                    ].join(' · '),
                  ),
                  child: readButton,
                ),
          narrow: !wide,
          iconsOnly: width < 170 + largeText * 12,
        );
        final cover = SizedBox(
          width: coverWidth,
          height: (coverWidth / .72).roundToDouble(),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x260F213A),
                  blurRadius: 18,
                  offset: Offset(0, 7),
                ),
              ],
            ),
            child: ComicCover(
              comicId: comic.id,
              coverPath: comic.coverPath,
              allowHoverPreview: false,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
        final status = Text(
          readingStatus,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 13,
            color: colors.onSurfaceVariant,
          ),
        );
        final bar = pages > 0
            ? LinearProgressIndicator(
                semanticsLabel: '本章阅读进度',
                value: (page / pages).clamp(0.0, 1.0),
                minHeight: 3,
                borderRadius: BorderRadius.circular(3),
                color: AppColors.readingAccent(theme.brightness),
                backgroundColor: colors.onSurface.withValues(alpha: .09),
                stopIndicatorRadius: 0,
                trackGap: 0,
              )
            : null;
        final descriptionBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tooltip(
              message: comic.displayTitle,
              excludeFromSemantics: true,
              child: Text(
                title,
                maxLines: wide ? 2 : 3,
                overflow: TextOverflow.ellipsis,
                semanticsLabel: comic.displayTitle,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: wide
                      ? 28
                      : compact
                      ? 18
                      : 20,
                  height: 1.24,
                  fontWeight: compact ? FontWeight.w600 : FontWeight.w700,
                ),
              ),
            ),
            SizedBox(height: wide ? 12 : 9),
            Text(
              description,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: wide ? 13 : 12,
                color: colors.onSurfaceVariant,
              ),
            ),
            if (tags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                tags.map((t) => '# ${t.name}').join('    '),
                maxLines: compact ? 2 : null,
                overflow: compact ? TextOverflow.ellipsis : null,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  color: compact
                      ? colors.onSurfaceVariant
                      : theme.brightness == Brightness.dark
                      ? const Color(0xFF9AC7EC)
                      : const Color(0xFF416889),
                ),
              ),
            ],
            if (!compact) ...[
              SizedBox(height: wide ? 18 : 10),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  status,
                  if (bar != null) SizedBox(width: wide ? 124 : 70, child: bar),
                ],
              ),
            ],
            if (wide) ...[const SizedBox(height: 20), actions],
          ],
        );
        final book = Row(
          children: [
            cover,
            SizedBox(width: wide ? 28 : 16),
            Expanded(child: descriptionBlock),
          ],
        );
        if (compact) {
          return _MobileHeader(
            comicId: comic.isPrivate ? null : comic.id,
            gutter: gutter,
            canvas: canvas,
            book: book,
            actions: actions,
            progress: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                status,
                if (bar != null) ...[const SizedBox(height: 8), bar],
              ],
            ),
            stackProgress: stackProgress,
            readButton: readButton,
          );
        }
        return Stack(
          children: [
            Positioned.fill(
              child: _HeaderBackground(
                canvas: canvas,
                comicId: wide && !comic.isPrivate ? comic.id : null,
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                gutter,
                wide ? 20 : 8,
                gutter,
                wide ? 26 : 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  book,
                  if (!wide) ...[const SizedBox(height: 16), actions],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MobileHeader extends StatelessWidget {
  const _MobileHeader({
    required this.comicId,
    required this.canvas,
    required this.gutter,
    required this.book,
    required this.actions,
    required this.progress,
    required this.readButton,
    required this.stackProgress,
  });

  final int? comicId;
  final Color canvas;
  final double gutter;
  final Widget book, actions, progress, readButton;
  final bool stackProgress;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final top = dark ? AppColors.canvasTopDark : AppColors.canvasTop;
    final tint = dark ? const Color(0xff36313d) : const Color(0xfff7edef);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, tint],
        ),
      ),
      child: Stack(
        children: [
          if (comicId case final id?)
            Positioned.fill(
              child: ComicCoverBackdrop(
                comicId: id,
                blurred: true,
                fade: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.white.withValues(alpha: dark ? .20 : .14),
                  ],
                  stops: const [0, .66],
                ),
              ),
            ),
          Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 16),
                child: Column(
                  children: [book, const SizedBox(height: 18), actions],
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: canvas,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(22),
                  ),
                ),
                padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 8),
                child: stackProgress
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          progress,
                          const SizedBox(height: 12),
                          readButton,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: progress),
                          const SizedBox(width: 24),
                          readButton,
                        ],
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderBackground extends StatelessWidget {
  const _HeaderBackground({required this.canvas, required this.comicId});
  final Color canvas;
  final int? comicId;

  @override
  Widget build(BuildContext context) {
    final id = comicId;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final top = dark ? AppColors.canvasTopDark : AppColors.canvasTop;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, canvas],
        ),
      ),
      child: id == null
          ? null
          : ComicCoverBackdrop(
              comicId: id,
              fade: const LinearGradient(
                colors: [
                  Colors.transparent,
                  Color(0x0AFFFFFF),
                  Color(0x38FFFFFF),
                ],
                stops: [0, .32, 1],
              ),
              verticalFade: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  top,
                  top.withValues(alpha: 0),
                  canvas.withValues(alpha: 0),
                  canvas,
                ],
                stops: [.01, .21, .62, .98],
              ),
            ),
    );
  }
}

class _ActionSection extends ConsumerWidget {
  const _ActionSection({
    required this.comic,
    required this.readButton,
    required this.narrow,
    required this.iconsOnly,
  });
  final Comic comic;
  final Widget? readButton;
  final bool narrow, iconsOnly;
  int get comicId => comic.id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pill = BorderRadius.circular(24);
    final mobile = readButton == null;
    Widget action(
      Widget icon,
      String label,
      VoidCallback onPressed, {
      bool iconOnly = false,
      String? shortLabel,
    }) {
      if (mobile) {
        final button = UiButton.ghost(
          expands: true,
          foregroundColor: colors.onSurface,
          padding: const EdgeInsets.symmetric(vertical: 6),
          onPressed: onPressed,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(height: 5),
              Text(
                shortLabel ?? label,
                semanticsLabel: label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        );
        return Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: button,
        );
      }
      final button = UiButton.ghost(
        onPressed: onPressed,
        borderRadius: pill,
        width: iconOnly ? 36 : null,
        padding: EdgeInsets.symmetric(
          horizontal: iconOnly
              ? 0
              : narrow
              ? 8
              : 16,
          vertical: 6,
        ),
        backgroundColor: context.theme.colors.card.withValues(alpha: .58),
        hoverBackgroundColor: context.theme.colors.card,
        borderColors: (
          idle: colors.onSurface.withValues(alpha: .11),
          hover: colors.onSurface.withValues(alpha: .24),
        ),
        leading: narrow || iconOnly ? null : icon,
        child: iconOnly ? icon : Text(label),
      );
      return iconOnly ? Tooltip(message: label, child: button) : button;
    }

    final tools = [
      action(
        AppHeartIcon(
          filled: comic.favorite,
          size: mobile ? 23 : 17,
          color: comic.favorite ? colors.primary : null,
        ),
        comic.favorite ? '已收藏' : '收藏',
        () async {
          final result = await ref
              .read(comicRepositoryProvider)
              .setFavorite(comic.id, !comic.favorite);
          if (context.mounted && result.isFailure) {
            AppToast.error(context, result.failureOrNull!.displayMessage);
          }
        },
        iconOnly: narrow,
      ),
      if (!comic.isPrivate)
        action(
          Icon(
            mobile ? AppIcons.pageText : AppIcons.search,
            size: mobile ? 23 : 16,
          ),
          '搜本书台词',
          () => showComicDialogueSearch(context, comicId),
          shortLabel: '搜台词',
          iconOnly: iconsOnly,
        ),
      action(
        Icon(AppIcons.contactRound, size: mobile ? 23 : 16),
        '角色相册',
        () => context.push(AppRoutes.comicCharactersPath(comic.id)),
        shortLabel: iconsOnly ? '角色' : null,
        iconOnly: iconsOnly,
      ),
      UiMenu(
        builder: (_, controller) => action(
          Icon(AppIcons.more, size: mobile ? 23 : 20),
          '更多操作',
          controller.toggle,
          shortLabel: '更多',
          iconOnly: true,
        ),
        items: [
          copyComicTitleAction(context, comic),
          UiMenuItem(
            leading: const Icon(AppIcons.tag),
            child: const Text('管理标签'),
            onPressed: () => _showTagDialog(context, ref),
          ),
          UiMenuItem(
            leading: const Icon(AppIcons.folderPlus),
            child: const Text('加入收藏夹'),
            onPressed: () => showAddToCollectionDialog(context, ref, comicId),
          ),
          if (comic.sourcePath.isNotEmpty)
            UiMenuItem(
              leading: const Icon(AppIcons.folder),
              child: const Text('查看文件路径'),
              onPressed: () => AppDialog.show(
                context,
                title: '文件路径',
                content: PathDisplayUtils.displayPath(comic.sourcePath),
              ),
            ),
          UiMenuItem(
            dividerBefore: true,
            leading: Icon(comic.isPrivate ? AppIcons.unlock : AppIcons.lock),
            child: Text(comic.isPrivate ? '移出隐私文件夹' : '移入隐私文件夹'),
            onPressed: () => comic.isPrivate
                ? _moveOut(context, ref)
                : _moveIn(context, ref),
          ),
        ],
      ),
    ];
    if (mobile) {
      return Row(children: [for (final tool in tools) Expanded(child: tool)]);
    }
    return Wrap(
      spacing: narrow ? 6 : 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [?readButton, ...tools],
    );
  }

  Future<void> _showTagDialog(BuildContext context, WidgetRef ref) async {
    final tagRepo = ref.read(tagRepositoryProvider);
    final comicTags =
        (await tagRepo.getComicTags(comicId)).dataOrNull ?? const <Tag>[];
    final allResult = await ref.read(tagsProvider.future);
    if (!context.mounted) return;

    final confirmed = await showUiDialog<({List<int> tagIds, String? newTag})>(
      context: context,
      barrierDismissible: true,
      builder: (_) => Material(
        type: MaterialType.transparency,
        child: UiDialog(
          title: Text('管理标签'),
          constraints: const BoxConstraints(maxWidth: 560),
          actions: const [],
          child: _TagEditContent(
            allTags: [for (final t in allResult) t.tag],
            selectedTagIds: comicTags.map((t) => t.id).toSet(),
          ),
        ),
      ),
    );
    if (confirmed == null) return;

    var tagIds = confirmed.tagIds;
    final newTag = confirmed.newTag;
    if (newTag != null && newTag.isNotEmpty) {
      final created = await tagRepo.createTag(newTag);
      final tag = created.dataOrNull;
      if (tag != null) {
        tagIds = [...tagIds, tag.id];
      } else if (context.mounted) {
        AppToast.error(context, created.failureOrNull!.displayMessage);
      }
    }
    await tagRepo.setComicTags(comicId, tagIds);
  }

  /// 移入：确认 → （未启用时先设置密码）→ 移动到隐私文件夹
  Future<void> _moveIn(BuildContext context, WidgetRef ref) async {
    final passwordStore = ref.read(privacyPasswordStoreProvider);
    if (!passwordStore.hasPassword) {
      final passwordController = TextEditingController();
      final password = await showUiDialog<String>(
        context: context,
        barrierDismissible: true,
        builder: (_) => Material(
          type: MaterialType.transparency,
          child: UiDialog(
            title: Text('启用隐私文件夹'),
            constraints: const BoxConstraints(maxWidth: 400),
            actions: [
              Builder(
                builder: (dialogContext) => UiButton.secondary(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
              ),
              Builder(
                builder: (dialogContext) => UiButton(
                  onPressed: () {
                    if (passwordController.text.isEmpty) return;
                    Navigator.pop(dialogContext, passwordController.text);
                  },
                  child: const Text('设置并移入'),
                ),
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('首次移入需要设置隐私密码（仅密码验证通过后可见）。'),
                const SizedBox(height: 12),
                UiInput(
                  controller: passwordController,
                  autofocus: true,
                  obscureText: true,
                  label: Text('隐私密码'),
                ),
              ],
            ),
          ),
        ),
      );
      if (password == null || !context.mounted) return;
      await passwordStore.setPassword(password);
      if (!context.mounted) return;
    }

    final confirmed = await AppDialog.confirm(
      context,
      title: '移入隐私文件夹？',
      content: '漫画将移动到「隐私文件夹」，目录结构同步更新。',
      confirmText: '移入',
    );
    if (!confirmed || !context.mounted) return;

    final result = await ref.read(moveDirectoryUseCaseProvider)(
      comicId: comicId,
      baseDir: ref.read(managedBaseDirProvider),
      folderName: LibraryDirectoryNames.privacyFolderName,
      rootName: LibraryDirectoryNames.privacyRootName,
      setPrivate: true,
    );
    if (!context.mounted) return;
    _showResult(context, '移入隐私文件夹', result);
    ref.invalidate(comicByIdProvider(comicId));
  }

  /// 移出：移动到总集文件夹并清除隐私标记
  Future<void> _moveOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await AppDialog.confirm(
      context,
      title: '移出隐私文件夹？',
      content: '漫画将移动到「总集文件夹」，不再需要密码即可访问。',
      confirmText: '移出',
    );
    if (!confirmed || !context.mounted) return;

    final result = await ref.read(moveDirectoryUseCaseProvider)(
      comicId: comicId,
      baseDir: ref.read(managedBaseDirProvider),
      folderName: LibraryDirectoryNames.totalFolderName,
      rootName: LibraryDirectoryNames.totalRootName,
      setPrivate: false,
    );
    if (!context.mounted) return;
    _showResult(context, '移出隐私文件夹', result);
    ref.invalidate(comicByIdProvider(comicId));
  }

  void _showResult(
    BuildContext context,
    String action,
    DirectoryMoveResult result,
  ) {
    AppToast.show(context, '$action：${result.message}');
  }
}

class _ChapterHeading extends StatelessWidget {
  const _ChapterHeading({
    required this.count,
    required this.descending,
    required this.onSort,
  });
  final int count;
  final bool descending;
  final VoidCallback onSort;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final columns = _ChapterMetadata.showColumns(context, box.maxWidth);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ComicDetailHeading(
              label: '章节目录',
              count: count,
              action: count <= 1
                  ? null
                  : UiButton.ghost(
                      leading: Icon(
                        descending ? AppIcons.arrowDown : AppIcons.arrowUp,
                        size: 16,
                      ),
                      onPressed: onSort,
                      child: Text(descending ? '降序' : '升序'),
                    ),
            ),
            if (columns && count > 0)
              Padding(
                padding: const EdgeInsets.only(
                  left: AppContentRow.horizontalInset,
                  right: AppContentRow.horizontalInset,
                  bottom: 18,
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                  child: Row(
                    spacing: AppContentRow.columnGap,
                    children: [
                      const SizedBox(
                        width: AppContentRow.ordinalWidth,
                        child: Center(child: Text('#')),
                      ),
                      const Expanded(child: Text('章节名称')),
                      _ChapterMetadata(width: box.maxWidth),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ChapterMetadata extends StatelessWidget {
  const _ChapterMetadata({required this.width, this.chapter, this.currentPage});
  final double width;
  final Chapter? chapter;
  final int? currentPage;

  static bool showColumns(BuildContext context, double width) =>
      width >= 620 && MediaQuery.textScalerOf(context).scale(12) <= width / 46;

  @override
  Widget build(BuildContext context) {
    final item = chapter;
    Widget cell(String text, {bool end = false}) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: end ? TextAlign.end : TextAlign.start,
    );
    return SizedBox(
      width: width * .46,
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: cell(
              item == null
                  ? '阅读进度'
                  : currentPage == null
                  ? '—'
                  : '读到第 $currentPage 页',
            ),
          ),
          Expanded(
            flex: 3,
            child: cell(
              item == null
                  ? '文件大小'
                  : item.fileSize > 0
                  ? _formatBytes(item.fileSize)
                  : '—',
            ),
          ),
          Expanded(
            flex: 2,
            child: cell(
              item == null
                  ? '页数'
                  : item.pageCount > 0
                  ? '${item.pageCount} 页'
                  : '—',
              end: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChapterTile extends StatelessWidget {
  const _ChapterTile({
    super.key,
    required this.chapter,
    required this.number,
    required this.currentPage,
  });

  final Chapter chapter;
  final int number;
  final int? currentPage;

  @override
  Widget build(BuildContext context) {
    final metadata = [
      if (chapter.fileSize > 0) _formatBytes(chapter.fileSize),
      if (currentPage != null) '读到第 $currentPage 页',
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final columns = _ChapterMetadata.showColumns(context, box.maxWidth);
        return AppContentRow(
          minVerticalPadding: columns ? 15 : null,
          ordinal: number,
          primaryActionIcon: AppIcons.play,
          selected: currentPage != null,
          title: Text(
            chapter.displayTitle,
            style: TextStyle(
              fontSize: 14,
              color: currentPage != null
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: columns || metadata.isEmpty
              ? null
              : Text(
                  metadata.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
          trailing: columns
              ? _ChapterMetadata(
                  width: box.maxWidth,
                  chapter: chapter,
                  currentPage: currentPage,
                )
              : Text(
                  chapter.pageCount > 0
                      ? '${chapter.pageCount} 页'
                      : ComicFileRules.isPdfPath(chapter.path)
                      ? 'PDF'
                      : ComicFileRules.isEpubPath(chapter.path)
                      ? 'EPUB'
                      : '压缩包',
                ),
          onTap: () => context.push(
            AppRoutes.readerPath(chapter.comicId),
            extra: AppRoutes.readerLocation(chapterId: chapter.id, page: 0),
          ),
        );
      },
    );
  }
}

String _formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(1)} ${units[unit]}';
}

/// 标签编辑对话框内容（勾选已有 + 新建）
///
/// 由 UiDialog 的 child 承载；确定/取消按钮在 dialog actions，
/// 通过 pop 返回选中结果。
class _TagEditContent extends StatefulWidget {
  const _TagEditContent({required this.allTags, required this.selectedTagIds});

  final List<Tag> allTags;
  final Set<int> selectedTagIds;

  @override
  State<_TagEditContent> createState() => _TagEditContentState();
}

class _TagEditContentState extends State<_TagEditContent> {
  late final Set<int> _selected = {...widget.selectedTagIds};
  final _newTagController = TextEditingController();

  @override
  void dispose() {
    _newTagController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 将本地状态暴露给外层 dialog actions：通过 Inherited 同步不必要，
    // UiDialog 的 actions 在同一 Navigator 上，直接在这里挂一个
    // 隐藏的结果出口 —— 更简单的做法是把 actions 放进本 State。
    // 这里改为：确定按钮由本 content 底部提供，与 Ui dialog actions 等价。
    return SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.allTags.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('还没有标签，先创建一个吧'),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final tag in widget.allTags)
                  UiButton.raw(
                    variant: _selected.contains(tag.id)
                        ? FButtonVariant.primary
                        : FButtonVariant.outline,
                    size: UiControlSize.compact,
                    onPressed: () => setState(() {
                      _selected.contains(tag.id)
                          ? _selected.remove(tag.id)
                          : _selected.add(tag.id);
                    }),
                    child: Text(tag.name),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          UiInput(controller: _newTagController, label: Text('新建标签')),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Builder(
                builder: (dialogContext) => UiButton.secondary(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 8),
              Builder(
                builder: (dialogContext) => UiButton(
                  onPressed: () => Navigator.pop(dialogContext, (
                    tagIds: _selected.toList(),
                    newTag: _newTagController.text.trim(),
                  )),
                  child: const Text('确定'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
