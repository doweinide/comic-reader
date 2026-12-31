import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../library/presentation/providers/bookmark_thumb_bytes.dart';
import '../../../library/domain/entities/reading_progress.dart';
import '../../domain/entities/reader_config.dart';
import '../providers/reader_controller.dart';
import '../reader_image_utils.dart';
import '../settings/reader_settings_panel.dart';
import '../settings/reader_settings_shared.dart';
import '../widgets/reader_navigation_panel.dart';
import '../widgets/reader_bookmarks.dart';
import 'reader_chapter_controls.dart';
import 'reader_chrome.dart';

/// 悬浮控制条：物理页进度、章节选择和阅读操作分组。
class ReaderBottomBar extends ConsumerStatefulWidget {
  const ReaderBottomBar({super.key});

  @override
  ConsumerState<ReaderBottomBar> createState() => ReaderBottomBarState();
}

class ReaderBottomBarState extends ConsumerState<ReaderBottomBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(readerControllerProvider.notifier);
    final (
      mode,
      multiple,
      comicId,
      chapter,
      pageCount,
      displayPage,
      visiblePart,
      isPreviewing,
      favorite,
    ) = ref.watch(
      readerControllerProvider.select((session) {
        final chapter = session.currentChapter;
        final page = session.displayPageIndex;
        return (
          session.config.mode,
          session.chapters.length > 1,
          session.comic?.id,
          chapter,
          session.pages.length,
          page,
          session.visiblePagePart,
          session.isPreviewing,
          chapter != null && session.isPageFavorite(chapter.path, page),
        );
      }),
    );
    final width = MediaQuery.sizeOf(context).width;
    final compact = width <= readerCompactWidth;
    final controlSize = readerToolbarControlSize(width);
    final lastPage = math.max(1, pageCount).toDouble();
    final sliderValue = (_dragValue ?? (displayPage + 1).toDouble()).clamp(
      1.0,
      lastPage,
    );
    final partLabel = switch (visiblePart) {
      ReadingPagePart.full => '',
      ReadingPagePart.left => ' · 左半',
      ReadingPagePart.right => ' · 右半',
    };
    final padding = MediaQuery.paddingOf(context);
    final inset = readerChromeInset(width);
    final available =
        width - math.max(inset, padding.left) - math.max(inset, padding.right);
    final counterWidth = partLabel.isNotEmpty
        ? 96.0
        : compact
        ? 64.0
        : 72.0;
    final showLabel =
        available >= 432 && MediaQuery.textScalerOf(context).scale(12) <= 14;
    final modeWidth = showLabel ? 96.0 : controlSize.extent;
    final actionWidth = modeWidth + 2 * controlSize.extent;
    const separatorWidth = 17.0;
    // Leave room for a usable track even with a half-page label or side insets.
    final twoRows =
        multiple ||
        available - counterWidth - actionWidth - separatorWidth < 88;

    final progress = SizedBox(
      height: controlSize.extent,
      child: Row(
        children: [
          Expanded(
            child: AppSlider(
              showTooltip: false,
              inactiveColor: const Color(0x52FFFFFF),
              thumbColor: Colors.white,
              value: sliderValue,
              min: 1,
              max: lastPage,
              divisions: pageCount > 1 ? pageCount - 1 : null,
              label: '第 ${sliderValue.round()} 页，共 $pageCount 页$partLabel',
              onChangeStart: pageCount == 0
                  ? null
                  : (value) => setState(() => _dragValue = value),
              onChanged: pageCount == 0
                  ? null
                  : (value) {
                      setState(() => _dragValue = value);
                      controller.previewPageThrottled((value - 1).round());
                    },
              onChangeEnd: pageCount == 0
                  ? null
                  : (_) {
                      controller.commitCurrentPage();
                      if (mounted) setState(() => _dragValue = null);
                    },
            ),
          ),
          Tooltip(
            message: '输入页码跳转$partLabel',
            child: UiButton.ghost(
              key: const ValueKey('reader-page-counter'),
              width: counterWidth,
              expands: true,
              size: controlSize,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              hoverBackgroundColor: const Color(0x12FFFFFF),
              onPressed: pageCount == 0
                  ? null
                  : () => showReaderNavigation(context, ref, pageOnly: true),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${pageCount == 0 ? 0 : sliderValue.round()}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text: ' / $pageCount$partLabel',
                        style: const TextStyle(color: Color(0xFFB6B6C0)),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  style: const TextStyle(
                    color: Color(0xFFF6F6F8),
                    fontSize: 13,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final actions = Builder(
      builder: (context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ReaderModeButton(
            mode: mode,
            controlSize: controlSize,
            showLabel: showLabel,
            width: modeWidth,
            onPressed: () => _chooseMode(context, mode),
          ),
          ReaderControlButton(
            label: favorite ? '移除本页书签' : '添加本页书签',
            selected: favorite,
            icon: AppHeartIcon(filled: favorite, size: 20),
            onPressed:
                comicId == null ||
                    chapter == null ||
                    pageCount == 0 ||
                    isPreviewing
                ? null
                : () => setReaderBookmarkWithUndo(
                    context,
                    ref,
                    comicId: comicId,
                    chapterId: chapter.id,
                    page: displayPage,
                    marked: !favorite,
                  ),
          ),
          ReaderControlButton(
            label: '阅读设置',
            icon: const Icon(AppIcons.sliders, size: 19),
            onPressed: () => _openSettingsPanel(context),
          ),
        ],
      ),
    );

    return ReaderChrome(
      twoRows: twoRows,
      trailingWidth:
          counterWidth + (twoRows ? 0 : actionWidth + separatorWidth),
      previewFraction: pageCount > 1 ? (sliderValue - 1) / (pageCount - 1) : 0,
      preview: _dragValue != null && chapter != null && pageCount > 0
          ? _ReaderScrubPreview(
              path: chapter.path,
              page: sliderValue.round() - 1,
            )
          : null,
      child: twoRows
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                progress,
                const SizedBox(height: 5),
                SizedBox(
                  height: controlSize.extent,
                  child: Row(
                    mainAxisAlignment: multiple
                        ? MainAxisAlignment.spaceBetween
                        : MainAxisAlignment.center,
                    children: [
                      if (multiple)
                        const Flexible(child: ReaderChapterControls()),
                      actions,
                    ],
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: progress),
                const SizedBox(
                  width: separatorWidth,
                  height: 18,
                  child: VerticalDivider(
                    width: separatorWidth,
                    color: Color(0x38FFFFFF),
                  ),
                ),
                actions,
              ],
            ),
    );
  }

  Future<void> _chooseMode(BuildContext context, ReaderMode current) async {
    final comicId = ref.read(readerControllerProvider).comic?.id;
    final mode = await showUiDialog<ReaderMode>(
      context: context,
      builder: (dialogContext) => Theme(
        data: AppTheme.dark(),
        child: AppUiTheme(
          child: UiDialog(
            title: const Text('阅读模式'),
            constraints: const BoxConstraints(maxWidth: 430),
            child: ReaderModeOptions(
              compact: true,
              mode: current,
              onChanged: (mode) => Navigator.pop(dialogContext, mode),
            ),
          ),
        ),
      ),
    );
    if (!mounted || mode == null || mode == current) return;
    final session = ref.read(readerControllerProvider);
    if (session.comic?.id != comicId) return;
    await ref
        .read(readerControllerProvider.notifier)
        .updateConfig(
          session.config.copyWith(
            mode: mode,
            fit: ReaderConfig.defaultFitFor(mode),
          ),
        );
  }

  void _openSettingsPanel(BuildContext context) {
    Widget panel(BuildContext dialogContext) => ReaderSettingsPanel(
      onOpenAllSettings: () {
        Navigator.pop(dialogContext);
        if (context.mounted) context.push(AppRoutes.readingSettings);
      },
    );
    if (useUiBottomSheet(context)) {
      showUiDialog<void>(context: context, builder: panel);
      return;
    }
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭阅读设置',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (dialogContext, _, _) {
        final screen = MediaQuery.sizeOf(dialogContext);
        final compact = screen.width <= readerCompactWidth;
        final inset = readerChromeInset(screen.width);
        final controlHeight = readerToolbarControlSize(screen.width).extent;
        final bottom = inset + controlHeight * 2 + 30;
        return SafeArea(
          child: Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsets.fromLTRB(inset, 64, inset, bottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: compact ? screen.width - inset * 2 : 350,
                  maxHeight: math.max(0, screen.height - bottom - 64),
                ),
                child: Theme(
                  data: AppTheme.dark(),
                  child: AppUiTheme(
                    child: UiPopoverSurface(child: panel(dialogContext)),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }
}

class _ReaderModeButton extends StatelessWidget {
  const _ReaderModeButton({
    required this.mode,
    required this.controlSize,
    required this.showLabel,
    required this.width,
    required this.onPressed,
  });

  final ReaderMode mode;
  final UiControlSize controlSize;
  final bool showLabel;
  final double width;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = context.theme.colors.primary;
    return Tooltip(
      message: '切换阅读模式',
      child: Semantics(
        label: '当前阅读模式：${mode.label}',
        child: UiButton.ghost(
          key: const ValueKey('reader-mode-selector'),
          width: width,
          size: controlSize,
          padding: EdgeInsets.zero,
          borderRadius: BorderRadius.circular(24),
          backgroundColor: Colors.transparent,
          hoverBackgroundColor: const Color(0x1AFFFFFF),
          foregroundColor: Colors.white,
          onPressed: onPressed,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              Icon(readerModeIcon(mode), size: 19, color: accent),
              if (showLabel)
                Flexible(
                  child: Text(
                    mode.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReaderScrubPreview extends ConsumerWidget {
  const _ReaderScrubPreview({required this.path, required this.page});
  final String path;
  final int page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ComicFileRules.isPdfPath(path)
        ? watchReaderPdfPreview(ref, path, page)
        : ref.watch(pageBytesProvider((path, page)));
    final compact = MediaQuery.sizeOf(context).width <= readerCompactWidth;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return IgnorePointer(
      child: ReaderGlass(
        color: const Color(0xFF1C1D22),
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SizedBox(
                width: double.infinity,
                height: compact
                    ? readerCompactScrubImageHeight
                    : readerScrubImageHeight,
                child: bytes.when(
                  loading: () => const Center(
                    child: SizedBox.square(
                      dimension: 14,
                      child: UiLoading(size: UiLoadingSize.small),
                    ),
                  ),
                  error: (_, _) => const Icon(AppIcons.imageOff, size: 20),
                  data: (bytes) => LayoutBuilder(
                    builder: (context, constraints) => Image(
                      image: readerImageProvider(
                        bytes,
                        cacheWidth: (constraints.maxWidth * pixelRatio)
                            .ceil()
                            .clamp(1, 640),
                        cacheHeight: (constraints.maxHeight * pixelRatio)
                            .ceil()
                            .clamp(1, 640),
                      ),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) =>
                          const Icon(AppIcons.imageOff, size: 20),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '第 ${page + 1} 页',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                height: 1.4,
                color: Color(0xFFEEEEEE),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
