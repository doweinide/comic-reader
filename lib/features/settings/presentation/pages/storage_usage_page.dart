import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/router/route_names.dart';
import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/error_view.dart';
import '../../../../shared/widgets/loading_view.dart';
import '../../../../shared/widgets/settings_layout.dart';
import '../../domain/storage_usage.dart';
import '../providers/storage_usage_provider.dart';

class StorageUsagePage extends ConsumerWidget {
  const StorageUsagePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(storageUsageProvider);
    void refresh() => ref.invalidate(storageUsageProvider);

    return SettingsScaffold(
      title: '存储使用情况',
      backRoute: AppRoutes.settings,
      actions: [
        Tooltip(
          message: usage.isLoading ? '正在统计存储' : '重新统计',
          child: UiIconButton.ghost(
            size: UiControlSize.prominent,
            icon: usage.isLoading && usage.hasValue
                ? const UiLoading(size: UiLoadingSize.small)
                : const Icon(AppIcons.refresh, size: 18),
            onPressed: usage.isLoading ? null : refresh,
          ),
        ),
      ],
      body: AppPageList(
        topPadding: 8,
        maxContentWidth: 760,
        children: [
          usage.when(
            data: (usage) => _StorageBreakdown(usage: usage),
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: LoadingView(message: '正在统计存储使用情况…'),
            ),
            error: (_, _) => ErrorView(message: '无法统计存储使用情况', onRetry: refresh),
          ),
        ],
      ),
    );
  }
}

class _StorageBreakdown extends StatelessWidget {
  const _StorageBreakdown({required this.usage});

  final StorageUsage usage;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final typography = Theme.of(context).textTheme;
    final totalBytes = usage.totalBytes;
    final isPartial = usage.incompleteCategories.isNotEmpty;
    final categories = StorageCategory.values.toList()
      ..sort((a, b) {
        final sizeOrder = _sizeOf(b).compareTo(_sizeOf(a));
        return sizeOrder == 0 ? a.index.compareTo(b.index) : sizeOrder;
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isPartial ? '已统计总量' : '存储总量', style: typography.titleMedium),
              const SizedBox(height: 3),
              Tooltip(
                message: '$totalBytes 字节',
                child: Text(
                  _formatSize(totalBytes),
                  style: typography.displayLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: SizedBox(
                    height: 14,
                    child: ColoredBox(
                      color: colors.secondary,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final category in categories)
                            if (_sizeOf(category) > 0)
                              Expanded(
                                flex: _sizeOf(category),
                                child: ColoredBox(
                                  color: _styleOf(category).color,
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text('漫画文件及阅读器本机数据', style: typography.bodySmall),
              if (isPartial) ...[
                const SizedBox(height: 6),
                Text('部分项目无法完整统计，占比按已统计空间计算。', style: typography.bodySmall),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        SettingsGroup(
          title: '分类明细',
          child: Column(
            children: [
              for (final category in categories)
                _StorageCategoryRow(
                  category: category,
                  bytes: _sizeOf(category),
                  totalBytes: totalBytes,
                  isPartial: usage.incompleteCategories.contains(category),
                ),
            ],
          ),
        ),
        if (usage.databaseBreakdownEstimated) ...[
          const SizedBox(height: 10),
          Text('数据库各分类大小为估算值。', style: typography.bodySmall),
        ],
      ],
    );
  }

  int _sizeOf(StorageCategory category) => usage.bytesByCategory[category] ?? 0;
}

class _StorageCategoryRow extends StatelessWidget {
  const _StorageCategoryRow({
    required this.category,
    required this.bytes,
    required this.totalBytes,
    required this.isPartial,
  });

  final StorageCategory category;
  final int bytes;
  final int totalBytes;
  final bool isPartial;

  @override
  Widget build(BuildContext context) {
    final style = _styleOf(category);
    final typography = Theme.of(context).textTheme;
    final sizeAvailable = !isPartial || bytes > 0;
    return AppContentRow(
      dense: true,
      leading: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: style.color, shape: BoxShape.circle),
      ),
      title: Text(style.label, style: const TextStyle(fontSize: 13)),
      subtitle: isPartial && sizeAvailable ? const Text('仅统计可读取部分') : null,
      trailing: sizeAvailable
          ? Tooltip(
              message: '$bytes 字节',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _formatSize(bytes),
                    style: typography.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    _formatShare(bytes, totalBytes),
                    style: typography.bodySmall,
                  ),
                ],
              ),
            )
          : Text('未能统计', style: typography.bodySmall),
    );
  }
}

({String label, Color color}) _styleOf(
  StorageCategory category,
) => switch (category) {
  StorageCategory.localComics => (
    label: '本地漫画',
    color: const Color(0xffdc425a),
  ),
  StorageCategory.libraryIndex => (
    label: '书架索引',
    color: const Color(0xff4e79d4),
  ),
  StorageCategory.pageColorIndex => (
    label: '漫画页颜色索引',
    color: const Color(0xff9863cc),
  ),
  StorageCategory.bookmarks => (label: '书签与快照', color: const Color(0xffdb9632)),
  StorageCategory.readingData => (
    label: '阅读数据',
    color: const Color(0xff368d77),
  ),
  StorageCategory.characters => (
    label: '角色相册与模型',
    color: const Color(0xffcc6095),
  ),
  StorageCategory.backups => (label: '本地备份', color: const Color(0xff4d9fbf)),
  StorageCategory.syncData => (label: '同步数据', color: const Color(0xff727dc4)),
  StorageCategory.cache => (label: '缓存与临时文件', color: const Color(0xff6b9849)),
  StorageCategory.settings => (label: '设置', color: const Color(0xffb77754)),
  StorageCategory.other => (label: '其他数据', color: const Color(0xff828894)),
};

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB'];
  var amount = bytes.toDouble();
  var unit = 0;
  while (amount >= 1024 && unit < units.length - 1) {
    amount /= 1024;
    unit++;
  }
  return '${amount.toStringAsFixed(1)} ${units[unit]}';
}

String _formatShare(int bytes, int totalBytes) {
  if (bytes == 0 || totalBytes == 0) return '0%';
  if (bytes == totalBytes) return '100%';
  final percent = bytes / totalBytes * 100;
  if (percent < 0.1) return '<0.1%';
  if (percent > 99.9) return '>99.9%';
  return '${percent.toStringAsFixed(1)}%';
}
