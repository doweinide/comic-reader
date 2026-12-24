import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_list_item.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/collection_view_mode.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart'
    show LibraryViewMode, collectionsProvider;
import 'package:flutter_starter/features/library/presentation/providers/library_shelf_order.dart';
import 'package:flutter_starter/features/library/presentation/widgets/collection_artwork.dart';
import 'package:flutter_starter/features/library/presentation/widgets/collection_name_dialog.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_browse_sliver.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_content_row.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_shelf_display_control.dart';
import 'package:flutter_starter/features/library/presentation/widgets/library_shelf.dart';
import 'package:flutter_starter/shared/providers/thumbnail_scale_provider.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/empty_view.dart';
import 'package:flutter_starter/shared/widgets/error_view.dart';
import 'package:flutter_starter/shared/widgets/loading_view.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_gallery_layout.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_resize_region.dart';
import 'package:go_router/go_router.dart';

/// 通用漫画列表页：收藏 / 标签 / 集合 共用
///
/// 数据源由 [source] 决定：
/// - favorites → ComicRepository.watchComicList(favorites)
/// - collection/:id → CollectionRepository.watchComicsInCollection
/// - tag/:id → SQL 按 comic_tags 过滤（DataSource 提供）
///
/// 条目支持长按（移动端）/ 右键（桌面端）弹出收藏浮窗。
class ComicListPage extends ConsumerWidget {
  const ComicListPage({
    super.key,
    required this.title,
    required this.source,
    this.id,
  });

  final String title;

  /// favorites / tag / collection
  final String source;

  final int? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 隐私解锁后：收藏 / 标签 / 集合中的隐私漫画一并可见
    final privacyUnlocked = ref.watch(privacyFolderUnlockedProvider);
    final Stream<List<ComicListItem>> stream;
    switch (source) {
      case 'favorites':
        stream = ref
            .watch(comicRepositoryProvider)
            .watchComicList(
              filter: ComicFilter.favorites,
              sort: ComicSort.title,
              excludePrivate: !privacyUnlocked,
            );
      case 'collection':
        stream = id == null
            ? Stream.value(const <ComicListItem>[])
            : ref
                  .watch(collectionRepositoryProvider)
                  .watchComicsInCollection(id!)
                  .map(
                    (items) => privacyUnlocked
                        ? items
                        : items.where((i) => !i.comic.isPrivate).toList(),
                  );
      case 'tag':
        stream = id == null
            ? Stream.value(const <ComicListItem>[])
            : ref
                  .watch(tagRepositoryProvider)
                  .watchComicsByTag(id!)
                  .map(
                    (items) => privacyUnlocked
                        ? items
                        : items.where((i) => !i.comic.isPrivate).toList(),
                  );
      default:
        stream = Stream.value(const <ComicListItem>[]);
    }

    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final customFolder = source == 'collection';
    final gutter = appPageHorizontalGutter(context);
    return Scaffold(
      appBar: customFolder && !compact
          ? null
          : AppBar(
              automaticallyImplyLeading: false,
              leading: compact
                  ? BackButton(
                      onPressed: () => context.canPop()
                          ? context.pop()
                          : context.go(AppRoutes.collections),
                    )
                  : null,
              toolbarHeight: customFolder ? 44 : 64,
              titleSpacing: compact ? null : gutter,
              centerTitle: compact ? null : false,
              title: customFolder ? null : Text(title),
              actions: const [AppHeaderControls()],
            ),
      body: AppPageBody(
        horizontalPadding: 0,
        child: StreamBuilder<List<ComicListItem>>(
          key: ValueKey((source, id, privacyUnlocked)),
          stream: stream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return ErrorView(message: '读取失败：${snapshot.error}');
            }
            if (!snapshot.hasData) {
              return const LoadingView(message: '加载中…');
            }
            final items = [
              for (final item in snapshot.data!)
                if (privacyUnlocked || !item.comic.isPrivate) item,
            ];
            return _ComicResults(
              source: source,
              id: id,
              items: items,
              title: title,
            );
          },
        ),
      ),
    );
  }
}

class _ComicResults extends ConsumerWidget {
  const _ComicResults({
    required this.source,
    required this.id,
    required this.items,
    required this.title,
  });

  final String source;
  final int? id;
  final List<ComicListItem> items;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCollection = source == 'favorites' || source == 'collection';
    final viewProvider = isCollection
        ? collectionComicsViewProvider
        : tagComicsViewProvider;
    final sizeKey = isCollection
        ? LibraryStorageKeys.collectionComicsThumbnailScale
        : LibraryStorageKeys.tagComicsThumbnailScale;
    final view = ref.watch(viewProvider);
    final scale = ref.watch(thumbnailScaleProvider(sizeKey));
    final fitWidth = ref.watch(thumbnailFitWidthProvider(sizeKey));
    final gutter = appPageHorizontalGutter(context);
    final scrollKey = PageStorageKey((source, id));
    final summary = Row(
      children: [
        Expanded(
          child: Text(
            '${items.length} 本漫画',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        ComicShelfDisplayControl(
          keyPrefix: 'comic-list',
          view: view,
          storageKey: sizeKey,
          onViewChanged: ref.read(viewProvider.notifier).setView,
        ),
      ],
    );
    final Widget content;
    if (items.isEmpty) {
      content = EmptyView(
        message: source == 'favorites' ? '还没有收藏的漫画' : '这里还没有漫画',
        icon: source == 'favorites' ? AppIcons.heart : AppIcons.bookMarked,
      );
    } else if (isCollection) {
      content = LibraryShelf.forCollection(
        key: scrollKey,
        items: items,
        view: view,
        thumbnailScale: scale,
        fitWidth: fitWidth,
        scope: source == 'favorites'
            ? LibraryShelfOrderScope.favorites
            : LibraryShelfOrderScope.folder(id!),
        horizontalPadding: gutter,
        bottomPadding: 16,
      );
    } else {
      content = CustomScrollView(
        scrollCacheExtent: thumbnailGalleryCacheExtent,
        key: scrollKey,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 16),
            sliver: ComicBrowseSliver(
              items: items,
              view: view,
              thumbnailScale: scale,
              fitWidth: fitWidth,
            ),
          ),
        ],
      );
    }
    final gallery = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (source == 'collection')
          _CollectionHeader(
            id: id,
            fallbackTitle: title,
            gutter: gutter,
            compact:
                MediaQuery.sizeOf(context).width <= appCompactNavigationWidth,
            summary: summary,
          )
        else
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 8),
            child: summary,
          ),
        if (items.isNotEmpty && view == LibraryViewMode.list)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: const ComicContentListHeader(),
          ),
        Expanded(child: content),
      ],
    );
    return PersistentThumbnailResizeRegion(storageKey: sizeKey, child: gallery);
  }
}

class _CollectionHeader extends ConsumerWidget {
  const _CollectionHeader({
    required this.id,
    required this.fallbackTitle,
    required this.gutter,
    required this.compact,
    required this.summary,
  });

  final int? id;
  final String fallbackTitle;
  final double gutter;
  final bool compact;
  final Widget summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folder = ref.watch(
      collectionsProvider.select(
        (items) => items.valueOrNull
            ?.where((item) => item.collection.id == id)
            .firstOrNull,
      ),
    );
    final theme = Theme.of(context);
    final short = MediaQuery.sizeOf(context).height < 550;
    final coverSize = compact || short ? 80.0 : 152.0;
    final collection = folder?.collection;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        compact ? 4 : 10,
        gutter,
        compact ? 6 : 10,
      ),
      child: Row(
        spacing: compact ? 14 : 24,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: coverSize,
            child: CollectionArtwork(
              cover: folder?.cover,
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Semantics(
                        header: true,
                        child: Text(
                          collection?.name ?? fallbackTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: compact ? 20 : 24,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ),
                    if (collection != null)
                      Tooltip(
                        message: '编辑收藏夹名称',
                        child: UiIconButton.ghost(
                          width: compact ? 44 : 34,
                          height: compact ? 44 : 34,
                          icon: const Icon(AppIcons.editSquare, size: 18),
                          foregroundColor: theme.colorScheme.onSurfaceVariant,
                          onPressed: () => showCollectionNameDialog(
                            context,
                            ref.read(collectionRepositoryProvider),
                            collection: collection,
                          ),
                        ),
                      ),
                  ],
                ),
                summary,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
