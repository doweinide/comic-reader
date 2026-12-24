import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_slider.dart';
import '../../../../shared/widgets/app_ui.dart';
import 'gallery_display_controls.dart';

typedef BookmarkImageColorFilter = ({int rgb, double accuracy});

const _defaultFilter = (rgb: 0x63a7db, accuracy: .6);
const _presets = {
  '黑色': 0x000000,
  '深灰': 0x525252,
  '浅灰': 0xb5b5b5,
  '白色': 0xffffff,
  '棕色': 0x926d4f,
  '粉色': 0xe985b3,
  '红色': 0xe14848,
  '橙色': 0xf19844,
  '黄色': 0xe9c847,
  '绿色': 0x54a763,
  '青色': 0x38adab,
  '蓝色': 0x448ad8,
  '紫色': 0x8860ce,
  '天蓝色': 0x63a7db,
};

String _hex(int rgb) =>
    '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
Color _color(int rgb) => Color(0xff000000 | rgb);

class BookmarkImageColorPicker extends StatelessWidget {
  const BookmarkImageColorPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.iconOnly = false,
  });

  final BookmarkImageColorFilter? value;
  final ValueChanged<BookmarkImageColorFilter?> onChanged;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final touchLayout = media.size.width <= 650;
    final width = math.min(touchLayout ? 264.0 : 212.0, media.size.width - 24);
    final colors = Theme.of(context).colorScheme;
    final selected = value;
    const swatchSize = 16.0;
    return UiPanelPopover(
      popoverAnchor: iconOnly ? Alignment.topRight : Alignment.topLeft,
      childAnchor: iconOnly ? Alignment.bottomRight : Alignment.bottomLeft,
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: math.max(
          100,
          media.size.height -
              media.viewInsets.vertical -
              media.padding.vertical -
              64,
        ),
      ),
      builder: (_, controller, _) => ListenableBuilder(
        listenable: controller,
        builder: (_, _) => GalleryFilterButton(
          buttonKey: const ValueKey('bookmark-image-color-filter'),
          iconOnly: iconOnly,
          label: '颜色',
          selected: selected != null,
          expanded: controller.status.isForwardOrCompleted,
          tooltip: selected == null ? '按图片颜色筛选' : '图片颜色 ${_hex(selected.rgb)}',
          onPressed: controller.toggle,
          clearAction: (
            key: const ValueKey('bookmark-image-color-clear'),
            label: '清除图片颜色',
            onPressed: () {
              controller.reverse();
              onChanged(null);
            },
          ),
          leading: selected == null
              ? _HueRing(size: swatchSize)
              : Container(
                  width: swatchSize,
                  height: swatchSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _color(selected.rgb),
                    border: Border.all(color: colors.outline),
                  ),
                ),
          child: const Text('颜色'),
        ),
      ),
      popoverBuilder: (_, _) => SingleChildScrollView(
        padding: EdgeInsets.all(touchLayout ? 10 : 8),
        child: _ColorPanel(
          initial: value,
          onChanged: onChanged,
          touchLayout: touchLayout,
        ),
      ),
    );
  }
}

class _HueRing extends StatelessWidget {
  const _HueRing({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.srcIn,
    shaderCallback: const SweepGradient(
      colors: [
        Color(0xffff453a),
        Color(0xffffb52e),
        Color(0xff47c85c),
        Color(0xff24b7cf),
        Color(0xff537df5),
        Color(0xffc254da),
        Color(0xffff453a),
      ],
    ).createShader,
    child: SizedBox.square(
      dimension: size,
      child: const DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.fromBorderSide(
            BorderSide(color: Colors.white, width: 2.5),
          ),
        ),
      ),
    ),
  );
}

class _ColorPanel extends StatefulWidget {
  const _ColorPanel({
    required this.initial,
    required this.onChanged,
    required this.touchLayout,
  });

  final BookmarkImageColorFilter? initial;
  final ValueChanged<BookmarkImageColorFilter?> onChanged;
  final bool touchLayout;

  @override
  State<_ColorPanel> createState() => _ColorPanelState();
}

class _ColorPanelState extends State<_ColorPanel> {
  late final _initial = widget.initial ?? _defaultFilter;
  late HSVColor _hsv = HSVColor.fromColor(_color(_initial.rgb));
  late double _accuracy = _initial.accuracy;
  late TextEditingValue _input = TextEditingValue(text: _hex(_initial.rgb));
  static final _hexPattern = RegExp(r'^#?([a-fA-F0-9]{6})$');

  int? get _parsedRgb {
    final digits = _hexPattern.firstMatch(_input.text.trim())?.group(1);
    return digits == null ? null : int.parse(digits, radix: 16);
  }

  late BookmarkImageColorFilter? _lastSelection = widget.initial;
  void _publish(int rgb) {
    final selection = (rgb: rgb, accuracy: _accuracy);
    if (_lastSelection == selection) return;
    _lastSelection = selection;
    widget.onChanged(selection);
  }

  void _setColor(HSVColor color) {
    final rgb = color.toColor().toARGB32() & 0xffffff;
    final hex = _hex(rgb);
    setState(() {
      _hsv = color;
      _input = TextEditingValue(
        text: hex,
        selection: TextSelection.collapsed(offset: hex.length),
      );
    });
    _publish(rgb);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rgb = _parsedRgb;
    final percent = '${(_accuracy * 100).round()}%';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: widget.touchLayout ? 7 : 5,
      children: [
        _ColorPlane(
          value: _hsv,
          onChanged: _setColor,
          hueWidth: widget.touchLayout ? 30 : 22,
        ),
        for (final row in [_presets.entries.take(7), _presets.entries.skip(7)])
          Row(
            children: [
              for (final preset in row)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: rgb == preset.value,
                    child: Tooltip(
                      message: preset.key,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(5),
                        onTap: () =>
                            _setColor(HSVColor.fromColor(_color(preset.value))),
                        child: SizedBox(
                          height: widget.touchLayout ? 32 : 23,
                          child: Center(
                            child: _Swatch(
                              color: _color(preset.value),
                              size: widget.touchLayout ? 25 : 21,
                              selected: rgb == preset.value,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        Semantics(
          label: 'HEX 色值',
          child: FTextField(
            key: const ValueKey('bookmark-image-color-hex'),
            size: FTextFieldSizeVariant.sm,
            control: FTextFieldControl.lifted(
              value: _input,
              onChange: (input) {
                final previousText = _input.text;
                setState(() => _input = input);
                final parsed = _parsedRgb;
                if (parsed == null || previousText == input.text) return;
                if (parsed != (_hsv.toColor().toARGB32() & 0xffffff)) {
                  _hsv = HSVColor.fromColor(_color(parsed));
                }
                _publish(parsed);
              },
            ),
            error: rgb == null ? const Text('请输入 6 位十六进制色值') : null,
            prefixBuilder: (_, _, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _Swatch(color: _hsv.toColor(), size: 15),
            ),
            selectAllOnFocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
          ),
        ),
        Row(
          spacing: 5,
          children: [
            Text('准确度', style: theme.textTheme.labelSmall),
            Expanded(
              child: AppSlider(
                value: _accuracy,
                divisions: 20,
                label: '准确度 $percent',
                showTooltip: false,
                onChanged: (v) {
                  setState(() => _accuracy = v);
                  _publish(_hsv.toColor().toARGB32() & 0xffffff);
                },
              ),
            ),
            Text(percent, style: theme.textTheme.labelSmall),
          ],
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.size,
    this.selected = false,
  });
  final Color color;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: selected
        ? Icon(
            AppIcons.check,
            size: 15,
            color: color.computeLuminance() > .3 ? Colors.black : Colors.white,
          )
        : null,
  );
}

class _ColorPlane extends StatelessWidget {
  const _ColorPlane({
    required this.value,
    required this.onChanged,
    required this.hueWidth,
  });
  final double hueWidth;

  final HSVColor value;
  final ValueChanged<HSVColor> onChanged;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(8));
    Widget track({
      required String label,
      required Widget child,
      required ValueChanged<Offset> onPosition,
    }) => LayoutBuilder(
      builder: (context, constraints) {
        void update(Offset local) => onPosition(
          Offset(
            (local.dx / constraints.maxWidth).clamp(0, 1),
            (local.dy / constraints.maxHeight).clamp(0, 1),
          ),
        );
        return Semantics(
          label: label,
          child: MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => update(details.localPosition),
              // 分轴识别与外层文字选择、滚动使用相同的启动阈值，取色区优先接管。
              // 始终使用触点的二维位置，斜向拖动可同时改变饱和度和明度。
              onHorizontalDragStart: (details) => update(details.localPosition),
              onHorizontalDragUpdate: (details) =>
                  update(details.localPosition),
              onVerticalDragStart: (details) => update(details.localPosition),
              onVerticalDragUpdate: (details) => update(details.localPosition),
              child: child,
            ),
          ),
        );
      },
    );
    const marker = BoxDecoration(
      shape: BoxShape.circle,
      border: Border.fromBorderSide(BorderSide(color: Colors.white, width: 2)),
      boxShadow: [BoxShadow(color: Colors.black45, blurRadius: 3)],
    );
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: math.max(1, constraints.maxWidth - hueWidth - 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: track(
                label: '饱和度与明度',
                onPosition: (p) =>
                    onChanged(value.withSaturation(p.dx).withValue(1 - p.dy)),
                child: ClipRRect(
                  borderRadius: radius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white,
                              HSVColor.fromAHSV(1, value.hue, 1, 1).toColor(),
                            ],
                          ),
                        ),
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black],
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment(
                          2 * value.saturation - 1,
                          1 - 2 * value.value,
                        ),
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: marker.copyWith(color: value.toColor()),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            SizedBox(
              width: hueWidth,
              child: track(
                label: '色相',
                onPosition: (p) => onChanged(value.withHue(p.dy * 360)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      borderRadius: radius,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xffff0000),
                          Color(0xffffff00),
                          Color(0xff00ff00),
                          Color(0xff00ffff),
                          Color(0xff0000ff),
                          Color(0xffff00ff),
                          Color(0xffff0000),
                        ],
                      ),
                    ),
                    child: Align(
                      alignment: Alignment(0, value.hue / 180 - 1),
                      child: Container(
                        height: 7,
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white, width: 2),
                          borderRadius: radius,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
