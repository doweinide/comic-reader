import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/database/database_providers.dart';
import '../../data/local/page_color_index_store.dart';
import '../../domain/entities/bookmark_image_palette.dart';

final pageColorIndexStoreProvider = Provider<PageColorIndexStore>(
  (ref) => PageColorIndexStore(ref.watch(appDatabaseProvider)),
);

typedef PageColorPaletteWindow = ({
  int chapterId,
  String revision,
  int start,
  int end,
});

final pageColorBrowsePalettesProvider = FutureProvider.autoDispose
    .family<
      Map<IndexedPageColorKey, BookmarkImagePalette>,
      PageColorPaletteWindow
    >((ref, window) {
      return ref.watch(pageColorIndexStoreProvider).palettesForPages({
        for (var page = window.start; page < window.end; page++)
          (chapterId: window.chapterId, page: page, revision: window.revision),
      });
    });
