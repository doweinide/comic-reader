import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../../../../shared/providers/thumbnail_scale_provider.dart';

enum BookmarkOverviewLayout { masonry, grid }

class BookmarkOverviewSettings {
  const BookmarkOverviewSettings({
    this.layout = BookmarkOverviewLayout.masonry,
    this.grouped = false,
    this.showHoverPreview = true,
    this.thumbnailScale = defaultThumbnailScale,
  });

  final BookmarkOverviewLayout layout;
  final bool grouped;
  final bool showHoverPreview;
  final double thumbnailScale;

  BookmarkOverviewSettings copyWith({
    BookmarkOverviewLayout? layout,
    bool? grouped,
    bool? showHoverPreview,
    double? thumbnailScale,
  }) => BookmarkOverviewSettings(
    layout: layout ?? this.layout,
    grouped: grouped ?? this.grouped,
    showHoverPreview: showHoverPreview ?? this.showHoverPreview,
    thumbnailScale: thumbnailScale ?? this.thumbnailScale,
  );
}

class BookmarkOverviewSettingsNotifier
    extends Notifier<BookmarkOverviewSettings> {
  Future<void> _pendingWrite = Future<void>.value();

  @override
  BookmarkOverviewSettings build() {
    final storage = ref.watch(localStorageProvider);
    return BookmarkOverviewSettings(
      layout:
          storage.getString(LibraryStorageKeys.bookmarkOverviewLayout) == 'grid'
          ? BookmarkOverviewLayout.grid
          : BookmarkOverviewLayout.masonry,
      grouped:
          storage.getBool(LibraryStorageKeys.bookmarkOverviewGrouped) ?? false,
      showHoverPreview:
          storage.getBool(
            LibraryStorageKeys.bookmarkOverviewShowHoverPreview,
          ) ??
          true,
      thumbnailScale: normalizeThumbnailScale(
        storage.getDouble(LibraryStorageKeys.bookmarkOverviewThumbnailScale) ??
            defaultThumbnailScale,
      ),
    );
  }

  Future<void> setLayout(BookmarkOverviewLayout layout) => _write(() async {
    final storage = ref.read(localStorageProvider);
    if (!await storage.setString(
      LibraryStorageKeys.bookmarkOverviewLayout,
      layout.name,
    )) {
      throw const CacheException(message: '保存书签布局失败');
    }
    state = state.copyWith(layout: layout);
  });

  Future<void> setGrouped(bool grouped) => _write(() async {
    final storage = ref.read(localStorageProvider);
    if (!await storage.setBool(
      LibraryStorageKeys.bookmarkOverviewGrouped,
      grouped,
    )) {
      throw const CacheException(message: '保存书签分组设置失败');
    }
    state = state.copyWith(grouped: grouped);
  });

  Future<void> setShowHoverPreview(bool show) => _write(() async {
    final storage = ref.read(localStorageProvider);
    if (!await storage.setBool(
      LibraryStorageKeys.bookmarkOverviewShowHoverPreview,
      show,
    )) {
      throw const CacheException(message: '保存书签悬停预览设置失败');
    }
    state = state.copyWith(showHoverPreview: show);
  });

  void previewThumbnailScale(double scale) {
    final next = normalizeThumbnailScale(scale);
    if (state.thumbnailScale != next) {
      state = state.copyWith(thumbnailScale: next);
    }
  }

  Future<void> saveThumbnailScale(double scale) {
    previewThumbnailScale(scale);
    final selected = state.thumbnailScale;
    final storage = ref.read(localStorageProvider);
    return _write(() async {
      if (!await storage.setDouble(
        LibraryStorageKeys.bookmarkOverviewThumbnailScale,
        selected,
      )) {
        throw const CacheException(message: '保存书签缩略图大小失败');
      }
    });
  }

  Future<void> _write(Future<void> Function() write) {
    final result = _pendingWrite.then((_) => write());
    // 写入失败保留当前选择，并允许后续设置继续保存。
    _pendingWrite = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

final bookmarkOverviewSettingsProvider =
    NotifierProvider<
      BookmarkOverviewSettingsNotifier,
      BookmarkOverviewSettings
    >(BookmarkOverviewSettingsNotifier.new);
