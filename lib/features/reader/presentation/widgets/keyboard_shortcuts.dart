import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/reader_config.dart';
import '../../domain/entities/reader_gesture.dart';
import '../providers/reader_controller.dart';
import '../reader_key_bindings.dart';
import '../../../../shared/widgets/app_toast.dart';
import 'reader_bookmarks.dart';

/// 默认方向键随 RTL 镜像，自定义组合按指定动作执行。
class KeyboardShortcuts extends ConsumerWidget {
  const KeyboardShortcuts({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Focus(
    autofocus: true,
    onKeyEvent: (node, event) {
      if (event is! KeyDownEvent || isReaderModifier(event.logicalKey)) {
        return KeyEventResult.ignored;
      }
      // 对话框/输入框持有键盘时，不将页码编辑、文字输入解释为翻页。
      if (ModalRoute.of(context)?.isCurrent == false) {
        return KeyEventResult.ignored;
      }
      final focusContext = FocusManager.instance.primaryFocus?.context;
      if (focusContext?.widget is EditableText ||
          focusContext?.findAncestorWidgetOfExactType<EditableText>() != null) {
        return KeyEventResult.ignored;
      }
      final config = ref.read(readerControllerProvider).config;
      final chord = readerBindingForEvent(event).chord;
      final bindings = readerKeyBindings(
        config.keyboard,
        isRtl: config.direction == ReadingDirection.rtl,
      );
      for (final binding in bindings) {
        if (binding.chord != chord) continue;
        if (binding.action == ReaderAction.none) return KeyEventResult.handled;
        unawaited(() async {
          try {
            if (binding.action == ReaderAction.favoritePage) {
              final session = ref.read(readerControllerProvider);
              final chapter = session.currentChapter;
              if (session.comic == null ||
                  chapter == null ||
                  session.loading ||
                  session.isPreviewing) {
                return;
              }
              await setReaderBookmarkWithUndo(
                context,
                ref,
                comicId: session.comic!.id,
                chapterId: chapter.id,
                page: session.displayPageIndex,
                marked: !session.favoritePages.contains((
                  chapter.path,
                  session.displayPageIndex,
                )),
              );
              return;
            }
            await ref
                .read(readerControllerProvider.notifier)
                .executeAction(binding.action);
          } catch (error) {
            if (context.mounted) AppToast.error(context, '操作失败：$error');
          }
        }());
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: child,
  );
}
