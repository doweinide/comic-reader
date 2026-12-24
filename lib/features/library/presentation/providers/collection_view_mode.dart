import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../data/local/keys/library_storage_keys.dart';
import 'library_settings.dart';

final collectionOverviewViewProvider = _storedComicView(
  LibraryStorageKeys.collectionOverviewView,
);

/// 我的收藏与夹内漫画共用偏好。首次打开沿用书架布局。
final collectionComicsViewProvider = _storedComicView(
  LibraryStorageKeys.collectionComicsView,
);

final tagComicsViewProvider = _storedComicView(
  LibraryStorageKeys.tagComicsView,
  fallback: LibraryViewMode.list,
);
final historyViewProvider = _storedComicView(
  LibraryStorageKeys.historyView,
  fallback: LibraryViewMode.list,
);
final directoryComicsViewProvider = _storedComicView(
  LibraryStorageKeys.directoryComicsView,
  fallback: LibraryViewMode.list,
);
final privateDirectoryComicsViewProvider = _storedComicView(
  LibraryStorageKeys.privateDirectoryComicsView,
  fallback: LibraryViewMode.compact,
);

NotifierProvider<ComicViewModeNotifier, LibraryViewMode> _storedComicView(
  String key, {
  LibraryViewMode fallback = LibraryViewMode.grid,
}) => NotifierProvider(() => ComicViewModeNotifier(key, fallback));

class ComicViewModeNotifier extends Notifier<LibraryViewMode> {
  ComicViewModeNotifier(this._key, this._fallback);

  final String _key;
  final LibraryViewMode _fallback;
  Future<void> _pendingWrite = Future<void>.value();

  @override
  LibraryViewMode build() {
    final saved = ref.watch(localStorageProvider).getString(_key);
    for (final view in LibraryViewMode.values) {
      if (view.name == saved) return view;
    }
    if (_key == LibraryStorageKeys.collectionComicsView) {
      return ref.watch(
        librarySettingsProvider.select((settings) => settings.view),
      );
    }
    return _fallback;
  }

  Future<void> setView(LibraryViewMode view) {
    final write = _pendingWrite.then((_) async {
      if (!await ref.read(localStorageProvider).setString(_key, view.name)) {
        throw const CacheException(message: '保存漫画布局失败');
      }
      state = view;
    });
    _pendingWrite = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }
}
