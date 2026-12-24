import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../reader/presentation/providers/reader_cache_providers.dart'
    show invalidateReaderSource;
import '../../data/local/bookmark_palette_cache.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/entities/bookmark_image_palette.dart';
import '../../domain/entities/page_color_index.dart';
import '../bookmark_cover_image.dart';
import 'bookmark_palette_cache_provider.dart';
import 'bookmark_thumb_bytes.dart';
import 'page_color_store_provider.dart';

typedef BookmarkImageSampleLoader =
    Future<Uint8List?> Function(
      BookmarkOverviewEntry entry,
      bool Function() isCancelled,
      VoidCallback onSnapshotFallback,
    );

typedef _SourceVersion = (String?, DateTime?, int, int);
_SourceVersion _version(BookmarkOverviewEntry entry) => (
  entry.sourceRevision,
  entry.chapter.fileModifiedAt,
  entry.chapter.fileSize,
  entry.chapter.pageCount,
);

final bookmarkImageSampleLoaderProvider =
    Provider.autoDispose<BookmarkImageSampleLoader>((ref) {
      final versions = <String, _SourceVersion>{};
      return (
        entry,
        isCancelled,
        onSnapshotFallback,
      ) => loadBookmarkImageSample(
        entry.bookmark,
        isCancelled: isCancelled,
        onSnapshotFallback: onSnapshotFallback,
        readPage: (page) async {
          final path = entry.chapter.path;
          final version = _version(entry);
          final previous = versions[path];
          final bytes = bookmarkThumbBytesProvider((
            path,
            page,
            entry.sourceRevision,
          ));
          if (previous != version) {
            // Versioned reads use independent source and page families. A
            // legacy entry can only invalidate its unversioned observations.
            if (entry.sourceRevision == null) {
              invalidateReaderSource(path);
              if (previous != null) {
                ref.invalidate(bookmarkThumbSourceProvider((path, null)));
              }
            }
            versions[path] = version;
          }
          if (ref.read(bytes).hasError) ref.invalidate(bytes);
          final subscription = ref.listen(bytes, (_, _) {});
          try {
            return await ref.read(bytes.future);
          } finally {
            subscription.close();
          }
        },
      );
    });

final bookmarkImageColorIndexProvider = ChangeNotifierProvider.autoDispose(
  (ref) => BookmarkImageColorIndex(
    ref.watch(bookmarkImageSampleLoaderProvider),
    cache: ref.watch(bookmarkPaletteCacheProvider),
    readPagePalettes: (keys) =>
        ref.read(pageColorIndexStoreProvider).palettesForPages(keys),
  ),
);

IndexedPageColorKey? _wholePageKey(BookmarkOverviewEntry entry) {
  final revision = entry.sourceRevision;
  final mark = entry.bookmark;
  if (revision == null || mark.snapshot != null) return null;
  final crop = mark.coverCrop;
  if (crop != null &&
      (crop.secondPage != null ||
          crop.left != 0 ||
          crop.top != 0 ||
          crop.width != 1 ||
          crop.height != 1)) {
    return null;
  }
  return (
    chapterId: mark.chapterId,
    page: crop?.firstPage ?? mark.page,
    revision: revision,
  );
}

class _Cover {
  _Cover(this.entry);
  BookmarkOverviewEntry entry;
  BookmarkImagePalette? palette;
  _CoverSignal? signal;
  bool attempted = false;
  bool probed = false;
  String? cacheKey;
  int epoch = 0;
  int position = 0;

  bool hasSameImage(BookmarkOverviewEntry next) {
    if (identical(entry, next)) return true;
    final old = entry.bookmark;
    final mark = next.bookmark;
    if (old.coverCrop != mark.coverCrop ||
        !listEquals(old.snapshot, mark.snapshot)) {
      return false;
    }
    if (mark.coverCrop == null && mark.snapshot != null) return true;
    return entry.chapter.path == next.chapter.path &&
        _version(entry) == _version(next);
  }
}

/// 同一筛选条件下只给新到的色板打分，同分按公开列表原顺序排列。
class _ColorRanking {
  _ColorRanking(this.rgb, this.accuracy)
    : query = BookmarkImageColorQuery(rgb, accuracy: accuracy);

  final int rgb;
  final double accuracy;
  final BookmarkImageColorQuery query;
  final _hits =
      SplayTreeMap<({double score, int position}), BookmarkOverviewEntry>((
        a,
        b,
      ) {
        final order = b.score.compareTo(a.score);
        return order == 0 ? a.position.compareTo(b.position) : order;
      });
  List<BookmarkOverviewEntry>? _snapshot;

  void add(_Cover cover) {
    final palette = cover.palette;
    if (palette == null) return;
    final score = query.score(palette);
    if (score == null) return;
    _hits[(score: score, position: cover.position)] = cover.entry;
    _snapshot = null;
  }

  List<BookmarkOverviewEntry> get entries =>
      _snapshot ??= List.unmodifiable(_hits.values);
}

/// Only live card subscriptions give an image priority over the full search.
class _CoverSignal extends ValueNotifier<AsyncValue<BookmarkImagePalette?>> {
  _CoverSignal(super.value, this.onDemand);
  final ValueChanged<bool> onDemand;
  bool get needed => hasListeners;

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) onDemand(true);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) onDemand(false);
  }
}

class BookmarkImageColorIndex extends ChangeNotifier {
  BookmarkImageColorIndex(this._load, {this.cache, this.readPagePalettes})
    : _writeGeneration = cache?.generation;

  final BookmarkImageSampleLoader _load;
  final BookmarkPaletteCache? cache;
  final Future<Map<IndexedPageColorKey, BookmarkImagePalette>> Function(
    Set<IndexedPageColorKey>,
  )?
  readPagePalettes;
  final int? _writeGeneration;
  var _covers = <BookmarkIdentity, _Cover>{};
  final _demanded = <_Cover>{};
  final _urgent = <_Cover>{};
  final _toProbe = <_Cover>{};
  final _toSample = <_Cover>{};
  final _unsaved = <_Cover>{};
  List<BookmarkOverviewEntry>? _entries;
  _ColorRanking? _ranking;
  bool _active = false;
  bool _visible = true;
  bool _running = false;
  _Cover? _reading;
  bool _disposed = false;
  Timer? _publication;
  int _completed = 0;
  int _failed = 0;

  int get total => _entries?.length ?? 0;
  int get completed => _completed;
  int get failed => _failed;
  bool get loading => _active && completed < total;

  List<BookmarkOverviewEntry> ranked(int rgb, {required double accuracy}) {
    final entries = _entries;
    if (!_active || entries == null) return const [];
    var ranking = _ranking;
    if (ranking == null || ranking.rgb != rgb || ranking.accuracy != accuracy) {
      ranking = _ColorRanking(rgb, accuracy);
      for (final (position, entry) in entries.indexed) {
        final cover = _find(entry.bookmark);
        if (cover == null) continue;
        cover.position = position;
        ranking.add(cover);
      }
      _ranking = ranking;
    }
    return ranking.entries;
  }

  BookmarkImagePalette? paletteFor(BookmarkOverviewEntry entry) =>
      paletteForBookmark(entry.bookmark);

  _Cover? _find(Bookmark bookmark) {
    final cover = _covers[bookmark.identity];
    return identical(cover?.entry.bookmark, bookmark) ? cover : null;
  }

  BookmarkImagePalette? paletteForBookmark(Bookmark bookmark) =>
      _find(bookmark)?.palette;

  ValueListenable<AsyncValue<BookmarkImagePalette?>>? signalForBookmark(
    Bookmark bookmark,
  ) {
    var current = _find(bookmark);
    final entries = _entries;
    if (current == null && entries is BookmarkOverviewList) {
      final entry = entries.lookup(bookmark.identity);
      if (entry != null && identical(entry.bookmark, bookmark)) {
        current = _covers[bookmark.identity] = _Cover(entry);
      }
    }
    final cover = current;
    if (cover == null) return null;
    return cover.signal ??= _CoverSignal(
      cover.attempted ? AsyncData(cover.palette) : const AsyncLoading(),
      (needed) {
        if (_disposed || !_current(cover)) return;
        if (needed) {
          _demanded.add(cover);
          if (_visible && !cover.attempted) {
            _urgent.add(cover);
            _start();
          }
        } else {
          _demanded.remove(cover);
          _urgent.remove(cover);
          if (!_active) cover.epoch++;
        }
      },
    );
  }

  bool _current(_Cover cover) =>
      identical(_covers[cover.entry.bookmark.identity], cover);
  bool _wanted(_Cover cover) =>
      !_disposed &&
      _visible &&
      _current(cover) &&
      (_active || (cover.signal?.needed ?? false));

  /// Call with the complete public list before building cards. Color/accuracy
  /// changes do not affect image identity or disturb a running read.
  void update(
    List<BookmarkOverviewEntry> entries, {
    required bool active,
    bool visible = true,
  }) {
    if (_disposed ||
        identical(_entries, entries) &&
            _active == active &&
            _visible == visible) {
      return;
    }
    final changed = !identical(_entries, entries);
    if (changed || !active) _ranking = null;
    if (changed || (active && _covers.length < entries.length)) {
      // Ordinary browsing only needs the covers requested by mounted cards.
      // A color search needs all entries, including those never scrolled to.
      final next = <BookmarkIdentity, _Cover>{};
      if (!active && entries is BookmarkOverviewList) {
        for (final prior in _covers.entries) {
          final entry = entries.lookup(prior.key);
          if (entry != null && prior.value.hasSameImage(entry)) {
            next[prior.key] = prior.value..entry = entry;
          }
        }
      } else {
        for (final entry in entries) {
          final key = entry.bookmark.identity;
          final old = _covers[key];
          next[key] = old != null && old.hasSameImage(entry)
              ? (old..entry = entry)
              : _Cover(entry);
        }
      }
      _covers = next;
      _entries = entries;
      _demanded.removeWhere((cover) => !_current(cover));
    }
    if ((_visible && !visible) || (_active && !active)) {
      // Sampling is serial. Only the in-flight read can outlive the queue.
      final reading = _reading;
      if (reading != null && (!visible || !(reading.signal?.needed ?? false))) {
        reading.epoch++;
      }
    }
    _active = active;
    _visible = visible;
    if (!changed && (!visible || !active)) {
      // Switching routes must not walk every previously viewed bookmark.
      _urgent.clear();
      _toProbe.clear();
      _toSample.clear();
      if (visible) {
        _urgent.addAll(_demanded.where((cover) => !cover.attempted));
        _start();
      }
      return;
    }
    _requeue();
  }

  void retryFailed() {
    if (!_active || _disposed || failed == 0) return;
    for (final cover in _covers.values) {
      if (cover.attempted && cover.palette == null) _resetFailed(cover);
    }
    _requeue();
    notifyListeners();
  }

  void retryBookmark(Bookmark bookmark) {
    final cover = _find(bookmark);
    if (cover == null || !cover.attempted || cover.palette != null) return;
    _resetFailed(cover);
    _requeue();
    if (_active) notifyListeners();
  }

  void _resetFailed(_Cover cover) {
    cover.attempted = false;
    cover.signal?.value = const AsyncLoading();
  }

  void _requeue() {
    _urgent.clear();
    _toProbe.clear();
    _toSample.clear();
    _completed = 0;
    _failed = 0;
    for (final cover in _covers.values) {
      if (cover.attempted) {
        _completed++;
        if (cover.palette == null) _failed++;
      } else if (_visible) {
        if (cover.signal?.needed ?? false) _urgent.add(cover);
        if (_active) {
          (cache != null && !cover.probed ? _toProbe : _toSample).add(cover);
        }
      }
    }
    _start();
  }

  bool get _hasWork =>
      _urgent.isNotEmpty || _toProbe.isNotEmpty || _toSample.isNotEmpty;

  void _start() {
    if (_running || !_hasWork || _disposed) return;
    _running = true;
    scheduleMicrotask(_drain);
  }

  Future<void> _drain() async {
    try {
      while (_hasWork && !_disposed) {
        final priority = _urgent.firstOrNull;
        if (priority != null && (priority.probed || cache == null)) {
          await _sample(priority);
        } else if (priority != null || _toProbe.isNotEmpty) {
          await _hydrate();
        } else {
          await _sample(_toSample.first);
        }
      }
    } finally {
      _running = false;
      _flushWrites();
    }
  }

  Future<void> _hydrate() async {
    final batch = <_Cover>{};
    var bytes = 0;
    for (final cover in _urgent.followedBy(_toProbe)) {
      if (!cover.probed && batch.add(cover)) {
        bytes += cover.entry.bookmark.snapshot?.length ?? 0;
        if (batch.length >= 64 || bytes >= 1024 * 1024) break;
      }
    }
    final generation = cache!.generation;
    List<String?> keys = const [];
    Map<String, BookmarkImagePalette> restored = const {};
    final pageKeys = <_Cover, IndexedPageColorKey>{};
    Map<IndexedPageColorKey, BookmarkImagePalette> pagePalettes = const {};
    try {
      keys = await bookmarkPaletteCacheKeys([
        for (final cover in batch) cover.entry,
      ]);
      if (_disposed) return;
      final valid = keys.nonNulls.toSet();
      if (valid.isNotEmpty) restored = await cache!.readMany(valid);
      if (_disposed) return;
      if (readPagePalettes case final lookup?) {
        for (final (i, cover) in batch.indexed) {
          if (_current(cover) &&
              keys[i] != null &&
              !restored.containsKey(keys[i])) {
            if (_wholePageKey(cover.entry) case final key?) {
              pageKeys[cover] = key;
            }
          }
        }
        if (pageKeys.isNotEmpty) {
          pagePalettes = await lookup(pageKeys.values.toSet());
        }
      }
    } catch (_) {
      // An unavailable cache never prevents local extraction.
    }
    for (final (i, cover) in batch.indexed) {
      _toProbe.remove(cover);
      if (!_current(cover)) continue;
      cover.probed = true;
      cover.cacheKey = i < keys.length ? keys[i] : null;
      final palette = restored[cover.cacheKey] ?? pagePalettes[pageKeys[cover]];
      if (palette != null && cache!.generation == generation) {
        _finish(cover, palette);
      } else if (_active && _visible) {
        _toSample.add(cover);
      }
    }
  }

  Future<void> _sample(_Cover cover) async {
    // Remove before await. Reacquiring demand while an obsolete read settles
    // can requeue the same cover; only a successful current read consumes it.
    _urgent.remove(cover);
    _toSample.remove(cover);
    if (cover.attempted || !_wanted(cover)) return;
    _reading = cover;
    final epoch = cover.epoch;
    bool stale() => cover.epoch != epoch || !_wanted(cover);
    var fallback = false;
    BookmarkImagePalette? palette;
    try {
      final pixels = await _load(cover.entry, stale, () => fallback = true);
      if (pixels != null && !stale()) {
        palette = BookmarkImagePalette.fromRgba(pixels);
      }
    } catch (_) {
      // Skip a damaged image and leave the rest of the queue running.
    } finally {
      _reading = null;
    }
    if (stale()) return;
    if (!fallback &&
        palette != null &&
        cover.cacheKey != null &&
        cache?.generation == _writeGeneration) {
      _unsaved.add(cover);
    }
    _finish(cover, palette);
    if (_unsaved.length >= 32) _flushWrites();
  }

  void _finish(_Cover cover, BookmarkImagePalette? palette) {
    _urgent.remove(cover);
    _toSample.remove(cover);
    cover.palette = palette;
    _ranking?.add(cover);
    cover.attempted = true;
    _completed++;
    if (palette == null) _failed++;
    cover.signal?.value = AsyncData(palette);
    if (!_active || !_visible) return;
    if (loading) {
      _publication ??= Timer(const Duration(milliseconds: 150), _publish);
    } else {
      _publish();
    }
  }

  void _flushWrites() {
    if (_unsaved.isEmpty) return;
    final generation = cache!.generation;
    final batch = {
      if (_writeGeneration == generation)
        for (final cover in _unsaved)
          if (_current(cover)) cover.cacheKey!: cover.palette!,
    };
    _unsaved.clear();
    if (batch.isNotEmpty) {
      unawaited(
        cache!
            .writeMany(batch, generation: generation)
            .catchError((Object _) {}),
      );
    }
  }

  void _publish() {
    _publication?.cancel();
    _publication = null;
    if (!_disposed && _active && _visible) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _flushWrites();
    _publication?.cancel();
    _demanded.clear();
    _urgent.clear();
    _toProbe.clear();
    _toSample.clear();
    _covers.clear();
    _entries = null;
    _ranking = null;
    super.dispose();
  }
}
