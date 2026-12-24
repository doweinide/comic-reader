import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// 将页码等实际数值转换为 Forui 的归一化滑条值。
class AppSlider extends StatefulWidget {
  const AppSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.showTooltip = true,
    this.inactiveColor,
    this.thumbColor,
    this.onChangeStart,
    this.onChangeEnd,
  });
  final double value, min, max;
  final int? divisions;
  final String? label;
  final bool showTooltip;
  final Color? inactiveColor, thumbColor;
  final ValueChanged<double>? onChanged, onChangeStart, onChangeEnd;
  @override
  State<AppSlider> createState() => _AppSliderState();
}

class _AppSliderState extends State<AppSlider> {
  bool _changing = false;
  double _decode(FSliderValue value) {
    var result = widget.min + value.max * (widget.max - widget.min);
    if (widget.divisions case final divisions? when divisions > 0) {
      final step = (widget.max - widget.min) / divisions;
      result = widget.min + ((result - widget.min) / step).round() * step;
    }
    return result.clamp(widget.min, widget.max);
  }

  @override
  Widget build(BuildContext context) => Center(
    child: FSlider(
      // 固定完整滑块高度并由外层居中，兼容 36/40/44px 控制行。
      style: FSliderStyleDelta.delta(
        inactiveColor: widget.inactiveColor == null
            ? null
            : FVariants.all(widget.inactiveColor!),
        thumbStyle: widget.thumbColor == null
            ? null
            : FSliderThumbStyleDelta.delta(
                color: FVariants.all(widget.thumbColor!),
                borderColor: FVariants.all(widget.thumbColor!),
              ),
        childPadding: const EdgeInsetsGeometryDelta.value(
          EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        ),
        thumbSize: 16,
        crossAxisExtent: 3,
      ),
      enabled: widget.onChanged != null && widget.max > widget.min,
      tooltipControls: widget.showTooltip
          ? const FSliderTooltipControls()
          : const FSliderTooltipControls.disabled(),
      control: FSliderControl.liftedContinuous(
        value: FSliderValue(
          max: widget.max > widget.min
              ? ((widget.value - widget.min) / (widget.max - widget.min)).clamp(
                  0,
                  1,
                )
              : 0,
        ),
        stepPercentage: widget.divisions != null && widget.divisions! > 0
            ? 1 / widget.divisions!
            : 0.05,
        onChange: (value) {
          final decoded = _decode(value);
          if (!_changing) {
            _changing = true;
            widget.onChangeStart?.call(decoded);
          }
          widget.onChanged?.call(decoded);
        },
      ),
      semanticFormatterCallback: (_) =>
          widget.label ?? '${widget.value.round()}',
      onEnd: (value) {
        _changing = false;
        widget.onChangeEnd?.call(_decode(value));
      },
    ),
  );
}
