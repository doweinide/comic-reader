import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../../../shared/providers/thumbnail_layout_provider.dart';
import '../../../../shared/widgets/page_thumbnail_display.dart';
import '../../data/local/keys/library_storage_keys.dart';

typedef PageColorLayout = PageThumbnailLayout;

// Global and in-book searches share a preference independent of the page gallery.
final pageOcrLayoutProvider = Provider<PageColorLayout>((ref) {
  final value = ref.watch(
    thumbnailLayoutProvider(LibraryStorageKeys.pageOcrView),
  );
  return PageColorLayout.values.asNameMap()[value] ?? PageColorLayout.list;
});

typedef PageColorDisplay = ({
  PageColorLayout layout,
  bool grouped,
  bool limitMasonryHeight,
  bool showHoverPreview,
});

extension PageColorThumbnailDisplay on PageColorDisplay {
  PageThumbnailDisplay get thumbnails => PageThumbnailDisplay(
    layout: layout,
    limitMasonryHeight: limitMasonryHeight,
    showHoverPreview: showHoverPreview,
    minimumMasonryHeightRatio: .65,
  );
}

/// The host owns the layout preference. Changing the query never changes it.
enum PageLayoutPreference {
  gallery,
  search;

  PageColorDisplay watch(WidgetRef ref) {
    final display = ref.watch(pageColorDisplayProvider);
    if (this == gallery) return display;
    return (
      layout: ref.watch(pageOcrLayoutProvider),
      grouped: display.grouped,
      limitMasonryHeight: display.limitMasonryHeight,
      showHoverPreview: display.showHoverPreview,
    );
  }

  Future<void> save(WidgetRef ref, PageColorLayout layout) => switch (this) {
    gallery =>
      ref.read(pageColorDisplayProvider.notifier).update(layout: layout),
    search =>
      ref
          .read(
            thumbnailLayoutProvider(LibraryStorageKeys.pageOcrView).notifier,
          )
          .save(layout.name),
  };
}

final pageColorDisplayProvider =
    NotifierProvider<PageColorDisplayNotifier, PageColorDisplay>(
      PageColorDisplayNotifier.new,
    );

class PageColorDisplayNotifier extends Notifier<PageColorDisplay> {
  Future<void> _pending = Future.value();

  @override
  PageColorDisplay build() {
    final storage = ref.watch(localStorageProvider);
    final fields = storage
        .getString(LibraryStorageKeys.pageColorDisplay)
        ?.split('/');
    final layout =
        PageColorLayout.values.asNameMap()[fields?.first] ??
        PageColorLayout.masonry;
    return (
      layout: layout,
      grouped: fields?.last == 'grouped',
      limitMasonryHeight:
          storage.getBool(LibraryStorageKeys.pageColorLimitMasonryHeight) ??
          true,
      showHoverPreview:
          storage.getBool(LibraryStorageKeys.pageColorShowHoverPreview) ?? true,
    );
  }

  Future<void> update({
    PageColorLayout? layout,
    bool? grouped,
    bool? limitMasonryHeight,
    bool? showHoverPreview,
  }) {
    final previous = state;
    final next = (
      layout: layout ?? previous.layout,
      grouped: grouped ?? previous.grouped,
      limitMasonryHeight: limitMasonryHeight ?? previous.limitMasonryHeight,
      showHoverPreview: showHoverPreview ?? previous.showHoverPreview,
    );
    if (next == previous) return Future.value();
    state = next;
    final storage = ref.read(localStorageProvider);
    return _write(() async {
      if (next.limitMasonryHeight != previous.limitMasonryHeight &&
          !await storage.setBool(
            LibraryStorageKeys.pageColorLimitMasonryHeight,
            next.limitMasonryHeight,
          )) {
        return false;
      }
      if (next.showHoverPreview != previous.showHoverPreview &&
          !await storage.setBool(
            LibraryStorageKeys.pageColorShowHoverPreview,
            next.showHoverPreview,
          )) {
        return false;
      }
      if (next.layout == previous.layout && next.grouped == previous.grouped) {
        return true;
      }
      return storage.setString(
        LibraryStorageKeys.pageColorDisplay,
        '${next.layout.name}/${next.grouped ? 'grouped' : 'flat'}',
      );
    });
  }

  Future<void> _write(Future<bool> Function() write) {
    final result = _pending.then((_) async {
      if (!await write()) {
        throw const CacheException(message: '保存搜页视图失败');
      }
    });
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
