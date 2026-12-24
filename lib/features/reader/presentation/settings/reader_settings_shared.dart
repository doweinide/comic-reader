import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import '../../domain/entities/reader_config.dart';

IconData readerModeIcon(ReaderMode mode) => switch (mode) {
  ReaderMode.single => AppIcons.rectangleVertical,
  ReaderMode.doublePage => AppIcons.bookOpen,
  ReaderMode.adaptive => AppIcons.layers,
  ReaderMode.continuous => AppIcons.list,
};

String readerDirectionLabel(ReadingDirection direction) => switch (direction) {
  ReadingDirection.ltr => '从左向右 →',
  ReadingDirection.rtl => '从右向左 ←',
  ReadingDirection.vertical => '从上向下 ↓',
};

String readerPageFitLabel(PageFit fit) => switch (fit) {
  PageFit.screen => '适应屏幕',
  PageFit.width => '适应宽度',
  PageFit.height => '适应高度',
  PageFit.original => '原始尺寸',
  PageFit.smart => '智能适配',
};

String readerZoomScaleLabel(double scale) => '${(scale * 100).round()}%';

class ReaderChoiceRow<T> extends StatelessWidget {
  const ReaderChoiceRow({
    super.key,
    required this.title,
    required this.value,
    required this.values,
    required this.labelOf,
    required this.onChanged,
    required this.contentPadding,
  });

  final Widget title;
  final T value;
  final List<T> values;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) => AppContentRow(
    contentPadding: contentPadding,
    title: title,
    trailing: UiSelect<T>(
      key: ValueKey(value),
      minWidth: 128,
      initialValue: value,
      selectedOptionBuilder: (_, selected) => Text(labelOf(selected)),
      options: [
        for (final option in values)
          UiOption(value: option, child: Text(labelOf(option))),
      ],
      onChanged: (selected) {
        if (selected != null) onChanged(selected);
      },
    ),
  );
}

/// 同一组模式在全局偏好与阅读浮层中使用，选择后立即沿原配置链路保存。
class ReaderModeOptions extends StatelessWidget {
  const ReaderModeOptions({
    super.key,
    required this.mode,
    required this.onChanged,
    this.compact = false,
  });

  final ReaderMode mode;
  final ValueChanged<ReaderMode> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth - (compact ? 0 : 8);
        final wrap = !compact && availableWidth < 300;
        final gap = compact ? 6.0 : 2.0;
        final columns = wrap ? 2 : 4;
        final content = Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final value in ReaderMode.values)
              SizedBox(
                width: (availableWidth - (columns - 1) * gap) / columns,
                child: Semantics(
                  selected: mode == value,
                  button: true,
                  label: value.label,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(compact ? 9 : 999),
                      border: compact
                          ? Border.all(
                              color: mode == value
                                  ? colors.primary
                                  : colors.border,
                            )
                          : null,
                    ),
                    child: UiButton.ghost(
                      expands: true,
                      width: double.infinity,
                      height: compact ? 56 : null,
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      borderRadius: BorderRadius.circular(compact ? 9 : 999),
                      backgroundColor: mode == value
                          ? colors.primary.withValues(alpha: .13)
                          : compact
                          ? colors.background
                          : Colors.transparent,
                      foregroundColor: mode == value ? colors.primary : null,
                      onPressed: () => onChanged(value),
                      child: compact
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  readerModeIcon(value),
                                  size: 20,
                                  color: mode == value
                                      ? colors.primary
                                      : colors.mutedForeground,
                                ),
                                const SizedBox(height: 4),
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      value.label,
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: mode == value
                                            ? colors.primary
                                            : colors.mutedForeground,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(readerModeIcon(value), size: 15),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    value.label,
                                    style: const TextStyle(fontSize: 12),
                                    maxLines: 1,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
          ],
        );
        if (compact) return content;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colors.background.withValues(alpha: .4),
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Padding(padding: const EdgeInsets.all(3), child: content),
        );
      },
    );
  }
}

Future<void> showReaderSettingsEditor(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) => showUiDialog<void>(
  context: context,
  builder: (dialogContext) => Material(
    type: MaterialType.transparency,
    child: UiDialog(
      title: Text(title),
      constraints: const BoxConstraints(maxWidth: 510),
      actions: [
        UiButton.secondary(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('完成'),
        ),
      ],
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(dialogContext).height * .65,
        ),
        child: SingleChildScrollView(child: builder(dialogContext)),
      ),
    ),
  ),
);

/// 四边边距裁切滑条（阅读器内面板 / 全局阅读设置共用）
class CropMarginsEditor extends StatelessWidget {
  const CropMarginsEditor({
    super.key,
    required this.margins,
    required this.onChanged,
    this.labelColor,
  });

  final CropMargins margins;
  final ValueChanged<CropMargins> onChanged;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onDark = theme.brightness == Brightness.dark;
    final titleColor =
        labelColor ??
        (onDark ? Colors.white : theme.textTheme.bodyLarge?.color);
    final mutedColor =
        labelColor ??
        (onDark ? Colors.white70 : theme.colorScheme.onSurfaceVariant);
    final valueColor = theme.colorScheme.primary;

    return Padding(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '边距裁切',
            style: TextStyle(
              color: titleColor,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '手动裁掉页面四周空白',
            style: TextStyle(
              color: mutedColor.withValues(alpha: 0.9),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 6),
          for (final (label, value, apply) in [
            ('左', margins.left, (double v) => margins.copyWith(left: v)),
            ('上', margins.top, (double v) => margins.copyWith(top: v)),
            ('右', margins.right, (double v) => margins.copyWith(right: v)),
            ('下', margins.bottom, (double v) => margins.copyWith(bottom: v)),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      label,
                      style: TextStyle(color: mutedColor, fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: AppSlider(
                        value: value.clamp(0.0, 0.25),
                        max: 0.25,
                        divisions: 25,
                        label: '${(value * 100).toStringAsFixed(0)}%',
                        onChanged: (v) => onChanged(apply(v)),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 42,
                    child: Text(
                      '${(value * 100).toStringAsFixed(0)}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: valueColor,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 翻页动画时长选择
class PageTurnAnimDurationTile extends StatelessWidget {
  const PageTurnAnimDurationTile({
    super.key,
    required this.milliseconds,
    required this.onChanged,
    this.dense = false,
  });

  final int milliseconds;
  final ValueChanged<int> onChanged;
  final bool dense;

  static const options = [400, 600, 800, 1000, 1200];

  static int effectiveDuration(int milliseconds) =>
      options.contains(milliseconds) ? milliseconds : 800;

  static String labelOf(int ms) =>
      ms % 1000 == 0 ? '${ms ~/ 1000}s' : '${ms / 1000}s';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onDark = theme.brightness == Brightness.dark;
    final effective = effectiveDuration(milliseconds);
    final titleColor = onDark ? Colors.white : theme.textTheme.bodyLarge?.color;
    final subtitleColor = onDark
        ? Colors.white54
        : theme.colorScheme.onSurfaceVariant;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: dense ? 2 : 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '翻页动画时长',
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '点击翻页的过渡时长',
                  style: TextStyle(color: subtitleColor, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 104,
            child: UiSelect<int>(
              key: ValueKey(effective),
              initialValue: effective,
              selectedOptionBuilder: (_, value) => Text(labelOf(value)),
              options: [
                for (final ms in options)
                  UiOption(value: ms, child: Text(labelOf(ms))),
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
