import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';

import 'ui_popover_style.dart';

/// An anchored panel whose position is calculated during the overlay's own
/// layout. Resizing its trigger never queues work against an outgoing route.
class UiPanelPopover extends StatefulWidget {
  const UiPanelPopover({
    super.key,
    required this.popoverBuilder,
    required this.builder,
    this.popoverAnchor,
    this.childAnchor,
    this.onChange,
    this.spacing = const FPortalSpacing.spacing(4),
    this.groupId,
    this.onTapHide,
    this.constraints = const BoxConstraints(),
    this.semanticsLabel,
  });

  final Widget Function(BuildContext, AnimationController) popoverBuilder;
  final ValueWidgetBuilder<AnimationController> builder;
  final AlignmentGeometry? popoverAnchor, childAnchor;
  final BoxConstraints constraints;
  final FPortalSpacing spacing;
  final Object? groupId;
  final ValueChanged<bool>? onChange;
  final VoidCallback? onTapHide;
  final String? semanticsLabel;

  @override
  State<UiPanelPopover> createState() => _UiPanelPopoverState();
}

class _UiPanelPopoverState extends State<UiPanelPopover>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  late final _controller = AnimationController(vsync: this)
    ..addStatusListener(_onStatus);

  late final _fade = CurvedAnimation(parent: _controller, curve: Curves.linear);
  late final _scale = CurvedAnimation(
    parent: _controller,
    curve: Curves.linear,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = context.theme.popoverStyle.motion;
    _controller
      ..duration = motion.entranceDuration
      ..reverseDuration = motion.exitDuration;
    _fade
      ..curve = motion.fadeInCurve
      ..reverseCurve = motion.fadeOutCurve;
    _scale
      ..curve = motion.expandCurve
      ..reverseCurve = motion.collapseCurve;
    // A retained tab's ticker stops when the branch goes offstage. Finish
    // dismissal there as well, so the old panel cannot reappear on return.
    if (_branchIsHidden && _portal.isShowing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _portal.isShowing && _branchIsHidden) {
          _controller.reset();
        }
      });
    }
  }

  bool get _branchIsHidden =>
      !TickerMode.valuesOf(context).enabled &&
      ModalRoute.isCurrentOf(context) == true;

  void _onStatus(AnimationStatus status) {
    if (status.isForwardOrCompleted && !_portal.isShowing) {
      _portal.show();
    }
    if (status == AnimationStatus.dismissed && _portal.isShowing) {
      _portal.hide();
    }
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      widget.onChange?.call(status == AnimationStatus.completed);
    }
  }

  void _dismiss() {
    if (!_controller.isForwardOrCompleted) return;
    _controller.reverse();
    widget.onTapHide?.call();
  }

  @override
  void dispose() {
    _scale.dispose();
    _fade.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.groupId ?? this;
    final portal = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (_, event) {
        if (_controller.isForwardOrCompleted &&
            const SingleActivator(
              LogicalKeyboardKey.escape,
            ).accepts(event, HardwareKeyboard.instance)) {
          _dismiss();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: (context, geometry) {
          final direction = Directionality.of(context);
          final touch = context.platformVariant.touch;
          final anchor =
              (widget.childAnchor ??
                      (touch ? Alignment.topCenter : Alignment.bottomCenter))
                  .resolve(direction);
          final panel =
              (widget.popoverAnchor ??
                      (touch ? Alignment.bottomCenter : Alignment.topCenter))
                  .resolve(direction);
          final media = MediaQuery.of(context);
          final style = context.theme.popoverStyle;
          final padding =
              media.padding +
              media.viewInsets +
              style.popoverPadding.resolve(direction);
          final rect = MatrixUtils.transformRect(
            geometry.childPaintTransform,
            Offset.zero & geometry.childSize,
          );
          Widget content = Semantics(
            label: widget.semanticsLabel,
            container: true,
            child: FocusScope(
              child: TapRegion(
                groupId: group,
                onTapOutside: (_) => _dismiss(),
                child: UiPopoverSurface(
                  child: widget.popoverBuilder(context, _controller),
                ),
              ),
            ),
          );
          final motion = context.accessibility.motion;
          if (motion != FAccessibilityMotion.disabled) {
            content = FadeTransition(
              opacity: _fade.drive(style.motion.fadeTween),
              child: content,
            );
          }
          if (motion == FAccessibilityMotion.all) {
            content = ScaleTransition(
              alignment: panel,
              scale: _scale.drive(style.motion.scaleTween),
              child: content,
            );
          }
          return CustomSingleChildLayout(
            delegate: _PanelLayout(
              rect,
              anchor,
              panel,
              widget.spacing(anchor, panel),
              padding,
              widget.constraints,
            ),
            child: content,
          );
        },
        child: TapRegion(
          groupId: group,
          // A trigger may host its own tooltip portal.
          child: Semantics(
            explicitChildNodes: true,
            child: widget.builder(context, _controller, null),
          ),
        ),
      ),
    );
    // Keep the panel's traversal anchor separate from neighboring controls.
    return Semantics(explicitChildNodes: true, child: portal);
  }
}

class _PanelLayout extends SingleChildLayoutDelegate {
  const _PanelLayout(
    this.trigger,
    this.childAnchor,
    this.panelAnchor,
    this.spacing,
    this.padding,
    this.constraints,
  );
  final Rect trigger;
  final Alignment childAnchor, panelAnchor;
  final Offset spacing;
  final EdgeInsets padding;
  final BoxConstraints constraints;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints parent) =>
      constraints.enforce(parent.deflate(padding).loosen());

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final bounds = padding.deflateRect(Offset.zero & size);
    return trigger.topLeft +
        FPortalOverflow.flip(
          bounds.size,
          (
            offset: trigger.topLeft - bounds.topLeft,
            size: trigger.size,
            anchor: childAnchor,
          ),
          (offset: spacing, size: childSize, anchor: panelAnchor),
        );
  }

  @override
  bool shouldRelayout(_PanelLayout old) =>
      trigger != old.trigger ||
      childAnchor != old.childAnchor ||
      panelAnchor != old.panelAnchor ||
      spacing != old.spacing ||
      padding != old.padding ||
      constraints != old.constraints;
}
