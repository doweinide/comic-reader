import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_providers.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/local_storage.dart';
import 'managed_library_provider.dart';
import '../../data/local/keys/library_storage_keys.dart';

/// 收藏页的本机顺序与首页的平铺、分组顺序分别保存。
abstract final class LibraryShelfOrderScope {
  static const favorites = 'favorites';
  static const folders = 'folders';
  static const _folderPrefix = 'folder_';

  static String folder(int id) => '$_folderPrefix$id';

  static int? folderId(String scope) {
    if (!scope.startsWith(_folderPrefix)) return null;
    final id = int.tryParse(scope.substring(_folderPrefix.length));
    return id != null && id > 0 && scope == folder(id) ? id : null;
  }
}

/// 只排列当前可见的条目。新成员接在已排序成员之后，保持查询顺序。
List<int> orderedShelfIds(Iterable<int> natural, List<int>? saved) {
  if (saved == null || saved.isEmpty) return natural.toList();
  final remaining = natural.toSet();
  return [
    for (final id in saved)
      if (remaining.remove(id)) id,
    ...remaining,
  ];
}

Map<String, List<int>> readStoredLibraryShelfOrders(LocalStorage storage) => {
  for (final key in storage.keysWithPrefix(LibraryStorageKeys.shelfOrderPrefix))
    key.substring(
      LibraryStorageKeys.shelfOrderPrefix.length,
    ): List<int>.unmodifiable({
      for (final value in storage.getStringList(key) ?? <String>[])
        if (int.tryParse(value) case final int id when id > 0) id,
    }),
};

/// Hydrate the synchronous shelf view from the portable catalog before opening.
Future<void> loadManagedLibraryShelfOrders(
  AppDatabase database,
  LocalStorage storage,
) async {
  final prefix = LibraryStorageKeys.shelfOrderPrefix;
  final rows =
      await (database.select(database.appSettings)..where(
            (row) =>
                row.key.isBiggerOrEqualValue(prefix) &
                row.key.isSmallerThanValue('$prefix\uFFFF'),
          ))
          .get();
  for (final row in rows) {
    Object? value;
    try {
      value = jsonDecode(row.value);
    } on FormatException {
      continue;
    }
    if (value is List && value.every((id) => id is int && id > 0)) {
      await storage.setStringList(row.key, value.map((id) => '$id').toList());
    }
  }
}

/// 手动排序按管理书库保存在目录数据库，旧书库沿用本机偏好。
final libraryShelfOrderProvider =
    NotifierProvider<LibraryShelfOrderNotifier, Map<String, List<int>>>(
      LibraryShelfOrderNotifier.new,
    );

class LibraryShelfOrderNotifier extends Notifier<Map<String, List<int>>> {
  Future<void> _pendingWrite = Future<void>.value();

  @override
  Map<String, List<int>> build() => Map.unmodifiable(
    readStoredLibraryShelfOrders(ref.watch(libraryLocalStorageProvider)),
  );

  /// 只替换本次可见书所在的位置，搜索/筛选隐藏的书保留原位置。
  /// 首次保存可传完整默认书序，避免只拖动过滤结果时把它们移到最前。
  Future<void> saveOrder(
    String scope,
    List<int> visibleOrder, {
    List<int>? baselineOrder,
  }) {
    final visible = visibleOrder.where((id) => id > 0).toSet().toList();
    final baseline = baselineOrder?.where((id) => id > 0).toSet().toList();
    final result = _pendingWrite.then((_) async {
      final visibleSet = visible.toSet();
      final existing = state[scope] ?? baseline ?? const <int>[];
      var index = 0;
      final merged = <int>[
        for (final id in existing)
          if (visibleSet.contains(id)) visible[index++] else id,
        ...visible.skip(index),
      ];
      final storage = ref.read(libraryLocalStorageProvider);
      final key = LibraryStorageKeys.shelfOrder(scope);
      final saved = await storage.setStringList(
        key,
        merged.map((id) => '$id').toList(),
      );
      if (!saved) {
        throw const CacheException(message: '保存书架顺序失败');
      }
      if (ref.read(managedLibraryPathProvider) != null) {
        await ref
            .read(appDatabaseProvider)
            .appSettingDao
            .set(key, jsonEncode(merged));
      }
      state = Map.unmodifiable({
        ...state,
        scope: List<int>.unmodifiable(merged),
      });
    });
    _pendingWrite = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
