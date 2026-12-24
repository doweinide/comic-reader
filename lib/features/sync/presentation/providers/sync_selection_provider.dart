import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/storage/local_storage.dart';
import '../../../../core/utils/logger.dart';
import '../../../library/presentation/providers/managed_library_provider.dart';
import '../../data/local/keys/sync_storage_keys.dart';
import '../../domain/entities/sync_selection.dart';

final syncSelectionProvider =
    StateNotifierProvider<SyncSelectionNotifier, SyncSelection>(
      (ref) => SyncSelectionNotifier(ref.watch(libraryLocalStorageProvider)),
    );

class SyncSelectionNotifier extends StateNotifier<SyncSelection> {
  SyncSelectionNotifier(this._storage) : super(_load(_storage)) {
    _persisted = state;
  }

  final LocalStorage _storage;
  late SyncSelection _persisted;
  Future<void> _writes = Future<void>.value();

  static SyncSelection _load(LocalStorage storage) {
    try {
      final saved = storage.getString(SyncStorageKeys.contentSelection);
      if (saved != null) {
        return SyncSelection.fromJson(
          jsonDecode(saved) as Map<String, dynamic>,
        );
      }
    } catch (error) {
      AppLogger.w('同步内容设置无法读取，使用默认选择', error);
    }
    return const SyncSelection();
  }

  Future<void> set(SyncSelection selection) {
    state = selection;
    final result = _writes.then((_) async {
      try {
        final saved = await _storage.setString(
          SyncStorageKeys.contentSelection,
          jsonEncode(selection.toJson()),
        );
        if (!saved) throw StateError('同步内容设置未能保存');
        _persisted = selection;
      } catch (_) {
        if (mounted && identical(state, selection)) state = _persisted;
        rethrow;
      }
    });
    _writes = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
