import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_ui.dart';
import '../../domain/character_models.dart';

/// Only filters the current view. Selection and edits still use the full cast.
class CharacterSearchField extends StatelessWidget {
  const CharacterSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.autofocus = false,
  });

  static const minGroups = 8;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  static List<CharacterGroup> filter(List<CharacterGroup> groups, String text) {
    final query = text.trim().toLowerCase();
    if (query.isEmpty) return groups;
    return groups.where((g) => g.name.toLowerCase().contains(query)).toList();
  }

  @override
  Widget build(BuildContext context) => UiSearchField(
    backgroundGradient: LinearGradient(
      colors: [
        Theme.of(context).colorScheme.onSurface.withValues(alpha: .055),
        Theme.of(context).colorScheme.onSurface.withValues(alpha: .035),
      ],
    ),
    hint: '搜索角色名',
    compactHint: '角色名',
    autofocus: autofocus,
    control: FTextFieldControl.managed(
      controller: controller,
      onChange: (next) => onChanged(next.text),
    ),
  );
}
