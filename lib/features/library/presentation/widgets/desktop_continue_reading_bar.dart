import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/reader_navigation.dart';
import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../platform/platform_file_bridge.dart';
import '../../../../platform/platform_providers.dart';
import '../../../../shared/widgets/app_counted_icon.dart';
import '../../../../shared/widgets/app_heart_icon.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/overflow_marquee.dart';
import '../../../reader/presentation/providers/reader_controller.dart'
    show readerEngineProvider;
import '../../domain/entities/chapter.dart';
import '../../domain/entities/comic.dart';
import '../providers/library_providers.dart';
import 'add_to_collection_dialog.dart';
import 'comic_cover.dart';
import 'comic_favorite_action.dart';
import 'continue_reading_button.dart';

/// Scanned archives can lack a catalog count until their page manifest is opened.
final _manifestPageCount = FutureProvider.autoDispose
    .family<int, ({String path, int bytes, DateTime? modified})>((
      ref,
      file,
    ) async {
      final source = ref.watch(readerEngineProvider).sourceFor(file.path);
      try {
        return (await source.getPages(file.path)).length;
      } finally {
        await source.dispose();
      }
    });

class DesktopContinueReadingBar extends ConsumerWidget {
  const DesktopContinueReadingBar({
    super.key,
    required this.comic,
    required this.chapter,
    required this.chapterTitle,
    required this.page,
  });

  final Comic comic;
  final Chapter? chapter;
  final String? chapterTitle;
  final int? page;

  Future<void> _openFolder(BuildContext context, WidgetRef ref) async {
    try {
      final opened = await ref
          .read(platformFileBridgeProvider)
          .openSourceFolder(comic.sourcePath);
      if (opened || !context.mounted) return;
    } catch (_) {
      if (!context.mounted) return;
    }
    AppToast.error(context, '无法打开所在文件夹，请检查来源是否仍在原位置或已获得授权');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentChapter = chapter;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final iconColor = AppColors.desktopIcon(theme.brightness);
    final accent = AppColors.readingAccent(theme.brightness);
    final count = ref.watch(comicBookmarkCountProvider(comic.id)).valueOrNull;
    final desktop = ref.watch(platformCapabilitiesProvider).isDesktop;
    var total = currentChapter?.pageCount ?? 0;
    if (total == 0 && desktop && currentChapter != null && page != null) {
      total =
          ref
              .watch(
                _manifestPageCount((
                  path: currentChapter.path,
                  bytes: currentChapter.fileSize,
                  modified: currentChapter.fileModifiedAt,
                )),
              )
              .valueOrNull ??
          0;
    }
    final subtitle = TextStyle(
      fontSize: 12,
      height: 1.3,
      color: colors.onSurfaceVariant,
    );
    final actions = Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Tooltip(
          message: comic.favorite ? '已收藏，点击取消收藏' : '收藏漫画',
          child: UiIconButton.ghost(
            key: const ValueKey('continue-reading-favorite'),
            padding: EdgeInsets.zero,
            icon: AppHeartIcon(
              filled: comic.favorite,
              size: 22,
              color: comic.favorite ? accent : iconColor,
            ),
            onPressed: () => toggleComicFavorite(context, ref, comic),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Tooltip(
            message: count == null ? '本书书签' : '本书共 $count 个书签',
            child: AppCountedIcon(
              size: 22,
              count: count,
              countColor: iconColor,
              child: Icon(AppIcons.bookMarked, size: 22, color: iconColor),
            ),
          ),
        ),
        _moreMenu(context, ref, desktop, iconColor),
        const SizedBox(width: 8),
        ContinueReadingButton(
          key: const ValueKey('continue-reading-play'),
          onPressed: () => pushComicReader(context, comic.id),
        ),
      ],
    );
    final text = MediaQuery.textScalerOf(context);
    final height = math.max(
      68.0,
      text.scale(15) * 1.3 + text.scale(12) * 1.3 + 24,
    );
    return Material(
      key: const ValueKey('desktop-continue-reading'),
      color: theme.cardColor,
      shape: Border(
        top: BorderSide(
          color: colors.onSurface.withValues(alpha: .10),
          width: 0,
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.symmetric(horizontal: 24),
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Balance the two sides around the window centre. Limit only
              // the track's reach on wide monitors, never the bar itself.
              final width = constraints.maxWidth;
              final middle = math.min(740.0, width * .46);
              final side = math.max(212.0, (width - middle) / 2);
              final stacked = width - side * 2 < 340 || text.scale(12) > 16;
              return Row(
                children: [
                  SizedBox(
                    width: side,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _bookInfo(context, subtitle),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ChapterProgress(
                      key: ValueKey((chapter?.id, total, page)),
                      chapter: chapter,
                      page: page,
                      total: total,
                      stacked: stacked,
                      style: subtitle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(width: side, child: actions),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _bookInfo(BuildContext context, TextStyle subtitle) {
    final colors = Theme.of(context).colorScheme;
    return UiSelectionArea(
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: () => openComicDetail(context, comic.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 38,
                height: 48,
                child: ComicCover(
                  comicId: comic.id,
                  coverPath: comic.coverPath,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OverflowMarquee(
                      comic.displayTitle,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      chapterTitle ?? '继续上次阅读',
                      style: subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

  Widget _moreMenu(
    BuildContext context,
    WidgetRef ref,
    bool desktop,
    Color iconColor,
  ) {
    return UiMenu(
      menuAnchor: Alignment.bottomRight,
      childAnchor: Alignment.topRight,
      items: [
        UiMenuItem(
          leading: const Icon(AppIcons.bookOpen, size: 16),
          onPressed: () => openComicDetail(context, comic.id),
          child: const Text('打开漫画详情'),
        ),
        copyComicTitleAction(context, comic),
        if (desktop)
          UiMenuItem(
            leading: const Icon(AppIcons.folderOpen, size: 16),
            onPressed: () => _openFolder(context, ref),
            child: const Text('打开所在文件夹'),
          ),
        UiMenuItem(
          dividerBefore: true,
          leading: const Icon(AppIcons.folderPlus, size: 16),
          onPressed: () => showAddToCollectionDialog(context, ref, comic.id),
          child: const Text('加入收藏夹'),
        ),
        UiMenuItem(
          leading: const Icon(AppIcons.history, size: 16),
          onPressed: () => context.go(AppRoutes.history),
          child: const Text('最近浏览'),
        ),
      ],
      builder: (_, controller) => Tooltip(
        message: '更多操作',
        child: UiIconButton.ghost(
          key: const ValueKey('continue-reading-more'),
          icon: const Icon(AppIcons.more, size: 22),
          foregroundColor: iconColor,
          onPressed: controller.toggle,
        ),
      ),
    );
  }
}

/// Dragging only updates the track and its page number. The cover, scrolling
/// title and bookmark subscription stay mounted without rebuilding.
class _ChapterProgress extends StatefulWidget {
  const _ChapterProgress({
    super.key,
    required this.chapter,
    required this.page,
    required this.total,
    required this.stacked,
    required this.style,
  });
  final Chapter? chapter;
  final int? page;
  final int total;
  final bool stacked;
  final TextStyle style;

  @override
  State<_ChapterProgress> createState() => _ChapterProgressState();
}

class _ChapterProgressState extends State<_ChapterProgress> {
  int? _previewPage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accent = AppColors.readingAccent(theme.brightness);
    final total = widget.total;
    final chapter = widget.chapter;
    final page = _previewPage ?? widget.page;
    final pageLabel = page == null
        ? null
        : total == 0
        ? '第 $page 页'
        : '第 $page / $total 页';
    final canSeek = page != null && total > 1 && chapter != null;
    final fraction = page == null || total <= 0
        ? 0.0
        : (page / total).clamp(0.0, 1.0);
    int pageAt(double value) => (value * total).round().clamp(1, total);
    final track = colors.onSurface.withValues(alpha: dark ? .18 : .10);
    final progress = canSeek
        ? SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: accent,
              inactiveTrackColor: track,
              thumbColor: accent,
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 5,
                elevation: 0,
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              overlayColor: accent.withValues(alpha: .12),
              showValueIndicator: ShowValueIndicator.never,
            ),
            child: Slider(
              key: const ValueKey('continue-reading-seek'),
              value: fraction,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              semanticFormatterCallback: (value) => '第 ${pageAt(value)} 页',
              onChanged: (value) =>
                  setState(() => _previewPage = pageAt(value)),
              onChangeEnd: (value) {
                setState(() => _previewPage = null);
                context.push(
                  AppRoutes.readerPath(chapter.comicId),
                  extra: AppRoutes.readerLocation(
                    chapterId: chapter.id,
                    page: pageAt(value) - 1,
                  ),
                );
              },
            ),
          )
        : LinearProgressIndicator(
            value: fraction,
            minHeight: 4,
            color: accent,
            backgroundColor: track,
            borderRadius: BorderRadius.circular(2),
            stopIndicatorRadius: 0,
            semanticsLabel: '章节阅读进度，${pageLabel ?? '暂无进度'}',
          );

    if (pageLabel == null) return progress;
    final label = Text(
      pageLabel,
      style: widget.style.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (widget.stacked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: 28, child: Center(child: progress)),
          label,
        ],
      );
    }
    // Reserve both sets of digits so the track stays fixed while dragging.
    final digits = total.toString().length;
    final em = MediaQuery.textScalerOf(context).scale(12);
    return Row(
      children: [
        Expanded(
          child: SizedBox(height: 36, child: Center(child: progress)),
        ),
        const SizedBox(width: 12),
        SizedBox(width: em * (4.5 + digits * 1.35), child: label),
      ],
    );
  }
}
