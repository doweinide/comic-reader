import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;

const shelfTouchHoldDelay = Duration(milliseconds: 350);

/// Selection and reordering share a card. Only a press on selectable text
/// belongs to the system text-selection gesture.
bool hitsShelfText(PointerDownEvent event) {
  final hit = HitTestResult();
  GestureBinding.instance.hitTestInView(hit, event.position, event.viewId);
  return hit.path.any((entry) {
    final target = entry.target;
    return target is RenderParagraph && target.registrar != null;
  });
}

class ShelfMouseDragGestureRecognizer
    extends ImmediateMultiDragGestureRecognizer {
  ShelfMouseDragGestureRecognizer()
    : super(supportedDevices: {PointerDeviceKind.mouse});

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && !hitsShelfText(event);
}

/// Lets cards rule out simultaneous touches across the entire shelf viewport.
class ShelfTouchRegion extends InheritedWidget {
  const ShelfTouchRegion({
    super.key,
    required this.isOnlyTouch,
    required super.child,
  });

  final bool Function(int pointer) isOnlyTouch;

  static ShelfTouchRegion? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ShelfTouchRegion>();

  @override
  bool updateShouldNotify(ShelfTouchRegion oldWidget) =>
      isOnlyTouch != oldWidget.isOnlyTouch;
}

/// A hold claims the gesture, but the drag avatar is only needed once the
/// finger moves. The original card stays mounted so a stationary hold can open
/// its context menu without starting a drag.
class ShelfTouchDragGestureRecognizer
    extends DelayedMultiDragGestureRecognizer {
  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && !hitsShelfText(event);

  ShelfTouchDragGestureRecognizer({
    required GestureMultiDragStartCallback onDragStart,
  }) : super(
         delay: shelfTouchHoldDelay,
         supportedDevices: {
           PointerDeviceKind.touch,
           PointerDeviceKind.stylus,
           PointerDeviceKind.invertedStylus,
           PointerDeviceKind.unknown,
         },
       ) {
    onStart = (position) => _HeldShelfDrag(
      position,
      gestureSettings?.touchSlop ?? kTouchSlop,
      onDragStart,
    );
  }
}

class _HeldShelfDrag extends Drag {
  _HeldShelfDrag(this.origin, this.slop, this.start);

  final Offset origin;
  final double slop;
  final GestureMultiDragStartCallback start;
  Offset _pendingDelta = Offset.zero;
  Drag? _drag;

  @override
  void update(DragUpdateDetails details) {
    if (_drag case final drag?) {
      drag.update(details);
      return;
    }
    _pendingDelta += details.delta;
    if (_pendingDelta.distance <= slop) return;
    _drag = start(origin);
    _drag?.update(
      DragUpdateDetails(
        delta: _pendingDelta,
        globalPosition: origin + _pendingDelta,
        sourceTimeStamp: details.sourceTimeStamp,
      ),
    );
  }

  @override
  void end(DragEndDetails details) => _drag?.end(details);

  @override
  void cancel() => _drag?.cancel();
}
