import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../platform/platform_providers.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/secondary_touch_gesture.dart';
import '../bars/reader_chrome.dart';
import '../providers/reader_controller.dart';
import '../reader_key_bindings.dart';
import '../reader_scroll_physics.dart';
import '../reader_viewport_position.dart';
import 'reader_bookmark_drag.dart';
import 'reader_bookmarks.dart';

/// Owns the selection pointer on a spread or on the whole scrolling
/// viewport, so recycling the row under the initial press cannot end a drag.
class ReaderBookmarkGesture extends ConsumerStatefulWidget {
  const ReaderBookmarkGesture({
    super.key,
    this.continuous = false,
    required this.child,
  });

  final bool continuous;
  final Widget child;

  @override
  ConsumerState<ReaderBookmarkGesture> createState() =>
      ReaderBookmarkGestureState();
}

class ReaderBookmarkGestureState extends ConsumerState<ReaderBookmarkGesture>
    with SingleTickerProviderStateMixin {
  late final _drag = ReaderBookmarkDrag(
    pageAxis: widget.continuous ? Axis.vertical : Axis.horizontal,
  );
  Ticker? _edgeTicker;
  static const _dragSlop = 4.0;
  static const _threeFingerJoinWindow = Duration(milliseconds: 250);
  static const _threeFingerSwipeWindow = Duration(milliseconds: 650);
  static const _threeFingerSwipeDistance = 40.0;
  Duration _lastTick = Duration.zero;
  double _edgeSpeed = 0;
  double _pendingWheel = 0;
  Timer? _hold;
  Timer? _tapTimer;
  ({Offset position, VoidCallback action})? _pendingTap;
  int? _pointer;
  int _buttons = 0;
  Offset _down = Offset.zero;
  Offset _point = Offset.zero;
  ValueChanged<Offset>? _showMenu;
  ReaderViewportPosition? _startViewport;
  ScrollableState? _list;
  ScrollPosition? _position;
  bool _armed = false;
  bool _released = false;
  final _touchPointers = <int, PointerDownEvent>{};
  bool _selectionMode = false;
  bool _canSwipe = false;
  bool _holdsSwipeFreeze = false;
  Map<int, Offset>? _swipeTravel;
  _ReaderSelectionTouchRecognizer? _selectionRecognizer;
  ({int pointer, BuildContext context, ValueChanged<Offset> showMenu})?
  _pendingTouch;
  Offset _touchPoint = Offset.zero;

  void press(
    PointerDownEvent event,
    BuildContext pageContext,
    ValueChanged<Offset> showMenu,
  ) {
    if (_pointer != null) return;
    _begin(
      event.pointer,
      event.buttons,
      event.position,
      pageContext,
      showMenu: showMenu,
    );
    _hold = Timer(kLongPressTimeout, _activate);
  }

  void prepareTouch(
    PointerDownEvent event,
    BuildContext pageContext,
    ValueChanged<Offset> showMenu,
  ) {
    if (_selectionMode || _pointer != null || _touchPointers.isNotEmpty) {
      return;
    }
    _pendingTouch = (
      pointer: event.pointer,
      context: pageContext,
      showMenu: showMenu,
    );
    _touchPoint = event.position;
  }

  bool _isSelectingTouch(int pointer) =>
      _pointer == pointer && _buttons == kPrimaryButton;

  bool blocksTouchMotion(int pointer) =>
      _holdsSwipeFreeze || _isSelectingTouch(pointer);

  bool pressInSelectionMode(PointerDownEvent event, BuildContext pageContext) {
    if (!_selectionMode) return false;
    if (_pointer == null && _touchPointers.isEmpty) {
      _begin(event.pointer, event.buttons, event.position, pageContext);
      _activate();
    }
    return true;
  }

  bool deferTouchTap(TapUpDetails tap, VoidCallback action) {
    if (tap.kind != PointerDeviceKind.touch ||
        !ref.read(platformCapabilitiesProvider).isMobile) {
      return false;
    }
    final session = ref.read(readerControllerProvider);
    if (session.loading || session.isPreviewing || session.pages.isEmpty) {
      return false;
    }
    final previous = _pendingTap;
    _cancelPendingTap();
    previous?.action();
    _pendingTap = (position: tap.globalPosition, action: action);
    _tapTimer = Timer(kDoubleTapTimeout, () {
      _pendingTap = null;
      _tapTimer = null;
      action();
    });
    return true;
  }

  bool pressAfterTap(PointerDownEvent event, BuildContext pageContext) {
    final tap = _pendingTap;
    if (tap == null ||
        event.kind != PointerDeviceKind.touch ||
        _pointer != null ||
        _touchPointers.isNotEmpty ||
        (event.position - tap.position).distance > kDoubleTapSlop) {
      return false;
    }
    // TapZones sees the down before the viewport recognizer joins the arena.
    // Give that recognizer ownership of the second contact immediately.
    _cancelPendingTap();
    setState(() => _selectionMode = true);
    return pressInSelectionMode(event, pageContext);
  }

  void _cancelPendingTap() {
    _tapTimer?.cancel();
    _tapTimer = null;
    _pendingTap = null;
  }

  void _trackTouchDown(PointerDownEvent event, bool mobile) {
    if (_touchPointers.isEmpty) _canSwipe = mobile && !_selectionMode;
    _touchPointers[event.pointer] = event;
    if (!_canSwipe) return;
    if (event.kind != PointerDeviceKind.touch ||
        event.buttons != kPrimaryButton ||
        _touchPointers.length > 3 ||
        event.timeStamp - _touchPointers.values.first.timeStamp >
            _threeFingerJoinWindow) {
      _cancelSwipe();
      return;
    }
    if (_touchPointers.length == 3) {
      _swipeTravel = {
        for (final pointer in _touchPointers.keys) pointer: Offset.zero,
      };
      _holdsSwipeFreeze = true;
      acquireReaderListFreeze();
    }
  }

  void _trackSwipeMove(PointerMoveEvent event) {
    if (!_canSwipe || !_touchPointers.containsKey(event.pointer)) return;
    final travel = event.position - _touchPointers[event.pointer]!.position;
    final swipe = _swipeTravel;
    if (swipe == null) {
      if (travel.distanceSquared > kTouchSlop * kTouchSlop) _cancelSwipe();
      return;
    }
    if (event.timeStamp - _touchPointers.values.last.timeStamp >
        _threeFingerSwipeWindow) {
      _cancelSwipe();
      return;
    }
    swipe[event.pointer] = travel;
    if (swipe.values.every(
      (delta) =>
          delta.dy >= _threeFingerSwipeDistance &&
          delta.dx.abs() <= delta.dy * .65,
    )) {
      _cancelSwipe();
      final session = ref.read(readerControllerProvider);
      if (session.loading || session.isPreviewing || session.pages.isEmpty) {
        return;
      }
      if (session.menuVisible) {
        ref.read(readerControllerProvider.notifier).toggleMenu();
      }
      setState(() => _selectionMode = true);
    }
  }

  void _cancelSwipe() {
    _canSwipe = false;
    _swipeTravel = null;
  }

  bool _canStartTouch(PointerDownEvent event) {
    final pending = _pendingTouch;
    return pending != null &&
        pending.pointer == event.pointer &&
        pending.context.mounted;
  }

  void _startHeldTouch() {
    final pending = _pendingTouch!;
    _pendingTouch = null;
    _begin(
      pending.pointer,
      kPrimaryButton,
      _touchPoint,
      pending.context,
      showMenu: pending.showMenu,
    );
    _activate(keepMenu: true);
    if (ref.read(platformCapabilitiesProvider).isMobile) {
      unawaited(HapticFeedback.vibrate());
    }
  }

  void _begin(
    int pointer,
    int buttons,
    Offset point,
    BuildContext pageContext, {
    ValueChanged<Offset>? showMenu,
  }) {
    _pointer = pointer;
    _buttons = buttons;
    _down = _point = point;
    _showMenu = showMenu;
    _startViewport = ref
        .read(readerControllerProvider.notifier)
        .currentViewportPosition;
    // During a programmatic transition the positioned list can mount two
    // scrollables. Bind both geometry and scrolling to the one actually hit.
    _list = widget.continuous ? Scrollable.maybeOf(pageContext) : null;
    _position = _list?.position;
    final canvas = _drag.canvasKey.currentContext;
    if (canvas != null) {
      _drag.begin(
        canvas,
        _down,
        pageTree: _list?.context,
        scrollPosition: _position,
        deferHighlight: true,
      );
    }
  }

  void _activate({bool keepMenu = false}) {
    if (!keepMenu) _showMenu = null;
    if (_armed) return;
    _hold?.cancel();
    _armed = true;
    _drag.showAnchor();
    if (_position != null && _drag.origin != null) {
      _observeLayout(_pointer!);
    }
  }

  void handleSignal(PointerSignalEvent event) {
    _cancelPendingTap();
    _pendingTouch = null;
    if (_pointer == null || _released) return;
    if (_isSelectingTouch(_pointer!)) return;
    final keys = HardwareKeyboard.instance;
    if (!widget.continuous || matchesReaderZoomWheel(context)) {
      _clear();
      return;
    }
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    _activate();
    final position = _position;
    if (position == null || _drag.origin == null || keys.isShiftPressed) return;
    _point = event.position;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (_pointer == null || _released) return;
      final delta = event.scrollDelta.dy;
      if (_pendingWheel.sign != delta.sign) _pendingWheel = 0;
      _pendingWheel += delta;
      _applyWheel(position);
    });
  }

  // A large wheel event can cross several as-yet unbuilt rows. Consume its
  // remaining distance after each layout so their source geometry is captured.
  void _applyWheel(ScrollPosition position) {
    if (_pendingWheel == 0) return;
    final target = (position.pixels + _pendingWheel).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _pendingWheel = target - position.pixels;
    final step = _drag.limitScrollDelta(_pendingWheel);
    if (step == 0) return;
    _pendingWheel -= step;
    position.pointerScroll(step);
  }

  void _move(PointerMoveEvent event) {
    _trackSwipeMove(event);
    if (_pendingTouch?.pointer == event.pointer) _touchPoint = event.position;
    if (event.pointer != _pointer || _released) return;
    if (event.buttons != _buttons) {
      _clear();
      return;
    }
    _point = event.position;
    if ((_point - _down).distanceSquared >= _dragSlop * _dragSlop) _activate();
    if (_drag.origin == null) return;
    if (_position == null) {
      _drag.move(_point);
    } else {
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  // Scroll metrics change before layout, and an adjacent image can finish
  // decoding after scrolling stops. Follow frames that actually occur until
  // release, without requesting idle frames for a stationary selection.
  void _observeLayout(int pointer) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || pointer != _pointer) return;
      if (_list?.mounted != true || !identical(_list!.position, _position)) {
        _clear();
        return;
      }
      if (_released) {
        _finish();
        return;
      }
      _drag.move(_point);
      if (_drag.origin == null) {
        _clear();
        return;
      }
      if (_showMenu == null &&
          (_point != _down || _edgeTicker?.isActive == true)) {
        _updateEdgeScrolling();
      }
      _applyWheel(_position!);
      _observeLayout(pointer);
    });
  }

  void _updateEdgeScrolling() {
    final position = _position;
    if (position == null) return;
    final canvas = _drag.canvasKey.currentContext?.findRenderObject();
    if (canvas is! RenderBox || !canvas.hasSize) return;
    final height = canvas.size.height;
    final edge = math.min(48.0, height / 4);
    if (edge <= 0) return;
    final y = canvas.globalToLocal(_point).dy;
    final penetration = y < edge
        ? (y - edge) / edge
        : math.max(0.0, y - (height - edge)) / edge;
    _edgeSpeed = 720 * penetration.clamp(-1.0, 1.0);
    if (_edgeTarget(position, _edgeSpeed.sign) == position.pixels) {
      _edgeTicker?.stop();
    } else if (_edgeTicker?.isActive != true) {
      _lastTick = Duration.zero;
      (_edgeTicker ??= createTicker(_scrollAtEdge)).start();
    }
  }

  double _edgeTarget(ScrollPosition position, double step) =>
      (position.pixels + _drag.limitScrollDelta(step)).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );

  void _scrollAtEdge(Duration elapsed) {
    final position = _position;
    if (_list?.mounted != true || !identical(_list!.position, position)) {
      _clear();
      return;
    }
    final dt = elapsed - _lastTick;
    _lastTick = elapsed;
    if (dt <= Duration.zero || position == null) return;
    final step = _edgeSpeed * dt.inMicroseconds.clamp(0, 50000) / 1000000;
    final target = _edgeTarget(position, step);
    if (target == position.pixels) {
      _edgeTicker?.stop();
      return;
    }
    position.jumpTo(target);
  }

  void _up(PointerUpEvent event) {
    _endTouch(event);
    if (event.pointer != _pointer) return;
    _point = event.position;
    if ((_point - _down).distanceSquared >= _dragSlop * _dragSlop) _activate();
    _edgeTicker?.stop();
    _hold?.cancel();
    _released = true;
    if (_position != null && _drag.origin != null) {
      WidgetsBinding.instance.scheduleFrame();
    } else {
      _finish();
    }
  }

  void _finish() {
    final menu = _showMenu;
    final viewport = _startViewport;
    final result = menu == null ? _drag.end(_point) : null;
    _clear();
    if (menu != null) {
      menu(_point);
    } else if (result != null) {
      if (_selectionMode) setState(() => _selectionMode = false);
      unawaited(
        openReaderBookmarkSelection(
          ref,
          context,
          selection: result.selection,
          startViewport: viewport,
          page: result.page,
        ),
      );
    }
  }

  void _clear() {
    _hold?.cancel();
    _edgeTicker?.stop();
    _list = null;
    _position = null;
    _startViewport = null;
    _pointer = null;
    _pendingTouch = null;
    _showMenu = null;
    _armed = false;
    _released = false;
    _pendingWheel = 0;
    _drag.clear();
  }

  void _endTouch(PointerEvent event) {
    if (_touchPointers.remove(event.pointer) != null) {
      _cancelSwipe();
      if (_touchPointers.isEmpty && _holdsSwipeFreeze) {
        _holdsSwipeFreeze = false;
        // Keep native scrolling frozen while it handles this final release.
        scheduleMicrotask(releaseReaderListFreeze);
      }
    }
    if (_pendingTouch?.pointer == event.pointer) _pendingTouch = null;
  }

  void _dismissSelectionMode() {
    _clear();
    setState(() => _selectionMode = false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) {
      _cancelPendingTap();
      _clear();
      _cancelSwipe();
      _selectionMode = false;
    }
  }

  @override
  void dispose() {
    _cancelPendingTap();
    _clear();
    if (_holdsSwipeFreeze) releaseReaderListFreeze();
    _drag.dispose();
    _edgeTicker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mobile = ref.watch(platformCapabilitiesProvider).isMobile;
    ref.listen(
      readerControllerProvider.select(
        (s) => (
          s.currentChapter?.id,
          s.currentChapter?.path,
          s.config,
          s.loading,
          s.isPreviewing,
          s.zoomed,
          s.menuVisible,
          s.positionRevision,
          widget.continuous ? null : s.displayPageIndex,
          s.spreads,
        ),
      ),
      (_, _) {
        _cancelPendingTap();
        _cancelSwipe();
        if (_selectionMode) {
          _dismissSelectionMode();
        } else if (_pointer != null || _pendingTouch != null) {
          _clear();
        }
      },
    );
    final reader = Listener(
      onPointerDown: (e) {
        if (secondaryTouchDeviceKinds.contains(e.kind)) {
          _trackTouchDown(e, mobile);
          if (_touchPointers.length > 1) _cancelPendingTap();
          if (_holdsSwipeFreeze) _selectionRecognizer?.claimTouches();
        }
        if ((_pointer != null && _pointer != e.pointer) ||
            (_pendingTouch != null && _pendingTouch!.pointer != e.pointer)) {
          _clear();
        }
      },
      onPointerPanZoomStart: (_) {
        if (_buttons == kSecondaryButton &&
            _pointer != null &&
            widget.continuous) {
          _activate();
        }
      },
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: (e) {
        _endTouch(e);
        if (_pointer == e.pointer) _clear();
      },
      child: RawGestureDetector(
        excludeFromSemantics: true,
        gestures: {
          if (mobile)
            _ReaderSelectionTouchRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  _ReaderSelectionTouchRecognizer
                >(
                  () => _selectionRecognizer = _ReaderSelectionTouchRecognizer(
                    _isSelectingTouch,
                  ),
                  (_) {},
                ),
          _ReaderTouchHoldRecognizer:
              GestureRecognizerFactoryWithHandlers<_ReaderTouchHoldRecognizer>(
                () => _ReaderTouchHoldRecognizer(_canStartTouch),
                (recognizer) => recognizer.onLongPressStart = (_) {
                  _startHeldTouch();
                },
              ),
        },
        child: _drag.buildCanvas(widget.child),
      ),
    );
    return PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) _dismissSelectionMode();
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          reader,
          if (_selectionMode)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                minimum: const EdgeInsets.all(8),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ReaderGlass(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Semantics(
                            liveRegion: true,
                            child: const Text(
                              '拖动划出书签选区',
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        UiButton.ghost(
                          foregroundColor: Colors.white,
                          onPressed: _dismissSelectionMode,
                          child: const Text('取消框选'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReaderSelectionTouchRecognizer extends OneSequenceGestureRecognizer {
  _ReaderSelectionTouchRecognizer(this.isSelecting)
    : super(supportedDevices: secondaryTouchDeviceKinds);

  final bool Function(int pointer) isSelecting;

  // The viewport observes the third down after this recognizer has registered
  // all three pointers. Claim them before a page scroll or image pan can start.
  void claimTouches() => resolve(GestureDisposition.accepted);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (isSelecting(event.pointer)) claimTouches();
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      resolvePointer(event.pointer, GestureDisposition.rejected);
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'reader selection';
}

class _ReaderTouchHoldRecognizer extends LongPressGestureRecognizer {
  _ReaderTouchHoldRecognizer(this.canStart)
    : super(
        duration: secondaryTouchHoldDuration,
        supportedDevices: secondaryTouchDeviceKinds,
      );

  final bool Function(PointerDownEvent) canStart;

  @override
  double get preAcceptSlopTolerance => secondaryTouchHoldSlop;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (canStart(event)) super.addAllowedPointer(event);
  }

  @override
  void didExceedDeadlineWithEvent(PointerDownEvent event) {
    if (canStart(event)) {
      super.didExceedDeadlineWithEvent(event);
    } else {
      resolve(GestureDisposition.rejected);
      stopTrackingPointer(event.pointer);
    }
  }
}
