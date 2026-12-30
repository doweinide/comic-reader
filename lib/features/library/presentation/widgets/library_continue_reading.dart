import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_starter/app/router/reader_navigation.dart';
import 'package:flutter_starter/app/router/reader_opening_motion.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/theme/app_colors.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_list_item.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart'
    show chaptersByComicProvider;
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/overflow_marquee.dart';

import '../../domain/entities/chapter.dart';
import 'continue_reading_button.dart';
import 'desktop_continue_reading_bar.dart';
import 'shelf_continue_reading_visibility.dart';

/// 顶部续读卡独立订阅最近阅读，书架列表继续使用自身的进度查询。
class ShelfContinueReading extends ConsumerWidget {
  const ShelfContinueReading({super.key, required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(_latestPublicComicProvider).valueOrNull;
    if (item == null) return const SizedBox.shrink();
    final feature = _ContinueReadingFeature(
      key: const ValueKey('shelf-continue-reading'),
      item: item,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShelfContinueReadingMarker(child: feature),
        SizedBox(height: compact ? 14 : 20),
      ],
    );
  }
}

final _latestPublicComicProvider = StreamProvider.autoDispose<ComicListItem?>((
  ref,
) {
  return ref
      .watch(comicRepositoryProvider)
      .watchHistory(limit: 1, excludePrivate: true)
      .map((items) => items.firstOrNull);
});

final _latestPublicProgressProvider =
    FutureProvider.autoDispose<ReadingProgress?>((ref) async {
      final comic = ref.watch(_latestPublicComicProvider).valueOrNull?.comic;
      if (comic == null) return null;
      final repository = ref.watch(readingProgressRepositoryProvider);
      return (await repository.getProgress(comic.id)).dataOrNull;
    });

({String? title, Chapter? chapter, int? page}) _watchResume(
  WidgetRef ref,
  ComicListItem item,
) {
  final latest = ref.watch(_latestPublicProgressProvider).valueOrNull;
  final progress = latest?.comicId == item.comic.id ? latest : null;
  final chapters = ref
      .watch(chaptersByComicProvider(item.comic.id))
      .valueOrNull;
  final chapter = chapters
      ?.where((c) => c.id == progress?.chapterId)
      .firstOrNull;
  final chapterTitle = chapter?.displayTitle;
  return (
    title: chapterTitle == item.comic.displayTitle ? null : chapterTitle,
    chapter: chapter,
    page: progress == null ? null : progress.page + 1,
  );
}

class _ContinueReadingFeature extends ConsumerWidget {
  const _ContinueReadingFeature({super.key, required this.item});

  final ComicListItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comic = item.comic;
    final resume = _watchResume(ref, item);
    final scheme = Theme.of(context).colorScheme;
    final page = resume.page;
    final total = resume.chapter?.pageCount ?? 0;
    final pageLabel = page == null
        ? null
        : total > 0
        ? '第 $page / $total 页'
        : '第 $page 页';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 540;
        final dark = scheme.brightness == Brightness.dark;
        final showArtwork = constraints.maxWidth >= 680;
        final coverWidth = compact ? 72.0 : 104.0;
        final inset = compact ? 12.0 : 20.0;
        final gap = compact ? 14.0 : 24.0;
        final radius = BorderRadius.circular(compact ? 9 : 11);
        // 让书名和操作停在背景图的淡出区域，避免长标题与封面重叠。
        final available =
            constraints.maxWidth * (showArtwork ? .60 : 1) -
            inset * 2 -
            coverWidth -
            gap;
        final textWidth = available.clamp(0.0, 720.0);
        final actionFont = MediaQuery.textScalerOf(context).scale(13);
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.comic.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 17 : 24,
                height: 1.25,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            if (resume.title != null || pageLabel != null)
              Padding(
                padding: EdgeInsets.only(top: compact ? 5 : 8),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    fontSize: compact ? 11 : 13,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 2,
                    children: [
                      if (resume.title case final chapter?)
                        Text(
                          chapter,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (pageLabel != null) Text(pageLabel),
                    ],
                  ),
                ),
              ),
            SizedBox(height: compact ? 10 : 18),
            _actions(
              context,
              compact: compact,
              short: textWidth < 210 * actionFont / 13,
              showPlay: textWidth >= 4 * actionFont + 90,
            ),
          ],
        );
        final cover = ExcludeSemantics(
          child: Container(
            width: coverWidth,
            height: coverWidth * 1.36,
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .28 : .16),
                  offset: const Offset(0, 5),
                  blurRadius: 12,
                  spreadRadius: -2,
                ),
              ],
            ),
            child: ComicCover(
              comicId: comic.id,
              coverPath: comic.coverPath,
              borderRadius: radius,
            ),
          ),
        );
        return Stack(
          children: [
            Positioned.fill(
              child: _background(
                compact: compact,
                dark: dark,
                showArtwork: showArtwork,
              ),
            ),
            Padding(
              padding: EdgeInsets.all(inset),
              child: Row(
                children: [
                  cover,
                  SizedBox(width: gap),
                  SizedBox(width: textWidth, child: content),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _background({
    required bool compact,
    required bool dark,
    required bool showArtwork,
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(compact ? 16 : 20),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF392D37), Color(0xFF292A35), Color(0xFF343543)]
              : const [Color(0xFFFCE6E8), Color(0xFFF5EDF3), Color(0xFFE2E7F6)],
        ),
      ),
      child: showArtwork
          ? ComicCoverBackdrop(
              comicId: item.comic.id,
              fade: LinearGradient(
                colors: [
                  Colors.transparent,
                  Colors.white.withValues(alpha: .05),
                  Colors.white.withValues(alpha: dark ? .64 : .84),
                ],
                stops: const [0, .26, 1],
              ),
            )
          : null,
    ),
  );

  Widget _actions(
    BuildContext context, {
    required bool compact,
    required bool short,
    required bool showPlay,
  }) => Wrap(
    spacing: compact ? 4 : 10,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      UiButton(
        backgroundColor: AppColors.primary,
        hoverBackgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        borderRadius: BorderRadius.circular(32),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 18,
          vertical: 6,
        ),
        leading: showPlay ? const Icon(AppIcons.playFill, size: 16) : null,
        onPressed: () => openComicReader(context, item.comic.id),
        child: const Text('继续阅读'),
      ),
      if (short)
        Tooltip(
          message: '漫画详情',
          child: UiIconButton.ghost(
            icon: const Icon(AppIcons.chevronRight, semanticLabel: '漫画详情'),
            onPressed: () => openComicDetail(context, item.comic.id),
          ),
        )
      else
        UiButton.ghost(
          borderRadius: BorderRadius.circular(32),
          foregroundColor: Theme.of(context).colorScheme.onSurface,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          trailing: const Icon(AppIcons.chevronRight, size: 13),
          onPressed: () => openComicDetail(context, item.comic.id),
          child: const Text('漫画详情'),
        ),
    ],
  );
}

/// The branch stays mounted while the reading bar slides over it.
class LibraryContinueReadingLayout extends ConsumerWidget {
  const LibraryContinueReadingLayout({
    super.key,
    this.compact = false,
    this.enabled = true,
    this.visible = true,
    required this.child,
  });

  static const _mobileOverlap = 18.0;
  final bool compact;
  final bool enabled;
  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = enabled
        ? ref.watch(_latestPublicComicProvider).valueOrNull
        : null;
    return _ReadingBarTransition(
      visible: visible && item != null,
      compact: compact,
      reduceMotion: compact
          ? !canPlayReaderOpening(context)
          : MediaQuery.disableAnimationsOf(context),
      body: child,
      bar: item == null
          ? null
          : Consumer(
              builder: (context, ref, _) => _content(context, ref, item),
            ),
    );
  }

  Widget _content(BuildContext context, WidgetRef ref, ComicListItem item) {
    final comic = item.comic;
    final resume = _watchResume(ref, item);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final page = resume.page;
    final total = resume.chapter?.pageCount ?? 0;
    if (compact) {
      final radius = BorderRadius.circular(18);
      final dark = theme.brightness == Brightness.dark;
      return SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 3, 16, 8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: colors.shadow.withValues(alpha: dark ? .22 : .06),
                  blurRadius: 14,
                  offset: const Offset(0, -3),
                ),
                BoxShadow(
                  color: colors.shadow.withValues(alpha: dark ? .32 : .10),
                  blurRadius: 16,
                  spreadRadius: -2,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Material(
              key: const ValueKey('mobile-continue-reading'),
              color: theme.cardColor,
              borderRadius: radius,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(9, 5, 6, 5),
                child: Row(
                  children: [
                    Expanded(
                      child: UiSelectionArea(
                        child: InkWell(
                          borderRadius: radius,
                          onTap: () => openComicDetail(context, comic.id),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 36,
                                height: 44,
                                child: ComicCover(
                                  comicId: comic.id,
                                  coverPath: comic.coverPath,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    OverflowMarquee(
                                      comic.displayTitle,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        height: 1.25,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (page != null)
                                      Text(
                                        total > 0
                                            ? '第 $page 页 · 共 $total 页'
                                            : '第 $page 页',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          height: 1.35,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('continue-reading-history'),
                      tooltip: '最近浏览',
                      onPressed: () => context.go(AppRoutes.history),
                      color: colors.onSurfaceVariant,
                      icon: const Icon(AppIcons.history, size: 20),
                    ),
                    ContinueReadingButton(
                      compact: true,
                      onPressed: () => openComicReader(context, comic.id),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return DesktopContinueReadingBar(
      key: ValueKey(comic.id),
      comic: comic,
      chapter: resume.chapter,
      chapterTitle: resume.title,
      page: page,
    );
  }
}

/// Reserve the bar's height only once it lands. Reversing mid-flight keeps
/// the shelf behind it, without exposing a blank strip or reflowing the grid.
class _ReadingBarTransition extends StatefulWidget {
  const _ReadingBarTransition({
    required this.visible,
    required this.compact,
    required this.reduceMotion,
    required this.body,
    required this.bar,
  });

  final bool visible;
  final bool compact;
  final bool reduceMotion;
  final Widget body;
  final Widget? bar;

  @override
  State<_ReadingBarTransition> createState() => _ReadingBarTransitionState();
}

class _ReadingBarTransitionState extends State<_ReadingBarTransition>
    with SingleTickerProviderStateMixin {
  static const _gradientHeight = 28.0;

  late final _progress = AnimationController(
    vsync: this,
    animationBehavior: AnimationBehavior.preserve,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 160),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_ReadingBarTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible ||
        oldWidget.reduceMotion != widget.reduceMotion ||
        (oldWidget.bar != null && widget.bar == null)) {
      _sync();
    }
  }

  void _sync() {
    // animateTo/Back scale the duration by the remaining distance on reversal.
    if (widget.reduceMotion || widget.bar == null) {
      _progress.value = widget.visible ? 1 : 0;
    } else if (widget.visible) {
      _progress.animateTo(1, curve: Curves.easeOutCubic);
    } else {
      _progress.animateBack(0, curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final backdrop = compact && widget.bar != null
        ? _mobileBackdrop(Theme.of(context).colorScheme.surface)
        : null;
    final body = LayoutId(id: _Slot.body, child: widget.body);
    return AnimatedBuilder(
      animation: _progress,
      child: RepaintBoundary(child: widget.bar),
      builder: (context, child) {
        final value = _progress.value;
        final settled = widget.visible && _progress.isCompleted;
        final inactive = !widget.visible || value == 0;
        return CustomMultiChildLayout(
          delegate: _ReadingBarLayout(reserve: settled, compact: compact),
          children: [
            body,
            if (widget.bar != null && (widget.visible || value > 0))
              LayoutId(
                id: _Slot.bar,
                child: RepaintBoundary(
                  child: ExcludeSemantics(
                    excluding: inactive,
                    child: _slide(
                      value,
                      AbsorbPointer(absorbing: inactive, child: child),
                      backdrop,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _slide(double value, Widget child, Widget? backdrop) {
    final distance = 1 - value;
    // Keep the surface opaque as it passes over book titles and artwork.
    final slide = FractionalTranslation(
      translation: Offset(0, distance),
      child: backdrop == null
          ? child
          : Transform.scale(
              alignment: Alignment.bottomCenter,
              scale: 1 - .03 * distance,
              child: child,
            ),
    );
    if (backdrop == null) return slide;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: LibraryContinueReadingLayout._mobileOverlap - _gradientHeight,
          child: Opacity(opacity: value, child: backdrop),
        ),
        slide,
      ],
    );
  }

  Widget _mobileBackdrop(Color surface) {
    return IgnorePointer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _gradientHeight,
            child: DecoratedBox(
              key: const ValueKey('mobile-continue-gradient'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .38, .8, 1],
                  colors: [
                    surface.withValues(alpha: 0),
                    surface.withValues(alpha: .14),
                    surface.withValues(alpha: .82),
                    surface,
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: ColoredBox(color: surface)),
        ],
      ),
    );
  }
}

enum _Slot { body, bar }

class _ReadingBarLayout extends MultiChildLayoutDelegate {
  _ReadingBarLayout({required this.reserve, required this.compact});

  final bool reserve;
  final bool compact;

  @override
  void performLayout(Size size) {
    var height = size.height;
    if (hasChild(_Slot.bar)) {
      final bar = layoutChild(
        _Slot.bar,
        BoxConstraints.loose(size).tighten(width: size.width),
      );
      positionChild(_Slot.bar, Offset(0, size.height - bar.height));
      if (reserve) {
        final overlap = compact
            ? LibraryContinueReadingLayout._mobileOverlap
            : 0.0;
        height -= (bar.height - overlap).clamp(0.0, size.height);
      }
    }
    layoutChild(_Slot.body, BoxConstraints.tight(Size(size.width, height)));
  }

  @override
  bool shouldRelayout(_ReadingBarLayout oldDelegate) =>
      oldDelegate.reserve != reserve || oldDelegate.compact != compact;
}
