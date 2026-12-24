import 'package:flutter/material.dart';

import 'app_ui.dart';

/// A full-width list row. Secondary controls keep their own hit targets and
/// keyboard focus inside the row's shared hover surface.
class AppContentRow extends StatefulWidget {
  const AppContentRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.leadingThumbnailScale,
    this.trailing,
    this.ordinal,
    this.primaryActionIcon,
    this.onPrimaryAction,
    this.primaryActionLabel,
    this.hoverActions,
    this.selected = false,
    this.onTap,
    this.focusNode,
    this.enabled = true,
    this.dense = false,
    this.isThreeLine = false,
    this.contentPadding,
    this.minVerticalPadding,
    this.borderRadius = defaultRadius,
  }) : assert(
         onPrimaryAction == null ||
             (ordinal != null &&
                 primaryActionIcon != null &&
                 primaryActionLabel != null),
       );

  static const defaultRadius = BorderRadius.all(Radius.circular(10));
  static const horizontalInset = 14.0;
  static const ordinalWidth = 32.0;
  static const columnGap = 10.0;
  static double thumbnailSize(double scale) => 40 * scale;

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;

  /// Sizes [leading] as a square thumbnail using the view's scale.
  final double? leadingThumbnailScale;
  final Widget? trailing;
  final int? ordinal;
  final IconData? primaryActionIcon;
  final VoidCallback? onPrimaryAction;
  final String? primaryActionLabel;

  /// Stays mounted and reserves its width even while hidden on desktop.
  final Widget? hoverActions;
  final bool selected;
  final VoidCallback? onTap;
  final FocusNode? focusNode;
  final bool enabled;
  final bool dense;
  final bool isThreeLine;
  final EdgeInsetsGeometry? contentPadding;
  final double? minVerticalPadding;
  final BorderRadius borderRadius;

  @override
  State<AppContentRow> createState() => _AppContentRowState();
}

class _AppContentRowState extends State<AppContentRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final active = widget.enabled && (_hovered || _focused);
    final showActions =
        active ||
        context.platformVariant.touch ||
        context.accessibility.accessibleNavigation;
    final foreground = colors.foreground;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Keep the tint's RGB even at zero opacity. Interpolating from
    // transparent black introduces a dark frame over a light page.
    final hoverOpacity = dark ? .075 : .055;
    final background = widget.selected
        ? colors.primary.withValues(alpha: active ? .12 : .07)
        : foreground.withValues(alpha: active ? hoverOpacity : 0);
    final content = Padding(
      padding:
          widget.contentPadding ??
          EdgeInsets.symmetric(
            horizontal: AppContentRow.horizontalInset,
            vertical: widget.minVerticalPadding ?? (widget.dense ? 6 : 9),
          ),
      child: IconTheme(
        data: IconThemeData(size: 16, color: colors.mutedForeground),
        child: Row(
          spacing: AppContentRow.columnGap,
          children: [
            if (widget.ordinal != null)
              _ordinal(
                context,
                active || (widget.onPrimaryAction != null && showActions),
              ),
            if (widget.leading case final leading?)
              if (widget.leadingThumbnailScale case final scale?)
                SizedBox.square(
                  dimension: AppContentRow.thumbnailSize(scale),
                  child: leading,
                )
              else
                leading,
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle(
                    textAlign: TextAlign.start,
                    style: theme.typography.body.sm.copyWith(
                      fontSize: 13,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: foreground,
                    ),
                    child: widget.title,
                  ),
                  if (widget.subtitle != null) ...[
                    const SizedBox(height: 3),
                    DefaultTextStyle(
                      textAlign: TextAlign.start,
                      style: theme.typography.body.sm.copyWith(
                        fontSize: 11,
                        height: 1.35,
                        color: colors.mutedForeground,
                      ),
                      child: widget.subtitle!,
                    ),
                  ],
                ],
              ),
            ),
            if (widget.hoverActions case final actions?)
              // Popup anchors must still paint their composited transform while
              // the pointer is over the menu. Visibility/Opacity(0) would
              // unlink the open menu and move it to the overlay's origin.
              ExcludeSemantics(
                excluding: !showActions,
                child: IgnorePointer(
                  ignoring: !showActions,
                  child: ImageFiltered(
                    enabled: !showActions,
                    imageFilter: const ColorFilter.mode(
                      Colors.transparent,
                      BlendMode.srcIn,
                    ),
                    child: actions,
                  ),
                ),
              ),
            if (widget.trailing case final trailing?)
              DefaultTextStyle(
                style: theme.typography.body.xs.copyWith(
                  color: colors.mutedForeground,
                ),
                child: trailing,
              ),
          ],
        ),
      ),
    );
    final body = widget.onTap == null
        ? content
        : UiButton.ghost(
            width: double.infinity,
            height: 0,
            expands: true,
            padding: EdgeInsets.zero,
            borderRadius: widget.borderRadius,
            backgroundColor: Colors.transparent,
            hoverBackgroundColor: Colors.transparent,
            enabled: widget.enabled,
            focusNode: widget.focusNode,
            onPressed: widget.onTap,
            child: content,
          );
    return Semantics(
      selected: widget.selected ? true : null,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Focus(
          canRequestFocus: false,
          onFocusChange: (value) => setState(() => _focused = value),
          child: AnimatedContainer(
            curve: Curves.easeOut,
            duration: context.accessibility.motion != FAccessibilityMotion.all
                ? Duration.zero
                : const Duration(milliseconds: 100),
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              color: background,
            ),
            child: widget.enabled ? body : Opacity(opacity: .5, child: body),
          ),
        ),
      ),
    );
  }

  Widget _ordinal(BuildContext context, bool active) {
    final icon = widget.primaryActionIcon;
    final number = Text(
      widget.ordinal.toString().padLeft(2, '0'),
      maxLines: 1,
      style: context.theme.typography.body.xs.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
        color: context.theme.colors.mutedForeground,
      ),
    );
    final action = widget.onPrimaryAction;
    final showIcon = active && icon != null && widget.enabled;
    return SizedBox(
      width: AppContentRow.ordinalWidth,
      child: Stack(
        alignment: Alignment.center,
        children: [
          _revealed(
            visible: !showIcon,
            child: FittedBox(fit: BoxFit.scaleDown, child: number),
          ),
          if (icon != null && action != null)
            _revealed(
              visible: showIcon,
              child: Tooltip(
                message: widget.primaryActionLabel!,
                child: UiIconButton.ghost(
                  width: AppContentRow.ordinalWidth,
                  height: AppContentRow.ordinalWidth,
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    icon,
                    size: 17,
                    semanticLabel: widget.primaryActionLabel,
                  ),
                  onPressed: widget.enabled ? action : null,
                ),
              ),
            )
          else if (showIcon)
            ExcludeSemantics(
              child: Icon(
                icon,
                size: 16,
                color: context.theme.colors.foreground,
              ),
            ),
        ],
      ),
    );
  }

  Widget _revealed({required bool visible, required Widget child}) =>
      Visibility(
        visible: visible,
        maintainState: true,
        maintainSize: true,
        maintainAnimation: true,
        maintainFocusability: true,
        child: child,
      );
}
