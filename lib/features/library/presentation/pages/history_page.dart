import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/reader_navigation.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_list_item.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/collection_view_mode.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_browse_sliver.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_content_row.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_shelf_display_control.dart';
import 'package:flutter_starter/shared/providers/thumbnail_scale_provider.dart';
import 'package:flutter_starter/shared/widgets/app_dialog.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/empty_view.dart';
import 'package:flutter_starter/shared/widgets/error_view.dart';
import 'package:flutter_starter/shared/widgets/loading_view.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_gallery_layout.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_resize_region.dart';

/// 按阅读日期分组展示足迹，保持逐行懒加载。
class HistoryPage extends ConsumerWidget {
  const HistoryPage({
    super.key,
    this.embedded = false,
    this.horizontalPadding = 0,
  });

  final bool embedded;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(historyProvider);
    const sizeKey = LibraryStorageKeys.historyThumbnailScale;
    final view = ref.watch(historyViewProvider);
    final scale = ref.watch(thumbnailScaleProvider(sizeKey));
    final fitWidth = ref.watch(thumbnailFitWidthProvider(sizeKey));
    final gutter = embedded
        ? horizontalPadding
        : appPageHorizontalGutter(context);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            spacing: 8,
            children: [
              Text(
                historyAsync.maybeWhen(
                  data: (items) => '${items.length} 条记录',
                  orElse: () => '最近阅读',
                ),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(fontSize: 11),
              ),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (historyAsync.valueOrNull?.firstOrNull
                      case final recent?) ...[
                    UiButton(
                      onPressed: () =>
                          openComicReader(context, recent.comic.id),
                      height: 36,
                      leading: const Icon(AppIcons.bookOpen, size: 14),
                      child: const Text('继续阅读', style: TextStyle(fontSize: 12)),
                    ),
                    UiButton.ghost(
                      onPressed: () => _confirmClear(context, ref),
                      height: 36,
                      leading: const Icon(AppIcons.trash, size: 14),
                      child: const Text('清空记录', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                  ComicShelfDisplayControl(
                    keyPrefix: 'reading-history',
                    view: view,
                    storageKey: sizeKey,
                    onViewChanged: ref
                        .read(historyViewProvider.notifier)
                        .setView,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: historyAsync.when(
            loading: () => const LoadingView(message: '读取历史…'),
            error: (error, _) => ErrorView(message: '读取历史失败：$error'),
            data: (items) {
              if (items.isEmpty) {
                return const EmptyView(
                  message: '暂无阅读记录',
                  icon: AppIcons.history,
                );
              }
              final days = <String, List<ComicListItem>>{};
              final indexByComic = <int, int>{};
              for (var index = 0; index < items.length; index++) {
                final item = items[index];
                final day = _dayLabel(item.comic.lastReadAt);
                (days[day] ??= []).add(item);
                indexByComic[item.comic.id] = index;
              }
              final style = Theme.of(context).textTheme.labelMedium?.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              );
              return CustomScrollView(
                scrollCacheExtent: thumbnailGalleryCacheExtent,
                key: PageStorageKey(('history', embedded)),
                slivers: [
                  for (final MapEntry(:key, :value) in days.entries) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          gutter,
                          key == days.keys.first ? 0 : 14,
                          gutter,
                          8,
                        ),
                        child: Text(key, style: style),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      sliver: ComicBrowseSliver(
                        key: ValueKey(key),
                        view: view,
                        items: value,
                        thumbnailScale: scale,
                        fitWidth: fitWidth,
                        itemBuilder: view == LibraryViewMode.list
                            ? (item, _) => _HistoryTile(
                                item: item,
                                index: indexByComic[item.comic.id]!,
                                thumbnailScale: scale,
                              )
                            : null,
                      ),
                    ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),
                ],
              );
            },
          ),
        ),
      ],
    );
    final gallery = PersistentThumbnailResizeRegion(
      storageKey: sizeKey,
      child: content,
    );
    if (embedded) return gallery;
    return Scaffold(
      body: AppPageBody(
        horizontalPadding: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: const AppPageHeader(title: '阅读足迹'),
            ),
            Expanded(child: gallery),
          ],
        ),
      ),
    );
  }

  String _dayLabel(DateTime? date) {
    if (date == null) return '更早';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final localDate = date.toLocal();
    final day = DateTime(localDate.year, localDate.month, localDate.day);
    if (day == today) return '今天';
    if (day == DateTime(now.year, now.month, now.day - 1)) return '昨天';
    return '${day.year} 年 ${day.month} 月 ${day.day} 日';
  }

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final confirmed = await AppDialog.confirm(
      context,
      title: '清空阅读历史？',
      content: '删除全部阅读进度记录（不影响收藏、标签与集合）。',
      confirmText: '清空',
      isDestructive: true,
    );
    if (!confirmed) return;

    final result = await ref.read(comicRepositoryProvider).clearHistory();
    if (context.mounted) {
      result.when(
        onSuccess: (_) => AppToast.success(context, '已清空阅读历史'),
        onFailure: (f) => AppToast.error(context, f.displayMessage),
      );
    }
  }
}

// A new history row is emitted when saving progress updates lastReadAt. Use
// that row as the key so progress is refreshed even within the same second.
final _historyProgressProvider = FutureProvider.autoDispose
    .family<ReadingProgress?, ComicListItem>((ref, item) async {
      final repository = ref.watch(readingProgressRepositoryProvider);
      return (await repository.getProgress(item.comic.id)).dataOrNull;
    });

class _HistoryTile extends ConsumerWidget {
  const _HistoryTile({
    required this.item,
    required this.index,
    required this.thumbnailScale,
  });

  final ComicListItem item;
  final int index;
  final double thumbnailScale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comic = item.comic;
    final lastRead = comic.lastReadAt?.toLocal();
    final timeText = lastRead != null
        ? '${lastRead.hour.toString().padLeft(2, '0')}:${lastRead.minute.toString().padLeft(2, '0')}'
        : '';
    final progress = ref.watch(_historyProgressProvider(item)).valueOrNull;
    final currentChapter = progress == null
        ? null
        : ref
              .watch(chaptersByComicProvider(comic.id))
              .valueOrNull
              ?.where((chapter) => chapter.id == progress.chapterId)
              .firstOrNull;
    return ComicContentRow(
      item: item,
      index: index,
      thumbnailScale: thumbnailScale,
      subtitle: [
        if (timeText.isNotEmpty) timeText,
        currentChapter?.title ?? '${item.chapterCount} 章',
      ].join(' · '),
    );
  }
}
