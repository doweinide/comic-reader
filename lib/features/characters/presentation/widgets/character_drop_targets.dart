import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/character_models.dart';
import 'character_cards.dart';
import 'character_search_field.dart';

class CharacterDropTargets extends StatefulWidget {
  const CharacterDropTargets({
    super.key,
    required this.groups,
    required this.showReviewTarget,
    required this.onOpenGroup,
    this.picker = false,
    this.enabled = true,
    this.hasSelection = false,
    this.onAssignSelection,
    this.onDrop,
  });

  final List<CharacterGroup> groups;
  final bool picker;
  final bool enabled;
  final bool hasSelection;
  final bool showReviewTarget;
  final ValueChanged<int?>? onAssignSelection;
  final ValueChanged<int?> onOpenGroup;
  final void Function(List<int> appearanceIds, int? groupId)? onDrop;

  @override
  State<CharacterDropTargets> createState() => _CharacterDropTargetsState();
}

class _CharacterDropTargetsState extends State<CharacterDropTargets> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filter(String query) {
    if (query != _query) setState(() => _query = query);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dock = widget.onDrop != null;
    final assigning = widget.hasSelection;
    final title = assigning
        ? '选择归属'
        : widget.showReviewTarget
        ? '其他角色'
        : '已确认角色';
    final hint = assigning ? '点击或拖放到角色即可归类' : '点击角色查看出场';
    final scaler = MediaQuery.textScalerOf(context);
    final stacked = !dock || scaler.scale(14) > 20;
    final rowExtent = stacked
        ? (scaler.scale(36) + 16).clamp(60.0, double.infinity)
        : 56.0;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final groups = CharacterSearchField.filter(widget.groups, _query);
    final reviewOffset = widget.showReviewTarget && _query.trim().isEmpty
        ? 1
        : 0;
    final targetCount = groups.length + reviewOffset;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final showHeading = !widget.picker && height >= scaler.scale(26) + 80;
        final showHint =
            dock &&
            widget.groups.isNotEmpty &&
            height >= scaler.scale(50) + 104;
        final searchable =
            widget.groups.length >= CharacterSearchField.minGroups ||
            _query.isNotEmpty;
        final showSearch =
            searchable &&
            height >=
                (widget.picker
                    ? scaler.scale(40) + 70
                    : scaler.scale(70) + 130);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showHeading)
              Padding(
                key: const ValueKey('character-role-rail-heading'),
                padding: EdgeInsetsDirectional.fromSTEB(
                  16,
                  dock ? 12 : 6,
                  16,
                  10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text('${groups.length}', style: muted),
                      ],
                    ),
                    if (showHint)
                      Text(
                        hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: assigning
                            ? muted?.copyWith(color: colors.primary)
                            : muted,
                      ),
                  ],
                ),
              ),
            if (showSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: CharacterSearchField(
                  controller: _search,
                  onChanged: _filter,
                ),
              ),
            if (!showSearch && _query.isNotEmpty)
              UiButton.ghost(
                size: UiControlSize.compact,
                onPressed: () {
                  _search.clear();
                  _filter('');
                },
                child: const Text('清除搜索'),
              ),
            Expanded(
              child: ListView.builder(
                key: const ValueKey('character-role-target-list'),
                primary: false,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                itemCount: targetCount == 0 ? 1 : targetCount,
                itemExtent: rowExtent,
                itemBuilder: (context, index) {
                  if (targetCount == 0) {
                    return Center(
                      child: Text(
                        _query.trim().isEmpty ? '暂无已确认角色' : '没有匹配的角色',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                    );
                  }
                  final groupIndex = index - reviewOffset;
                  return _buildTarget(
                    context,
                    groupIndex < 0 ? null : groups[groupIndex],
                    dock: dock,
                    stacked: stacked,
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTarget(
    BuildContext context,
    CharacterGroup? group, {
    required bool dock,
    required bool stacked,
  }) {
    final id = group?.id;
    final key = ValueKey(
      widget.picker ? 'character-choice-$id' : 'character-drop-target-$id',
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = group?.name ?? '待确认';
    final appearances = group?.appearanceCount;
    final subtitle = appearances != null
        ? (dock ? '$appearances 张' : '$appearances 处出场')
        : '查看未分类面孔';
    final count = Text(
      subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        color: colors.onSurfaceVariant,
      ),
    );
    final row = AppContentRow(
      contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      enabled: !widget.hasSelection || widget.enabled,
      leading: ClipOval(
        child: SizedBox.square(
          dimension: dock ? 42 : 44,
          child: group == null
              ? ColoredBox(
                  color: colors.surfaceContainerHighest,
                  child: Icon(
                    AppIcons.inbox,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                )
              : CharacterThumbnail(bytes: group.cover?.thumbnail),
        ),
      ),
      title: Tooltip(
        message: title,
        excludeFromSemantics: true,
        child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      subtitle: stacked ? count : null,
      trailing: !stacked && appearances != null ? count : null,
      onTap: widget.hasSelection
          ? () => widget.onAssignSelection?.call(id)
          : () => widget.onOpenGroup(id),
    );
    final drop = widget.onDrop;
    final enabled = widget.enabled;
    if (drop == null) return KeyedSubtree(key: key, child: row);

    return DragTarget<List<int>>(
      key: key,
      onWillAcceptWithDetails: (details) => enabled && details.data.isNotEmpty,
      onAcceptWithDetails: (details) {
        if (enabled && details.data.isNotEmpty) drop(details.data, id);
      },
      builder: (context, candidates, _) {
        final highlighted = enabled && candidates.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: colors.primary.withValues(alpha: highlighted ? .08 : 0),
            border: Border.all(
              color: highlighted ? colors.primary : Colors.transparent,
            ),
          ),
          child: row,
        );
      },
    );
  }
}
