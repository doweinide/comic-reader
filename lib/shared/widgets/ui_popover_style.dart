import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'ui_selection_area.dart';

const uiMenuPadding = EdgeInsets.all(5);

/// The portal owns the surface so the shadow stays outside the clipped content.
DecorationDelta uiPopoverDecoration(BuildContext context) =>
    DecorationDelta.value(_decoration(context));

BoxDecoration _decoration(BuildContext context) {
  final colors = context.theme.colors;
  final dark = colors.brightness == Brightness.dark;
  return BoxDecoration(
    color: dark
        ? colors.card
        : Color.alphaBlend(const Color(0x0CF2DFC9), colors.card),
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: colors.foreground.withValues(alpha: .12)),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? .28 : .09),
        blurRadius: 16,
        offset: const Offset(0, 5),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? .18 : .05),
        blurRadius: 3,
        offset: const Offset(0, 1),
      ),
    ],
  );
}

/// Floating content presented by a route that already manages its own anchor.
class UiPopoverSurface extends StatelessWidget {
  const UiPopoverSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final decoration = _decoration(context);
    return DecoratedBox(
      decoration: decoration,
      child: ClipRRect(
        borderRadius: decoration.borderRadius!,
        child: Material(
          type: MaterialType.transparency,
          child: UiSelectionArea(child: child),
        ),
      ),
    );
  }
}

FItemStyleDelta uiMenuItemStyle(
  BuildContext context, {
  EdgeInsetsGeometry inset = EdgeInsets.zero,
}) {
  final colors = context.theme.colors;
  final foreground = colors.foreground;
  final iconStyle =
      FVariants<
        FTappableVariantConstraint,
        FTappableVariant,
        IconThemeData,
        IconThemeDataDelta
      >.from(
        IconThemeData(size: 15, color: foreground),
        variants: {
          [.disabled]: .delta(color: colors.disable(foreground)),
        },
      );
  final padding = EdgeInsetsGeometryDelta.value(
    EdgeInsets.symmetric(
      horizontal: 10,
      vertical: context.platformVariant.touch ? 15 : 5,
    ),
  );
  final active = foreground.withValues(
    alpha: colors.brightness == Brightness.dark ? .10 : .055,
  );
  return FItemStyleDelta.delta(
    padding: .value(inset),
    backgroundColor: const FVariants.all(Colors.transparent),
    contentDecoration: FVariants.from(
      const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        color: Colors.transparent,
      ),
      variants: {
        [.hovered, .focused, .selected]: .boxDelta(color: active),
        [.pressed]: .boxDelta(color: foreground.withValues(alpha: .13)),
        [.disabled]: const .boxDelta(color: Colors.transparent),
      },
    ),
    contentStyle: .delta(
      prefixIconStyle: iconStyle,
      suffixIconStyle: iconStyle,
      prefixIconSpacing: 8,
      suffixedPadding: padding,
      unsuffixedPadding: padding,
      titleTextStyle: FVariants.from(
        context.theme.typography.body.sm.copyWith(color: foreground),
        variants: {
          [.disabled]: .delta(color: colors.disable(foreground)),
        },
      ),
    ),
  );
}

FPopoverMenuStyleDelta uiMenuStyle(
  BuildContext context, {
  required double minWidth,
  required double maxWidth,
}) => FPopoverMenuStyleDelta.delta(
  decoration: uiPopoverDecoration(context),
  minWidth: minWidth,
  maxWidth: maxWidth,
  itemGroupStyle: .delta(
    // Clip full-width group rules to the same gutter as the hover background.
    decoration: const .value(
      BoxDecoration(
        border: Border.symmetric(
          vertical: BorderSide(color: Colors.transparent, width: 5),
        ),
      ),
    ),
    spacing: uiMenuPadding.top,
    dividerColor: FVariants.all(
      context.theme.colors.foreground.withValues(alpha: .12),
    ),
    dividerWidth: 1,
    itemStyles: .delta([
      .all(
        uiMenuItemStyle(
          context,
          inset: EdgeInsets.symmetric(horizontal: uiMenuPadding.left),
        ),
      ),
    ]),
  ),
);
