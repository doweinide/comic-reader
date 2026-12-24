import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../files/domain/utils/path_display_utils.dart';
import '../../domain/entities/comic.dart';
import '../../domain/entities/library_root.dart';
import '../providers/local_source_removal_provider.dart';

UiMenuItem removeLocalComicAction(
  BuildContext context,
  WidgetRef ref,
  Comic comic,
) => _removalAction(
  context,
  label: '本地移除',
  title: '从本机移除《${comic.displayTitle}》？',
  content:
      '将永久删除以下文件或目录。若为目录，其中的全部内容都会删除。\n\n'
      '${_targetPath(comic.sourcePath)}\n\n'
      '如果这是本机唯一的已登记副本，也会移除本书的书签、阅读进度和分组关系。',
  remove: () => ref.read(localSourceRemovalProvider).deleteComic(comic),
);

UiMenuItem deleteLocalRootAction(
  BuildContext context,
  WidgetRef ref,
  LibraryRoot root,
) => _removalAction(
  context,
  label: '删除本地文件夹',
  title: '删除本机上的「${root.name}」？',
  content:
      '将永久删除整个文件夹及其所有子目录和文件，包括非漫画文件。\n\n'
      '${_targetPath(root.path)}\n\n'
      '仅存放于此的漫画也会从本机书架移除，连同本机的书签、阅读进度和分组关系。',
  remove: () => ref.read(localSourceRemovalProvider).deleteRoot(root),
);

String _targetPath(String path) => PathDisplayUtils.isSafPath(path)
    ? '${PathDisplayUtils.displayPath(path)}\n$path'
    : path;

UiMenuItem _removalAction(
  BuildContext context, {
  required String label,
  required String title,
  required String content,
  required Future<void> Function() remove,
}) {
  final color = Theme.of(context).colorScheme.error;
  return UiMenuItem(
    dividerBefore: true,
    leading: Icon(AppIcons.trash, size: 16, color: color),
    child: Text(label, style: TextStyle(color: color)),
    onPressed: () async {
      final confirmed = await AppDialog.confirm(
        context,
        title: title,
        content: content,
        confirmText: '永久删除',
        isDestructive: true,
      );
      if (!confirmed || !context.mounted) return;
      // Successful removal can unmount the initiating row before the toast.
      final feedback = Navigator.of(context).context;
      try {
        await remove();
        if (feedback.mounted) AppToast.success(feedback, '已移除所选本地来源');
      } catch (error) {
        if (feedback.mounted) AppToast.error(feedback, '本地移除失败：$error');
      }
    },
  );
}
