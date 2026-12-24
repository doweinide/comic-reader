import 'package:flutter/material.dart';

import '../../domain/entities/comic_list_item.dart';
import '../providers/library_settings.dart';
import 'comic_content_row.dart';
import 'comic_grid_card.dart';
import 'comic_grid_layout.dart';

/// A lazy list or cover grid for book collections whose order comes from a query.
class ComicBrowseSliver extends StatelessWidget {
  const ComicBrowseSliver({
    super.key,
    required this.items,
    required this.view,
    required this.thumbnailScale,
    required this.fitWidth,
    this.itemBuilder,
  });

  final List<ComicListItem> items;
  final LibraryViewMode view;
  final double thumbnailScale;
  final bool fitWidth;
  final Widget Function(ComicListItem item, int index)? itemBuilder;

  @override
  Widget build(BuildContext context) {
    final isList = view == LibraryViewMode.list;
    final indexById = {
      for (var index = 0; index < items.length; index++)
        items[index].comic.id: index,
    };
    int? findIndex(Key key) =>
        key is ValueKey<int> ? indexById[key.value] : null;
    Widget buildItem(BuildContext context, int index) {
      final item = items[index];
      return KeyedSubtree(
        key: ValueKey(item.comic.id),
        child:
            itemBuilder?.call(item, index) ??
            (isList
                ? ComicContentRow(
                    item: item,
                    index: index,
                    thumbnailScale: thumbnailScale,
                  )
                : ComicGridCard(item: item)),
      );
    }

    if (isList) {
      return SliverList.builder(
        itemCount: items.length,
        itemBuilder: buildItem,
        findChildIndexCallback: findIndex,
      );
    }
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final metrics = ComicGridMetrics.forWidth(
          context,
          constraints.crossAxisExtent,
          view,
          thumbnailScale: thumbnailScale,
          fitWidth: fitWidth,
        );
        return SliverPadding(
          padding: EdgeInsetsDirectional.only(
            end: metrics.endPaddingFor(constraints.crossAxisExtent),
          ),
          sliver: SliverGrid.builder(
            gridDelegate: metrics.delegate,
            itemCount: items.length,
            itemBuilder: buildItem,
            findChildIndexCallback: findIndex,
          ),
        );
      },
    );
  }
}
