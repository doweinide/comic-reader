import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'app_icons.dart';
import 'forui_controls.dart';

class UiSearchField extends StatelessWidget {
  const UiSearchField({
    super.key,
    required this.hint,
    this.compactHint,
    this.control = const FTextFieldControl.managed(),
    this.size = UiControlSize.regular,
    this.focusNode,
    this.autofocus = false,
    this.readOnly = false,
    this.embedded = false,
    this.backgroundGradient,
    this.groupId = EditableText,
    this.trailing,
    this.onTap,
    this.onEditingComplete,
    this.onSubmitted,
  });

  static LinearGradient libraryGradient(BuildContext context) =>
      switch (Theme.of(context).brightness) {
        Brightness.light => const LinearGradient(
          colors: [Color(0xFFE5E9F2), Color(0xFFF2E6EF)],
        ),
        Brightness.dark => const LinearGradient(
          colors: [Color(0xFF353845), Color(0xFF3C333F)],
        ),
      };

  final String hint;
  final String? compactHint;
  final FTextFieldControl control;
  final UiControlSize size;
  final FocusNode? focusNode;
  final bool autofocus, readOnly;

  /// The surrounding toolbar supplies the search surface.
  final bool embedded;

  /// Optional fill for a standalone search field.
  final Gradient? backgroundGradient;
  final Object groupId;
  final Widget? trailing;
  final VoidCallback? onTap, onEditingComplete;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final gradient = embedded ? null : backgroundGradient;
    final compactEmbedded = embedded && size != UiControlSize.prominent;
    final (fontSize, prefixWidth, iconInset) = switch ((embedded, size)) {
      (true, UiControlSize.prominent) => (15.0, 37.0, 3.0),
      (true, _) => (12.0, 29.0, 2.0),
      (false, UiControlSize.prominent) => (16.0, 49.0, 9.0),
      _ => (13.0, 42.0, 6.0),
    };
    final Color fill, activeFill;
    if (embedded || gradient != null) {
      fill = Colors.transparent;
      activeFill = colors.onSurface.withValues(alpha: dark ? .055 : .035);
    } else if (dark) {
      fill = colors.onSurface.withValues(alpha: .065);
      activeFill = colors.onSurface.withValues(alpha: .095);
    } else {
      fill = colors.surfaceContainer;
      activeFill = theme.cardColor;
    }
    final muted = switch (theme.brightness) {
      Brightness.light => colors.onSurfaceVariant,
      Brightness.dark when embedded => Color.alphaBlend(
        colors.onSurface.withValues(alpha: .20),
        colors.onSurfaceVariant,
      ),
      Brightness.dark => colors.onSurfaceVariant,
    };
    final style = theme.textTheme.bodyMedium!.copyWith(
      fontSize: fontSize,
      height: 1.25,
    );
    final border = ShapedInputBorder(
      shape: embedded
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(compactEmbedded ? 10 : 15),
            )
          : const StadiumBorder(),
      borderSide: BorderSide.none,
    );
    final endPadding = compactEmbedded ? 6.0 : 10.0;
    final verticalPadding = compactEmbedded ? 4.0 : 8.0;
    Widget field(String visibleHint) => FTextField(
      hint: visibleHint,
      builder: (_, _, _, child) =>
          visibleHint == hint ? child : Semantics(hint: hint, child: child),
      control: control,
      groupId: groupId,
      focusNode: focusNode,
      autofocus: autofocus,
      readOnly: readOnly,
      canRequestFocus: !readOnly,
      enableInteractiveSelection: !readOnly,
      onTap: onTap,
      onTapAlwaysCalled: true,
      onEditingComplete: onEditingComplete,
      onSubmit: onSubmitted,
      textInputAction: TextInputAction.search,
      style: FTextFieldStyleDelta.delta(
        constraints: BoxConstraints(minHeight: size.extent),
        contentPadding: EdgeInsetsGeometryDelta.value(
          EdgeInsetsDirectional.fromSTEB(
            0,
            verticalPadding,
            endPadding,
            verticalPadding,
          ),
        ),
        contentTextStyle: FVariants.all(style),
        hintTextStyle: FVariants.all(style.copyWith(color: muted)),
        color: FVariants(
          fill,
          variants: {
            [.hovered]: activeFill,
            [.focused]: activeFill,
          },
        ),
        border: FVariants(
          border,
          variants: {
            if (!embedded)
              [.focused]: border.copyWith(
                borderSide: BorderSide(color: colors.outline),
              ),
          },
        ),
      ),
      prefixBuilder: (_, _, _) => SizedBox(
        width: prefixWidth,
        height: size.extent,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: iconInset),
          child: Center(
            child: Icon(
              AppIcons.search,
              size: compactEmbedded ? 14 : 18,
              color: muted,
            ),
          ),
        ),
      ),
      suffixBuilder: trailing == null ? null : (_, _, _) => trailing!,
      clearable: (value) => !readOnly && value.text.isNotEmpty,
      clearIconBuilder: (_, _, clear) {
        void clearSearch() {
          clear();
          focusNode?.requestFocus();
        }

        // Keep the tooltip's traversal anchor outside the replaced button semantics.
        return Tooltip(
          message: '清除搜索',
          excludeFromSemantics: true,
          child: Semantics(
            label: '清除搜索',
            button: true,
            onTap: clearSearch,
            excludeSemantics: true,
            child: FTappable.static(
              style: const FTappableStyleDelta.delta(
                cursor: FVariants.all(SystemMouseCursors.click),
              ),
              onPress: clearSearch,
              child: Icon(
                AppIcons.close,
                size: compactEmbedded ? 12 : 16,
                color: muted,
              ),
              builder: (_, states, icon) {
                final pressed = states.contains(FTappableVariant.pressed);
                final hovered = states.contains(FTappableVariant.hovered);
                final focused = states.contains(FTappableVariant.focused);
                // Keep the whole end cap clickable and inset its feedback.
                return SizedBox.square(
                  dimension: size.extent,
                  child: Padding(
                    padding: EdgeInsets.all(compactEmbedded ? 4 : 6),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: colors.onSurface.withValues(
                          alpha: pressed
                              ? .14
                              : hovered
                              ? .08
                              : 0,
                        ),
                        shape: CircleBorder(
                          side: focused
                              ? BorderSide(color: colors.outline)
                              : BorderSide.none,
                        ),
                      ),
                      child: Center(child: icon),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
    // Keep the full accessible name when the short prompt fits a narrow field.
    final short = compactHint;
    final input = short == null
        ? field(hint)
        : LayoutBuilder(
            builder: (context, constraints) {
              final hintWidth = TextPainter.computeWidth(
                text: TextSpan(text: hint, style: style),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 1,
              );
              final fits =
                  hintWidth + prefixWidth + endPadding <= constraints.maxWidth;
              return field(fits ? hint : short);
            },
          );
    return InputDecorationTheme(
      data: const InputDecorationThemeData(),
      child: Semantics(
        label: hint,
        child: gradient == null
            ? input
            : DecoratedBox(
                decoration: ShapeDecoration(
                  gradient: gradient,
                  shape: const StadiumBorder(),
                ),
                child: input,
              ),
      ),
    );
  }
}
