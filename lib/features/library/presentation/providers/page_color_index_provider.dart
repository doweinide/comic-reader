import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/storage/storage_providers.dart';
import '../../../reader/domain/contracts/comic_source.dart';
import '../../../reader/domain/contracts/reader_engine.dart';
import '../../../reader/presentation/providers/reader_cache_providers.dart';
import '../../../reader/presentation/providers/reader_controller.dart'
    show readerEngineProvider;
import '../../data/local/keys/library_storage_keys.dart';
import '../../data/local/page_color_index_store.dart';
import '../../domain/entities/bookmark_image_palette.dart';
import '../../domain/entities/chapter.dart';
import '../page_image_palette.dart';
import 'public_chapter_version_provider.dart';
import 'page_color_store_provider.dart';
import 'scan_controller.dart';

enum PageColorIndexPhase {
  checking,
  waiting,
  running,
  paused,
  suspended,
  complete,
  empty,
  failed,
}

class PageColorIndexState {
  const PageColorIndexState({
    this.enabled = false,
    this.running = false,
    this.suspended = false,
    this.processed = 0,
    this.failed = 0,
    this.failedSources = 0,
    this.chapterTitle,
    this.error,
  });
  final bool enabled, running, suspended;
  final int processed, failed, failedSources;
  final String? chapterTitle, error;

  PageColorIndexPhase phaseFor(PageColorCoverage? coverage) {
    if (coverage == null) {
      if (error != null) return PageColorIndexPhase.failed;
      return running
          ? PageColorIndexPhase.running
          : PageColorIndexPhase.checking;
    }
    // A new archive can have zero known pages. Its chapter still needs work
    // even if every page in the current denominator has been indexed.
    if (coverage.pendingChapters == 0 &&
        coverage.failedPages == 0 &&
        coverage.indexedPages == coverage.totalPages) {
      return coverage.totalPages > 0
          ? PageColorIndexPhase.complete
          : PageColorIndexPhase.empty;
    }
    if (running) return PageColorIndexPhase.running;
    if (error != null || failedSources > 0 || coverage.failedPages > 0) {
      return PageColorIndexPhase.failed;
    }
    if (!enabled) return PageColorIndexPhase.paused;
    if (suspended) return PageColorIndexPhase.suspended;
    return PageColorIndexPhase.waiting;
  }
}

final _pageColorLocalWrites = Provider<StreamController<void>>((ref) {
  final events = StreamController<void>.broadcast();
  ref.onDispose(events.close);
  return events;
});

/// One notification after a worker run that committed new local palettes.
/// Listening does not activate the worker or open the library database.
final pageColorLocalWritesProvider = Provider<Stream<void>>(
  (ref) => ref.watch(_pageColorLocalWrites).stream,
);

final pageColorIndexProvider =
    StateNotifierProvider<PageColorIndexController, PageColorIndexState>((ref) {
      final storage = ref.watch(localStorageProvider);
      final store = ref.watch(pageColorIndexStoreProvider);
      final localWrites = ref.watch(_pageColorLocalWrites);
      final controller = PageColorIndexController(
        store: store,
        onLocalWrite: () => localWrites.add(null),
        reader: ref.watch(readerEngineProvider),
        initialPreference:
            storage.getBool(LibraryStorageKeys.pageColorIndexEnabled) ?? true,
        persist: (enabled) =>
            storage.setBool(LibraryStorageKeys.pageColorIndexEnabled, enabled),
        prepare: () async {
          await ref.read(restoreScopedAccessProvider.future);
        },
        invalidateSource: invalidateReaderSource,
        sample: (bytes, cancelled) =>
            extractPageImagePalette(bytes, isCancelled: cancelled),
        versionChapter: ref.watch(publicChapterVersionerProvider),
        initiallySuspended: _suspended(WidgetsBinding.instance.lifecycleState),
      );
      final observer = _Lifecycle(controller);
      WidgetsBinding.instance.addObserver(observer);
      ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
      return controller;
    });

bool _suspended(AppLifecycleState? state) =>
    state == AppLifecycleState.paused ||
    state == AppLifecycleState.hidden ||
    state == AppLifecycleState.detached;

class _Lifecycle extends WidgetsBindingObserver {
  _Lifecycle(this.controller);
  final PageColorIndexController controller;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      controller.setSuspended(_suspended(state));
}

typedef PageColorSampler =
    Future<BookmarkImagePalette?> Function(
      Uint8List bytes,
      bool Function() cancelled,
    );
typedef PageColorChapterVersioner =
    Future<void> Function(Chapter chapter, bool Function() cancelled);

class PageColorIndexController extends StateNotifier<PageColorIndexState> {
  PageColorIndexController({
    required this.store,
    required this.reader,
    required this.prepare,
    required this.persist,
    required this.sample,
    required this.versionChapter,
    required this.invalidateSource,
    required bool initialPreference,
    this.onLocalWrite,
    bool initiallySuspended = false,
  }) : _preference = initialPreference,
       _suspended = initiallySuspended,
       super(
         PageColorIndexState(
           enabled: initialPreference,
           suspended: initiallySuspended,
         ),
       ) {
    if (_preference) scheduleMicrotask(_activate);
  }

  final PageColorIndexStore store;
  final ReaderEngine reader;
  final Future<void> Function() prepare;
  final Future<bool> Function(bool) persist;
  final PageColorSampler sample;
  final PageColorChapterVersioner versionChapter;
  final void Function(String) invalidateSource;
  final void Function()? onLocalWrite;
  bool _preference;
  bool _suspended;
  bool _working = false, _requested = false, _retryFailed = false;
  bool _wrotePalettes = false;
  int _epoch = 0, _catalogEpoch = 0, _processed = 0, _failed = 0;
  String? _chapterTitle, _error;
  StreamSubscription<void>? _catalog;
  Timer? _catalogTimer;
  Future<void> _settingsTail = Future.value();
  // Avoid rehashing a broken source on every catalog notification. Explicit
  // retry or a changed chapter signature makes it eligible again.
  final _unreadable = <int, String>{};
  final _failedHashes = <int, (String, int, DateTime?)>{};

  Future<void> start() async {
    if (!mounted) return;
    final needsSave = !_preference;
    _preference = true;
    _processed = 0;
    _failed = 0;
    _error = null;
    _activate();
    if (needsSave) await _savePreference(true);
  }

  Future<void> retry() {
    _retryFailed = true;
    _failedHashes.clear();
    _unreadable.clear();
    return start();
  }

  Future<void> pause() async {
    if (!mounted) return;
    _preference = false;
    _epoch++;
    _requested = false;
    _retryFailed = false;
    _chapterTitle = null;
    _catalogTimer?.cancel();
    final subscription = _catalog;
    _catalog = null;
    if (subscription != null) unawaited(subscription.cancel());
    _publish();
    await _savePreference(false);
  }

  Future<void> _savePreference(bool value) {
    return _settingsTail = _settingsTail.then((_) async {
      try {
        if (!await persist(value)) throw StateError('保存失败');
      } catch (_) {
        if (mounted && _preference == value) {
          _error = '索引设置未保存，下次打开时可能需要重新选择';
          _publish();
        }
      }
    });
  }

  void setSuspended(bool value) {
    if (!mounted || _suspended == value) return;
    _suspended = value;
    _epoch++;
    if (value) {
      _chapterTitle = null;
      _publish();
    } else if (_preference) {
      _request();
    } else {
      _publish();
    }
  }

  void _activate() {
    if (!mounted || !_preference) return;
    _catalog ??= store.watchCatalog().listen(
      (_) {
        _catalogEpoch++;
        _catalogTimer?.cancel();
        _catalogTimer = Timer(const Duration(milliseconds: 450), _request);
      },
      onError: (Object _) {
        if (!mounted) return;
        _error = '书库变更监视失败，可重新开始索引';
        _publish();
      },
    );
    _request();
  }

  bool get _canRun => mounted && _preference && !_suspended;
  void _request() {
    if (!mounted || !_preference) return;
    _requested = true;
    if (!_working && _canRun) {
      _working = true;
      scheduleMicrotask(_drain);
    }
    _publish();
  }

  void _publish() {
    if (!mounted) return;
    state = PageColorIndexState(
      enabled: _preference,
      running: _working && _canRun,
      suspended: _suspended,
      processed: _processed,
      failed: _failed + _unreadable.length + _failedHashes.length,
      failedSources: _unreadable.length + _failedHashes.length,
      chapterTitle: _chapterTitle,
      error: _error,
    );
  }

  Future<void> _drain() async {
    try {
      while (_canRun && _requested) {
        _requested = false;
        final epoch = _epoch;
        bool cancelled() => !_canRun || _epoch != epoch;
        final retry = _retryFailed;
        _retryFailed = false;
        await prepare();
        if (cancelled()) continue;
        await _indexKnown(retry, cancelled);
        if (!cancelled()) await _identifySources(cancelled);
      }
    } catch (_) {
      if (mounted && _preference) {
        _error = '索引未完成，请重试';
      }
    } finally {
      _working = false;
      _chapterTitle = null;
      if (_wrotePalettes) {
        _wrotePalettes = false;
        if (mounted) onLocalWrite?.call();
      }
      _publish();
      if (_canRun && _requested) _request();
    }
  }

  Future<void> _identifySources(bool Function() cancelled) async {
    var after = 0;
    final obsoleteFailures = _failedHashes.keys.toSet();
    while (!cancelled()) {
      final chapters = await store.unversionedChaptersAfter(after);
      if (cancelled()) return;
      if (chapters.isEmpty) {
        _failedHashes.removeWhere((id, _) => obsoleteFailures.contains(id));
        return;
      }
      for (final chapter in chapters) {
        if (cancelled()) return;
        after = chapter.id;
        obsoleteFailures.remove(after);
        final signature = (
          chapter.path,
          chapter.fileSize,
          chapter.fileModifiedAt,
        );
        if (_failedHashes[after] == signature) continue;
        _failedHashes.remove(after);
        try {
          await versionChapter(chapter, cancelled);
          if (cancelled()) return;
          // Start producing results as soon as a legacy chapter has an identity.
          final editions = await store.chaptersAfter(after - 1, limit: 1);
          if (cancelled()) return;
          if (editions.isNotEmpty && editions.first.id == after) {
            await _indexChapter(editions.first, false, cancelled);
          } else if (await store.isStillUnversioned(chapter) && !cancelled()) {
            _failedHashes[after] = signature;
          }
        } catch (_) {
          if (!cancelled()) _failedHashes[after] = signature;
        }
      }
    }
  }

  Future<void> _indexKnown(bool retry, bool Function() cancelled) async {
    var after = 0;
    final obsoleteFailures = _unreadable.keys.toSet();
    while (!cancelled()) {
      final chapters = await store.chaptersAfter(
        after,
        onlyPending: true,
        retryFailed: retry,
      );
      if (cancelled()) return;
      if (chapters.isEmpty) {
        _unreadable.removeWhere((id, _) => obsoleteFailures.contains(id));
        return;
      }
      for (final chapter in chapters) {
        if (cancelled()) return;
        after = chapter.id;
        obsoleteFailures.remove(after);
        await _indexChapter(chapter, retry, cancelled);
      }
    }
  }

  Future<void> _indexChapter(
    PageColorChapter chapter,
    bool retry,
    bool Function() cancelled,
  ) async {
    if (cancelled()) return;
    if (await store.reuseLocalEdition(chapter, canApply: () => !cancelled())) {
      _unreadable.remove(chapter.id);
      _failedHashes.remove(chapter.id);
      // The donor revision already has a public complete palette to sync.
      return;
    }
    if (cancelled()) return;
    if (_unreadable[chapter.id] == chapter.revision) return;
    _unreadable.remove(chapter.id);
    _failedHashes.remove(chapter.id);
    var cursor = -1;
    Future<List<int>> pending() => store.pendingPages(
      chapter,
      afterPage: cursor,
      limit: 48,
      retryFailed: retry,
    );
    var work = await pending();
    if (cancelled() || (work.isEmpty && chapter.pageCount > 0)) return;
    var checkedCatalog = _catalogEpoch;
    if (!await store.isCurrent(chapter) || cancelled()) return;
    Future<bool> checkCatalogChange() async {
      checkedCatalog = _catalogEpoch;
      return await store.isCurrent(chapter) && !cancelled();
    }

    _chapterTitle = chapter.chapterTitle;
    _publish();
    late ComicSource source;
    late List<PageEntry> pages;
    try {
      invalidateSource(chapter.path);
      source = reader.sourceFor(chapter.path);
      pages = await source.getPages(chapter.path);
    } catch (_) {
      if (!cancelled()) {
        _unreadable[chapter.id] = chapter.revision;
        _publish();
      }
      return;
    }
    if (cancelled()) return;
    if (pages.isEmpty) {
      _unreadable[chapter.id] = chapter.revision;
      _publish();
      return;
    }
    if (pages.length != chapter.pageCount) {
      if (!await store.setPageCount(chapter, pages.length) || cancelled()) {
        return;
      }
      work = await pending();
    }
    final batch = <int, BookmarkImagePalette?>{};
    final sinceCommit = Stopwatch()..start();
    while (work.isNotEmpty && !cancelled()) {
      for (final page in work) {
        if (cancelled()) return;
        if (checkedCatalog != _catalogEpoch && !await checkCatalogChange()) {
          return;
        }
        BookmarkImagePalette? palette;
        try {
          if (page >= 0 &&
              page < pages.length &&
              pages[page].size <= 48 * 1024 * 1024) {
            final bytes = await source.readPage(chapter.path, page);
            if (cancelled()) return;
            if (checkedCatalog != _catalogEpoch &&
                !await checkCatalogChange()) {
              return;
            }
            if (bytes.isNotEmpty && bytes.length <= 48 * 1024 * 1024) {
              palette = await sample(bytes, cancelled);
            }
          }
        } catch (_) {
          // An unreadable page is retried on demand, without blocking the chapter.
        }
        if (cancelled()) return;
        batch[page] = palette;
        // Show the first result promptly. Later commits bound memory, work
        // lost on pause, source validation queries and reactive updates.
        if (_processed + _failed == 0 ||
            batch.length >= 16 ||
            sinceCommit.elapsedMilliseconds >= 250 ||
            page == work.last) {
          if (!await store.savePages(chapter, batch)) return;
          final failed = batch.values
              .where((palette) => palette == null)
              .length;
          if (failed < batch.length) _wrotePalettes = true;
          if (cancelled()) return;
          _processed += batch.length - failed;
          _failed += failed;
          batch.clear();
          sinceCommit.reset();
          _publish();
        }
        cursor = page;
        await Future<void>.delayed(Duration.zero);
      }
      if (!cancelled()) work = await pending();
    }
  }

  @override
  void dispose() {
    _epoch++;
    _catalogTimer?.cancel();
    final subscription = _catalog;
    if (subscription != null) unawaited(subscription.cancel());
    super.dispose();
  }
}
