import 'dart:ui' show FlutterView;

import 'package:flutter/gestures.dart'
    show
        GestureDisposition,
        GestureTapDownCallback,
        GestureTapUpCallback,
        PointerDownEvent,
        TapGestureRecognizer,
        kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show UncontrolledProviderScope;

import 'app_icons.dart';
import 'app_layout_breakpoints.dart';
import 'ui_popover_style.dart';
import 'ui_selection_area.dart';

export 'ui_panel_popover.dart';

bool useUiBottomSheet(BuildContext context) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => MediaQuery.sizeOf(context).width <= appCompactNavigationWidth,
    };

/// Uses a transparent modal barrier for centered desktop dialogs.
/// Mobile and compact windows present a bottom sheet above the full app.
Future<T?> showUiDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = false,
  bool enableDrag = true,
}) {
  // Root overlays must see the initiating reader's catalog, even if it is
  // scoped below the Navigator. Standalone dialogs need no ProviderScope.
  final scope = context
      .getInheritedWidgetOfExactType<UncontrolledProviderScope>();
  Widget content(BuildContext ctx) =>
      scope == null ||
          ctx
                  .getInheritedWidgetOfExactType<UncontrolledProviderScope>()
                  ?.container ==
              scope.container
      ? builder(ctx)
      : UncontrolledProviderScope(
          container: scope.container,
          child: Builder(builder: builder),
        );
  if (!useUiBottomSheet(context)) {
    return showFDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
      routeStyle: FDialogRouteStyleDelta.delta(barrierFilter: () => null),
      builder: (context, _, _) => content(context),
    );
  }

  final navigator = Navigator.of(context, rootNavigator: true);
  final forui = FTheme.capture(from: context, to: navigator.context);
  final draggable = barrierDismissible && enableDrag;
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    isDismissible: barrierDismissible,
    enableDrag: draggable,
    showDragHandle: draggable,
    barrierColor: Colors.black45,
    backgroundColor: context.theme.colors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    constraints: const BoxConstraints(maxWidth: appCompactNavigationWidth),
    clipBehavior: Clip.antiAlias,
    builder: (context) => forui.wrap(
      Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: _UiBottomSheetScope(child: Builder(builder: content)),
        ),
      ),
    ),
  );
}

class _UiBottomSheetScope extends InheritedWidget {
  const _UiBottomSheetScope({required super.child});

  @override
  bool updateShouldNotify(_UiBottomSheetScope oldWidget) => false;
}

class UiDialog extends StatelessWidget {
  const UiDialog({
    super.key,
    this.title,
    this.description,
    this.child,
    this.actions = const [],
    this.constraints = const BoxConstraints(maxWidth: 560),
  }) : _customLayout = false,
       selectable = true;

  /// Shares the dialog decoration and padding while letting the child own scrolling.
  /// Layouts with their own drag gestures can scope selection to text sections.
  const UiDialog.custom({
    super.key,
    required Widget this.child,
    required this.constraints,
    this.selectable = true,
  }) : title = null,
       description = null,
       actions = const [],
       _customLayout = true;

  final Widget? title, description, child;
  final List<Widget> actions;
  final BoxConstraints constraints;
  final bool _customLayout;
  final bool selectable;
  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final dark = colors.brightness == Brightness.dark;
    final layout = Padding(
      padding: EdgeInsets.all(
        MediaQuery.sizeOf(context).width < 600
            ? 16
            : _customLayout
            ? 20
            : 24,
      ),
      child: _customLayout
          ? child
          : SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null)
                    DefaultTextStyle(
                      style: context.theme.typography.display.xl,
                      child: title!,
                    ),
                  if (description != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: description,
                    ),
                  if (child != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: child,
                    ),
                  if (actions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: actions,
                      ),
                    ),
                ],
              ),
            ),
    );
    final content = selectable ? UiSelectionArea(child: layout) : layout;
    if (context.dependOnInheritedWidgetOfExactType<_UiBottomSheetScope>() !=
        null) {
      return ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: constraints.minHeight,
          maxHeight: constraints.maxHeight,
        ),
        child: content,
      );
    }
    return FDialog(
      constraints: constraints,
      clipBehavior: Clip.antiAlias,
      style: FDialogStyleDelta.delta(
        insetPadding: const EdgeInsetsGeometryDelta.value(
          EdgeInsets.symmetric(horizontal: 14, vertical: 24),
        ),
        decoration: DecorationDelta.value(
          BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: colors.foreground.withValues(alpha: dark ? .12 : .07),
            ),
            color: colors.card,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? .34 : .12),
                blurRadius: 40,
                spreadRadius: -6,
                offset: const Offset(0, 12),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? .16 : .045),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
        ),
      ),
      builder: (_, _) => content,
    );
  }
}

/// Pointer coordinates are converted to the local Forui portal anchor.
class UiGlobalAnchor {
  const UiGlobalAnchor(this.position);
  final Offset position;
}

class UiPopoverController extends ValueNotifier<bool> {
  UiPopoverController() : super(false);
  void show() => value = true;
  void hide() => value = false;
  void toggle() => value = !value;
}

/// A menu entry can either invoke an action or open a group of related actions.
class UiMenuItem {
  const UiMenuItem({
    this.key,
    required this.child,
    this.leading,
    this.onPressed,
    this.enabled = true,
    this.selected = false,
    this.dividerBefore = false,
    this.children = const [],
  });

  final Key? key;
  final Widget child;
  final Widget? leading;
  final VoidCallback? onPressed;
  final bool enabled;
  final bool selected;
  final bool dividerBefore;
  final List<UiMenuItem> children;

  Widget? get _prefix {
    final widget = leading;
    if (widget is! Icon) return widget;
    final filled = AppIcons.menuIcons[widget.icon];
    if (filled == null) return widget;
    return Icon(
      filled,
      key: widget.key,
      size: widget.size,
      color: widget.color,
      semanticLabel: widget.semanticLabel,
      textDirection: widget.textDirection,
      applyTextScaling: widget.applyTextScaling,
    );
  }
}

/// Anchored action menu. Forui owns traversal, scrolling, and submenu hover.
class UiMenu extends StatefulWidget {
  const UiMenu({
    super.key,
    this.items,
    this.itemsBuilder,
    required this.builder,
    this.menuAnchor = Alignment.topCenter,
    this.childAnchor = Alignment.bottomCenter,
    this.maxHeight = double.infinity,
    this.intrinsicWidth = true,
    this.control = const FPopoverControl.managed(),
    this.anchor,
  }) : assert((items == null) != (itemsBuilder == null));

  final List<UiMenuItem>? items;
  final List<UiMenuItem> Function()? itemsBuilder;
  final Widget Function(BuildContext, FPopoverController) builder;
  final AlignmentGeometry menuAnchor, childAnchor;
  final double maxHeight;
  final bool intrinsicWidth;
  final FPopoverControl control;
  final UiGlobalAnchor? anchor;

  @override
  State<UiMenu> createState() => _UiMenuState();
}

class _UiMenuState extends State<UiMenu> with WidgetsBindingObserver {
  FPopoverController? _visibleMenu;
  FlutterView? _view;
  Size? _viewSize;
  Key? _menuKey;

  // Temporary action menus close before window resizing can move their anchor.
  // Only the painted menu observes metrics; keyboard inset changes keep it open.
  void _watchSize(BuildContext context, FPopoverController menu) {
    if (identical(_visibleMenu, menu)) return;
    _stopWatching();
    final view = View.of(context);
    _view = view;
    _viewSize = view.physicalSize / view.devicePixelRatio;
    _visibleMenu = menu..addListener(_onMenuChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  void _onMenuChanged() {
    if (_visibleMenu?.status == AnimationStatus.dismissed) _stopWatching();
  }

  void _stopWatching() {
    if (_visibleMenu == null) return;
    WidgetsBinding.instance.removeObserver(this);
    _visibleMenu?.removeListener(_onMenuChanged);
    _visibleMenu = null;
    _view = null;
  }

  @override
  void didChangeMetrics() {
    final view = _view;
    final menu = _visibleMenu;
    if (view == null ||
        menu == null ||
        _viewSize == view.physicalSize / view.devicePixelRatio) {
      return;
    }
    _stopWatching();
    if (menu.status == AnimationStatus.reverse) {
      // Forui ignores hide() during its exit animation. Retire that subtree
      // before the new window geometry reaches its already-closing portal.
      setState(() => _menuKey = UniqueKey());
    } else {
      menu.hide(animated: false);
    }
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pointer = widget.anchor;
    return FPopoverMenu(
      key: _menuKey,
      control: widget.control,
      style: uiMenuStyle(context, minWidth: 164, maxWidth: 280),
      menuAnchor: widget.menuAnchor,
      childAnchor: widget.childAnchor,
      intrinsicWidth: widget.intrinsicWidth,
      maxHeight: widget.maxHeight,
      spacing: pointer == null
          ? const FPortalSpacing.spacing(4)
          : FPortalSpacing.zero,
      overflow: pointer == null
          ? FPortalOverflow.flip
          : _PointerAnchorOverflow(context, pointer.position),
      menuBuilder: (context, controller, _) {
        if (pointer == null) _watchSize(context, controller);
        return _groups(
          widget.itemsBuilder?.call() ?? widget.items!,
          controller,
        );
      },
      builder: (context, controller, _) => widget.builder(context, controller),
    );
  }

  // Forui draws separators between groups and handles scrolling across them.
  static List<FItemGroup> _groups(
    List<UiMenuItem> entries,
    FPopoverController root,
  ) {
    final groups = <FItemGroup>[];
    var rows = <FItemMixin>[];
    for (final entry in entries) {
      if (entry.dividerBefore && rows.isNotEmpty) {
        groups.add(FItemGroup(children: rows));
        rows = [];
      }
      final isSubmenu = entry.children.isNotEmpty;
      assert(!isSubmenu || entry.onPressed == null);
      if (isSubmenu && entry.enabled) {
        rows.add(
          FSubmenuItem(
            key: entry.key,
            title: entry.child,
            prefix: entry._prefix,
            suffix: const Icon(AppIcons.chevronRight, size: 12),
            submenu: _groups(entry.children, root),
          ),
        );
      } else {
        final action = entry.onPressed;
        rows.add(
          FItem(
            key: entry.key,
            title: entry.child,
            prefix: entry._prefix,
            suffix: isSubmenu
                ? const Icon(AppIcons.chevronRight, size: 12)
                : entry.selected
                ? const Icon(AppIcons.check, size: 13)
                : null,
            selected: entry.selected,
            enabled: entry.enabled && action != null,
            onPress: action == null
                ? null
                : () {
                    root.hide();
                    action();
                  },
          ),
        );
      }
    }
    if (rows.isNotEmpty) groups.add(FItemGroup(children: rows));
    return groups;
  }
}

class UiContextMenu extends StatefulWidget {
  const UiContextMenu({
    super.key,
    required this.controller,
    required this.items,
    required this.child,
    this.anchor,
    this.onSecondaryTapDown,
    this.onSecondaryTapUp,
  });

  final UiPopoverController controller;
  final List<UiMenuItem> items;
  final Widget child;
  final UiGlobalAnchor? anchor;
  final GestureTapDownCallback? onSecondaryTapDown;
  final GestureTapUpCallback? onSecondaryTapUp;

  @override
  State<UiContextMenu> createState() => _UiContextMenuState();
}

class _UiContextMenuState extends State<UiContextMenu> {
  final _host = OverlayPortalController();
  FPopoverController? _menu;
  UiGlobalAnchor? _defaultAnchor;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
    if (widget.controller.value) _syncAfterLayout();
  }

  @override
  void didUpdateWidget(UiContextMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
      _syncAfterLayout();
    }
  }

  void _syncAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  void _sync() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _syncAfterLayout();
      return;
    }
    if (!widget.controller.value) {
      _menu?.hide();
      return;
    }
    if (_host.isShowing) {
      _menu?.show();
      return;
    }
    ContextMenuController.removeAny();
    if (widget.anchor == null) {
      final box = context.findRenderObject() as RenderBox;
      _defaultAnchor = UiGlobalAnchor(
        box.localToGlobal(box.size.bottomRight(Offset.zero)),
      );
    }
    _host.show();
    // Paint the fixed trigger before opening Forui. Its geometry stays stable
    // when the originating grid cell moves, resizes or is recycled.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_host.isShowing) return;
      if (widget.controller.value) {
        _menu?.show();
      } else {
        _dismiss();
      }
    });
  }

  void _dismiss() {
    _menu = null;
    if (_host.isShowing) _host.hide();
    widget.controller.hide();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    super.dispose();
  }

  bool _isActive(BuildContext context) =>
      TickerMode.valuesOf(context).enabled &&
      ModalRoute.isCurrentOf(context) != false;

  Widget _buildHost(BuildContext context) {
    // 菜单动作可能立即打开模态框。只让正在退场的菜单在原锚点淡出，
    // 失去交互的路由不接受后续点击，隐藏分支仍立即卸载。
    final active = _isActive(context);
    final fading =
        _menu?.status == AnimationStatus.reverse &&
        TickerMode.valuesOf(context).enabled;
    if (!active && !fading) {
      _menu = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _host.isShowing && !_isActive(this.context)) {
          _dismiss();
        }
      });
      return const SizedBox.shrink();
    }
    // Keep the trigger and all levels of its menu in paint order, within
    // the portal owned by the originating route.
    return IgnorePointer(
      ignoring: !active,
      child: Overlay.wrap(
        child: Align(
          alignment: Alignment.topLeft,
          child: UiMenu(
            control: FPopoverControl.managed(
              onChange: (shown) {
                if (!shown && mounted) _dismiss();
              },
            ),
            childAnchor: Alignment.topLeft,
            menuAnchor: Alignment.topLeft,
            anchor: widget.anchor ?? _defaultAnchor,
            items: widget.items,
            builder: (_, menu) {
              _menu = menu;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    overlayLocation: OverlayChildLocation.rootOverlay,
    controller: _host,
    overlayChildBuilder: _buildHost,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (_, event) {
        if (widget.controller.value &&
            const SingleActivator(
              LogicalKeyboardKey.escape,
            ).accepts(event, HardwareKeyboard.instance)) {
          widget.controller.hide();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child:
          widget.onSecondaryTapDown == null && widget.onSecondaryTapUp == null
          ? widget.child
          : RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              gestures: {
                _ContextMenuTapRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      _ContextMenuTapRecognizer
                    >(
                      _ContextMenuTapRecognizer.new,
                      (tap) => tap
                        ..onSecondaryTapDown = widget.onSecondaryTapDown
                        ..onSecondaryTapUp = widget.onSecondaryTapUp,
                    ),
              },
              child: widget.child,
            ),
    ),
  );
}

class _ContextMenuTapRecognizer extends TapGestureRecognizer {
  _ContextMenuTapRecognizer()
    : super(allowedButtonsFilter: (buttons) => buttons == kSecondaryButton);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    // SelectableRegion can show its toolbar before the tap arena settles.
    if (primaryPointer == event.pointer) {
      resolvePointer(event.pointer, GestureDisposition.accepted);
    }
  }
}

class _PointerAnchorOverflow implements FPortalOverflow {
  const _PointerAnchorOverflow(this.context, this.position);

  final BuildContext context;
  final Offset position;

  @override
  Offset call(Size view, FPortalChildRect child, FPortalRect portal) {
    // Forui calls overflow during paint. The trigger has finished layout here,
    // and its last position is still valid while the menu animates out.
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) {
      return FPortalOverflow.flip(view, child, portal);
    }
    final point = box.globalToLocal(position);
    return point +
        FPortalOverflow.flip(view, (
          offset: child.offset + point,
          size: Size.zero,
          anchor: Alignment.topLeft,
        ), portal);
  }
}
