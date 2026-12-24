import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/settings_layout.dart';
import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../providers/backup_providers.dart';
import 'backup_restore_dialog.dart';

class BackupControls extends ConsumerStatefulWidget {
  const BackupControls({super.key});

  @override
  ConsumerState<BackupControls> createState() => _BackupControlsState();
}

class _BackupControlsState extends ConsumerState<BackupControls> {
  bool _busy = false;

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final backup = await ref.read(libraryBackupServiceProvider).export();
      if (!mounted) return;
      final privateCount = backup.comics
          .where((c) => c['private'] == true)
          .length;
      final confirmed = await AppDialog.confirm(
        context,
        title: '导出元数据备份',
        content:
            '包含 ${backup.comics.length} 本漫画的标题、作者、收藏、阅读进度、标签、合集、书签（含笔记与页面快照）、阅读设置及双页校正。'
            '\n其中有 $privateCount 本隐私漫画；导出文件未加密，请妥善保管。'
            '\n不包含漫画文件、封面文件、设备令牌、密码或目录授权。',
        confirmText: '选择保存位置',
      );
      if (!confirmed || !mounted) return;
      final saved = await ref.read(backupFileStoreProvider).save(backup);
      if (mounted && saved) AppToast.success(context, '备份已导出');
    } catch (error) {
      if (mounted) AppToast.error(context, '导出失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    try {
      final result = await restoreBackupFromFile(
        context,
        ref.read(libraryBackupServiceProvider),
        ref.read(backupFileStoreProvider),
      );
      if (!mounted || result == null) return;
      AppToast.success(
        context,
        '已恢复 ${result.restored} 本，跳过 ${result.skipped} 本与 ${result.skippedLocations} 处无效位置',
      );
    } catch (error) {
      if (mounted) AppToast.error(context, '恢复失败，未提交数据库变更：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SettingsLink(
        _busy ? '正在处理备份…' : '导出元数据备份',
        onTap: _busy ? null : _export,
      ),
      SettingsLink('从备份恢复', onTap: _busy ? null : _restore),
    ],
  );
}
