import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import '../../domain/entities/reader_gesture.dart';

/// 手势映射行（阅读器内面板 / 全局阅读设置共用）
class GestureRow extends StatelessWidget {
  const GestureRow({
    super.key,
    required this.label,
    required this.action,
    required this.onChanged,
    this.labelWidth = 72,
    this.noneLabel,
  });

  final String label;
  final double labelWidth;
  final ReaderAction action;
  final String? noneLabel;
  final ValueChanged<ReaderAction> onChanged;

  static const actionLabels = {
    ReaderAction.nextPage: '下一页',
    ReaderAction.previousPage: '上一页',
    ReaderAction.nextChapter: '下一章',
    ReaderAction.previousChapter: '上一章',
    ReaderAction.toggleMenu: '菜单',
    ReaderAction.toggleZoom: '缩放',
    ReaderAction.favoritePage: '切换本页书签',
    ReaderAction.none: '无操作',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onDark = theme.brightness == Brightness.dark;
    final labelColor = onDark
        ? Colors.white70
        : theme.colorScheme.onSurfaceVariant;
    final effective = actionLabels.containsKey(action)
        ? action
        : ReaderAction.none;
    String labelFor(ReaderAction action) =>
        action == ReaderAction.none && noneLabel != null
        ? noneLabel!
        : actionLabels[action]!;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(
              label,
              style: TextStyle(color: labelColor, fontSize: 13),
            ),
          ),
          Expanded(
            child: UiSelect<ReaderAction>(
              key: ValueKey(effective),
              initialValue: effective,
              selectedOptionBuilder: (_, value) => Text(labelFor(value)),
              options: [
                for (final action in actionLabels.keys)
                  UiOption(value: action, child: Text(labelFor(action))),
              ],
              onChanged: (value) {
                if (value != null) onChanged(value);
              },
            ),
          ),
        ],
      ),
    );
  }
}
