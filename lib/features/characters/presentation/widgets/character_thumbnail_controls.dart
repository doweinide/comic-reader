import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/thumbnail_layout_provider.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/thumbnail_layout_control.dart';
import '../../../../shared/widgets/thumbnail_size_control.dart';
import '../../data/local/keys/character_storage_keys.dart';

enum CharacterThumbnailGallery {
  overview(
    'character-overview',
    CharacterStorageKeys.overviewLayout,
    CharacterStorageKeys.overviewThumbnailScale,
  ),
  appearances(
    'character-appearances',
    CharacterStorageKeys.appearanceLayout,
    CharacterStorageKeys.appearanceThumbnailScale,
  );

  const CharacterThumbnailGallery(
    this.keyPrefix,
    this.layoutKey,
    this.scaleKey,
  );

  final String keyPrefix, layoutKey, scaleKey;

  bool usesList(WidgetRef ref) =>
      ref.watch(thumbnailLayoutProvider(layoutKey)) == 'list';
}

class CharacterThumbnailControls extends ConsumerWidget {
  const CharacterThumbnailControls({
    super.key,
    required this.gallery,
    this.showSize = true,
  });

  final CharacterThumbnailGallery gallery;
  final bool showSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = gallery.usesList(ref);
    Future<void> select(String layout) async {
      try {
        await ref
            .read(thumbnailLayoutProvider(gallery.layoutKey).notifier)
            .save(layout);
      } catch (_) {
        if (context.mounted) AppToast.error(context, '保存角色缩略图布局失败');
      }
    }

    return ThumbnailLayoutControl(
      keyPrefix: gallery.keyPrefix,
      hoverPreviewStorageKey: gallery.scaleKey,
      fitWidthStorageKey: list ? null : gallery.scaleKey,
      thumbnailSize: showSize
          ? PersistentThumbnailSizeControl(storageKey: gallery.scaleKey)
          : null,
      layouts: [
        (
          id: 'grid',
          label: '网格',
          icon: AppIcons.grid,
          selected: !list,
          onPressed: () => select('grid'),
        ),
        (
          id: 'list',
          label: '列表',
          icon: AppIcons.list,
          selected: list,
          onPressed: () => select('list'),
        ),
      ],
    );
  }
}
