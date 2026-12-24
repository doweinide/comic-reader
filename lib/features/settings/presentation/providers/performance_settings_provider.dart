import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../data/local/keys/settings_storage_keys.dart';

final frameRateOverlayEnabledProvider =
    NotifierProvider<FrameRateOverlayEnabledNotifier, bool>(
      FrameRateOverlayEnabledNotifier.new,
    );

class FrameRateOverlayEnabledNotifier extends Notifier<bool> {
  Future<void> _pendingWrite = Future<void>.value();
  int _generation = 0;

  @override
  bool build() {
    _generation++;
    ref.onDispose(() => _generation++);
    return ref
            .watch(localStorageProvider)
            .getBool(SettingsStorageKeys.frameRateOverlayEnabled) ??
        false;
  }

  Future<void> setEnabled(bool enabled) {
    final storage = ref.read(localStorageProvider);
    final generation = _generation;
    final result = _pendingWrite.then((_) async {
      if (!await storage.setBool(
        SettingsStorageKeys.frameRateOverlayEnabled,
        enabled,
      )) {
        throw const CacheException(message: '保存帧率显示设置失败');
      }
      if (generation == _generation) state = enabled;
    });
    _pendingWrite = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
