import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error/exceptions.dart';
import '../../core/storage/storage_providers.dart';

const minThumbnailScale = .5;
const maxThumbnailScale = 2.0;
const defaultThumbnailScale = 1.0;
const thumbnailScaleStep = .25;

double normalizeThumbnailScale(double value) => value.isFinite
    ? value.clamp(minThumbnailScale, maxThumbnailScale)
    : defaultThumbnailScale;

final thumbnailScaleProvider =
    NotifierProvider.family<ThumbnailScaleNotifier, double, String>(
      ThumbnailScaleNotifier.new,
    );

class ThumbnailScaleNotifier extends FamilyNotifier<double, String> {
  Future<void> _pendingWrite = Future<void>.value();

  @override
  double build(String key) {
    final saved = ref.watch(localStorageProvider).getDouble(key);
    return normalizeThumbnailScale(saved ?? defaultThumbnailScale);
  }

  void preview(double scale) {
    final next = normalizeThumbnailScale(scale);
    if (next != state) state = next;
  }

  Future<void> save(double scale) {
    preview(scale);
    final selected = state;
    final storage = ref.read(localStorageProvider);
    final key = arg;
    final result = _pendingWrite.then((_) async {
      if (!await storage.setDouble(key, selected)) {
        throw const CacheException(message: '保存缩略图大小失败');
      }
    });
    _pendingWrite = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Uses the same display region as the zoom control, with a separate value.
final thumbnailFitWidthProvider =
    NotifierProvider.family<ThumbnailFitWidthNotifier, bool, String>(
      ThumbnailFitWidthNotifier.new,
    );

class ThumbnailFitWidthNotifier extends FamilyNotifier<bool, String> {
  Future<void> _pendingWrite = Future<void>.value();

  String get _storageKey => '${arg}_fit_width';

  @override
  bool build(String key) =>
      ref.watch(localStorageProvider).getBool(_storageKey) ?? false;

  Future<void> save(bool enabled) {
    final storage = ref.read(localStorageProvider);
    final key = _storageKey;
    final result = _pendingWrite.then((_) async {
      if (!await storage.setBool(key, enabled)) {
        throw const CacheException(message: '保存缩略图宽度设置失败');
      }
      state = enabled;
    });
    _pendingWrite = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

final thumbnailHoverPreviewProvider =
    NotifierProvider.family<ThumbnailHoverPreviewNotifier, bool, String>(
      ThumbnailHoverPreviewNotifier.new,
    );

class ThumbnailHoverPreviewNotifier extends FamilyNotifier<bool, String> {
  Future<void> _pendingWrite = Future<void>.value();

  String get _storageKey => '${arg}_hover_preview';

  @override
  bool build(String key) =>
      ref.watch(localStorageProvider).getBool(_storageKey) ?? true;

  Future<void> save(bool enabled) {
    final storage = ref.read(localStorageProvider);
    final key = _storageKey;
    final result = _pendingWrite.then((_) async {
      if (!await storage.setBool(key, enabled)) {
        throw const CacheException(message: '保存悬停放大预览失败');
      }
      state = enabled;
    });
    _pendingWrite = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

final hoverDelayProvider = NotifierProvider<HoverDelayNotifier, int>(
  HoverDelayNotifier.new,
);

class HoverDelayNotifier extends Notifier<int> {
  static const _key = 'thumbnail_hover_delay_ms';
  static const choices = [0, 250, 500, 1000, 1500, 2000, 3000, 5000];

  @override
  int build() {
    final saved = ref.watch(localStorageProvider).getInt(_key);
    return saved != null && choices.contains(saved) ? saved : 1000;
  }

  Future<void> save(int value) async {
    if (!await ref.read(localStorageProvider).setInt(_key, value)) {
      throw const CacheException(message: '保存预览等待时间失败');
    }
    state = value;
  }
}
