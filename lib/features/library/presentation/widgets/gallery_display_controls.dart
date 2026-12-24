import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/thumbnail_layout_control.dart';

const mobileGalleryControlSize = UiControlSize.regular;

class MobileGalleryBackButton extends StatelessWidget {
  const MobileGalleryBackButton({
    super.key,
    required this.onPressed,
    this.tooltip,
  });

  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip ?? MaterialLocalizations.of(context).backButtonTooltip,
    child: UiIconButton.ghost(
      size: mobileGalleryControlSize,
      icon: const Icon(AppIcons.chevronLeft, size: 16),
      onPressed: onPressed,
    ),
  );
}

bool useMobileGalleryToolbar(BuildContext context) =>
    switch (AppNavigationScope.maybeOf(context)) {
      AppNavigationLayout.mobile => true,
      AppNavigationLayout.desktop => false,
      null => MediaQuery.sizeOf(context).width <= appCompactNavigationWidth,
    };

bool useCompactGalleryToolbar(BuildContext context, double availableWidth) {
  if (AppNavigationScope.maybeOf(context) == AppNavigationLayout.mobile) {
    return true;
  }
  final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
  return availableWidth <= appCompactNavigationWidth * math.max(1, textScale);
}

class GallerySearchToolbar extends StatelessWidget {
  const GallerySearchToolbar({
    super.key,
    required this.gutter,
    required this.hint,
    this.compactHint,
    required this.searchKey,
    required this.control,
    required this.actions,
    this.leading,
    this.autofocus = false,
    this.inline = false,
  });

  final double gutter;
  final String hint;
  final String? compactHint;
  final Key searchKey;
  final FTextFieldControl control;
  final List<Widget> actions;
  final Widget? leading;
  final bool autofocus;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final field = UiSearchField(
      key: searchKey,
      hint: hint,
      compactHint: compactHint,
      size: inline ? UiControlSize.prominent : mobileGalleryControlSize,
      autofocus: autofocus,
      control: control,
      embedded: !inline,
    );
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: actions,
    );
    if (inline) {
      return Padding(
        padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 10),
        child: Row(
          spacing: 6,
          children: [
            ?leading,
            Expanded(child: field),
            buttons,
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final surface = dark
        ? Color.alphaBlend(
            colors.onSurface.withValues(alpha: .10),
            AppColors.canvasTopDark,
          )
        : theme.cardColor;
    final bar = DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(1.5),
        child: Row(
          children: [
            Expanded(child: field),
            if (actions.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: SizedBox(
                  width: 1,
                  height: 11,
                  child: ColoredBox(
                    color: colors.onSurface.withValues(alpha: .14),
                  ),
                ),
              ),
              buttons,
            ],
          ],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 9),
      child: leading == null
          ? bar
          : Row(
              spacing: 3,
              children: [
                leading!,
                Expanded(child: bar),
              ],
            ),
    );
  }
}

class GalleryCompactToolbar extends StatelessWidget {
  const GalleryCompactToolbar({
    super.key,
    required this.title,
    required this.filters,
    required this.actions,
    this.leading,
    this.count,
    this.additionalAction,
  });

  final String title;
  final String? count;
  final Widget filters;
  final List<Widget> actions;
  final Widget? leading, additionalAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 3, bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPageHeader(
          title: title,
          subtitle: count,
          showSubtitle: true,
          showSearch: false,
          showTheme: false,
          leading: leading,
          actions: actions,
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 8,
            children: [
              _CompactGalleryFilters(child: filters),
              ?additionalAction,
            ],
          ),
        ),
      ],
    ),
  );
}

class _CompactGalleryFilters extends InheritedWidget {
  const _CompactGalleryFilters({required super.child});

  @override
  bool updateShouldNotify(_CompactGalleryFilters oldWidget) => false;
}

class GalleryFilterButton extends StatelessWidget {
  const GalleryFilterButton({
    super.key,
    required this.buttonKey,
    required this.label,
    required this.leading,
    required this.child,
    required this.selected,
    required this.expanded,
    required this.onPressed,
    this.iconOnly = false,
    this.tooltip,
    this.clearAction,
  });

  final Key buttonKey;
  final String label;
  final Widget leading, child;
  final bool selected, expanded;
  final bool iconOnly;
  final VoidCallback onPressed;
  final String? tooltip;
  final ({Key key, String label, VoidCallback onPressed})? clearAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final active = selected || expanded;
    final compact =
        context.dependOnInheritedWidgetOfExactType<_CompactGalleryFilters>() !=
        null;
    final size = iconOnly
        ? mobileGalleryControlSize
        : thumbnailControlSize(context);
    final touch = size == UiControlSize.prominent;
    final clearWidth = touch ? 44.0 : 24.0;
    final clear = selected ? clearAction : null;
    final button = Semantics(
      label: label,
      selected: selected,
      expanded: expanded,
      child: iconOnly
          ? UiIconButton.ghost(
              key: buttonKey,
              size: size,
              foregroundColor: active ? colors.primary : null,
              backgroundColor: active ? colors.primaryContainer : null,
              icon: leading,
              onPressed: onPressed,
            )
          : UiButton.ghost(
              key: buttonKey,
              size: size,
              padding: clear == null
                  ? null
                  : EdgeInsetsDirectional.fromSTEB(
                      touch ? 16 : 12,
                      touch ? 8 : 6,
                      clearWidth,
                      touch ? 8 : 6,
                    ),
              leading: leading,
              borderRadius: compact ? BorderRadius.circular(12) : null,
              foregroundColor: compact && active
                  ? colors.onSecondaryContainer
                  : null,
              backgroundColor: active
                  ? (compact
                        ? colors.secondaryContainer
                        : colors.surfaceContainerHighest)
                  : compact
                  ? colors.surfaceContainerLow
                  : null,
              borderColors: (
                idle: compact || active ? colors.outlineVariant : null,
                hover: colors.outlineVariant,
              ),
              onPressed: onPressed,
              child: child,
            ),
    );
    final trigger = tooltip == null
        ? button
        : MergeSemantics(
            child: Tooltip(message: tooltip!, child: button),
          );
    if (clearAction == null || (iconOnly && clear == null)) return trigger;

    return Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      child: Stack(
        children: [
          // Reserve room for the badge without shifting the toolbar centerline.
          if (iconOnly)
            trigger
          else
            Padding(
              padding: const EdgeInsetsDirectional.only(
                top: 4,
                end: 4,
                bottom: 4,
              ),
              child: trigger,
            ),
          if (clear != null)
            PositionedDirectional(
              top: 0,
              end: 0,
              bottom: iconOnly ? null : 0,
              height: iconOnly ? 18 : null,
              width: iconOnly ? 18 : clearWidth,
              child: _GalleryFilterClear(
                buttonKey: clear.key,
                label: clear.label,
                onPressed: clear.onPressed,
                badgeSize: iconOnly ? 14 : 17,
              ),
            ),
        ],
      ),
    );
  }
}

class _GalleryFilterClear extends StatelessWidget {
  const _GalleryFilterClear({
    required this.buttonKey,
    required this.label,
    required this.onPressed,
    required this.badgeSize,
  });

  final Key buttonKey;
  final String label;
  final VoidCallback onPressed;
  final double badgeSize;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: FTappable.static(
        key: buttonKey,
        style: const FTappableStyleDelta.delta(
          cursor: FVariants.all(SystemMouseCursors.click),
        ),
        onPress: onPressed,
        builder: (_, states, _) {
          final focused = states.contains(FTappableVariant.focused);
          final active =
              states.contains(FTappableVariant.hovered) ||
              states.contains(FTappableVariant.pressed);
          // Only the small badge is painted inside the larger hit target.
          return Align(
            alignment: AlignmentDirectional.topEnd,
            child: SizedBox.square(
              dimension: badgeSize,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.surface,
                  shape: CircleBorder(
                    side: focused
                        ? BorderSide(color: colors.primary)
                        : BorderSide.none,
                  ),
                ),
                child: Icon(
                  AppIcons.circleClose,
                  size: badgeSize - 2,
                  color: active ? colors.onSurface : colors.onSurfaceVariant,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
