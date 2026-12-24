import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/character_models.dart';
import 'character_drop_targets.dart';

Future<String?> showCharacterNameDialog(
  BuildContext context, {
  String initialName = '',
  bool creating = false,
}) => showUiDialog<String>(
  context: context,
  builder: (_) =>
      _CharacterNameDialog(initialName: initialName, creating: creating),
);

class _CharacterNameDialog extends StatefulWidget {
  const _CharacterNameDialog({
    required this.initialName,
    required this.creating,
  });
  final String initialName;
  final bool creating;

  @override
  State<_CharacterNameDialog> createState() => _CharacterNameDialogState();
}

class _CharacterNameDialogState extends State<_CharacterNameDialog> {
  late final _text = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: UiDialog(
      title: Text(widget.creating ? '新建角色' : '角色名称'),
      constraints: const BoxConstraints(maxWidth: 420),
      actions: [
        UiButton.secondary(
          size: UiControlSize.prominent,
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        UiButton(
          size: UiControlSize.prominent,
          enabled: _text.text.trim().isNotEmpty,
          onPressed: () => Navigator.pop(context, _text.text.trim()),
          child: Text(widget.creating ? '创建' : '保存'),
        ),
      ],
      child: UiInput(
        controller: _text,
        autofocus: true,
        maxLength: 64,
        placeholder: const Text('输入角色名称'),
        onChanged: (_) => setState(() {}),
      ),
    ),
  );
}

/// Returns -1 for a new character; null means dismissal.
Future<int?> showCharacterGroupPicker(
  BuildContext context, {
  required List<CharacterGroup> groups,
  required String title,
  int? excludeGroupId,
  bool allowCreate = false,
}) => showUiDialog<int>(
  context: context,
  builder: (context) {
    final candidates = groups.where((g) => g.id != excludeGroupId).toList();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final rowHeight = (scaler.scale(38) + 14).clamp(64.0, double.infinity);
    return Material(
      type: MaterialType.transparency,
      child: UiDialog.custom(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SizedBox(
                width: double.maxFinite,
                height: (candidates.length * rowHeight).clamp(64.0, 360.0),
                child: candidates.isEmpty
                    ? Center(
                        child: Text(
                          allowCreate ? '暂无已确认角色' : '还没有其他角色可合并',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      )
                    : CharacterDropTargets(
                        groups: candidates,
                        picker: true,
                        showReviewTarget: false,
                        onOpenGroup: (id) => Navigator.pop(context, id),
                      ),
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              children: [
                UiButton.secondary(
                  size: UiControlSize.prominent,
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                if (allowCreate)
                  UiButton(
                    size: UiControlSize.prominent,
                    leading: const Icon(AppIcons.plus, size: 16),
                    onPressed: () => Navigator.pop(context, -1),
                    child: const Text('新建角色'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  },
);
