import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import '../../app/theme/app_theme.dart';

export 'package:forui/forui.dart';
export 'forui_controls.dart';
export 'forui_overlays.dart';
export 'loading_view.dart' show UiLoadingOverlay;
export 'ui_loading.dart';
export 'ui_popover_style.dart' show UiPopoverSurface;
export 'ui_search_field.dart';
export 'ui_selection_area.dart';

/// Standalone pages and reader controls inherit the same Forui theme.
class AppUiTheme extends StatelessWidget {
  const AppUiTheme({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      FTheme(data: AppTheme.forui(Theme.of(context).brightness), child: child);
}
