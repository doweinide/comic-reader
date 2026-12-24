import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/image_region_preview.dart';
import '../../../reader/domain/contracts/comic_source.dart';
import '../../../reader/presentation/providers/reader_cache_providers.dart';
import '../../../reader/presentation/providers/reader_controller.dart'
    show readerEngineProvider;
import '../../data/services/comic_hash_service.dart';

typedef ThumbnailPageKey = (String path, int page, String? revision);

// Scoped to the current library. Original page proportions are needed to
// lay out a masonry tile before resolving its size-specific cached bitmap.
final galleryPreviewCacheProvider = Provider((ref) {
  final cache = GalleryPreviewCache();
  ref.onDispose(cache.dispose);
  return cache;
});

class GalleryPreviewCache extends ImageRegionPreviewCache {
  final _aspects = <ThumbnailPageKey, double>{};

  double? aspectOf(ThumbnailPageKey key) => _aspects[key];

  void rememberAspect(ThumbnailPageKey key, double aspect) {
    _aspects.remove(key);
    _aspects[key] = aspect;
    if (_aspects.length > 512) _aspects.remove(_aspects.keys.first);
  }

  @override
  void didHaveMemoryPressure() {
    _aspects.clear();
    super.didHaveMemoryPressure();
  }
}

Future<Uint8List> readThumbnailPage(
  ProviderContainer container,
  String path,
  int page,
  String? sourceRevision,
) async {
  final provider = bookmarkThumbBytesProvider((path, page, sourceRevision));
  final subscription = container.listen(provider, (_, _) {});
  try {
    return await container.read(provider.future);
  } finally {
    subscription.close();
  }
}

// Mirrors the small archive/folder index caches across viewport lifetimes.
// A new library owns a new history. Evicted entries are verified on next use.
final _thumbnailRevisionsProvider = Provider(
  (ref) => <String, _SourceRevision>{},
);

class _SourceRevision {
  _SourceRevision(this.value);
  final String value;
}

final bookmarkThumbSourceProvider = Provider.autoDispose
    .family<ComicSource, (String, String?)>((ref, key) {
      final (path, revision) = key;
      // A rescan can replace the content without changing size or mtime.
      if (revision != null) {
        final recent = ref.watch(_thumbnailRevisionsProvider);
        final previous = recent.remove(path);
        if (previous == null || previous.value != revision) {
          invalidateReaderSource(path);
          recent[path] = _SourceRevision(revision);
        } else {
          recent[path] = previous;
        }
        if (recent.length > 32) recent.remove(recent.keys.first);
      }
      return ref.watch(readerEngineProvider).sourceFor(path);
    });

final _thumbReadGateProvider = Provider((_) => _ThumbnailReadGate(3));

final bookmarkThumbBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, ThumbnailPageKey>((ref, key) async {
      final (path, page, revision) = key;
      // Only callers displaying a validated public edition supply a revision.
      final reusable =
          revision != null && ComicHashService.isContentFingerprint(revision);
      final cache = reusable ? ref.watch(readerPageCacheProvider) : null;
      final source = ref.watch(bookmarkThumbSourceProvider((path, revision)));
      final versions = ref.watch(_thumbnailRevisionsProvider);
      final version = versions[path];
      final cacheKey = 'thumbnail\x00$path\x00$revision\x00$page';
      final cached = cache?.lookupMemory(cacheKey);
      if (cached != null) return cached;
      final generation = cache?.generation;
      final gate = ref.watch(_thumbReadGateProvider);
      var disposed = false;
      ref.onDispose(() => disposed = true);
      if (!await gate.acquire(ref)) return Uint8List(0);
      try {
        if (disposed) return Uint8List(0);
        // Re-entering the viewport can join an already-started file read.
        final request = ref.keepAlive();
        try {
          final bytes = await source.readPage(path, page);
          if (!disposed &&
              bytes.isNotEmpty &&
              cache != null &&
              version?.value == revision &&
              identical(version, versions[path])) {
            cache.rememberInMemory(cacheKey, bytes, generation: generation!);
          }
          return bytes;
        } finally {
          request.close();
        }
      } finally {
        gate.release();
      }
    });

class _ThumbnailReadGate {
  _ThumbnailReadGate(this.limit);
  final int limit;
  int _active = 0;
  final _waiters = Queue<Completer<bool>>();

  Future<bool> acquire(Ref ref) {
    if (_active < limit) {
      _active++;
      return Future.value(true);
    }
    final waiter = Completer<bool>();
    _waiters.addLast(waiter);
    ref.onDispose(() {
      if (!waiter.isCompleted) {
        _waiters.remove(waiter);
        waiter.complete(false);
      }
    });
    return waiter.future;
  }

  void release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete(true);
    } else {
      _active--;
    }
  }
}
