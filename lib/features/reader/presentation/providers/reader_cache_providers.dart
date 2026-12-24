import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/storage/storage_providers.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../library/presentation/providers/library_providers.dart';
import '../../data/datasources/archive_comic_source.dart';
import '../../data/datasources/folder_comic_source.dart';
import '../../data/local/keys/reader_cache_keys.dart';
import '../../data/services/reader_page_cache.dart';
import '../../domain/entities/reader_cache_budget.dart';

final readerCachePresetProvider =
    NotifierProvider<ReaderCachePresetController, ReaderCachePreset>(
      ReaderCachePresetController.new,
    );

class ReaderCachePresetController extends Notifier<ReaderCachePreset> {
  @override
  ReaderCachePreset build() {
    final stored = ref
        .watch(localStorageProvider)
        .getString(ReaderCacheKeys.preset);
    return ReaderCachePreset.values
            .where((preset) => preset.name == stored)
            .firstOrNull ??
        ReaderCachePreset.balanced;
  }

  Future<void> setPreset(ReaderCachePreset preset) async {
    final saved = await ref
        .read(localStorageProvider)
        .setString(ReaderCacheKeys.preset, preset.name);
    if (!saved) throw StateError('缓存预算保存失败');
    state = preset;
  }
}

final readerCacheBudgetProvider = Provider<ReaderCacheBudget>(
  (ref) => ReaderCacheBudget.forPreset(ref.watch(readerCachePresetProvider)),
);

final readerPageCacheProvider = Provider<ReaderPageCache>((ref) {
  final budget = ref.read(readerCacheBudgetProvider);
  // Reserve one quarter of the encoded-byte budget for source consumers such
  // as thumbnails. The remaining three quarters belong to the reader LRU.
  ArchiveComicSource.configureByteCache(budget.memoryBytes ~/ 4);
  final cache = ReaderPageCache(
    directory: Directory(
      '${ref.watch(managedStorageBaseDirProvider).path}/reader_page_cache_v1',
    ),
    memoryBytes: budget.memoryBytes * 3 ~/ 4,
    diskBytes: budget.diskBytes,
  );
  unawaited(
    cache
        .configure(
          memoryBytes: budget.memoryBytes * 3 ~/ 4,
          diskBytes: budget.diskBytes,
        )
        .catchError((Object _) {}),
  );
  ref.listen(readerCacheBudgetProvider, (previous, next) {
    ArchiveComicSource.configureByteCache(next.memoryBytes ~/ 4);
    unawaited(
      cache
          .configure(
            memoryBytes: next.memoryBytes * 3 ~/ 4,
            diskBytes: next.diskBytes,
          )
          .catchError((Object _) {}),
    );
  });
  ref.onDispose(() {
    cache.dispose();
    ArchiveComicSource.configureByteCache(16 * 1024 * 1024);
  });
  return cache;
});

/// Visual bindings are installed by a mounted page, not by headless encoded-byte
/// reads. This keeps the data cache usable without a WidgetsBinding.
final readerCacheBindingProvider = Provider<void>((ref) {
  ref.watch(readerPageCacheProvider);
  final imageCache = PaintingBinding.instance.imageCache;
  final previousBitmapBudget = imageCache.maximumSizeBytes;
  imageCache.maximumSizeBytes = ref.read(readerCacheBudgetProvider).bitmapBytes;
  ref.listen(readerCacheBudgetProvider, (previous, next) {
    imageCache.maximumSizeBytes = next.bitmapBytes;
  });
  ref.watch(readerCacheMemoryPressureProvider);
  ref.onDispose(() {
    imageCache.maximumSizeBytes = previousBitmapBudget;
  });
});

/// Browsing thumbnails can fill the encoded cache before a reader is opened.
final readerCacheMemoryPressureProvider = Provider<void>((ref) {
  final observer = _ReaderCacheMemoryObserver(() {
    if (ref.exists(readerPageCacheProvider)) {
      ref.read(readerPageCacheProvider).releaseSession();
    }
    ArchiveComicSource.clearByteCache();
  });
  WidgetsBinding.instance.addObserver(observer);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
});

class _ReaderCacheMemoryObserver extends WidgetsBindingObserver {
  _ReaderCacheMemoryObserver(this.onPressure);
  final VoidCallback onPressure;
  @override
  void didHaveMemoryPressure() => onPressure();
}

/// A chapter has only one subscription even when multiple visible pages use it.
/// Typed content revisions come from the library scan, never from a weak cache.
final readerSourceRevisionProvider = StreamProvider.family<String?, String>((
  ref,
  path,
) {
  return ref
      .watch(libraryIndexIdentityProvider)
      .watchSourceRevision(path)
      .distinct()
      .map((revision) {
        ArchiveComicSource.invalidate(path);
        FolderComicSource.invalidate(path);
        return revision;
      });
});

void invalidateReaderSource(String path) {
  ArchiveComicSource.invalidate(path);
  FolderComicSource.invalidate(path);
}

void invalidateAllReaderSources() {
  ArchiveComicSource.closeAll();
  FolderComicSource.closeAll();
}
