import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/settings_layout.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/sync_selection.dart';
import '../providers/sync_selection_provider.dart';

class SyncSelectionCard extends ConsumerWidget {
  const SyncSelectionCard({super.key, this.embedded = false});

  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(syncSelectionProvider);
    final theme = Theme.of(context);

    Widget option(
      String key,
      String label,
      bool value,
      SyncSelection Function(SyncSelection, bool) update,
    ) => FCheckbox(
      key: ValueKey('sync-selection-$key'),
      label: Text(label),
      value: value,
      onChange: (enabled) async {
        try {
          await ref
              .read(syncSelectionProvider.notifier)
              .set(update(ref.read(syncSelectionProvider), enabled));
        } catch (error) {
          if (context.mounted) AppToast.error(context, '同步内容保存失败：$error');
        }
      },
    );

    final options = [
      option(
        'readingProgress',
        '阅读进度',
        selection.readingProgress,
        (value, enabled) => value.copyWith(readingProgress: enabled),
      ),
      option(
        'readerSettings',
        '阅读设置',
        selection.readerSettings,
        (value, enabled) => value.copyWith(readerSettings: enabled),
      ),
      option(
        'favorites',
        '收藏',
        selection.favorites,
        (value, enabled) => value.copyWith(favorites: enabled),
      ),
      option(
        'bookmarks',
        '书签',
        selection.bookmarks,
        (value, enabled) => value.copyWith(bookmarks: enabled),
      ),
      option(
        'tags',
        '标签',
        selection.tags,
        (value, enabled) => value.copyWith(tags: enabled),
      ),
      option(
        'collections',
        '合集与隐私归档',
        selection.collections,
        (value, enabled) => value.copyWith(collections: enabled),
      ),
      option(
        'pageColorIndex',
        '漫画页颜色索引',
        selection.pageColorIndex,
        (value, enabled) => value.copyWith(pageColorIndex: enabled),
      ),
      option(
        'pageOcrIndex',
        '漫画页台词（OCR）',
        selection.pageOcrIndex,
        (value, enabled) => value.copyWith(pageOcrIndex: enabled),
      ),
      option(
        'comicFiles',
        '漫画文件',
        selection.comicFiles,
        (value, enabled) => value.copyWith(comicFiles: enabled),
      ),
    ];

    final selectedCount = [
      selection.readingProgress,
      selection.readerSettings,
      selection.favorites,
      selection.bookmarks,
      selection.tags,
      selection.collections,
      selection.pageColorIndex,
      selection.pageOcrIndex,
      selection.comicFiles,
    ].where((selected) => selected).length;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '同步内容',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (!embedded)
              Text('已选 $selectedCount 项', style: theme.textTheme.bodySmall),
          ],
        ),
        if (embedded) ...[
          const SizedBox(height: 4),
          Text('手动和自动同步只交换两台设备都勾选的内容。', style: theme.textTheme.bodySmall),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns =
                constraints.maxWidth >=
                    236 * MediaQuery.textScalerOf(context).scale(1)
                ? 2
                : 1;
            final width = (constraints.maxWidth - (columns - 1) * 16) / columns;
            return Wrap(
              spacing: 16,
              runSpacing: 12,
              children: [
                for (final item in options) SizedBox(width: width, child: item),
              ],
            );
          },
        ),
        if (!embedded) ...[
          const Divider(height: 26),
          Text('手动和自动同步只交换两台设备都勾选的内容。', style: theme.textTheme.bodySmall),
        ],
        if (selection.bookmarks) ...[
          SizedBox(height: embedded ? 16 : 4),
          Text(
            '两端各自新增的书签都会保留。编辑或删除某条书签，会同步到另一台设备。',
            style: theme.textTheme.bodySmall,
          ),
        ],
        if (selection.isEmpty) ...[
          const SizedBox(height: 12),
          Text(
            '请至少选择一项同步内容',
            key: const ValueKey('sync-selection-empty'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
    return embedded
        ? content
        : SettingsGroup(padding: const EdgeInsets.all(16), child: content);
  }
}
