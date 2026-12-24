import 'package:flutter/material.dart';

/// Keeps Flutter's selection gestures without overriding control cursors.
class UiSelectionArea extends StatelessWidget {
  const UiSelectionArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DefaultSelectionStyle.merge(
    mouseCursor: MouseCursor.defer,
    child: SelectionArea(child: child),
  );
}
