import 'package:flutter/material.dart';

/// Coordinates the shelf header with the mobile and desktop reading bars.
class ShelfContinueReadingScope extends InheritedWidget {
  const ShelfContinueReadingScope({
    super.key,
    required this.onVisibilityChanged,
    required super.child,
  });

  final void Function(Object card, bool visible) onVisibilityChanged;

  @override
  bool updateShouldNotify(ShelfContinueReadingScope oldWidget) =>
      onVisibilityChanged != oldWidget.onVisibilityChanged;
}

class ShelfContinueReadingMarker extends StatefulWidget {
  const ShelfContinueReadingMarker({super.key, required this.child});

  final Widget child;

  @override
  State<ShelfContinueReadingMarker> createState() =>
      _ShelfContinueReadingMarkerState();
}

class _ShelfContinueReadingMarkerState
    extends State<ShelfContinueReadingMarker> {
  ScrollPosition? _scroll;
  void Function(Object, bool)? _report;
  bool _active = false;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _report = context
        .dependOnInheritedWidgetOfExactType<ShelfContinueReadingScope>()
        ?.onVisibilityChanged;
    _active =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final scroll = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (_scroll != scroll) {
      _scroll?.removeListener(_scheduleCheck);
      _scroll = scroll;
      _scroll?.addListener(_scheduleCheck);
    }
    _scheduleCheck();
  }

  void _scheduleCheck() {
    if (_scheduled || _report == null) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final box = mounted && _active ? context.findRenderObject() : null;
      // The card is the first item in the vertical viewport. Empty and
      // loading shelves use the same card in a fixed header.
      final visible =
          box is RenderBox &&
          box.attached &&
          box.hasSize &&
          (_scroll?.hasPixels != true || _scroll!.pixels < box.size.height);
      _report?.call(this, visible);
    });
  }

  @override
  void dispose() {
    _scroll?.removeListener(_scheduleCheck);
    _scheduleCheck();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          _scheduleCheck();
          return false;
        },
        child: SizeChangedLayoutNotifier(child: widget.child),
      );
}
