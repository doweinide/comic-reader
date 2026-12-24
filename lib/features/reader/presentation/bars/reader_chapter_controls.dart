import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../providers/reader_controller.dart';
import 'reader_chrome.dart';

/// 章节切换区独立订阅章节状态，阅读进度变化时复用按钮及菜单。
class ReaderChapterControls extends ConsumerStatefulWidget {
  const ReaderChapterControls({super.key});

  @override
  ConsumerState<ReaderChapterControls> createState() =>
      _ReaderChapterControlsState();
}

class _ReaderChapterControlsState extends ConsumerState<ReaderChapterControls> {
  bool _chapterNoticeOpen = false;

  @override
  Widget build(BuildContext context) {
    final (chapters, currentIndex, currentTitle) = ref.watch(
      readerControllerProvider.select(
        (session) => (
          session.chapters,
          session.chapterIndex,
          session.currentChapter?.displayTitle,
        ),
      ),
    );
    final width = MediaQuery.sizeOf(context).width;
    final controller = ref.read(readerControllerProvider.notifier);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 330),
      child: Row(
        children: [
          ReaderControlButton(
            label: '上一章',
            icon: const Icon(AppIcons.skipBack, size: 17),
            onPressed: () => _navigate(previous: true),
          ),
          Expanded(
            child: UiMenu(
              menuAnchor: Alignment.bottomLeft,
              childAnchor: Alignment.topLeft,
              intrinsicWidth: false,
              itemsBuilder: () => [
                for (var i = 0; i < chapters.length; i++)
                  UiMenuItem(
                    child: Text(chapters[i].displayTitle),
                    selected: i == currentIndex,
                    onPressed: () => controller.jumpToChapter(i),
                  ),
              ],
              builder: (context, menu) => UiButton.ghost(
                key: const ValueKey('reader-chapter-selector'),
                width: double.infinity,
                expands: true,
                size: readerToolbarControlSize(width),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                borderRadius: BorderRadius.circular(22),
                backgroundColor: Colors.transparent,
                hoverBackgroundColor: const Color(0x22FFFFFF),
                onPressed: chapters.isEmpty ? null : menu.toggle,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final short =
                              constraints.maxWidth <
                              MediaQuery.textScalerOf(context).scale(13) * 5;
                          final title = currentTitle ?? '选择章节';
                          return Tooltip(
                            message: title,
                            excludeFromSemantics: true,
                            child: Text(
                              short && currentIndex >= 0
                                  ? '${currentIndex + 1}/${chapters.length}'
                                  : title,
                              semanticsLabel: title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFFF6F6F8),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 3),
                    const Icon(AppIcons.chevronDown, size: 14),
                  ],
                ),
              ),
            ),
          ),
          ReaderControlButton(
            label: '下一章',
            icon: const Icon(AppIcons.skipForward, size: 17),
            onPressed: () => _navigate(previous: false),
          ),
        ],
      ),
    );
  }

  Future<void> _navigate({required bool previous}) async {
    if (_chapterNoticeOpen) return;
    final session = ref.read(readerControllerProvider);
    final controller = ref.read(readerControllerProvider.notifier);
    if (previous ? session.hasPreviousChapter : session.hasNextChapter) {
      await (previous
          ? controller.previousChapter()
          : controller.nextChapter());
      return;
    }
    _chapterNoticeOpen = true;
    try {
      await AppDialog.show(
        context,
        title: previous ? '没有上一章' : '没有下一章',
        content: previous ? '已经是第一章了。' : '已经是最后一章了。',
      );
    } finally {
      _chapterNoticeOpen = false;
    }
  }
}
