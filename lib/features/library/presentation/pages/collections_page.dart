import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_collection.dart';
import 'package:flutter_starter/features/library/domain/entities/tag.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/collection_view_mode.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_shelf_order.dart';
import 'package:flutter_starter/features/library/presentation/widgets/collection_artwork.dart';
import 'package:flutter_starter/features/library/presentation/widgets/collection_name_dialog.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_grid_layout.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_shelf_display_control.dart';
import 'package:flutter_starter/features/library/presentation/widgets/library_section_tabs.dart';
import 'package:flutter_starter/features/library/presentation/widgets/reorderable_shelf.dart';
import 'package:flutter_starter/shared/providers/thumbnail_scale_provider.dart';
import 'package:flutter_starter/shared/widgets/app_artwork_button.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';
import 'package:flutter_starter/shared/widgets/app_dialog.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/error_view.dart';
import 'package:flutter_starter/shared/widgets/loading_view.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_gallery_layout.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_resize_region.dart';
import 'package:go_router/go_router.dart';

// 收藏总数独立于书架的搜索、筛选和排序设置。
final _favoriteCountProvider = StreamProvider.autoDispose<int>((ref) {
  final privacyUnlocked = ref.watch(privacyFolderUnlockedProvider);
  return ref
      .watch(comicRepositoryProvider)
      .watchComicList(
        filter: ComicFilter.favorites,
        excludePrivate: !privacyUnlocked,
      )
      .map((items) => items.length);
});

/// 以漫画封面浏览自建合集，收藏与标签各自保留管理入口。
class CollectionsPage extends ConsumerWidget {
  const CollectionsPage({
    super.key,
    this.embedded = false,
    this.includeFavorites = true,
    this.horizontalPadding = 0,
  });

  final bool embedded, includeFavorites;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final gutter = embedded
        ? horizontalPadding
        : appPageHorizontalGutter(context);
    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final tagsAsync = ref.watch(tagsProvider);
    final collectionsAsync = ref.watch(collectionsProvider);
    final favoriteCount = includeFavorites
        ? ref.watch(_favoriteCountProvider).asData?.value
        : null;

    final view = ref.watch(collectionOverviewViewProvider);
    const sizeKey = LibraryStorageKeys.collectionOverviewThumbnailScale;
    final thumbnailScale = ref.watch(thumbnailScaleProvider(sizeKey));
    final fitWidth = ref.watch(thumbnailFitWidthProvider(sizeKey));
    final collections = collectionsAsync.maybeWhen(
      data: (items) => items,
      orElse: () => const <CollectionWithCount>[],
    );
    final byId = {for (final item in collections) item.collection.id: item};
    const favoritesId = 0;
    Widget buildEntry(int id, int _) {
      if (id == favoritesId) {
        return _CollectionCard(
          view: view,
          thumbnailScale: thumbnailScale,
          title: '我的收藏',
          count: favoriteCount,
          favorite: true,
          inlineCaption: compact,
          onOpen: () => context.push(AppRoutes.favoritesPath),
        );
      }
      final item = byId[id]!;
      final collection = item.collection;
      return _CollectionCard(
        view: view,
        thumbnailScale: thumbnailScale,
        title: collection.name,
        count: item.comicCount,
        cover: item.cover,
        inlineCaption: compact,
        onOpen: () => context.push(
          AppRoutes.collectionPath(collection.id, collection.name),
        ),
        onRename: () => showCollectionNameDialog(
          context,
          ref.read(collectionRepositoryProvider),
          collection: collection,
        ),
        onDelete: () => _deleteCollection(context, ref, id, collection.name),
      );
    }

    Widget wrapEntry(int id, Widget draggable) {
      if (id == favoritesId) return draggable;
      final name = byId[id]!.collection.name;
      // 鼠标拖动由内层书架先识别；宽屏上的快速触屏横滑仍能删除。
      return Dismissible(
        key: ValueKey('collection-$id'),
        direction: compact
            ? DismissDirection.none
            : DismissDirection.endToStart,
        background: Container(
          color: theme.colorScheme.errorContainer,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 16),
          child: Icon(
            AppIcons.trash,
            color: theme.colorScheme.onErrorContainer,
            size: 17,
          ),
        ),
        confirmDismiss: (_) async {
          await _deleteCollection(context, ref, id, name);
          return false;
        },
        child: draggable,
      );
    }

    final footer = SliverList.list(
      children: [
        if (collectionsAsync.isLoading)
          const Padding(
            padding: EdgeInsets.all(12),
            child: LoadingView(size: 18),
          ),
        if (collectionsAsync.hasError)
          ErrorView(message: '读取收藏夹失败：${collectionsAsync.error}'),
        const SizedBox(height: 22),
        Row(
          children: [
            const Expanded(
              child: Text(
                '按标签浏览',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            UiButton.ghost(
              height: 36,
              leading: const Icon(AppIcons.plus, size: 14),
              child: const Text('新建标签', style: TextStyle(fontSize: 12)),
              onPressed: () => _createTag(context, ref),
            ),
          ],
        ),
        const SizedBox(height: 10),
        tagsAsync.when(
          loading: () => const LoadingView(size: 18),
          error: (error, _) => ErrorView(message: '读取标签失败：$error'),
          data: (tags) {
            if (tags.isEmpty) {
              return Text('暂无标签', style: theme.textTheme.bodySmall);
            }
            return LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final item in tags)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: .05,
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          UiButton.ghost(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            leading: const Icon(AppIcons.tag, size: 13),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: (constraints.maxWidth - 115)
                                        .clamp(24.0, double.infinity),
                                  ),
                                  child: Text(
                                    item.tag.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  '${item.comicCount}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                            onPressed: () => context.push(
                              AppRoutes.tagPath(item.tag.id, item.tag.name),
                            ),
                          ),
                          FTooltip(
                            tipBuilder: (_, _) => const Text('删除标签'),
                            child: UiIconButton.ghost(
                              width: 28,
                              height: 36,
                              padding: EdgeInsets.zero,
                              icon: const Icon(AppIcons.close, size: 12),
                              onPressed: () =>
                                  _deleteTag(context, ref, item.tag),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
    final collectionCount = collectionsAsync.asData?.value.length;
    final displayControl = ComicShelfDisplayControl(
      keyPrefix: 'collection-overview',
      view: view,
      storageKey: sizeKey,
      triggerSize: compact ? UiControlSize.prominent : null,
      onViewChanged: ref.read(collectionOverviewViewProvider.notifier).setView,
    );
    final header = Padding(
      padding: EdgeInsets.only(top: 2, bottom: compact ? 8 : 14),
      child: compact
          ? Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: '我创建的',
                      children: [
                        if (collectionCount != null)
                          TextSpan(
                            text: '  $collectionCount',
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    semanticsLabel: collectionCount == null
                        ? '我创建的'
                        : '我创建的，$collectionCount 个收藏夹',
                  ),
                ),
                Semantics(
                  label: '新建收藏夹',
                  child: FTooltip(
                    tipBuilder: (_, _) => const Text('新建收藏夹'),
                    child: UiIconButton.ghost(
                      key: const ValueKey('collection-overview-create'),
                      size: UiControlSize.prominent,
                      foregroundColor: theme.colorScheme.onSurfaceVariant,
                      icon: const Icon(AppIcons.plus, size: 16),
                      onPressed: () => createFolder(context, ref),
                    ),
                  ),
                ),
                displayControl,
              ],
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                final narrow = constraints.maxWidth < 410 * scale;
                final summary = Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (includeFavorites)
                        Text('漫画合集', style: theme.textTheme.titleMedium),
                      if (includeFavorites) const SizedBox(height: 3),
                      Text(
                        collectionCount == null
                            ? '正在读取收藏夹'
                            : '$collectionCount 个收藏夹',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                );
                final create = UiButton(
                  height: 36,
                  leading: const Icon(AppIcons.plus, size: 14),
                  child: const Text('新建收藏夹'),
                  onPressed: () => createFolder(context, ref),
                );
                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    spacing: 4,
                    children: [
                      Row(children: [summary, create]),
                      displayControl,
                    ],
                  );
                }
                return Row(
                  spacing: 8,
                  children: [summary, displayControl, create],
                );
              },
            ),
    );
    final shelf = ReorderableShelf.flat(
      key: const PageStorageKey('collection-comics-scroll'),
      scope: LibraryShelfOrderScope.folders,
      ids: [if (includeFavorites) favoritesId, ...byId.keys],
      view: view,
      thumbnailScale: thumbnailScale,
      fitWidth: fitWidth,
      itemBuilder: buildEntry,
      itemWrapper: wrapEntry,
      canDrag: (id) => id != favoritesId,
      onReorder: (ids) => ref
          .read(libraryShelfOrderProvider.notifier)
          .saveOrder(
            LibraryShelfOrderScope.folders,
            ids.where((id) => id != favoritesId).toList(),
          ),
      gridMetricsBuilder: view == LibraryViewMode.list
          ? null
          : (context, width) => _collectionGrid(
              context,
              width,
              view,
              thumbnailScale,
              inlineCaption: compact,
              fitWidth: fitWidth,
            ),
      horizontalPadding: gutter,
      bottomPadding: 24,
      header: header,
      footerSliver: footer,
    );
    final content = PersistentThumbnailResizeRegion(
      storageKey: sizeKey,
      child: shelf,
    );
    if (embedded) {
      return compact
          ? content
          : PageStorage(
              bucket: ref.watch(collectionSectionStorageProvider),
              child: content,
            );
    }
    return Scaffold(
      body: AppPageBody(
        horizontalPadding: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: const AppPageHeader(title: '收藏夹'),
            ),
            Expanded(child: content),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteCollection(
    BuildContext context,
    WidgetRef ref,
    int collectionId,
    String name,
  ) async {
    final confirmed = await _confirmDeleteCollection(context, name);
    if (confirmed == true && context.mounted) {
      await _removeCollection(context, ref, collectionId);
    }
  }

  Future<void> _removeCollection(
    BuildContext context,
    WidgetRef ref,
    int collectionId,
  ) async {
    final result = await ref
        .read(collectionRepositoryProvider)
        .deleteCollection(collectionId);
    if (context.mounted) {
      result.when(
        onSuccess: (_) => AppToast.success(context, '已删除收藏夹'),
        onFailure: (f) => AppToast.error(context, f.displayMessage),
      );
    }
  }

  Future<void> _createTag(BuildContext context, WidgetRef ref) async {
    final name = await _promptName(context, title: '新建标签', hint: '标签名称');
    if (!context.mounted || name == null || name.isEmpty) return;
    final result = await ref.read(tagRepositoryProvider).createTag(name);
    if (context.mounted) {
      result.when(
        onSuccess: (tag) => AppToast.success(context, '已创建标签「${tag.name}」'),
        onFailure: (f) => AppToast.error(context, f.displayMessage),
      );
    }
  }

  Future<void> _deleteTag(BuildContext context, WidgetRef ref, Tag tag) async {
    final confirmed = await AppDialog.confirm(
      context,
      title: '删除标签「${tag.name}」？',
      content: '漫画不会被删除，仅移除该标签。',
      confirmText: '删除',
      isDestructive: true,
    );
    if (confirmed) {
      await ref.read(tagRepositoryProvider).deleteTag(tag.id);
    }
  }

  static Future<void> createFolder(BuildContext context, WidgetRef ref) =>
      showCollectionNameDialog(context, ref.read(collectionRepositoryProvider));

  Future<bool?> _confirmDeleteCollection(BuildContext context, String name) {
    return AppDialog.confirm(
      context,
      title: '删除收藏夹「$name」？',
      content: '夹内漫画会保留在书架中。',
      confirmText: '删除',
      isDestructive: true,
    );
  }

  static Future<String?> _promptName(
    BuildContext context, {
    required String title,
    required String hint,
  }) {
    var name = '';
    return showUiDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => Material(
        type: MaterialType.transparency,
        child: UiDialog(
          title: Text(title),
          constraints: const BoxConstraints(maxWidth: 400),
          actions: [
            Builder(
              builder: (dialogContext) => UiButton.secondary(
                onPressed: () => Navigator.pop(dialogContext),
                height: 0,
                child: const Text('取消'),
              ),
            ),
            Builder(
              builder: (dialogContext) => UiButton(
                onPressed: () => Navigator.pop(dialogContext, name.trim()),
                height: 0,
                child: const Text('创建'),
              ),
            ),
          ],
          child: UiInput(
            onChanged: (value) => name = value,
            onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
            autofocus: true,
            placeholder: Text(hint),
          ),
        ),
      ),
    );
  }
}

/// Folder covers are landscape; the shared shelf uses this geometry for both
/// layout and the animated position of each folder.
ComicGridMetrics _collectionGrid(
  BuildContext context,
  double availableWidth,
  LibraryViewMode view,
  double thumbnailScale, {
  required bool inlineCaption,
  required bool fitWidth,
}) {
  final dense = view == LibraryViewMode.compact;
  final gap = dense ? 8.0 : 12.0;
  final scaler = MediaQuery.textScalerOf(context);
  final textScale = (scaler.scale(14) / 14).clamp(1.0, 1.6);
  final maxWidth = (dense ? 128 : 240) * textScale;
  final preferredColumns = availableWidth < (dense ? 164 : 280) * textScale
      ? 1
      : ((availableWidth + gap) / (maxWidth + gap)).ceil();
  final minCaptionWidth = UiControlSize.prominent.extent + scaler.scale(44);
  final defaultColumns = inlineCaption
      ? math.min(
          preferredColumns,
          math.max(
            1,
            ((availableWidth + gap) / (minCaptionWidth + gap)).floor(),
          ),
        )
      : preferredColumns;
  final defaultTileWidth =
      (availableWidth - (defaultColumns - 1) * gap) / defaultColumns;
  final minScale = inlineCaption && defaultTileWidth > 0
      ? minCaptionWidth / defaultTileWidth
      : 0.0;
  final (:columns, :tileWidth) = scaleThumbnailGrid(
    width: availableWidth,
    defaultTileWidth: defaultTileWidth,
    gap: gap,
    scale: math.max(minScale, thumbnailScale),
    fitWidth: fitWidth,
  );
  return ComicGridMetrics(
    tileWidth: tileWidth,
    delegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      crossAxisSpacing: gap,
      mainAxisSpacing: dense ? 8 : 14,
      mainAxisExtent:
          tileWidth / _CollectionCard.coverAspectRatio(view) +
          _collectionCaptionHeight(context, inlineCaption),
    ),
  );
}

double _collectionCaptionHeight(BuildContext context, bool inlineCaption) {
  final scaler = MediaQuery.textScalerOf(context);
  final typography = Theme.of(context).textTheme;
  double lineHeight(TextStyle style) =>
      (scaler.scale(style.fontSize!) * (style.height ?? 1.4)).ceilToDouble();
  final titleHeight = lineHeight(typography.titleSmall!);
  final countHeight = lineHeight(typography.bodySmall!);
  return inlineCaption
      ? math.max(
          UiControlSize.prominent.extent,
          math.max(titleHeight, countHeight),
        )
      : math.max(44.0, 16 + titleHeight + countHeight);
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({
    required this.view,
    required this.thumbnailScale,
    required this.title,
    required this.count,
    required this.onOpen,
    this.cover,
    this.favorite = false,
    this.inlineCaption = false,
    this.onRename,
    this.onDelete,
  });

  final LibraryViewMode view;
  final double thumbnailScale;
  final String title;
  final int? count;
  final CollectionCover? cover;
  final bool favorite;
  final bool inlineCaption;
  final VoidCallback onOpen;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  static double coverAspectRatio(LibraryViewMode view) =>
      view == LibraryViewMode.compact ? 1.5 : 2.15;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(10);
    final countLabel = count == null
        ? '…'
        : inlineCaption
        ? '$count 本'
        : '$count 本漫画';
    final list = view == LibraryViewMode.list;
    final compactGrid = view == LibraryViewMode.compact;
    final artwork = favorite
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: const RadialGradient(
                center: Alignment(.5, -.8),
                radius: 1.4,
                colors: [Color(0xFFE14B64), Color(0xFF8B2044)],
              ),
            ),
            child: Center(
              child: AppHeartIcon(
                filled: true,
                size: list
                    ? 19
                    : compactGrid
                    ? 26
                    : 37,
                color: Colors.white,
              ),
            ),
          )
        : CollectionArtwork(cover: cover, borderRadius: radius);
    final deleteIcon = Icon(
      AppIcons.trash,
      size: 15,
      color: compactGrid ? Colors.white : null,
      semanticLabel: '删除收藏夹「$title」',
    );
    final deleteButton = inlineCaption || onDelete == null
        ? null
        : Tooltip(
            message: '删除收藏夹',
            excludeFromSemantics: true,
            child: UiIconButton.ghost(
              width: 44,
              height: 44,
              padding: EdgeInsets.zero,
              icon: compactGrid
                  ? DecoratedBox(
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black54,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: deleteIcon,
                      ),
                    )
                  : deleteIcon,
              onPressed: onDelete,
            ),
          );
    final titleLabel = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: list
          ? null
          : theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    );
    final total = Text(
      countLabel,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall,
    );
    final caption = inlineCaption
        ? LayoutBuilder(
            builder: (context, constraints) => Row(
              spacing: 4,
              children: [
                Flexible(child: titleLabel),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(0, (constraints.maxWidth - 4) * .6),
                  ),
                  child: total,
                ),
              ],
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [titleLabel, const SizedBox(height: 2), total],
          );
    if (list) {
      return AppContentRow(
        dense: true,
        title: inlineCaption ? caption : titleLabel,
        subtitle: inlineCaption ? null : Text(countLabel),
        leadingThumbnailScale: thumbnailScale,
        leading: artwork,
        trailing: inlineCaption
            ? _moreMenu()
            : deleteButton ?? const Icon(AppIcons.chevronRight, size: 14),
        onTap: onOpen,
      );
    }
    final captionHeight = inlineCaption
        ? _collectionCaptionHeight(context, true)
        : 44.0;
    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        children: [
          AppArtworkButton(
            label: count == null ? title : '$title，$countLabel',
            radius: radius,
            onPressed: onOpen,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: coverAspectRatio(view),
                  child: artwork,
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: captionHeight),
                  child: Padding(
                    padding: inlineCaption
                        ? EdgeInsetsDirectional.only(
                            start: 2,
                            end: UiControlSize.prominent.extent + 2,
                          )
                        : EdgeInsetsDirectional.fromSTEB(
                            2,
                            8,
                            onDelete == null || compactGrid ? 6 : 54,
                            6,
                          ),
                    child: Row(
                      children: [
                        Expanded(child: caption),
                        if (!inlineCaption && onDelete == null) ...[
                          const SizedBox(width: 8),
                          const Icon(AppIcons.chevronRight, size: 14),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (inlineCaption)
            PositionedDirectional(
              end: 0,
              bottom: 0,
              height: captionHeight,
              child: Center(child: _moreMenu()),
            )
          else if (deleteButton != null)
            PositionedDirectional(
              end: compactGrid ? 0 : 4,
              top: compactGrid ? 0 : null,
              bottom: compactGrid ? null : 0,
              child: deleteButton,
            ),
        ],
      ),
    );
  }

  Widget _moreMenu() {
    return UiMenu(
      menuAnchor: AlignmentDirectional.topEnd,
      childAnchor: AlignmentDirectional.bottomEnd,
      items: [
        UiMenuItem(
          leading: const Icon(AppIcons.folderOpen, size: 16),
          onPressed: onOpen,
          child: Text(favorite ? '打开我的收藏' : '打开收藏夹'),
        ),
        if (onRename != null)
          UiMenuItem(
            leading: const Icon(AppIcons.edit, size: 16),
            onPressed: onRename,
            child: const Text('重命名'),
          ),
        if (onDelete != null)
          UiMenuItem(
            dividerBefore: true,
            leading: const Icon(AppIcons.trash, size: 16),
            onPressed: onDelete,
            child: const Text('删除收藏夹'),
          ),
      ],
      builder: (_, controller) => Tooltip(
        message: '「$title」的更多操作',
        child: UiIconButton.ghost(
          size: UiControlSize.prominent,
          padding: EdgeInsets.zero,
          icon: const Icon(AppIcons.more, size: 17),
          onPressed: controller.toggle,
        ),
      ),
    );
  }
}
