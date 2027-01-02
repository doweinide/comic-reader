import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/theme/app_colors.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_layout_breakpoints.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_layout_control.dart';

import 'comic_shelf_display_control.dart';

class LibraryShelfControls extends ConsumerWidget {
  const LibraryShelfControls({
    super.key,
    required this.settings,
    required this.count,
  });

  final LibrarySettings settings;
  final int? count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = ref.read(librarySettingsProvider.notifier);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 480;
        final actionSize =
            MediaQuery.sizeOf(context).width <= appCompactNavigationWidth
            ? UiControlSize.prominent
            : thumbnailControlSize(context);
        final display = ComicShelfDisplayControl(
          triggerSize: actionSize,
          keyPrefix: 'shelf',
          view: settings.view,
          onViewChanged: controller.setView,
          storageKey: LibraryStorageKeys.libraryThumbnailScale,
          grouped: settings.grouped,
          onGroupingChanged: controller.setGrouped,
        );
        final inline =
            constraints.maxWidth >= 720 &&
            MediaQuery.textScalerOf(context).scale(14) <= 17;
        final title = Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 9,
          children: [
            Text(
              '本地书库',
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: compact ? 18 : 21,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
            if (count case final count?)
              Text('$count 本漫画', style: theme.textTheme.bodySmall),
          ],
        );
        // 水平筛选栏不是正文，避免其滚动选区截获下方书名的鼠标拖选。
        final filters = SelectionContainer.disabled(
          child: _ShelfFilters(filter: settings.filter, compact: compact),
        );
        final sort = _SortButton(
          settings: settings,
          compact: compact,
          actionSize: actionSize,
        );
        final ai = FTooltip(
          tipBuilder: (_, _) => const Text('AI 整理'),
          child: UiIconButton.ghost(
            key: const ValueKey('shelf-ai-organization'),
            size: actionSize,
            icon: const Icon(AppIcons.sparkles),
            foregroundColor: colors.onSurfaceVariant,
            onPressed: () => context.push(AppRoutes.aiOrganization),
          ),
        );
        return Padding(
          padding: EdgeInsets.only(
            bottom: settings.grouped ? 4 : (compact ? 6 : 12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (inline) ...[
                    title,
                    const SizedBox(width: 24),
                    Expanded(child: filters),
                    sort,
                    const SizedBox(
                      height: 14,
                      child: VerticalDivider(width: 16),
                    ),
                  ] else
                    Expanded(child: title),
                  ai,
                  display,
                ],
              ),
              if (!inline) ...[
                if (!compact) const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(child: filters),
                    const SizedBox(width: 4),
                    sort,
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 搜索结果数量头部
class ShelfSearchResultHeader extends StatelessWidget {
  const ShelfSearchResultHeader({
    super.key,
    required this.count,
    required this.onClear,
  });

  final int count;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '找到 $count 本',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          UiButton.ghost(
            onPressed: onClear,
            size: UiControlSize.compact,
            leading: Icon(AppIcons.refresh, size: 14),
            child: const Text('显示全部', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }
}

/// 排序按钮（重复点击同一排序切换升降序）
class _SortButton extends ConsumerWidget {
  const _SortButton({
    required this.settings,
    required this.compact,
    required this.actionSize,
  });

  final UiControlSize actionSize;
  final LibrarySettings settings;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = {
      'manual': '手动排序',
      ComicSort.title.name: '标题',
      ComicSort.recentlyAdded.name: '最近添加',
      ComicSort.lastRead.name: '最近阅读',
      ComicSort.recentlyUpdated.name: '最近更新',
    };
    return FTooltip(
      tipBuilder: (_, _) => const Text('排序'),
      child: UiSelect<String>(
        minWidth: 0,
        controlSize: compact ? actionSize : UiControlSize.regular,
        padding: compact ? EdgeInsets.zero : null,
        key: ValueKey(settings.manualOrder ? 'manual' : settings.sort.name),
        initialValue: settings.manualOrder ? 'manual' : settings.sort.name,
        selectedOptionBuilder: (context, _) {
          final icon = Icon(
            settings.manualOrder
                ? AppIcons.manualOrder
                : settings.descending
                ? AppIcons.sortDescending
                : AppIcons.sortAscending,
            size: 18,
          );
          if (compact) {
            return SizedBox.square(
              dimension: actionSize.extent,
              child: Center(child: icon),
            );
          }
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 6),
              Text(
                labels[settings.manualOrder ? 'manual' : settings.sort.name]!,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          );
        },
        options: [
          for (final entry in labels.entries)
            UiOption(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: (value) async {
          if (value == null) return;
          try {
            final notifier = ref.read(librarySettingsProvider.notifier);
            if (value == 'manual') {
              await notifier.useManualOrder();
            } else {
              await notifier.setSort(ComicSort.values.byName(value));
            }
          } catch (error) {
            if (context.mounted) AppToast.error(context, '保存排序设置失败：$error');
          }
        },
      ),
    );
  }
}

class _ShelfFilters extends ConsumerWidget {
  const _ShelfFilters({required this.filter, required this.compact});
  final ComicFilter filter;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final selectedInk = colors.brightness == Brightness.light
        ? AppColors.primaryDark
        : colors.primary;
    final largeText = MediaQuery.textScalerOf(context).scale(12) > 18;
    const labels = {
      ComicFilter.all: '全部',
      ComicFilter.favorites: '收藏',
      ComicFilter.read: '在读',
      ComicFilter.unread: '未读',
    };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final entry in labels.entries) ...[
            UiButton.ghost(
              size: compact ? UiControlSize.compact : UiControlSize.regular,
              borderRadius: BorderRadius.circular(24),
              padding: EdgeInsets.symmetric(
                horizontal: largeText ? 6 : (compact ? 10 : 14),
                vertical: 4,
              ),
              backgroundColor: entry.key == filter
                  ? colors.primary.withValues(alpha: .085)
                  : null,
              foregroundColor: entry.key == filter
                  ? selectedInk
                  : colors.onSurfaceVariant,
              onPressed: () => ref
                  .read(librarySettingsProvider.notifier)
                  .setFilter(entry.key),
              child: Text(
                entry.value,
                style: TextStyle(
                  fontSize: compact ? 12 : 13,
                  fontWeight: entry.key == filter ? FontWeight.w600 : null,
                ),
              ),
            ),
            SizedBox(width: compact ? 2 : 3),
          ],
        ],
      ),
    );
  }
}
