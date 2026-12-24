import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/router/route_names.dart';
import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_switch_row.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/settings_layout.dart';
import '../../domain/automatic_backup.dart';
import '../providers/backup_providers.dart';
import 'backup_controls.dart';
import 'backup_restore_dialog.dart';

class BackupSettingsPage extends StatelessWidget {
  const BackupSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => const SettingsScaffold(
    title: '备份与恢复',
    backRoute: AppRoutes.settings,
    body: AppPageList(
      topPadding: 8,
      maxContentWidth: 960,
      children: [
        SettingsGroup(child: BackupControls()),
        SizedBox(height: 16),
        AutomaticBackupPanel(),
      ],
    ),
  );
}

class AutomaticBackupPanel extends ConsumerStatefulWidget {
  const AutomaticBackupPanel({super.key});

  @override
  ConsumerState<AutomaticBackupPanel> createState() =>
      _AutomaticBackupPanelState();
}

class _AutomaticBackupPanelState extends ConsumerState<AutomaticBackupPanel> {
  bool _busy = false;
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) AppToast.error(context, '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _configure(AutomaticBackupOptions options) => _run(() async {
    if (options.includePrivate &&
        !ref
            .read(automaticBackupServiceProvider)
            .state
            .options
            .includePrivate) {
      final confirmed = await AppDialog.confirm(
        context,
        title: '包含隐私漫画',
        content: '本地备份将包含隐私漫画的笔记、快照与阅读信息，备份文件未加密。',
        confirmText: '包含隐私内容',
      );
      if (!confirmed) return;
    }
    await ref.read(automaticBackupServiceProvider).configure(options);
  });

  Future<void> _restore(AutomaticBackupEntry entry) => _run(() async {
    final backup = await ref.read(automaticBackupServiceProvider).read(entry);
    if (!mounted) return;
    final result = await confirmRestoreBackup(
      context,
      ref.read(libraryBackupServiceProvider),
      backup,
    );
    if (mounted && result != null) {
      AppToast.success(
        context,
        '已恢复 ${result.restored} 本，跳过 ${result.skipped} 本',
      );
    }
  });

  @override
  Widget build(BuildContext context) => ref
      .watch(automaticBackupStateProvider)
      .when(
        loading: () => const Center(child: UiLoading()),
        error: (error, _) => Text('无法读取本地备份：$error'),
        data: (state) => LayoutBuilder(
          builder: (context, constraints) {
            final local = SettingsGroup(
              title: '本地备份',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Text(
                          '${state.entries.length} 份 · ${_size(state.entries.fold<int>(0, (sum, entry) => sum + entry.bytes))}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        UiButton(
                          onPressed: _busy || state.busy
                              ? null
                              : () => _run(() async {
                                  final entry = await ref
                                      .read(automaticBackupServiceProvider)
                                      .createNow();
                                  if (context.mounted && entry != null) {
                                    AppToast.success(context, '本地备份已保存');
                                  }
                                }),
                          leading: const Icon(AppIcons.plus, size: 15),
                          child: Text(
                            _busy || state.busy ? '正在处理…' : '立即保存本地备份',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (state.entries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 22),
                      child: Text(
                        '暂无本地备份',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  for (final (index, entry) in state.entries.indexed)
                    _entry(entry, ordinal: index + 1),
                  const Divider(height: 1, indent: 14, endIndent: 14),
                  if (state.lastSuccess != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                      child: Text(
                        '最近保存：${_date(state.lastSuccess!)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          AppIcons.folder,
                          size: 16,
                          color: context.theme.colors.mutedForeground,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '仅包含元数据与书签快照，不含源漫画。迁机需先授权目录并扫描。',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (state.error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '最近失败：${state.error}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
            );
            final options = SettingsGroup(
              title: '自动备份',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSwitchRow(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    title: const Text('自动保存'),
                    subtitle: const Text('仅在应用活动期间执行'),
                    toggleOnTap: false,
                    value: state.options.enabled,
                    onChanged: _busy
                        ? null
                        : (value) => _configure(
                            state.options.copyWith(enabled: value),
                          ),
                  ),
                  _option(
                    '保存间隔',
                    state.options.intervalMinutes,
                    {5, 30, 120, 1440, state.options.intervalMinutes},
                    (value) => value == 1440 ? '每天' : '每 $value 分钟',
                    (value) => _configure(
                      state.options.copyWith(intervalMinutes: value),
                    ),
                  ),
                  _option(
                    '保留份数',
                    state.options.maxCount,
                    {3, 5, 10, 20, state.options.maxCount},
                    (value) => '$value 份',
                    (value) =>
                        _configure(state.options.copyWith(maxCount: value)),
                  ),
                  _option(
                    '容量上限',
                    state.options.maxMiB,
                    {32, 128, 512, state.options.maxMiB},
                    (value) => '$value MiB',
                    (value) =>
                        _configure(state.options.copyWith(maxMiB: value)),
                  ),
                  AppSwitchRow(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    title: const Text('包含隐私漫画'),
                    subtitle: const Text('备份未加密，开启前需确认'),
                    toggleOnTap: false,
                    value: state.options.includePrivate,
                    onChanged: _busy
                        ? null
                        : (value) => _configure(
                            state.options.copyWith(includePrivate: value),
                          ),
                  ),
                ],
              ),
            );
            return constraints.maxWidth <
                    720 * MediaQuery.textScalerOf(context).scale(1)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [local, const SizedBox(height: 12), options],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 14, child: local),
                      const SizedBox(width: 12),
                      Expanded(flex: 10, child: options),
                    ],
                  );
          },
        ),
      );

  Widget _option(
    String label,
    int value,
    Set<int> choices,
    String Function(int) format,
    ValueChanged<int> onChanged,
  ) => SettingsChoice<int>(
    label,
    value: value,
    values: choices,
    labelOf: format,
    onChanged: _busy ? null : onChanged,
  );

  Widget _entry(
    AutomaticBackupEntry entry, {
    required int ordinal,
  }) => AppContentRow(
    key: ValueKey(entry.name),
    ordinal: ordinal,
    primaryActionIcon: AppIcons.refresh,
    primaryActionLabel: '恢复这份备份',
    onPrimaryAction: _busy ? null : () => _restore(entry),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    title: Text(
      _date(entry.createdAt),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12),
    ),
    subtitle: Text('${_size(entry.bytes)}${ordinal == 1 ? ' · 最近' : ''}'),
    onTap: _busy ? null : () => _restore(entry),
    hoverActions: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FTooltip(
          tipBuilder: (_, _) => const Text('导出这份备份'),
          child: UiIconButton.ghost(
            icon: const Icon(AppIcons.upload, size: 16),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    final backup = await ref
                        .read(automaticBackupServiceProvider)
                        .read(entry);
                    final saved = await ref
                        .read(backupFileStoreProvider)
                        .save(backup);
                    if (mounted && saved) AppToast.success(context, '备份已导出');
                  }),
          ),
        ),
        FTooltip(
          tipBuilder: (_, _) => const Text('删除这份备份'),
          child: UiIconButton.ghost(
            icon: const Icon(AppIcons.trash, size: 16),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (await AppDialog.confirm(
                      context,
                      title: '删除这份本地备份？',
                      content: '不会删除漫画、阅读记录或其他备份。',
                      confirmText: '删除',
                      isDestructive: true,
                    )) {
                      await ref
                          .read(automaticBackupServiceProvider)
                          .delete(entry);
                    }
                  }),
          ),
        ),
      ],
    ),
  );

  static String _date(DateTime value) =>
      value.toLocal().toString().split('.').first;

  static String _size(int bytes) => bytes >= 1024 * 1024
      ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MiB'
      : '${(bytes / 1024).toStringAsFixed(1)} KiB';
}
