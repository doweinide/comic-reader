import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../../../platform/page_ocr.dart';
import '../../../reader/domain/contracts/comic_source.dart';
import '../../../reader/domain/contracts/reader_engine.dart';
import '../../../reader/presentation/providers/reader_cache_providers.dart';
import '../../../reader/presentation/providers/reader_controller.dart'
    show readerEngineProvider;
import '../../data/local/keys/library_storage_keys.dart';
import '../../data/local/page_ocr_store.dart';
import '../../domain/entities/page_ocr.dart';
import 'public_chapter_version_provider.dart';
import 'scan_controller.dart';

export '../../domain/entities/page_ocr.dart';

final pageOcrStoreProvider = Provider(
  (ref) => PageOcrStore(ref.watch(appDatabaseProvider)),
);
final _localOcrWrites = Provider<StreamController<void>>((ref) {
  final events = StreamController<void>.broadcast();
  ref.onDispose(events.close);
  return events;
});
final pageOcrLocalWritesProvider = Provider<Stream<void>>(
  (ref) => ref.watch(_localOcrWrites).stream,
);
final pageOcrCoverageProvider = StreamProvider.autoDispose<PageOcrCoverage>((
  ref,
) {
  final store = ref.watch(pageOcrStoreProvider);
  return store.watch(store.coverage);
});
final pageOcrHitCurrentProvider = Provider<Future<bool> Function(PageOcrHit)>(
  (ref) => ref.watch(pageOcrStoreProvider).isHitCurrent,
);

const pageOcrSearchPageSize = 5;

final pageOcrSearchProvider = StreamProvider.autoDispose
    .family<List<PageOcrHit>, ({String query, int offset})>((ref, request) {
      final store = ref.watch(pageOcrStoreProvider);
      return store.watch(
        () => store.search(
          request.query,
          offset: request.offset,
          limit: pageOcrSearchPageSize + 1,
        ),
      );
    });

final pageOcrBookSearchProvider = StreamProvider.autoDispose
    .family<List<PageOcrHit>, ({int comicId, String query, int offset})>((
      ref,
      request,
    ) {
      final store = ref.watch(pageOcrStoreProvider);
      return store.watch(
        () => store.search(
          request.query,
          comicId: request.comicId,
          offset: request.offset,
          limit: pageOcrSearchPageSize + 1,
        ),
      );
    });

final pageOcrBookCoverageProvider = StreamProvider.autoDispose
    .family<PageOcrCoverage, int>((ref, comicId) {
      final store = ref.watch(pageOcrStoreProvider);
      return store.watch(() => store.coverage(comicId: comicId));
    });

final pageOcrPageTextProvider = StreamProvider.autoDispose
    .family<PageOcrPageText, ({int comicId, int chapterId, int page})>((
      ref,
      request,
    ) {
      final store = ref.watch(pageOcrStoreProvider);
      return store
          .watch(
            () => store.readPageText(
              comicId: request.comicId,
              chapterId: request.chapterId,
              page: request.page,
            ),
          )
          .distinct(
            (previous, next) =>
                previous.status == next.status && previous.text == next.text,
          );
    });

class PageOcrIndexState {
  const PageOcrIndexState({
    this.enabled = false,
    this.suspended = false,
    this.running = false,
    this.processed = 0,
    this.failed = 0,
    this.error,
    this.lastFailure,
  });
  final bool enabled, suspended, running;
  final int processed, failed;
  final String? error, lastFailure;
}

final pageOcrIndexProvider =
    StateNotifierProvider<PageOcrIndexController, PageOcrIndexState>((ref) {
      final store = ref.watch(pageOcrStoreProvider);
      final storage = ref.watch(localStorageProvider);
      final localWrites = ref.watch(_localOcrWrites);
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      final controller = PageOcrIndexController(
        store: store,
        onLocalWrite: () => localWrites.add(null),
        catalogChanges: store.watchCatalog(),
        initiallyEnabled:
            storage.getBool(LibraryStorageKeys.pageOcrIndexEnabled) ?? true,
        initiallySuspended:
            lifecycle == AppLifecycleState.hidden ||
            lifecycle == AppLifecycleState.paused ||
            lifecycle == AppLifecycleState.detached,
        persist: (enabled) =>
            storage.setBool(LibraryStorageKeys.pageOcrIndexEnabled, enabled),
        reader: ref.watch(readerEngineProvider),
        version: ref.watch(publicChapterVersionerProvider),
        restore: () async {
          await ref.read(restoreScopedAccessProvider.future);
        },
        recognize: PlatformPageOcr.recognize,
        invalidate: invalidateReaderSource,
      );
      final observer = AppLifecycleListener(
        onDetach: controller.suspend,
        onHide: controller.suspend,
        onPause: controller.suspend,
        onShow: controller.resume,
        onResume: controller.resume,
      );
      ref.onDispose(observer.dispose);
      return controller;
    });

/// Indexing follows the public catalog across routes. Each successful local
/// OCR call commits its own checkpoint. A paused call must drain before
/// another run can use the recognizer.
class PageOcrIndexController extends StateNotifier<PageOcrIndexState> {
  PageOcrIndexController({
    required this.store,
    required this.reader,
    required this.recognize,
    required this.restore,
    required this.version,
    required this.invalidate,
    bool initiallyEnabled = false,
    bool initiallySuspended = false,
    Stream<void>? catalogChanges,
    this.persist,
    this.onLocalWrite,
  }) : super(
         PageOcrIndexState(
           enabled: initiallyEnabled,
           suspended: initiallySuspended,
         ),
       ) {
    _catalog = catalogChanges?.listen((_) {
      if (!state.enabled || state.suspended || state.error != null) return;
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 450), _onCatalogChange);
    });
    if (initiallyEnabled && !initiallySuspended) {
      scheduleMicrotask(_onCatalogChange);
    }
  }
  final PageOcrStore store;
  final ReaderEngine reader;
  final Future<void> Function() restore;
  final Future<String> Function(Uint8List) recognize;
  final ChapterVersioner version;
  final void Function(String) invalidate;
  int _epoch = 0;
  Future<void> _tail = Future.value();
  final Future<bool> Function(bool)? persist;
  final void Function()? onLocalWrite;
  late final StreamSubscription<void>? _catalog;
  Timer? _debounce;
  bool _catalogDirty = false;
  bool _restartRequested = false;
  Future<void> _settingsTail = Future.value();

  // Remember bad editions until the user retries or their source changes.
  final _failures = <int, ({Object signature, int count, String reason})>{};
  String? _lastEngineFailure;
  int _consecutiveEngineFailures = 0;
  // A 128 × 64 PNG containing the horizontal letters OCR. This stays on-device
  // and has no chapter or page checkpoint.
  static final _probeImage = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAIAAAABAAQAAAAD6rULSAAAASUlEQVR4nGP4jwYYRprAPwbm'
    '//8PAAkGBn6qCRz8/0f+hz3QAvb/H+qHhgCG06khwH7wPw0E/qHbQr4APOZg4UENAZqk08Ep'
    'AACf916aFt5qnwAAAABJRU5ErkJggg==',
  );

  Future<void> _recognizerTail = Future.value();
  final _refreshes = <({int comicId, int chapterId, int page}), Future<void>>{};
  int _visibilityEpoch = 0;

  // Queue individual pages rather than whole-library scans. A page requested
  // by the reader can run as soon as the current native OCR call finishes.
  Future<T> _withRecognizer<T>(Future<T> Function() action) {
    final result = _recognizerTail.then((_) => action());
    _recognizerTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> refreshPage(({int comicId, int chapterId, int page}) target) =>
      _refreshes[target] ??= _refreshPage(target).whenComplete(() {
        _refreshes.remove(target);
      });

  Future<void> _refreshPage(
    ({int comicId, int chapterId, int page}) target,
  ) async {
    final visibility = _visibilityEpoch;
    bool active() =>
        mounted && !state.suspended && _visibilityEpoch == visibility;
    PlatformException unavailable() =>
        PlatformException(code: 'OCR_PAGE', message: '页面已变化或无法访问，请重新打开漫画页');
    try {
      if (!active() || target.page < 0) throw unavailable();
      await restore();
      var edition = await store.currentEdition(
        target.comicId,
        target.chapterId,
      );
      if (edition == null && active()) {
        final chapters = await store.unversionedChaptersAfter(
          target.chapterId - 1,
          limit: 1,
        );
        if (chapters.isNotEmpty &&
            chapters.first.id == target.chapterId &&
            chapters.first.comicId == target.comicId) {
          await version(chapters.first, () => !active());
        }
        edition = await store.currentEdition(target.comicId, target.chapterId);
      }
      final chapter = edition;
      if (chapter == null || !active()) throw unavailable();
      await _withRecognizer(() async {
        if (!active() || !await store.isCurrent(chapter)) throw unavailable();
        invalidate(chapter.path);
        final source = reader.sourceFor(chapter.path);
        final int pageCount;
        final String? text;
        try {
          final pages = await source.getPages(chapter.path);
          pageCount = pages.length;
          if (target.page >= pageCount) throw unavailable();
          text = await _recognizePage(
            chapter,
            source,
            target.page,
            pages[target.page],
            active,
          );
        } finally {
          await source.dispose();
        }
        if (text == null || !active()) throw unavailable();
        final saved = await store.savePage(
          chapter,
          target.page,
          text,
          refreshedPageCount: pageCount,
          canWrite: active,
        );
        if (!saved) throw unavailable();
        if (mounted) onLocalWrite?.call();
      });
    } on MissingPluginException {
      throw PlatformException(
        code: 'OCR_UNAVAILABLE',
        message: '当前平台的文字识别引擎不可用',
      );
    } on PlatformException catch (e) {
      if (e.message?.isNotEmpty == true) rethrow;
      throw PlatformException(code: e.code, message: '本页文字识别失败，请重试');
    } catch (_) {
      throw PlatformException(code: 'OCR_PAGE', message: '本页文字识别失败，请重试');
    }
  }

  Future<String?> _recognizePage(
    OcrChapter chapter,
    ComicSource source,
    int page,
    PageEntry entry,
    bool Function() active, {
    bool onlyPending = false,
  }) async {
    const sizeLimit = 48 * 1024 * 1024;
    Future<bool> stillNeeded() async =>
        active() &&
        await store.isCurrent(
          chapter,
          pendingPage: onlyPending ? page : null,
        ) &&
        active();
    if (!await stillNeeded()) return null;
    PlatformException tooLarge() =>
        PlatformException(code: 'OCR_INPUT', message: '原页图片超过 48 MiB');
    if (entry.size > sizeLimit) throw tooLarge();
    final Uint8List bytes;
    try {
      bytes = await source.readPage(chapter.path, page);
    } on Exception {
      throw PlatformException(
        code: 'OCR_SOURCE',
        message: '无法读取原页图片，请检查漫画来源和访问权限',
      );
    }
    if (bytes.isEmpty) {
      throw PlatformException(code: 'OCR_INPUT', message: '原页图片没有内容');
    }
    if (bytes.length > sizeLimit) throw tooLarge();
    if (!await stillNeeded()) return null;
    return recognize(bytes);
  }

  Future<void> _checkEngineFailure(PlatformException error, int epoch) async {
    // Older native runners report engine errors using the generic page code.
    // A valid control image distinguishes a broken engine from bad comic pages.
    if (error.code != 'OCR_ENGINE' && error.code != 'OCR_PAGE') {
      _consecutiveEngineFailures = 0;
      return;
    }
    final signature = error.code == 'OCR_ENGINE'
        ? error.code
        : error.message ?? error.code;
    if (signature != _lastEngineFailure) _consecutiveEngineFailures = 0;
    _lastEngineFailure = signature;
    if (++_consecutiveEngineFailures != 3) return;
    try {
      await _withRecognizer(() async {
        if (_active(epoch)) await recognize(_probeImage);
      });
    } on MissingPluginException {
      rethrow;
    } catch (failure) {
      if (!_active(epoch)) return;
      final reason = failure is PlatformException ? failure.message : null;
      throw PlatformException(
        code: 'OCR_UNAVAILABLE',
        message:
            '连续 3 页和内置校验图均识别失败，本轮已停止。'
            '${reason ?? error.message ?? '请重试文字识别引擎'}',
      );
    }
  }

  void _onCatalogChange() {
    if (!mounted || !state.enabled || state.suspended || state.error != null) {
      return;
    }
    if (state.running) {
      _catalogDirty = true;
    } else {
      unawaited(_begin());
    }
  }

  Future<void> start() => _start();

  Future<void> restart() => _start(restart: true);

  Future<void> _start({bool restart = false}) async {
    if (!mounted || (state.running && (!restart || _restartRequested))) {
      return _tail;
    }
    if (restart) _restartRequested = true;
    final changed = !state.enabled;
    _failures.clear();
    final saved = changed ? _savePreference(true) : _settingsTail;
    if (state.suspended) {
      state = const PageOcrIndexState(enabled: true, suspended: true);
    } else {
      await _begin();
    }
    await saved;
  }

  Future<void> _begin() {
    final epoch = ++_epoch;
    _catalogDirty = false;
    state = const PageOcrIndexState(enabled: true, running: true);
    return _tail = _tail.then((_) => _scan(epoch));
  }

  Future<void> pause() {
    if (!mounted || !state.enabled) return _settingsTail;
    _stop(enabled: false, suspended: state.suspended);
    return _savePreference(false);
  }

  Future<void> _savePreference(bool value) {
    return _settingsTail = _settingsTail.then((_) async {
      try {
        if (await persist?.call(value) == false) throw StateError('保存失败');
      } catch (_) {
        if (mounted && state.enabled == value) {
          state = PageOcrIndexState(
            enabled: state.enabled,
            running: state.running,
            suspended: state.suspended,
            processed: state.processed,
            failed: state.failed,
            lastFailure: state.lastFailure,
            error: '文字识别设置未保存',
          );
        }
      }
    });
  }

  void _stop({required bool enabled, required bool suspended}) {
    ++_epoch;
    _catalogDirty = false;
    _debounce?.cancel();
    state = PageOcrIndexState(
      enabled: enabled,
      suspended: suspended,
      processed: state.processed,
      failed: state.failed,
      lastFailure: state.lastFailure,
      error: state.error,
    );
  }

  void suspend() {
    if (mounted && !state.suspended) {
      ++_visibilityEpoch;
      _stop(enabled: state.enabled, suspended: true);
    }
  }

  void resume() {
    if (!mounted || !state.suspended) return;
    _stop(enabled: state.enabled, suspended: false);
    _onCatalogChange();
  }

  bool _active(int epoch) => mounted && _epoch == epoch;
  void _progress({int done = 0, String? failure}) {
    state = PageOcrIndexState(
      enabled: true,
      running: true,
      processed: state.processed + done,
      failed: state.failed + (failure == null ? 0 : 1),
      lastFailure: failure ?? state.lastFailure,
    );
  }

  Future<void> _scan(int epoch) async {
    if (!_active(epoch)) return;
    String? error;
    _consecutiveEngineFailures = 0;
    final obsolete = _failures.keys.toSet();
    try {
      if (_restartRequested) {
        // The previous scan has drained. Queue the reset with single-page
        // recognition so a result already in flight cannot land after it.
        await _withRecognizer(() async {
          if (!_active(epoch)) return;
          await store.resetCheckpoints();
          _restartRequested = false;
        });
        if (!_active(epoch)) return;
      }
      await restore();
      var after = 0;
      while (_active(epoch)) {
        final batch = await store.pendingChaptersAfter(after);
        if (batch.isEmpty) break;
        for (final c in batch) {
          if (!_active(epoch)) return;
          after = c.id;
          obsolete.remove(c.id);
          await _indexPending(c, epoch);
        }
      }
      after = 0;
      while (_active(epoch)) {
        final legacy = await store.unversionedChaptersAfter(after);
        if (legacy.isEmpty) break;
        for (final c in legacy) {
          if (!_active(epoch)) return;
          after = c.id;
          obsolete.remove(c.id);
          final signature = (c.path, c.fileSize, c.fileModifiedAt);
          if (_failures[c.id]?.signature == signature) continue;
          _failures.remove(c.id);
          try {
            await version(c, () => !_active(epoch));
          } catch (_) {
            if (_active(epoch)) {
              const reason = '无法校验章节内容，请检查漫画来源和访问权限';
              _failures[c.id] = (
                signature: signature,
                count: 1,
                reason: reason,
              );
              _progress(failure: reason);
            }
            continue;
          }
          if (!_active(epoch)) return;
          final editions = await store.pendingChaptersAfter(c.id - 1, limit: 1);
          if (!_active(epoch)) return;
          if (editions.isNotEmpty && editions.first.id == c.id) {
            await _indexPending(editions.first, epoch);
          }
        }
      }
      if (_active(epoch)) {
        _failures.removeWhere((id, _) => obsolete.contains(id));
      }
    } on MissingPluginException {
      error = '当前平台的文字识别引擎不可用';
    } on PlatformException catch (e) {
      error = e.message ?? '文字识别引擎不可用';
    } catch (_) {
      error = '文字索引中断，可重试并从已完成的页面继续';
    } finally {
      if (_active(epoch)) {
        state = PageOcrIndexState(
          enabled: true,
          processed: state.processed,
          failed: _failures.values.fold(
            0,
            (sum, failure) => sum + failure.count,
          ),
          lastFailure: _failures.values.lastOrNull?.reason,
          error: error,
        );
        if (_catalogDirty && error == null) _onCatalogChange();
      }
    }
  }

  Future<void> _indexPending(OcrChapter c, int epoch) async {
    final signature = (c.path, c.revision);
    if (_failures[c.id]?.signature == signature) return;
    _failures.remove(c.id);
    final before = state.failed;
    try {
      await _scanChapter(c, epoch);
    } finally {
      if (_active(epoch) && state.failed > before) {
        _failures[c.id] = (
          signature: signature,
          count: state.failed - before,
          reason: state.lastFailure!,
        );
      }
    }
  }

  @override
  void dispose() {
    ++_epoch;
    _debounce?.cancel();
    unawaited(_catalog?.cancel());
    super.dispose();
  }

  Future<void> _scanChapter(OcrChapter c, int epoch) async {
    if (!await store.isCurrent(c) || !_active(epoch)) return;
    var unpublishedPages = 0;
    ComicSource? source;
    try {
      late List<PageEntry> pages;
      try {
        invalidate(c.path);
        source = reader.sourceFor(c.path);
        pages = await source.getPages(c.path);
      } catch (_) {
        if (_active(epoch)) {
          _progress(failure: '无法读取章节页目录，请检查漫画来源和访问权限');
        }
        return;
      }
      if (!_active(epoch)) return;
      if (pages.isEmpty) {
        _progress(failure: '章节中没有可读取的漫画页');
        return;
      }
      if (!await store.beginChapter(c, pages.length)) return;
      const batchSize = 128;
      for (
        var start = 0;
        start < pages.length && _active(epoch);
        start += batchSize
      ) {
        final completed = await store.completedInRange(
          c.id,
          start,
          start + batchSize,
        );
        for (var i = start; i < start + batchSize && i < pages.length; i++) {
          if (!_active(epoch)) return;
          if (completed.contains(i)) continue;
          String? text;
          try {
            final currentSource = source;
            text = await _withRecognizer(
              () => _recognizePage(
                c,
                currentSource,
                i,
                pages[i],
                () => _active(epoch),
                onlyPending: true,
              ),
            );
          } on MissingPluginException {
            rethrow;
          } on PlatformException catch (e) {
            if (e.code == 'OCR_UNAVAILABLE') rethrow;
            if (_active(epoch)) {
              _progress(failure: '第 ${i + 1} 页 · ${e.message ?? '引擎未能识别该图片'}');
              await _checkEngineFailure(e, epoch);
            }
            continue;
          } catch (_) {
            if (_active(epoch)) {
              _progress(failure: '第 ${i + 1} 页 · 无法处理本页图片');
            }
            continue;
          }
          if (!_active(epoch)) return;
          if (text == null) {
            if (!await store.isCurrent(c)) return;
            continue;
          }
          _consecutiveEngineFailures = 0;
          final saved = await store.savePage(
            c,
            i,
            text,
            canWrite: () => _active(epoch),
          );
          if (!saved) return;
          unpublishedPages++;
          if (!_active(epoch)) return;
          _progress(done: 1);
          if (unpublishedPages == 32) {
            unpublishedPages = 0;
            onLocalWrite?.call();
          }
        }
      }
    } finally {
      if (mounted && unpublishedPages > 0) onLocalWrite?.call();
      await source?.dispose();
    }
  }
}

final pageOcrRefreshPageProvider =
    Provider<Future<void> Function(({int comicId, int chapterId, int page}))>(
      (ref) => ref.watch(pageOcrIndexProvider.notifier).refreshPage,
    );
