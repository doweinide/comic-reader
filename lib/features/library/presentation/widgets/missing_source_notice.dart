import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/chapter.dart';
import '../providers/library_providers.dart';

/// Missing files do not erase progress, tags or bookmarks during a scan.
class MissingSourceNotice extends ConsumerWidget {
  const MissingSourceNotice({
    super.key,
    required this.comicId,
    required this.chapters,
  });
  final int comicId;
  final List<Chapter> chapters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final missingBook =
        ref.watch(missingComicSourcesProvider).valueOrNull?.contains(comicId) ??
        false;
    final missingChapters =
        ref.watch(missingChapterSourcesProvider).valueOrNull ?? const <int>{};
    final count = chapters
        .where((chapter) => missingChapters.contains(chapter.id))
        .length;
    if (!missingBook && count == 0) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(AppIcons.folderX, size: 17),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  missingBook ? '漫画来源缺失，已保留阅读记录' : '$count 个章节来源缺失，已保留记录',
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '恢复文件或授权后重新扫描；唯一的内容匹配可重新关联。移除索引不会删除源文件。',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          UiButton.outline(
            child: const Text('移除本书索引'),
            onPressed: () async {
              final confirmed = await AppDialog.confirm(
                context,
                title: '移除本书索引？',
                content: '将移除本书的章节、阅读进度、收藏、标签关系、书签记录。源文件保留，此操作无法撤销。',
                confirmText: '移除索引',
                isDestructive: true,
              );
              if (!confirmed || !context.mounted) return;
              try {
                await ref
                    .read(libraryIndexIdentityProvider)
                    .forgetComic(comicId);
                if (context.mounted) context.go('/library');
              } catch (error) {
                if (context.mounted) AppToast.error(context, '移除失败：$error');
              }
            },
          ),
        ],
      ),
    );
  }
}
