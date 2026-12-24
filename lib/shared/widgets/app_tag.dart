import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import 'app_icons.dart';

/// 标签内容和删除动作各自可点击，避免删除时误触导航。
class AppTag extends StatelessWidget {
  const AppTag({
    super.key,
    required this.label,
    this.leading,
    this.onPressed,
    this.focusNode,
    this.borderRadius = const BorderRadius.all(Radius.circular(6)),
    this.deleteLabel = '移除标签',
    this.onDeleted,
    this.revealDeleteOnHover = false,
  });

  final Widget label;
  final FocusNode? focusNode;
  final BorderRadius borderRadius;
  final String deleteLabel;
  final Widget? leading;
  final VoidCallback? onPressed;
  final VoidCallback? onDeleted;
  final bool revealDeleteOnHover;

  @override
  Widget build(BuildContext context) {
    final colors = FTheme.of(context).colors;
    final overlay = revealDeleteOnHover && onDeleted != null;
    final hoverColor = overlay
        ? colors.foreground.withValues(alpha: .06)
        : colors.hover(colors.secondary);
    final tag = DecoratedBox(
      decoration: BoxDecoration(
        color: overlay
            ? colors.foreground.withValues(
                alpha: colors.brightness == Brightness.dark ? .08 : .043,
              )
            : colors.secondary,
        borderRadius: borderRadius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: UiButton.ghost(
              height: 30,
              padding: EdgeInsets.symmetric(horizontal: overlay ? 14 : 10),
              borderRadius: borderRadius,
              hoverBackgroundColor: hoverColor,
              focusNode: focusNode,
              onPressed: onPressed,
              leading: leading,
              child: Flexible(
                child: DefaultTextStyle.merge(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: label,
                ),
              ),
            ),
          ),
          if (!overlay && onDeleted != null)
            FTooltip(
              tipBuilder: (_, _) => Text(deleteLabel),
              child: UiIconButton.ghost(
                width: 26,
                height: 30,
                padding: EdgeInsets.zero,
                hoverBackgroundColor: hoverColor,
                icon: Icon(
                  AppIcons.close,
                  size: 13,
                  semanticLabel: deleteLabel,
                ),
                onPressed: onDeleted,
              ),
            ),
        ],
      ),
    );

    if (!overlay) return tag;
    return _HoverDelete(label: deleteLabel, onPressed: onDeleted!, child: tag);
  }
}

/// Reserve space for the dismiss target so revealing it never reflows the wrap.
class _HoverDelete extends StatefulWidget {
  const _HoverDelete({
    required this.label,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final VoidCallback onPressed;
  final Widget child;

  @override
  State<_HoverDelete> createState() => _HoverDeleteState();
}

class _HoverDeleteState extends State<_HoverDelete> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (value) => setState(() => _focused = value),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 3, end: 5),
              child: widget.child,
            ),
            if (_hovered || _focused)
              PositionedDirectional(
                top: 0,
                end: 0,
                child: FTooltip(
                  tipBuilder: (_, _) => Text(widget.label),
                  child: UiIconButton.ghost(
                    width: 18,
                    height: 18,
                    padding: EdgeInsets.zero,
                    foregroundColor: colors.card,
                    backgroundColor: colors.mutedForeground,
                    hoverBackgroundColor: colors.primary,
                    icon: Icon(
                      AppIcons.close,
                      size: 11,
                      semanticLabel: widget.label,
                    ),
                    onPressed: widget.onPressed,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
