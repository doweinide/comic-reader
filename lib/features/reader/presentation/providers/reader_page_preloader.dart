import 'dart:async';
import 'dart:collection';
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../reader_debug_log.dart';
import 'reader_page_providers.dart';
import 'reader_page_window.dart';
import 'reader_session.dart';

typedef _PageKey = (String, int);
typedef _Request = ({_PageKey key, bool bytes, bool crop});

/// 可见页直接读取。后台只把最近的两项交给缓存，快速跳页时替换剩余计划，
/// 避免旧窗口的远端页在底层文件队列中挡住新目标。位图仍由视图按实际尺寸解码。
class ReaderPagePreloader {
  ReaderPagePreloader(this._ref, this._onSize);

  final Ref _ref;
  final void Function(_PageKey, Size) _onSize;
  final _pending = Queue<_Request>();
  final _measured = <_PageKey>{};
  int _active = 0;
  int _session = 0;
  _PageKey? _visible;
  int _plan = 0;
  Completer<void>? _idle;
  bool _coverOpening = false;

  // 只暂停后台队列。可见页仍由 visible 和实际布局直接请求。
  void setCoverOpening(bool opening) {
    if (_coverOpening == opening) return;
    _coverOpening = opening;
    if (!opening) _pump();
  }

  void reset() {
    _session++;
    _visible = null;
    _measured.clear();
    _cancelPending();
  }

  void _cancelPending() {
    _plan++;
    _pending.clear();
    _idle?.complete();
    _idle = null;
  }

  void forget(String path, int page) => _measured.remove((path, page));

  Future<void> visible(ReaderSession state, int page) async {
    final chapter = state.currentChapter;
    if (chapter == null || page < 0 || page >= state.pages.length) return;
    final key = (chapter.path, page);
    _visible = key;
    final session = _session;
    // 并排的另一页同样可见，横图判断不能被上一屏尚未完成的预读阻塞。
    if (state.usesDoublePage) {
      for (final other in state.visiblePageIndices) {
        if (other != page) unawaited(_measure((chapter.path, other)));
      }
    }
    await _measure(key);
    if (session == _session && key == _visible && state.config.autoCrop) {
      await _crop(key);
    }
  }

  Future<void> around(
    ReaderSession state, {
    required int direction,
    required int window,
  }) {
    final chapter = state.currentChapter;
    if (chapter == null || state.pages.isEmpty) return Future.value();
    final center = state.displayPageIndex.clamp(0, state.pages.length - 1);
    final continuous = state.config.isVerticalScroll;
    final pages = state.preloadPages.isNotEmpty
        ? state.preloadPages
        : ReaderPageWindow.preloadPlan(
            center: center,
            pageCount: state.pages.length,
            baseWindow: window,
            isVerticalScroll: continuous,
            direction: direction,
          );
    _cancelPending();
    for (final (rank, page) in pages.indexed) {
      _pending.add((
        key: (chapter.path, page),
        bytes: rank < 4,
        crop: state.config.autoCrop,
      ));
    }
    // 连续阅读额外准备窗口外两行，避免向上回看时行高突变。
    if (continuous) {
      for (final page in ReaderPageWindow.scrollAhead(
        center: center,
        pageCount: state.pages.length,
        backward: direction < 0,
        ahead: ReaderPageWindow.continuousRadius + 2,
        behind: ReaderPageWindow.continuousRadius + 2,
      )) {
        if (!pages.contains(page)) _queueSize((chapter.path, page));
      }
    }
    return _start();
  }

  Future<void> scroll(
    ReaderSession state,
    int center, {
    required bool backward,
    required int ahead,
    int behind = 0,
  }) {
    final chapter = state.currentChapter;
    if (chapter == null || !state.config.isVerticalScroll) {
      return Future.value();
    }
    _cancelPending();
    for (final page in ReaderPageWindow.scrollAhead(
      center: center,
      pageCount: state.pages.length,
      backward: backward,
      ahead: ahead,
      behind: behind,
    )) {
      _queueSize((chapter.path, page));
    }
    return _start();
  }

  void _queueSize(_PageKey key) {
    if (!_measured.contains(key)) {
      _pending.add((key: key, bytes: false, crop: false));
    }
  }

  Future<void> _start() {
    if (_pending.isEmpty) return Future.value();
    final idle = _idle = Completer<void>();
    _pump();
    return idle.future;
  }

  void _pump() {
    if (_coverOpening) return;
    while (_active < 2 && _pending.isNotEmpty) {
      _active++;
      unawaited(_run(_pending.removeFirst(), _plan));
    }
    if (_active == 0) {
      _idle?.complete();
      _idle = null;
    }
  }

  Future<void> _run(_Request request, int plan) async {
    try {
      if (request.bytes) await _ref.read(pageBytesProvider(request.key).future);
      if (plan != _plan) return;
      await _measure(request.key);
      if (plan == _plan && request.crop) await _crop(request.key);
    } catch (_) {
      // 缓存预读失败仍允许后续页面继续，显示时走正常错误与重试流程。
    } finally {
      _active--;
      _pump();
    }
  }

  Future<void> _measure(_PageKey key) async {
    if (_measured.contains(key)) return;
    final session = _session;
    final sw = Stopwatch()..start();
    try {
      final size = await _ref.read(pageDimensionsProvider(key).future);
      if (session != _session || !_measured.add(key)) return;
      _onSize(key, size);
      if (sw.elapsedMilliseconds >= 80) {
        readerDebugLog('第 ${key.$2 + 1} 页尺寸预热偏慢：${sw.elapsedMilliseconds}ms');
      }
    } catch (_) {
      readerDebugLog('第 ${key.$2 + 1} 页尺寸预热失败');
    }
  }

  Future<void> _crop(_PageKey key) async {
    try {
      await _ref.read(autoCropRectProvider(key).future);
    } catch (_) {
      readerDebugLog('第 ${key.$2 + 1} 页裁边预热失败');
    }
  }
}
