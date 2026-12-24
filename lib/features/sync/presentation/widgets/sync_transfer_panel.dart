import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/settings_layout.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/sync_activity.dart';
import '../models/sync_views.dart';

/// 同步会话与文件传输共用的任务列表，筛选仅改变展示。
class SyncTransferPanel extends StatefulWidget {
  const SyncTransferPanel({
    super.key,
    required this.activities,
    required this.tasks,
    required this.itemBuilder,
    this.actions,
    this.headerActions,
    this.peerStatus,
    this.loading = false,
    this.error,
    this.compact = false,
  });

  final List<SyncActivity> activities;
  final List<TransferTaskView> tasks;
  final Widget Function(Object) itemBuilder;
  final Widget? actions;
  final Widget? headerActions, peerStatus;
  final bool loading;
  final String? error;
  final bool compact;

  @override
  State<SyncTransferPanel> createState() => _SyncTransferPanelState();
}

enum _TaskFilter { all, metadata, files }

class _SyncTransferPanelState extends State<SyncTransferPanel> {
  _TaskFilter _filter = _TaskFilter.all;
  int _mobileLimit = 12;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final children = widget.activities.where(
      (row) => row.kind != SyncActivityKind.merge,
    );
    // The overview already shows the round summary. Keep it in the task list
    // when it is the only available explanation (e.g. initial connection).
    final steps = widget.activities.where((row) {
      if (row.kind != SyncActivityKind.merge) return true;
      final related = children.where(
        (child) => row.deviceId == null || child.deviceId == row.deviceId,
      );
      if (related.isEmpty) return true;
      if (row.isActive) return !related.any((child) => child.isActive);
      if (row.phase == SyncActivityPhase.completed) return false;
      return !related.any((child) => child.phase == row.phase);
    }).toList();
    final files = widget.tasks;
    final unfinishedFiles = files.where(
      (task) => task.state != 'completed' && task.state != 'canceled',
    );
    final finishedFiles = files.where(
      (task) => task.state == 'completed' || task.state == 'canceled',
    );
    bool needsAttention(SyncActivity row) =>
        row.isActive || row.phase == SyncActivityPhase.failed;
    final entries = <Object>[
      if (_filter != _TaskFilter.files) ...steps.where(needsAttention),
      if (_filter != _TaskFilter.metadata) ...unfinishedFiles,
      if (_filter != _TaskFilter.files)
        ...steps.where((row) => !needsAttention(row)),
      if (_filter != _TaskFilter.metadata) ...finishedFiles,
    ];
    final count = steps.length + files.length;

    Widget tab(_TaskFilter filter, String label, int count) {
      final selected = _filter == filter;
      return Semantics(
        selected: selected,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected
                    ? theme.colorScheme.primary
                    : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: UiButton.ghost(
            key: ValueKey('sync-task-filter-${filter.name}'),
            height: 42,
            borderRadius: BorderRadius.zero,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            onPressed: () => setState(() {
              _filter = filter;
              _mobileLimit = 12;
            }),
            child: Text(
              '$label $count',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: selected
                    ? theme.colorScheme.onSurface
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      );
    }

    return SettingsGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '本轮同步',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (widget.headerActions != null) widget.headerActions!,
                  ],
                ),
                if (count > 0 && widget.actions != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: widget.actions!,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    tab(_TaskFilter.all, '全部', count),
                    const SizedBox(width: 8),
                    tab(_TaskFilter.metadata, '同步步骤', steps.length),
                    const SizedBox(width: 8),
                    tab(_TaskFilter.files, '漫画文件', files.length),
                  ],
                ),
              ),
            ),
          ),
          if (widget.peerStatus != null) widget.peerStatus!,
          if (widget.error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '无法读取传输任务：${widget.error}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          if (widget.loading && entries.isEmpty)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: UiLoading()),
            )
          else if (entries.isEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: widget.compact ? 132 : 260,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 22,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      AppIcons.download,
                      size: 28,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      switch (_filter) {
                        _TaskFilter.all => '暂无传输任务',
                        _TaskFilter.metadata => '暂无同步步骤',
                        _TaskFilter.files => '暂无漫画文件传输',
                      },
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '本轮同步步骤和文件收发进度会显示在这里',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            )
          else if (widget.compact)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, entry)
                    in entries.take(_mobileLimit).indexed) ...[
                  if (index > 0)
                    const Divider(height: 1, indent: 16, endIndent: 16),
                  widget.itemBuilder(entry),
                ],
                if (entries.length > _mobileLimit)
                  UiButton.ghost(
                    onPressed: () => setState(() => _mobileLimit += 12),
                    child: Text('显示更多（剩余 ${entries.length - _mobileLimit} 项）'),
                  ),
              ],
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 560),
              child: ListView.separated(
                key: ValueKey(_filter),
                primary: false,
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: entries.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, indent: 16, endIndent: 16),
                itemBuilder: (_, index) => widget.itemBuilder(entries[index]),
              ),
            ),
        ],
      ),
    );
  }
}
