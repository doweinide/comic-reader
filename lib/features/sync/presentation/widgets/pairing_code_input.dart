import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

/// Six individually spaced digits share Forui's editing and autofill session.
class PairingCodeInput extends StatelessWidget {
  const PairingCodeInput({
    super.key,
    required this.controller,
    this.enabled = true,
    this.autofocus = true,
    this.hasError = false,
    this.onChanged,
    this.onSubmitted,
  });

  static FOtpController createController({
    TextEditingValue value = TextEditingValue.empty,
  }) => _PairingCodeController(value);

  static const _gap = 6.0;
  static const _maxDigitWidth = 44.0;
  static const preferredWidth = 6 * _maxDigitWidth + 5 * _gap;

  static double slotHeight(BuildContext context) => math
      .max(46.0, MediaQuery.textScalerOf(context).scale(18) + 24)
      .ceilToDouble();

  final FOtpController controller;
  final bool enabled;
  final bool autofocus;
  final bool hasError;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  void _selectSlot(double x, double itemWidth) {
    final index = ((x + _gap / 2) / (itemWidth + _gap)).floor().clamp(
      0,
      math.min<int>(5, controller.text.length),
    );
    controller.selection = TextSelection(
      baseOffset: index,
      extentOffset: math.min(index + 1, controller.text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fontSize = MediaQuery.textScalerOf(context).scale(18);
    final height = slotHeight(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: preferredWidth),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final itemWidth = math.min(
            _maxDigitWidth,
            (constraints.maxWidth - 5 * _gap) / 6,
          );
          var tapX = 0.0;
          // EditableText forces a strut from the Material input text style.
          // Give its inline slots a full line or they paint above the hit area.
          final inputLine = theme.textTheme.bodyLarge?.copyWith(
            fontSize: height,
            height: 1,
            leadingDistribution: TextLeadingDistribution.even,
          );
          return Theme(
            // FOtpField embeds a Material TextField. Remove all inherited input
            // borders so only the six Forui slots draw borders and focus states.
            data: theme.copyWith(
              textTheme: theme.textTheme.copyWith(
                bodyLarge: inputLine,
                titleMedium: inputLine,
              ),
              inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: Listener(
                onPointerDown: (event) => tapX = event.localPosition.dx,
                child: Semantics(
                  label: '6 位配对验证码',
                  // WidgetSpan and its Text child would both inherit text
                  // scaling. Scale slot text once and keep all six slots in view.
                  child: MediaQuery.withNoTextScaling(
                    child: FOtpField(
                      control: FOtpFieldControl.managed(
                        controller: controller,
                        onChange: (value) => onChanged?.call(value.text),
                      ),
                      style: FOtpFieldStyleDelta.delta(
                        childPadding: const EdgeInsetsGeometryDelta.value(
                          EdgeInsets.zero,
                        ),
                        errorPadding: const EdgeInsetsGeometryDelta.value(
                          EdgeInsets.zero,
                        ),
                        itemSize: Size(itemWidth, height),
                        itemStyles: FVariantsDelta.delta([
                          FVariantOperation.all(
                            FOtpFieldItemStyleDelta.delta(
                              contentTextStyle: TextStyleDelta.delta(
                                fontSize: fontSize,
                              ),
                            ),
                          ),
                        ]),
                      ),
                      enabled: enabled,
                      autofocus: autofocus,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      forceErrorText: hasError ? '验证码错误' : null,
                      errorBuilder: (_, _) => const SizedBox.shrink(),
                      onSubmit: onSubmitted,
                      onTapAlwaysCalled: true,
                      onTap: () => _selectSlot(tapX, itemWidth),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PairingCodeController extends FOtpController {
  _PairingCodeController(TextEditingValue value)
    : super(
        value: value,
        children: const [
          _Digit(),
          _Digit(),
          _Digit(),
          _Digit(),
          _Digit(),
          _Digit(last: true),
        ],
      );
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final line = super.buildTextSpan(
      context: context,
      style: style,
      withComposing: withComposing,
    );
    // FOtpController does not propagate the editor's style to its span.
    // Its middle-aligned slots must use the same line metrics as the strut.
    return TextSpan(style: style, children: line.children);
  }
}

/// Preserve one editing offset per digit, including its trailing visual gap.
class _Digit extends StatelessWidget with FOtpItemMixin {
  const _Digit({this.last = false});

  final bool last;

  @override
  Widget build(BuildContext context) {
    final slot = FOtpItemScope.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        end: last ? 0 : PairingCodeInput._gap,
      ),
      child: FOtpItemScope(
        character: slot.character,
        focused: slot.focused,
        start: true,
        end: true,
        child: const FOtpItem(),
      ),
    );
  }
}
