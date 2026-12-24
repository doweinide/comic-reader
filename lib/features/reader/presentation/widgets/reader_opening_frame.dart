import 'package:flutter/widgets.dart';

/// Coordinates first-page rendering without controlling the route animation.
class ReaderOpeningFrame extends InheritedWidget {
  const ReaderOpeningFrame({
    super.key,
    required this.inFlight,
    required this.isPending,
    required this.onReady,
    required super.child,
  });

  final bool inFlight;
  final bool Function() isPending;
  final VoidCallback onReady;

  static ReaderOpeningFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReaderOpeningFrame>();

  @override
  bool updateShouldNotify(ReaderOpeningFrame oldWidget) =>
      inFlight != oldWidget.inFlight ||
      isPending != oldWidget.isPending ||
      onReady != oldWidget.onReady;
}
