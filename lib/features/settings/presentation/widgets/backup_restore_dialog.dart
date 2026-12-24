import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../data/backup_file_store.dart';
import '../../data/library_backup_service.dart';
import '../../domain/library_backup.dart';

Future<BackupRestoreResult?> restoreBackupFromFile(
  BuildContext context,
  LibraryBackupService service,
  BackupFileStore store,
) async {
  final backup = await store.pick();
  if (backup == null || !context.mounted) return null;
  return confirmRestoreBackup(
    context,
    service,
    backup,
    pickReplacement: store.pick,
  );
}

Future<BackupRestoreResult?> confirmRestoreBackup(
  BuildContext context,
  LibraryBackupService service,
  LibraryBackup backup, {
  Future<LibraryBackup?> Function()? pickReplacement,
}) async {
  var currentBackup = backup;
  var mappings = <int, int>{};
  var preview = await service.preview(currentBackup);
  while (true) {
    if (!context.mounted) return null;
    final action = await showUiDialog<String>(
      context: context,
      builder: (context) => Material(
        type: MaterialType.transparency,
        child: UiDialog(
          title: const Text('恢复预检'),
          constraints: const BoxConstraints(maxWidth: 780),
          actions: [
            UiButton.outline(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            if (preview.missing > 0 ||
                preview.ambiguous > 0 ||
                mappings.isNotEmpty)
              UiButton.outline(
                onPressed: () => Navigator.pop(context, 'map'),
                child: const Text('重新关联'),
              ),
            UiButton(
              onPressed: () => Navigator.pop(context, 'restore'),
              child: const Text('合并恢复'),
            ),
          ],
          child: _RestorePreview(
            backup: currentBackup,
            preview: preview,
            onChoose: pickReplacement == null
                ? null
                : () => Navigator.pop(context, 'choose'),
          ),
        ),
      ),
    );
    if (!context.mounted) return null;
    if (action == 'restore') {
      return mappings.isEmpty
          ? service.restore(currentBackup)
          : service.restoreMapped(currentBackup, mappings);
    }
    if (action == 'choose' && pickReplacement != null) {
      final chosen = await pickReplacement();
      if (chosen != null && context.mounted) {
        currentBackup = chosen;
        mappings = {};
        preview = await service.preview(currentBackup);
      }
      continue;
    }
    if (action != 'map') return null;
    final options = await service.mappingOptions(currentBackup);
    final targets = await service.localMappingTargets();
    if (!context.mounted) return null;
    final selected = await showUiDialog<Map<int, int>>(
      context: context,
      builder: (_) =>
          _MappingDialog(options: options, targets: targets, initial: mappings),
    );
    if (selected == null || !context.mounted) continue;
    preview = await service.previewMapped(currentBackup, selected);
    mappings = selected;
  }
}

class _RestorePreview extends StatelessWidget {
  const _RestorePreview({
    required this.backup,
    required this.preview,
    this.onChoose,
  });
  final LibraryBackup backup;
  final BackupPreview preview;
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final caption = Theme.of(context).textTheme.bodySmall;
    final stats = [
      ('可匹配', preview.matched, '本'),
      ('未找到', preview.missing, '本'),
      ('重名歧义', preview.ambiguous, '本'),
      ('不可恢复的位置', preview.missingChapters, '处'),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Wrap(
          spacing: 10,
          runSpacing: 7,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _RestoreStep(label: '选择备份', number: 1, complete: true),
            _RestoreStep(label: '预检匹配', number: 2, active: true),
            _RestoreStep(label: '确认合并', number: 3),
          ],
        ),
        const SizedBox(height: 14),
        AppSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const AppIconBadge(icon: AppIcons.folder),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '漫画元数据备份',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${backup.data['createdAt']} · ${backup.comics.length} 本漫画',
                          style: caption,
                        ),
                      ],
                    ),
                  ),
                  if (onChoose != null)
                    UiButton.ghost(
                      onPressed: onChoose,
                      child: const Text('重新选择'),
                    ),
                ],
              ),
              const Divider(height: 24),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 360 ? 4 : 2;
                  final width =
                      (constraints.maxWidth - (columns - 1) * 8) / columns;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (label, count, unit) in stats)
                        Container(
                          width: width,
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: colors.secondary,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$count',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                              const SizedBox(height: 4),
                              Text('$label $count $unit', style: caption),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (preview.missing + preview.ambiguous > 0) ...[
                const Divider(height: 24),
                Text(
                  '${preview.missing + preview.ambiguous} 本漫画待确认来源',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text('关联到已入库漫画，或跳过这些记录。缺失来源先授权并扫描。', style: caption),
              ],
              const Divider(height: 20),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 10),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                title: const Text('恢复范围与保留规则', style: TextStyle(fontSize: 12)),
                children: [
                  Text(
                    '将覆盖匹配漫画的标题、作者、收藏与备份中的阅读设置。较新的本地进度保留。\n'
                    '标签、合集、书签与双页校正合并，保留原隐私状态。\n'
                    '备份仅包含元数据。源漫画、目录授权、密码及设备令牌均由本机管理，未匹配记录会跳过。',
                    style: caption?.copyWith(height: 1.7),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RestoreStep extends StatelessWidget {
  const _RestoreStep({
    required this.label,
    required this.number,
    this.complete = false,
    this.active = false,
  });

  final String label;
  final int number;
  final bool complete;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active
                ? colors.primary
                : complete
                ? colors.primary.withValues(alpha: .10)
                : colors.secondary,
          ),
          child: complete
              ? Icon(AppIcons.check, size: 14, color: colors.primary)
              : Text(
                  '$number',
                  style: TextStyle(
                    fontSize: 11,
                    color: active
                        ? colors.primaryForeground
                        : colors.mutedForeground,
                  ),
                ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: active ? colors.primary : colors.mutedForeground,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ],
    );
  }
}

class _MappingDialog extends StatefulWidget {
  const _MappingDialog({
    required this.options,
    required this.targets,
    required this.initial,
  });
  final List<BackupMappingOption> options;
  final List<BackupLocalTarget> targets;
  final Map<int, int> initial;
  @override
  State<_MappingDialog> createState() => _MappingDialogState();
}

class _MappingDialogState extends State<_MappingDialog> {
  late final Map<int, int> _mappings = {...widget.initial};
  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: UiDialog(
      title: const Text('重新关联来源'),
      description: const Text(
        '选择已入库的漫画，不会移动源文件或授予新目录访问权。只列出公开漫画；隐私漫画按原稳定标识恢复。',
      ),
      actions: [
        UiButton.outline(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        UiButton(
          onPressed: () => Navigator.pop(context, _mappings),
          child: const Text('重新预检'),
        ),
      ],
      child: SizedBox(
        height: (MediaQuery.sizeOf(context).height * .5).clamp(160.0, 440.0),
        child: ListView.separated(
          itemCount: widget.options.length,
          separatorBuilder: (_, _) => const Divider(height: 24),
          itemBuilder: (context, index) {
            final option = widget.options[index];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  option.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                UiSelect<int>(
                  key: ValueKey('backup-mapping-$index'),
                  initialValue: _mappings[option.index] ?? -1,
                  options: [
                    UiOption(
                      value: -1,
                      child: Text(
                        option.automaticComicId == null ? '保持未匹配' : '使用自动匹配',
                      ),
                    ),
                    for (final target in widget.targets)
                      UiOption(value: target.id, child: Text(target.title)),
                  ],
                  selectedOptionBuilder: (_, id) => Text(
                    id == -1
                        ? (option.automaticComicId == null ? '保持未匹配' : '使用自动匹配')
                        : widget.targets
                              .firstWhere((target) => target.id == id)
                              .title,
                  ),
                  onChanged: (id) => setState(() {
                    if (id == null || id == -1) {
                      _mappings.remove(option.index);
                    } else {
                      _mappings[option.index] = id;
                    }
                  }),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
