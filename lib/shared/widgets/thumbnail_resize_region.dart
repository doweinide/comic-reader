import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/thumbnail_scale_provider.dart';
import '../shortcuts/app_shortcuts.dart';
import 'app_toast.dart';
import 'thumbnail_hover_preview.dart';

/// Shortcuts and touch resizing for views that use a local display preference.
class PersistentThumbnailResizeRegion extends ConsumerWidget {
  const PersistentThumbnailResizeRegion({
    super.key,
    required this.storageKey,
    required this.child,
    this.focusedOnly = false,
    this.enabled = true,
    this.wheelEnabled = true,
  });

  final String storageKey;
  final Widget child;
  final bool focusedOnly;
  final bool enabled;
  final bool wheelEnabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = thumbnailScaleProvider(storageKey);
    final notifier = ref.read(scale.notifier);
    // Pending wheel changes are saved before the gallery is disposed.
    final container = ProviderScope.containerOf(context, listen: false);
    return ThumbnailResizeRegion(
      key: ValueKey(storageKey),
      readScale: () => container.read(scale),
      onPreview: notifier.preview,
      onSave: notifier.save,
      focusedOnly: focusedOnly,
      enabled: enabled,
      wheelEnabled: wheelEnabled,
      child: ThumbnailHoverScope(storageKey: storageKey, child: child),
    );
  }
}

/// Adjusts the gallery's existing preference without applying an image transform.
class ThumbnailResizeRegion extends StatefulWidget {
  const ThumbnailResizeRegion({
    super.key,
    required this.readScale,
    required this.onPreview,
    required this.onSave,
    required this.child,
    this.focusedOnly = false,
    this.enabled = true,
    this.wheelEnabled = true,
  });

  /// The scale can also be read during disposal to finish pending wheel input.
  final ValueGetter<double> readScale;
  final ValueChanged<double> onPreview;
  final Future<void> Function(double) onSave;
  final Widget child;
  final bool focusedOnly;
  final bool enabled;
  final bool wheelEnabled;

  @override
  State<ThumbnailResizeRegion> createState() => _ThumbnailResizeRegionState();
}

class _ThumbnailResizeRegionState extends State<ThumbnailResizeRegion> {
  double? _pinchStart;
  double? _pinchPreview;
  double? _wheelPreview;
  Timer? _wheelCommit;
  final _draggingScrollables = <ScrollableState>{};
  final _scrollHolds = <ScrollHoldController>[];

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addLateKeyEventHandler(_onUnclaimedKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeLateKeyEventHandler(_onUnclaimedKey);
    _finishWheel();
    // The parent pager may be leaving the tree too. Let it dispose its own
    // position first; any live ancestor hold is then safe to release.
    if (_scrollHolds.isNotEmpty) scheduleMicrotask(_releaseScrollHolds);
    super.dispose();
  }

  Future<void> _save(double scale) async {
    try {
      await widget.onSave(scale);
    } catch (_) {
      if (mounted) AppToast.error(context, '未能保存缩略图大小');
    }
  }

  KeyEventResult _onUnclaimedKey(KeyEvent event) {
    if (widget.focusedOnly) return KeyEventResult.ignored;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus?.widget is EditableText ||
        focus?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    return _onKeyEvent(event);
  }

  bool get _isCurrentGallery {
    if (!TickerMode.valuesOf(context).enabled) return false;
    // A nested navigator can have a current page underneath a root modal.
    for (var route = ModalRoute.of(context); route != null;) {
      if (!route.isCurrent) return false;
      final navigator = route.navigator;
      route = navigator == null ? null : ModalRoute.of(navigator.context);
    }
    return true;
  }

  KeyEventResult _onKeyEvent(KeyEvent event) {
    if (!widget.enabled ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent) ||
        !_isCurrentGallery) {
      return KeyEventResult.ignored;
    }
    final shortcuts = AppShortcutScope.of(context);
    final platform = Theme.of(context).platform;
    final step =
        shortcuts.matchesKey(AppShortcut.thumbnailZoomIn, event, platform)
        ? thumbnailScaleStep
        : shortcuts.matchesKey(AppShortcut.thumbnailZoomOut, event, platform)
        ? -thumbnailScaleStep
        : null;
    if (step == null) return KeyEventResult.ignored;
    final current = widget.readScale();
    final next = normalizeThumbnailScale(current + step);
    if (next != current) {
      widget.onPreview(next);
      unawaited(_save(next));
    }
    return KeyEventResult.handled;
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.scrollDelta.dy == 0 ||
        !widget.enabled ||
        !_isCurrentGallery ||
        !AppShortcutScope.of(context).matchesModifiers(
          AppShortcut.thumbnailZoomWheel,
          Theme.of(context).platform,
        )) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      event.respond(allowPlatformDefault: false);
      final current = widget.readScale();
      final factor = math.exp(
        -event.scrollDelta.dy / kDefaultMouseScrollToScaleFactor,
      );
      final next = normalizeThumbnailScale(current * factor);
      if (next == current) return;
      widget.onPreview(next);
      _wheelPreview = next;
      _wheelCommit?.cancel();
      _wheelCommit = Timer(const Duration(milliseconds: 180), _finishWheel);
    });
  }

  void _finishWheel() {
    _wheelCommit?.cancel();
    _wheelCommit = null;
    final scale = _wheelPreview;
    _wheelPreview = null;
    if (scale != null && scale == widget.readScale()) unawaited(_save(scale));
  }

  void _startPinch() {
    _finishWheel();
    _pinchStart = widget.readScale();
    _pinchPreview = _pinchStart;
    // The first finger may already be scrolling the gallery or its section
    // pager. Stop that drag while both fingers resize the thumbnails.
    _draggingScrollables.removeWhere((scrollable) => !scrollable.mounted);
    for (final scrollable in _draggingScrollables.toList()) {
      _holdScroll(scrollable.position);
    }
    for (final position in _ancestorScrollPositions) {
      _holdScroll(position);
    }
  }

  Iterable<ScrollPosition> get _ancestorScrollPositions sync* {
    for (
      var ancestor = Scrollable.maybeOf(context);
      ancestor != null;
      ancestor = Scrollable.maybeOf(ancestor.context)
    ) {
      yield ancestor.position;
    }
  }

  bool _canTrackSecondTouch(PointerDownEvent event) {
    if (!widget.enabled ||
        !_isCurrentGallery ||
        event.viewId != View.of(context).viewId ||
        !_ancestorScrollPositions.any((p) => p.isScrollingNotifier.value)) {
      return false;
    }
    final box = context.findRenderObject();
    return box is RenderBox &&
        box.hasSize &&
        (Offset.zero & box.size).contains(box.globalToLocal(event.position));
  }

  bool _trackScroll(ScrollNotification notification) {
    final context = notification.context;
    if (context == null) return false;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      if (Scrollable.maybeOf(context) case final scrollable?) {
        _draggingScrollables.add(scrollable);
      }
    } else if (notification is ScrollEndNotification) {
      _draggingScrollables.remove(Scrollable.maybeOf(context));
    }
    return false;
  }

  void _holdScroll(ScrollPosition position) {
    if (!position.isScrollingNotifier.value) return;
    late final ScrollHoldController hold;
    hold = position.hold(() => _scrollHolds.remove(hold));
    _scrollHolds.add(hold);
  }

  void _releaseScrollHolds() {
    for (final hold in _scrollHolds.toList()) {
      hold.cancel();
    }
  }

  void _updatePinch(double ratio) {
    final start = _pinchStart;
    if (start == null || !widget.enabled) return;
    final next = normalizeThumbnailScale(start * ratio);
    if (next == _pinchPreview) return;
    _pinchPreview = next;
    widget.onPreview(next);
  }

  void _endPinch() {
    _releaseScrollHolds();
    final preview = _pinchPreview;
    if (preview != null && preview != _pinchStart) {
      unawaited(_save(preview));
    }
    _pinchStart = null;
    _pinchPreview = null;
  }

  @override
  Widget build(BuildContext context) {
    final touchEnabled = widget.enabled && _isCurrentGallery;
    if (!touchEnabled && _pinchStart != null) {
      // Releasing scroll activities can dispatch notifications. Do it after
      // building the disabled region, when listeners can update their state.
      scheduleMicrotask(() {
        if (mounted && _pinchStart != null) _endPinch();
      });
    }
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) => _onKeyEvent(event),
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        gestures: {
          if (touchEnabled)
            _ThumbnailPinchRecognizer:
                GestureRecognizerFactoryWithHandlers<_ThumbnailPinchRecognizer>(
                  _ThumbnailPinchRecognizer.new,
                  (recognizer) => recognizer
                    ..onStart = _startPinch
                    ..onUpdate = _updatePinch
                    ..onEnd = _endPinch
                    ..canTrackSecondTouch = _canTrackSecondTouch,
                ),
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: _trackScroll,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              widget.child,
              // The upper layer offers the signal before inner Scrollables
              // and lets ordinary hits pass through.
              if (touchEnabled && widget.wheelEnabled)
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerSignal: _onWheel,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Waits for a second touch before claiming the gesture. Pointer tracking
/// continues until lift even if the first touch's arena went to scrolling.
class _ThumbnailPinchRecognizer extends OneSequenceGestureRecognizer {
  _ThumbnailPinchRecognizer()
    : super(supportedDevices: {PointerDeviceKind.touch});

  late VoidCallback onStart;
  late ValueChanged<double> onUpdate;
  late VoidCallback onEnd;
  late bool Function(PointerDownEvent) canTrackSecondTouch;

  final _positions = <int, Offset>{};
  (int, int)? _pair;
  double _startDistance = 1;
  bool _claimed = false;
  bool _observingSecondTouch = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _positions[event.pointer] = event.position;
    if (_claimed) {
      resolvePointer(event.pointer, GestureDisposition.accepted);
    } else if (_positions.length == 2) {
      final (first, second) = (_positions.keys.first, event.pointer);
      _pair = (first, second);
      _startDistance = math.max(1, _distance(first, second));
      _claimed = true;
      _stopObservingSecondTouch();
      resolve(GestureDisposition.accepted);
      invokeCallback('onStart', onStart);
    }
  }

  @override
  void handleNonAllowedPointer(PointerDownEvent event) {}

  @override
  void rejectGesture(int pointer) {
    if (!_claimed &&
        _positions.containsKey(pointer) &&
        !_observingSecondTouch) {
      // A dragging ancestor Scrollable ignores hits to the child viewport.
      // Observe the second down only while the first pointer is still held.
      _observingSecondTouch = true;
      GestureBinding.instance.pointerRouter.addGlobalRoute(_observeSecondTouch);
    }
  }

  void _observeSecondTouch(PointerEvent event) {
    if (event is PointerDownEvent &&
        event.kind == PointerDeviceKind.touch &&
        !_claimed &&
        _positions.length == 1 &&
        !_positions.containsKey(event.pointer) &&
        canTrackSecondTouch(event)) {
      addPointer(event);
    }
  }

  void _stopObservingSecondTouch() {
    if (!_observingSecondTouch) return;
    _observingSecondTouch = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _observeSecondTouch,
    );
  }

  double _distance(int first, int second) =>
      (_positions[first]! - _positions[second]!).distance;

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      if (!_claimed) resolvePointer(event.pointer, GestureDisposition.rejected);
      _removePointer(event.pointer);
    } else if (event is PointerMoveEvent) {
      _positions[event.pointer] = event.position;
      if (_pair case (
        final first,
        final second,
      ) when event.pointer == first || event.pointer == second) {
        invokeCallback(
          'onUpdate',
          () => onUpdate(_distance(first, second) / _startDistance),
        );
      }
    }
  }

  void _removePointer(int pointer) {
    _positions.remove(pointer);
    if (_pair case (
      final first,
      final second,
    ) when pointer == first || pointer == second) {
      _pair = null;
      invokeCallback('onEnd', onEnd);
    }
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _claimed = false;
    _stopObservingSecondTouch();
  }

  @override
  void dispose() {
    _positions.clear();
    _stopObservingSecondTouch();
    super.dispose();
  }

  @override
  String get debugDescription => 'two-finger thumbnail resizing';
}
