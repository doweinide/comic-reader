import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../../files/presentation/providers/privacy_providers.dart';
import '../../domain/entities/comic_collection.dart';
import '../../domain/entities/comic_list_item.dart';
import '../../domain/repositories/comic_repository.dart';
import 'library_providers.dart';
import 'library_shelf_order.dart';
import '../../data/local/keys/library_storage_keys.dart';

/// 漫画库视图模式
enum LibraryViewMode { grid, compact, list }

/// 漫画库展示设置（搜索 / 排序 / 筛选 / 视图）
class LibrarySettings {
  const LibrarySettings({
    this.search,
    this.sort = ComicSort.title,
    this.filter = ComicFilter.all,
    this.descending = false,
    this.view = LibraryViewMode.grid,
    this.grouped = true,
    this.manualOrder = false,
  });

  final String? search;
  final ComicSort sort;
  final ComicFilter filter;
  final bool descending;
  final LibraryViewMode view;
  final bool grouped;
  final bool manualOrder;

  bool get hasActiveSearch => search != null && search!.isNotEmpty;

  LibrarySettings copyWith({
    String? search,
    bool clearSearch = false,
    ComicSort? sort,
    ComicFilter? filter,
    bool? descending,
    LibraryViewMode? view,
    bool? grouped,
    bool? manualOrder,
  }) => LibrarySettings(
    search: clearSearch ? null : (search ?? this.search),
    sort: sort ?? this.sort,
    filter: filter ?? this.filter,
    descending: descending ?? this.descending,
    view: view ?? this.view,
    grouped: grouped ?? this.grouped,
    manualOrder: manualOrder ?? this.manualOrder,
  );
}

/// 漫画库设置 Notifier（含搜索历史持久化）
class LibrarySettingsNotifier extends Notifier<LibrarySettings> {
  static const int _maxHistory = 10;
  Future<void> _pendingPreferenceWrite = Future<void>.value();

  @override
  LibrarySettings build() {
    // 恢复视图模式偏好（LocalStorage 自动添加前缀）
    final storage = ref.watch(localStorageProvider);
    final savedView = storage.getString(LibraryStorageKeys.libraryViewMode);
    final view =
        LibraryViewMode.values.asNameMap()[savedView] ?? LibraryViewMode.grid;
    return LibrarySettings(
      view: view,
      grouped: storage.getBool(LibraryStorageKeys.libraryGrouped) ?? true,
      manualOrder:
          storage.getBool(LibraryStorageKeys.libraryManualOrder) ?? false,
    );
  }

  void setSearch(String? keyword) {
    final trimmed = keyword?.trim();
    final effective = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    if (effective == state.search) return;
    state = state.copyWith(search: effective, clearSearch: effective == null);
  }

  /// 自动排序退出手动模式；选择与存储都成功后才更新界面。
  Future<void> setSort(ComicSort sort) => _writePreference(() async {
    final storage = ref.read(localStorageProvider);
    if (!await storage.setBool(LibraryStorageKeys.libraryManualOrder, false)) {
      throw const CacheException(message: '保存书架排序方式失败');
    }
    final repeat = !state.manualOrder && sort == state.sort;
    final descendingByDefault =
        sort == ComicSort.recentlyAdded || sort == ComicSort.lastRead;
    state = state.copyWith(
      sort: sort,
      descending: repeat ? !state.descending : descendingByDefault,
      manualOrder: false,
    );
  });

  Future<void> setGrouped(bool grouped) => _writePreference(() async {
    final storage = ref.read(localStorageProvider);
    if (!await storage.setBool(LibraryStorageKeys.libraryGrouped, grouped)) {
      throw const CacheException(message: '保存书架分组设置失败');
    }
    state = state.copyWith(grouped: grouped);
  });

  Future<void> useManualOrder() => _writePreference(() async {
    final storage = ref.read(localStorageProvider);
    if (!await storage.setBool(LibraryStorageKeys.libraryManualOrder, true)) {
      throw const CacheException(message: '保存书架排序方式失败');
    }
    state = state.copyWith(manualOrder: true);
  });

  Future<void> _writePreference(Future<void> Function() write) {
    final result = _pendingPreferenceWrite.then((_) => write());
    // 失败不阻断后续设置；仍由返回的 Future 向调用者报告失败。
    _pendingPreferenceWrite = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void setFilter(ComicFilter filter) {
    state = state.copyWith(filter: filter);
  }

  Future<void> setView(LibraryViewMode view) => _writePreference(() async {
    if (view == state.view) return;
    final storage = ref.read(localStorageProvider);
    if (!await storage.setString(
      LibraryStorageKeys.libraryViewMode,
      view.name,
    )) {
      throw const CacheException(message: '保存书架布局失败');
    }
    state = state.copyWith(view: view);
  });

  // ---------------- 搜索历史（SharedPreferences） ----------------

  List<String> get searchHistory => ref.read(searchHistoryProvider);

  static List<String> _uniqueSearches(Iterable<String> searches) {
    final seen = <String>{};
    return searches
        .map((query) => query.trim())
        .where((query) => query.isNotEmpty && seen.add(query.toLowerCase()))
        .take(_maxHistory)
        .toList();
  }

  /// 记录一次搜索（去重 + 最近优先 + 截断）
  void commitSearchToHistory(String keyword) {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return;
    final storage = ref.read(localStorageProvider);
    final history = _uniqueSearches([trimmed, ...searchHistory]);
    storage.setStringList(LibraryStorageKeys.searchHistory, history);
    ref.invalidate(searchHistoryProvider);
  }

  void removeSearchHistory(String keyword) {
    final storage = ref.read(localStorageProvider);
    storage.setStringList(
      LibraryStorageKeys.searchHistory,
      searchHistory
          .where((h) => h.toLowerCase() != keyword.trim().toLowerCase())
          .toList(),
    );
    ref.invalidate(searchHistoryProvider);
  }

  void clearSearchHistory() {
    final storage = ref.read(localStorageProvider);
    storage.remove(LibraryStorageKeys.searchHistory);
    ref.invalidate(searchHistoryProvider);
  }
}

/// 漫画库设置 Provider
final librarySettingsProvider =
    NotifierProvider<LibrarySettingsNotifier, LibrarySettings>(
      LibrarySettingsNotifier.new,
    );

/// 搜索历史（响应式）
final searchHistoryProvider = Provider<List<String>>((ref) {
  final storage = ref.watch(localStorageProvider);
  return LibrarySettingsNotifier._uniqueSearches(
    storage.getStringList(LibraryStorageKeys.searchHistory) ?? const [],
  );
});

/// 漫画库列表（按当前设置筛选 / 排序，响应式）
///
/// 隐私文件夹解锁（本会话密码验证通过）后，隐私漫画在主视图一并可见；
/// 未解锁时隐私漫画隐藏（仅隐私文件夹页可见）。
final libraryComicListProvider = StreamProvider<List<ComicListItem>>((ref) {
  final (search, filter, sort, descending) = ref.watch(
    librarySettingsProvider.select(
      (settings) => (
        settings.search,
        settings.filter,
        settings.sort,
        settings.descending,
      ),
    ),
  );
  final privacyUnlocked = ref.watch(privacyFolderUnlockedProvider);
  return ref
      .watch(comicRepositoryProvider)
      .watchComicList(
        search: search,
        filter: filter,
        sort: sort,
        descending: descending,
        excludePrivate: !privacyUnlocked,
      );
});

/// 阅读历史（History 页；解锁后包含隐私漫画）
final historyProvider = StreamProvider<List<ComicListItem>>((ref) {
  final privacyUnlocked = ref.watch(privacyFolderUnlockedProvider);
  return ref
      .watch(comicRepositoryProvider)
      .watchHistory(excludePrivate: !privacyUnlocked);
});

/// 标签列表（响应式，带计数）
final tagsProvider = StreamProvider(
  (ref) => ref.watch(tagRepositoryProvider).watchTags(),
);

/// 计数和封面均遵循当前隐私会话的可见性。
final collectionsProvider =
    StreamNotifierProvider<
      CollectionSummariesNotifier,
      List<CollectionWithCount>
    >(CollectionSummariesNotifier.new);

class CollectionSummariesNotifier
    extends StreamNotifier<List<CollectionWithCount>> {
  @override
  Stream<List<CollectionWithCount>> build() {
    final unlocked = ref.watch(privacyFolderUnlockedProvider);
    final orders = ref.read(libraryShelfOrderProvider);
    final memberOrders = _folderMemberOrders(orders);
    var folderOrder = orders[LibraryShelfOrderScope.folders];
    List<CollectionWithCount>? latest;
    List<CollectionWithCount> sorted(List<CollectionWithCount> folders) {
      if (folderOrder == null || folderOrder!.isEmpty) return folders;
      final byId = {for (final item in folders) item.collection.id: item};
      return [
        for (final id in orderedShelfIds(byId.keys, folderOrder)) byId[id]!,
      ];
    }

    ref.listen(libraryShelfOrderProvider, (_, next) {
      // 夹内换位需重新取首本可见封面。只移动收藏夹时沿用已有摘要，
      // 与已保存的拖动顺序在同一帧更新，不让列表跳回原位。
      if (!mapEquals(memberOrders, _folderMemberOrders(next))) {
        ref.invalidateSelf();
        return;
      }
      final newOrder = next[LibraryShelfOrderScope.folders];
      if (folderOrder == newOrder) return;
      folderOrder = newOrder;
      if (latest case final folders? when !state.hasError) {
        state = AsyncData(sorted(folders));
      }
    });
    return ref
        .watch(collectionRepositoryProvider)
        .watchCollections(excludePrivate: !unlocked, memberOrders: memberOrders)
        .map((folders) {
          latest = folders;
          return sorted(folders);
        });
  }
}

Map<int, List<int>> _folderMemberOrders(Map<String, List<int>> orders) => {
  for (final entry in orders.entries)
    if (LibraryShelfOrderScope.folderId(entry.key) case final int id)
      id: entry.value,
};

/// 漫画当前标签（详情页）
final comicTagsProvider = StreamProvider.autoDispose.family((ref, int comicId) {
  return ref.watch(tagRepositoryProvider).watchComicTags(comicId);
});

/// 漫画当前进度（详情页「继续阅读」）
final comicProgressProvider = FutureProvider.autoDispose.family((
  ref,
  int comicId,
) {
  return ref.watch(readingProgressRepositoryProvider).getProgress(comicId);
});
