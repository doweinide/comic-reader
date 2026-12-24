import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/gestures.dart'
    show
        GestureBinding,
        LongPressGestureRecognizer,
        computeHitSlop,
        kPrimaryButton,
        kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../platform/platform_providers.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/secondary_touch_gesture.dart';
import 'shelf_touch_drag.dart';

/// Shows the same library actions for a secondary click and a stationary hold.
class LibraryContextMenuArea extends ConsumerStatefulWidget {
  const LibraryContextMenuArea({
    super.key,
    required this.items,
    required this.child,
  });

  final List<UiMenuItem> items;
  final Widget child;

  @override
  ConsumerState<LibraryContextMenuArea> createState() =>
      _LibraryContextMenuAreaState();
}

class _LibraryContextMenuAreaState
    extends ConsumerState<LibraryContextMenuArea> {
  final _menu = UiPopoverController();
  Offset _position = Offset.zero;
  int? _touchPointer;
  Offset _touchDown = Offset.zero;
  Offset _touchPosition = Offset.zero;
  Timer? _holdTimer;

  @override
  void dispose() {
    _clearHold();
    _menu.dispose();
    super.dispose();
  }

  void _showAt(Offset position) {
    final selection = context.findAncestorStateOfType<SelectableRegionState>();
    selection?.hideToolbar();
    selection?.clearSelection();
    setState(() => _position = position);
    _menu.show();
  }

  void _clearHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _touchPointer = null;
  }

  void _pointerDown(PointerDownEvent event) {
    final alreadyTracking = _touchPointer != null;
    _clearHold();
    if (event.buttons == kSecondaryButton) return;
    _menu.hide();
    if (alreadyTracking ||
        !secondaryTouchDeviceKinds.contains(event.kind) ||
        event.buttons != kPrimaryButton ||
        hitsShelfText(event)) {
      return;
    }
    _touchPointer = event.pointer;
    _touchDown = event.position;
    _touchPosition = event.position;
    _holdTimer = Timer(secondaryTouchHoldDuration, () {
      _clearHold();
      if (ShelfTouchRegion.maybeOf(context)?.isOnlyTouch(event.pointer) ==
          false) {
        return;
      }
      if (ModalRoute.of(context)?.isCurrent == false) return;
      if (ref.read(platformCapabilitiesProvider).isMobile) {
        unawaited(HapticFeedback.vibrate());
      }
      // End the shelf's held drag before showing the menu. Keep the device and
      // position so touch resampling does not turn the cancel into a move.
      GestureBinding.instance.handlePointerEvent(
        PointerCancelEvent(
          viewId: event.viewId,
          timeStamp: event.timeStamp,
          pointer: event.pointer,
          kind: event.kind,
          device: event.device,
          position: _touchPosition,
        ),
      );
      _showAt(event.position);
    });
  }

  void _pointerMove(PointerMoveEvent event) {
    if (event.pointer != _touchPointer) return;
    _touchPosition = event.position;
    final slop = computeHitSlop(
      event.kind,
      MediaQuery.maybeGestureSettingsOf(context),
    );
    if ((event.position - _touchDown).distance >
        min(slop, secondaryTouchHoldSlop)) {
      _clearHold();
    }
  }

  void _pointerEnd(PointerEvent event) {
    if (event.pointer == _touchPointer) _clearHold();
  }

  @override
  Widget build(BuildContext context) {
    return UiContextMenu(
      controller: _menu,
      anchor: UiGlobalAnchor(_position),
      items: widget.items,
      onSecondaryTapDown: (details) => _showAt(details.globalPosition),
      child: Semantics(
        onLongPress: () {
          final box = context.findRenderObject() as RenderBox;
          _showAt(box.localToGlobal(box.size.center(Offset.zero)));
        },
        // The shelf and its scroll views own movement. Observe the stationary
        // hold without taking their gestures or a child's secondary click.
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _pointerDown,
          onPointerMove: _pointerMove,
          onPointerCancel: _pointerEnd,
          onPointerUp: _pointerEnd,
          onPointerSignal: (_) => _menu.hide(),
          child: RawGestureDetector(
            excludeFromSemantics: true,
            gestures: {
              _CoverLongPress:
                  GestureRecognizerFactoryWithHandlers<_CoverLongPress>(
                    _CoverLongPress.new,
                    (gesture) => gesture.onLongPress = () {},
                  ),
            },
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

// Keep the page's selection recognizer from selecting the nearest caption
// when the user holds a cover or padding. The item's timer owns that menu.
class _CoverLongPress extends LongPressGestureRecognizer {
  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && !hitsShelfText(event);
}
