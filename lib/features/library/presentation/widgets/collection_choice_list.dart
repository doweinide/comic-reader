import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_content_row.dart';
import '../../domain/entities/comic_collection.dart';
import 'collection_artwork.dart';

/// Folder choices shared by the favorite and filing dialogs.
class CollectionChoiceList extends StatelessWidget {
  const CollectionChoiceList({
    super.key,
    required this.folders,
    required this.onSelected,
  });

  final List<CollectionWithCount> folders;
  final ValueChanged<ComicCollection> onSelected;

  @override
  Widget build(BuildContext context) {
    if (folders.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .5,
      ),
      child: ListView.builder(
        primary: false,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: folders.length,
        itemBuilder: (context, index) {
          final folder = folders[index];
          return AppContentRow(
            key: ValueKey(folder.collection.id),
            leading: SizedBox.square(
              dimension: 30,
              child: CollectionArtwork(
                cover: folder.cover,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
            title: Text(
              folder.collection.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text('${folder.comicCount}'),
            onTap: () => onSelected(folder.collection),
          );
        },
      ),
    );
  }
}
