import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../domain/entities/reader_gesture.dart';
import '../../domain/entities/reader_keyboard.dart';
import '../reader_key_bindings.dart';
import 'gesture_row.dart';

/// 全局及漫画级设置共用，同一份映射直接交给阅读器执行。
class ReaderGestureSettings extends StatelessWidget {
  const ReaderGestureSettings({
    super.key,
    required this.mapping,
    required this.onChanged,
  });

  final GestureMapping mapping;
  final ValueChanged<GestureMapping> onChanged;

  static const labels = {
    TapZone.left: '点击左侧',
    TapZone.center: '点击中间',
    TapZone.right: '点击右侧',
    TapZone.topLeft: '点击左上',
    TapZone.topCenter: '点击中上',
    TapZone.topRight: '点击右上',
    TapZone.bottomLeft: '点击左下',
    TapZone.bottomCenter: '点击中下',
    TapZone.bottomRight: '点击右下',
  };

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final six = mapping.layout == TapZoneLayout.six;
    final zones = six
        ? TapZone.values.skip(3).toList()
        : TapZone.values.take(3).toList();
    final widths = [
      mapping.leftBoundary,
      mapping.rightBoundary - mapping.leftBoundary,
      1 - mapping.rightBoundary,
    ];
    final heights = six
        ? [mapping.rowBoundary, 1 - mapping.rowBoundary]
        : [1.0];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppContentRow(
          contentPadding: EdgeInsets.zero,
          title: const Text('点击区域'),
          trailing: SizedBox(
            width: 128,
            child: UiSelect<TapZoneLayout>(
              key: ValueKey(mapping.layout),
              initialValue: mapping.layout,
              selectedOptionBuilder: (_, value) =>
                  Text(value == TapZoneLayout.three ? '三区域' : '六区域'),
              options: const [
                UiOption(value: TapZoneLayout.three, child: Text('三区域')),
                UiOption(value: TapZoneLayout.six, child: Text('六区域')),
              ],
              onChanged: (value) {
                if (value != null) onChanged(mapping.copyWith(layout: value));
              },
            ),
          ),
        ),
        Text(
          '触区覆盖整个画面；RTL 自动互换上一页/下一页。拖动分界调整大小。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: six ? 110 : 64,
          child: Column(
            children: [
              for (var row = 0; row < heights.length; row++)
                Expanded(
                  flex: (heights[row] * 100).round().clamp(1, 100),
                  child: Row(
                    children: [
                      for (var column = 0; column < 3; column++)
                        Expanded(
                          flex: (widths[column] * 100).round().clamp(1, 100),
                          child: Container(
                            margin: const EdgeInsets.all(1),
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHighest,
                            alignment: Alignment.center,
                            child: Text(
                              GestureRow.actionLabels[mapping.actionFor(
                                zones[row * 3 + column],
                              )]!,
                              style: const TextStyle(fontSize: 11),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _boundary(
          '左侧分界',
          mapping.leftBoundary,
          0.1,
          mapping.rightBoundary - 0.1,
          (value) => onChanged(mapping.copyWith(leftBoundary: value)),
        ),
        _boundary(
          '右侧分界',
          mapping.rightBoundary,
          mapping.leftBoundary + 0.1,
          0.9,
          (value) => onChanged(mapping.copyWith(rightBoundary: value)),
        ),
        if (six)
          _boundary(
            '上下分界',
            mapping.rowBoundary,
            0.1,
            0.9,
            (value) => onChanged(mapping.copyWith(rowBoundary: value)),
          ),
        for (final zone in zones)
          GestureRow(
            label: labels[zone]!,
            action: mapping.actionFor(zone),
            onChanged: (action) =>
                onChanged(mapping.withZoneAction(zone, action)),
          ),
        GestureRow(
          label: '双击',
          action: mapping.doubleTap,
          noneLabel:
              platform == TargetPlatform.android ||
                  platform == TargetPlatform.iOS
              ? '框选书签'
              : null,
          onChanged: (action) => onChanged(mapping.copyWith(doubleTap: action)),
        ),
        AppContentRow(
          contentPadding: EdgeInsets.zero,
          title: const Text('长按框选与页面菜单'),
          subtitle: Text(
            mapping.longPressMenu
                ? '原地按住 1.5 秒，拖动框选书签，原地松手打开菜单'
                : '使用下方的自定义长按动作',
          ),
          trailing: UiSwitch(
            value: mapping.longPressMenu,
            onChange: (value) =>
                onChanged(mapping.copyWith(longPressMenu: value)),
          ),
        ),
        if (!mapping.longPressMenu)
          GestureRow(
            label: '长按',
            action: mapping.longPress,
            onChanged: (action) =>
                onChanged(mapping.copyWith(longPress: action)),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: UiButton.ghost(
            onPressed: () => onChanged(const GestureMapping()),
            child: const Text('重置触区与手势'),
          ),
        ),
      ],
    );
  }

  Widget _boundary(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) => Row(
    children: [
      SizedBox(
        width: 72,
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
      Expanded(
        child: AppSlider(
          value: value,
          min: min,
          max: max,
          label: '${(value * 100).round()}%',
          onChanged: onChanged,
        ),
      ),
      SizedBox(
        width: 40,
        child: Text(
          '${(value * 100).round()}%',
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 12),
        ),
      ),
    ],
  );
}

class ReaderKeyboardSettings extends StatelessWidget {
  const ReaderKeyboardSettings({
    super.key,
    required this.mapping,
    required this.isRtl,
    required this.onChanged,
  });

  final ReaderKeyboardMapping mapping;
  final bool isRtl;
  final ValueChanged<ReaderKeyboardMapping> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '选择组合对应的动作；“无操作”禁用该组合。自定义方向键按指定动作执行。',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      for (final binding in readerKeyBindings(mapping, isRtl: isRtl))
        GestureRow(
          label: readerKeyLabel(binding),
          labelWidth: 116,
          action: binding.action,
          onChanged: (action) =>
              onChanged(mapping.set(binding.withAction(action))),
        ),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        children: [
          UiButton.ghost(
            onPressed: () => onChanged(const ReaderKeyboardMapping()),
            child: const Text('重置键位'),
          ),
          UiButton.outline(
            onPressed: () async {
              final binding = await _captureBinding(context);
              if (binding != null) {
                onChanged(
                  mapping.set(binding.withAction(ReaderAction.nextPage)),
                );
              }
            },
            child: const Text('添加组合键'),
          ),
        ],
      ),
    ],
  );

  Future<ReaderKeyBinding?> _captureBinding(BuildContext context) =>
      showUiDialog<ReaderKeyBinding>(
        context: context,
        barrierDismissible: true,
        builder: (context) => Material(
          type: MaterialType.transparency,
          child: Focus(
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent ||
                  isReaderModifier(event.logicalKey)) {
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.escape) {
                Navigator.pop(context);
              } else {
                Navigator.pop(context, readerBindingForEvent(event));
              }
              return KeyEventResult.handled;
            },
            child: UiDialog(
              title: const Text('按下组合键'),
              constraints: const BoxConstraints(maxWidth: 400),
              actions: [
                UiButton.ghost(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
              ],
              child: const Text(
                '可同时按住 Ctrl、Shift、Alt 或 ⌘ / Meta。Esc 取消。已有组合将替换为下一页，之后可修改动作。',
              ),
            ),
          ),
        ),
      );
}
