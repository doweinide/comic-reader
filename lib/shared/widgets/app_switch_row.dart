import 'package:flutter/material.dart';

import 'app_content_row.dart';
import 'forui_controls.dart';

/// A content row with a switch, optionally allowing the whole row to toggle it.
class AppSwitchRow extends StatelessWidget {
  const AppSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.contentPadding,
    this.borderRadius = AppContentRow.defaultRadius,
    this.toggleOnTap = true,
    this.enabled = true,
    this.switchKey,
  });

  final Widget title;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? subtitle;
  final EdgeInsetsGeometry? contentPadding;
  final BorderRadius borderRadius;
  final bool toggleOnTap;
  final bool enabled;
  final Key? switchKey;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return AppContentRow(
      title: title,
      subtitle: subtitle,
      contentPadding: contentPadding,
      borderRadius: borderRadius,
      enabled: enabled,
      onTap: toggleOnTap && change != null ? () => change(!value) : null,
      trailing: UiSwitch(
        key: switchKey,
        value: value,
        onChange: enabled ? change : null,
      ),
    );
  }
}
