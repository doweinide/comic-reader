import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:go_router/go_router.dart';

import '../providers/reader_controller.dart';
import '../widgets/reader_bookmarks.dart';
import '../widgets/reader_navigation_panel.dart';
import '../widgets/reader_page_actions.dart';
import 'reader_chrome.dart';

/// 书名留在顶栏。多章时，当前章节只在底栏的切章入口显示。
class ReaderTopBar extends ConsumerWidget {
  const ReaderTopBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = MediaQuery.sizeOf(context).width <= readerCompactWidth;
    final (title, chapter, multiple) = ref.watch(
      readerControllerProvider.select(
        (session) => (
          session.comic?.displayTitle.trim() ?? '',
          session.currentChapter,
          session.chapters.length > 1,
        ),
      ),
    );
    final chapterTitle = chapter?.displayTitle.trim() ?? '';
    final heading = title.isEmpty ? chapterTitle : title;
    final caption = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          Tooltip(
            message: heading,
            excludeFromSemantics: true,
            triggerMode: TooltipTriggerMode.manual,
            child: Text(
              heading,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 14 : 16,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
          if (!multiple && chapterTitle.isNotEmpty && chapterTitle != heading)
            Text(
              chapterTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xD9FFFFFF),
                fontSize: 12,
                height: 1.3,
              ),
            ),
        ],
      ),
    );

    return ReaderChrome(
      top: true,
      child: Row(
        key: const ValueKey('reader-top-strip'),
        spacing: compact ? 1 : 6,
        children: [
          ReaderControlButton(
            icon: const Icon(AppIcons.arrowLeft, size: 20),
            label: '退出阅读器',
            onPressed: () => context.pop(),
          ),
          Expanded(
            child:
                AppPageActions.maybeOf(
                  context,
                )?.windowDragBuilder?.call(caption) ??
                caption,
          ),
          ReaderControlButton(
            icon: const Icon(AppIcons.grid, size: 19),
            label: '目录与页面总览',
            onPressed: chapter == null
                ? null
                : () => showReaderNavigation(context, ref),
          ),
          const ReaderBookmarksButton(),
          const ReaderPageActions(),
        ],
      ),
    );
  }
}
