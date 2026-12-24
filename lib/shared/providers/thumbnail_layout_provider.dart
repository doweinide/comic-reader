import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error/exceptions.dart';
import '../../core/storage/storage_providers.dart';

final thumbnailLayoutProvider =
    NotifierProvider.family<ThumbnailLayoutNotifier, String?, String>(
      ThumbnailLayoutNotifier.new,
    );

class ThumbnailLayoutNotifier extends FamilyNotifier<String?, String> {
  Future<void> _pendingWrite = Future<void>.value();

  @override
  String? build(String key) => ref.watch(localStorageProvider).getString(key);

  Future<void> save(String layout) {
    final storage = ref.read(localStorageProvider);
    final key = arg;
    final result = _pendingWrite.then((_) async {
      if (!await storage.setString(key, layout)) {
        throw const CacheException(message: '保存缩略图布局失败');
      }
      state = layout;
    });
    _pendingWrite = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
