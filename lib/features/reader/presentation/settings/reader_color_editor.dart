import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../domain/entities/reader_color_tuning.dart';

class ReaderColorEditor extends StatefulWidget {
  const ReaderColorEditor({
    super.key,
    required this.initial,
    required this.scopeLabel,
    required this.onApply,
    required this.onCancel,
    this.onPreview,
  });

  final ReaderColorTuning initial;
  final String scopeLabel;
  final Future<void> Function(ReaderColorTuning) onApply;
  final VoidCallback onCancel;
  final ValueChanged<ReaderColorTuning>? onPreview;

  @override
  State<ReaderColorEditor> createState() => _ReaderColorEditorState();
}

class _ReaderColorEditorState extends State<ReaderColorEditor> {
  late ReaderColorTuning _draft = widget.initial;
  bool _showOriginal = false;
  bool _saving = false;

  void _change(ReaderColorTuning value) {
    if (value == _draft && !_showOriginal) return;
    setState(() {
      _draft = value;
      _showOriginal = false;
    });
    widget.onPreview?.call(value);
  }

  void _compare() {
    setState(() => _showOriginal = !_showOriginal);
    widget.onPreview?.call(_showOriginal ? const ReaderColorTuning() : _draft);
  }

  Future<void> _apply() async {
    setState(() => _saving = true);
    try {
      await widget.onApply(_draft);
    } catch (_) {
      if (mounted) AppToast.error(context, '保存色彩调校失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final supportsChroma =
        _draft.mode == ReaderColorMode.color ||
        _draft.mode == ReaderColorMode.invert;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '色彩调校',
                style: TextStyle(
                  fontSize: 15,
                  color: colors.foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              widget.scopeLabel,
              style: TextStyle(fontSize: 12, color: colors.mutedForeground),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final (mode, label) in const [
              (ReaderColorMode.color, '彩色'),
              (ReaderColorMode.grayscale, '灰度'),
              (ReaderColorMode.invert, '反相'),
              (ReaderColorMode.fourTone, '四色调'),
            ])
              Semantics(
                selected: _draft.mode == mode,
                child: UiButton.ghost(
                  size: UiControlSize.compact,
                  backgroundColor: _draft.mode == mode
                      ? colors.primary.withValues(alpha: .14)
                      : null,
                  foregroundColor: _draft.mode == mode ? colors.primary : null,
                  onPressed: _saving
                      ? null
                      : () => _change(_draft.copyWith(mode: mode)),
                  child: Text(label),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        _slider(
          '亮度',
          _draft.brightness,
          ReaderColorTuning.brightnessRange,
          _percent(_draft.brightness),
          (value) => _change(_draft.copyWith(brightness: value)),
          divisions: 100,
        ),
        _slider(
          '对比度',
          _draft.contrast,
          ReaderColorTuning.contrastRange,
          _percent(_draft.contrast),
          (value) => _change(_draft.copyWith(contrast: value)),
          divisions: 200,
        ),
        _slider(
          'Gamma',
          _draft.gamma,
          ReaderColorTuning.gammaRange,
          _draft.gamma.toStringAsFixed(2),
          (value) => _change(_draft.copyWith(gamma: value)),
          divisions: 75,
        ),
        _slider(
          '饱和度',
          _draft.saturation,
          ReaderColorTuning.saturationRange,
          _percent(_draft.saturation),
          supportsChroma
              ? (v) => _change(_draft.copyWith(saturation: v))
              : null,
          divisions: 100,
        ),
        _slider(
          '色相',
          _draft.hue,
          ReaderColorTuning.hueRange,
          '${_draft.hue.round()}°',
          supportsChroma ? (v) => _change(_draft.copyWith(hue: v)) : null,
          divisions: 72,
        ),
        const SizedBox(height: 7),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 5,
          runSpacing: 5,
          children: [
            if (widget.onPreview != null)
              UiButton.ghost(
                size: UiControlSize.compact,
                onPressed: _saving || _draft.isOriginal ? null : _compare,
                child: Text(_showOriginal ? '查看调校' : '查看原图'),
              ),
            UiButton.ghost(
              size: UiControlSize.compact,
              onPressed: _saving || _draft.isOriginal
                  ? null
                  : () => _change(const ReaderColorTuning()),
              child: const Text('重置'),
            ),
            UiButton.ghost(
              size: UiControlSize.compact,
              onPressed: _saving ? null : widget.onCancel,
              child: const Text('取消'),
            ),
            UiButton(
              size: UiControlSize.compact,
              onPressed: _saving ? null : _apply,
              child: const Text('应用'),
            ),
          ],
        ),
      ],
    );
  }

  static String _percent(double value) => '${(value * 100).round()}%';

  Widget _slider(
    String title,
    double value,
    ({double min, double max}) range,
    String label,
    ValueChanged<double>? onChanged, {
    required int divisions,
  }) {
    final style = TextStyle(
      fontSize: 12,
      color: context.theme.colors.mutedForeground,
    );
    return Row(
      children: [
        SizedBox(width: 59, child: Text(title, style: style)),
        Expanded(
          child: AppSlider(
            showTooltip: false,
            value: value,
            min: range.min,
            max: range.max,
            divisions: divisions,
            label: '$title $label',
            onChanged: _saving ? null : onChanged,
          ),
        ),
        SizedBox(
          width: 50,
          child: Text(label, textAlign: TextAlign.end, style: style),
        ),
      ],
    );
  }
}
