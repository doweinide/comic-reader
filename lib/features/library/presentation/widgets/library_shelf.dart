import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../files/presentation/providers/privacy_providers.dart';
import '../../domain/entities/comic_list_item.dart';
import '../../domain/entities/comic_shelf_snapshot.dart';
import '../../domain/repositories/comic_repository.dart';
import '../providers/library_providers.dart';
import '../providers/library_settings.dart';
import '../providers/library_shelf_order.dart';
import 'comic_content_row.dart';
import 'comic_grid_card.dart';
import 'reorderable_shelf.dart';

final libraryMembershipsProvider = StreamProvider<Map<int, Set<int>>>((ref) {
  return ref.watch(collectionRepositoryProvider).watchMemberships();
});

/// Binds the shared shelf to comics and to the ordering policy of its page.
class LibraryShelf extends ConsumerWidget {
  const LibraryShelf({
    super.key,
    required this.items,
    required LibrarySettings this.settings,
    this.cardBuilder,
    this.tileBuilder,
    this.header,
    this.onOpenCollection,
    this.bottomPadding = 0,
    this.horizontalPadding = 0,
    this.thumbnailScale = 1,
    this.fitWidth = false,
  }) : _collectionScope = null,
       _collectionView = null;

  const LibraryShelf.forCollection({
    super.key,
    required this.items,
    required LibraryViewMode view,
    required String scope,
    this.header,
    this.bottomPadding = 0,
    this.horizontalPadding = 0,
    this.thumbnailScale = 1,
    this.fitWidth = false,
  }) : settings = null,
       _collectionScope = scope,
       _collectionView = view,
       cardBuilder = null,
       tileBuilder = null,
       onOpenCollection = null;

  final List<ComicListItem> items;
  final LibrarySettings? settings;
  final String? _collectionScope;
  final LibraryViewMode? _collectionView;
  final Widget Function(ComicListItem)? cardBuilder;
  final Widget Function(ComicListItem item, int index)? tileBuilder;
  final Widget? header;
  final void Function(int id, String name)? onOpenCollection;
  final double bottomPadding, horizontalPadding;
  final double thumbnailScale;
  final bool fitWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = _collectionScope;
    final view = _collectionView ?? this.settings!.view;
    final source = items;
    final snapshot = source is ComicShelfSnapshot ? source : null;
    final byId = snapshot == null
        ? {for (final item in items) item.comic.id: item}
        : null;
    final ids = snapshot?.ids ?? byId!.keys;
    ShelfSection flatSection(String scope, List<int>? order) {
      if (snapshot != null && (order == null || order.isEmpty)) {
        return ShelfSection(
          scope: scope,
          ids: snapshot.ids,
          positions: snapshot.positions,
        );
      }
      return ShelfSection(scope: scope, ids: orderedShelfIds(ids, order));
    }

    Widget buildItem(int id, int index) {
      final item = snapshot?.byId(id) ?? byId![id]!;
      if (view == LibraryViewMode.list) {
        return tileBuilder?.call(item, index) ??
            ComicContentRow(
              item: item,
              index: index,
              thumbnailScale: thumbnailScale,
            );
      }
      return cardBuilder?.call(item) ?? ComicGridCard(item: item);
    }

    if (scope != null) {
      final saved = ref.watch(
        libraryShelfOrderProvider.select((orders) => orders[scope]),
      );
      return ReorderableShelf(
        sections: [flatSection(scope, saved)],
        view: view,
        thumbnailScale: thumbnailScale,
        fitWidth: fitWidth,
        itemBuilder: buildItem,
        onDrop: (_, _, _, ids) =>
            ref.read(libraryShelfOrderProvider.notifier).saveOrder(scope, ids),
        header: header,
        horizontalPadding: horizontalPadding,
        bottomPadding: bottomPadding,
      );
    }

    final settings = this.settings!;
    final orders = settings.manualOrder
        ? ref.watch(libraryShelfOrderProvider)
        : null;
    final List<ShelfSection> sections;
    if (settings.grouped) {
      final collections = ref.watch(collectionsProvider);
      final memberships = ref.watch(libraryMembershipsProvider);
      if (collections.hasError || memberships.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('读取书架分组失败'),
              UiButton.ghost(
                onPressed: () {
                  ref.invalidate(collectionsProvider);
                  ref.invalidate(libraryMembershipsProvider);
                },
                child: const Text('重试'),
              ),
            ],
          ),
        );
      }
      if (!collections.hasValue || !memberships.hasValue) {
        return const Center(child: UiLoading());
      }
      final groups = {
        for (final item in collections.requireValue)
          item.collection.id: <int>[],
      };
      final ungrouped = <int>[];
      for (final id in ids) {
        var grouped = false;
        for (final groupId in memberships.requireValue[id] ?? const <int>{}) {
          final members = groups[groupId];
          if (members == null) continue;
          members.add(id);
          grouped = true;
        }
        if (!grouped) ungrouped.add(id);
      }
      sections = [
        for (final item in collections.requireValue)
          ShelfSection(
            scope: 'collection_${item.collection.id}',
            id: item.collection.id,
            name: item.collection.name,
            onOpen: onOpenCollection == null
                ? null
                : () => onOpenCollection!(
                    item.collection.id,
                    item.collection.name,
                  ),
            ids: orderedShelfIds(
              groups[item.collection.id]!,
              orders?['collection_${item.collection.id}'],
            ),
          ),
        ShelfSection(
          scope: 'ungrouped',
          name: '未分组',
          ids: orderedShelfIds(ungrouped, orders?['ungrouped']),
        ),
      ];
    } else {
      sections = [flatSection('all', orders?['all'])];
    }
    return ReorderableShelf(
      sections: sections,
      view: view,
      thumbnailScale: thumbnailScale,
      fitWidth: fitWidth,
      dragContext: settings,
      itemBuilder: buildItem,
      onDrop: (id, from, to, order) =>
          _saveHomeOrder(context, ref, settings, id, from, to, order),
      header: header,
      horizontalPadding: horizontalPadding,
      bottomPadding: bottomPadding,
    );
  }

  Future<void> _saveHomeOrder(
    BuildContext context,
    WidgetRef ref,
    LibrarySettings settings,
    int id,
    ShelfSection from,
    ShelfSection to,
    List<int> order,
  ) async {
    List<int>? baseline;
    if (!ref.read(libraryShelfOrderProvider).containsKey(to.scope) &&
        (settings.hasActiveSearch || settings.filter != ComicFilter.all)) {
      // Keep unseen slots in place on the first drag inside a filtered result.
      final all = await ref
          .read(comicRepositoryProvider)
          .watchComicList(
            sort: settings.sort,
            descending: settings.descending,
            excludePrivate: !ref.read(privacyFolderUnlockedProvider),
          )
          .first;
      if (!context.mounted) return;
      final memberships =
          ref.read(libraryMembershipsProvider).valueOrNull ?? {};
      baseline = [
        for (final item in all)
          if (to.flat ||
              (to.id == null
                  ? (memberships[item.comic.id] ?? {}).isEmpty
                  : (memberships[item.comic.id] ?? {}).contains(to.id)))
            item.comic.id,
      ];
    }
    final movingGroup = from.scope != to.scope;
    if (movingGroup) {
      final result = await ref
          .read(collectionRepositoryProvider)
          .moveComic(
            comicId: id,
            fromCollectionId: from.id,
            toCollectionId: to.id,
          );
      if (result.isFailure) {
        throw StateError(result.failureOrNull!.displayMessage);
      }
    }
    if (!context.mounted) return;
    try {
      await ref
          .read(libraryShelfOrderProvider.notifier)
          .saveOrder(to.scope, order, baselineOrder: baseline);
      if (context.mounted) {
        await ref.read(librarySettingsProvider.notifier).useManualOrder();
      }
    } catch (error) {
      if (!movingGroup) rethrow;
      if (context.mounted) AppToast.error(context, '分组已修改，但保存手动顺序失败：$error');
    }
  }
}
