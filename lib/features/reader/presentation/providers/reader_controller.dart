import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../../platform/security_scoped_access.dart';
import '../../../../core/error/exceptions.dart' show AppException;
import '../../../../core/utils/logger.dart';
import '../../../library/domain/entities/chapter.dart';
import '../../../library/domain/entities/reading_progress.dart';
import '../../../library/domain/entities/bookmark.dart';
import '../../../library/presentation/providers/library_providers.dart';
import '../../../library/presentation/providers/bookmark_palette_cache_provider.dart';
import '../../data/services/reader_page_cache.dart';
import '../../domain/entities/reader_config.dart';
import '../../domain/entities/reader_gesture.dart';
import '../../domain/entities/reader_spread_layout.dart';
import '../reader_scroll_physics.dart';
import '../reader_viewport_position.dart';
import 'reader_cache_providers.dart';
import 'reader_chapter_loader.dart';
import 'reader_page_preloader.dart';
import 'reader_page_providers.dart';
import 'reader_page_window.dart';
import 'reader_progress_tracker.dart';
import 'reader_session.dart';

export 'reader_page_providers.dart';
export 'reader_session.dart';

/// 屏幕常亮开关（测试环境无插件通道，静默降级）
Future<void> _setWakelock(bool enabled) async {
  try {
    await WakelockPlus.toggle(enable: enabled);
  } catch (_) {
    // 非插件环境（单元测试）忽略
  }
}

final pageRenderHintProvider = Provider.autoDispose
    .family<ReaderPageRenderHint, (String chapterPath, int pageIndex)>((
      ref,
      key,
    ) {
      // 用 select 只订阅与本页 hint 相关的字段：连续滚动时
      // pageIndex / 渲染窗口每次滑动都会改 session，若整棵 watch
      // session，视口内所有 _PageImage 会一齐重建，滚动隔几页卡一下。
      final page = key.$2;
      final inRender = ref.watch(
        readerControllerProvider.select((s) => s.isInRenderWindow(page)),
      );
      final inPreload = ref.watch(
        readerControllerProvider.select((s) => s.preloadPages.contains(page)),
      );
      final isPrimary = ref.watch(
        readerControllerProvider.select(
          (s) =>
              s.currentChapter?.path == key.$1 &&
              s.visiblePageIndices.contains(page),
        ),
      );
      return ReaderPageRenderHint(
        // 清晰度不能随页面焦点降级：在滚动/翻页时相邻页已经可见，
        // 以 preview 尺寸解码会使它们明显变糊。性能预算由渲染/预加载窗口
        // 控制，而不是通过降低实际显示页面的像素密度来换取。
        quality: PageDecodeQuality.normal,
        isPrimary: isPrimary,
        inRenderWindow: inRender,
        inPreloadWindow: inPreload,
      );
    });

/// 配置持久化层级
enum ConfigScope { global, comic }

/// 阅读控制器
///
/// - 进度：翻页节流保存（1s）+ 退出立即保存 + 跨章自动记录
/// - 配置：全局默认 + 漫画级覆盖
/// - 预加载：按模式和翻页方向预热邻页字节、尺寸与裁边
class ReaderController extends AutoDisposeNotifier<ReaderSession> {
  StreamSubscription<Set<(int, int)>>? _favoritePagesSubscription;
  final _favoritePendingWrites = <int, int>{};
  int _favoriteMutationRevision = 0;
  int _favoriteRefreshRevision = 0;
  StreamSubscription<List<Chapter>>? _chapterCatalogSubscription;
  StreamSubscription<({ReaderConfig config, bool hasComicOverride})>?
  _configSubscription;
  StreamSubscription<Set<String>>? _pairingSubscription;
  int _pendingConfigWrites = 0;
  int _configMutationRevision = 0;
  late final _progress = ReaderProgressTracker(() => state, (progress) async {
    await ref.read(readingProgressRepositoryProvider).saveProgress(progress);
  });
  Timer? _previewTimer;
  Timer? _previewWarmUpTimer;
  int? _pendingPreviewPage;
  int _lifecycleToken = 0;
  late final _preloader = ReaderPagePreloader(ref, _recordPageDimensions);
  int _chapterGeneration = 0;
  int _navigationRequest = 0;
  int _lastNavigationDirection = 1;
  ProviderSubscription<AsyncValue<String?>>? _sourceRevisionSubscription;
  int _sourceRevisionEpoch = 0;
  ReaderPageCache? _activePageCache;
  bool _controllerDisposed = false;

  void stageViewportPosition(
    ReaderViewportPosition position, {
    required int chapterId,
  }) => _progress.stage(position, chapterId: chapterId);

  ReaderViewportPosition? get currentViewportPosition => _progress.viewport;

  /// 防抖后的同页/跨页位置回写，不触发跳转或预加载。
  void syncViewportPosition(
    ReaderViewportPosition position, {
    required int chapterId,
  }) {
    if (state.isPreviewing || state.currentChapter?.id != chapterId) return;
    final pageChanged = state.pageIndex != position.pageIndex;
    stageViewportPosition(position, chapterId: chapterId);
    syncViewportPage(position.pageIndex);
    _pageChangeFromViewport = true;
    if (state.pageFraction == position.pageFraction &&
        state.viewportFraction == position.viewportFraction) {
      if (pageChanged) _progress.schedule();
      return;
    }
    state = state.copyWith(
      pageFraction: position.pageFraction,
      viewportFraction: position.viewportFraction,
    );
    _progress.schedule();
  }

  /// 最近一次页码变更是否来自视口滚动（滚动回写）。
  ///
  /// 滚动回写只更新位置、绝不触发程序跳转（视口本就在正确位置）；
  /// 程序翻页（左右点击 / 进度条 / 章节切换）则必须立即跳转目标行，
  /// 且要取消在途的滚动回写，避免迟到的 flush 覆盖程序翻页。
  bool _pageChangeFromViewport = false;

  /// 下一次程序滚动是否带动画（左右点击 / 快捷键翻页）。
  /// 单页与连续滚动均生效；进度条 / 换章 / 恢复进度仍瞬时跳转。
  bool _animateNextProgrammaticScroll = false;

  /// 供 [ContinuousScrollState] 判断页码变更来源
  bool get pageChangeFromViewport => _pageChangeFromViewport;

  /// 读取并清空「下一次程序滚动带动画」标记。
  bool consumeAnimateProgrammaticScroll() {
    final value = _animateNextProgrammaticScroll;
    _animateNextProgrammaticScroll = false;
    return value;
  }

  @override
  ReaderSession build() {
    _controllerDisposed = false;
    ref.onDispose(() {
      _controllerDisposed = true;
      _lifecycleToken++;
      _chapterGeneration++;
      _preloader.reset();
      _progress.reset();
      _previewTimer?.cancel();
      _previewWarmUpTimer?.cancel();
      _sourceRevisionSubscription?.close();
      _activePageCache?.releaseSession();
      unawaited(_favoritePagesSubscription?.cancel());
      unawaited(_chapterCatalogSubscription?.cancel());
      _stopWatchingConfig();
      _setWakelock(false);
      ref.invalidate(pageBytesProvider);
      ref.invalidate(pageDimensionsProvider);
      ref.invalidate(autoCropRectProvider);
      ref.invalidate(readerSourceRevisionProvider);
    });
    return const ReaderSession();
  }

  // ---------------- 打开 / 恢复 ----------------

  /// 打开漫画并恢复到上次进度（无进度则从第一章开始）
  Future<void> open(
    int comicId, {
    int? initialChapterId,
    int? initialPage,
    Bookmark? initialBookmark,
  }) async {
    _retryLoad = null;
    final token = ++_lifecycleToken;
    _preloader.reset();
    unawaited(_favoritePagesSubscription?.cancel());
    _favoritePagesSubscription = null;
    unawaited(_chapterCatalogSubscription?.cancel());
    _chapterCatalogSubscription = null;
    _stopWatchingConfig();
    _sourceRevisionSubscription?.close();
    _sourceRevisionSubscription = null;
    _activePageCache = ref.read(readerPageCacheProvider);
    _activePageCache!.releaseSession();
    _progress.reset();
    _pageChangeFromViewport = false;
    // 全量重置会话：provider 是全局单例，上一本书的 pages /
    // chapterIndex / spreads 若不清除，loading 期间 UI 会渲染旧数据；
    // 跨书打开时残留的 chapterIndex 还会让 currentChapter 越界为
    // null（纯黑屏零尺寸盒子，鼠标 hit test 断言连发）。
    state = const ReaderSession(loading: true);
    await _setWakelock(true);
    if (_shouldAbort(token)) return;

    final configStore = ref.read(readerConfigLocalProvider);
    final saved = await configStore.loadSnapshot(comicId: comicId);
    if (_shouldAbort(token)) return;

    final comicRepo = ref.read(comicRepositoryProvider);
    final chapterRepo = ref.read(chapterRepositoryProvider);

    final comicResult = await comicRepo.getComic(comicId);
    final comic = comicResult.dataOrNull;
    if (_shouldAbort(token)) return;
    if (comic == null) {
      state = state.copyWith(loading: false, error: '漫画不存在（可能已被移除）');
      return;
    }

    final chaptersResult = await chapterRepo.getChapters(comicId);
    final chapters = chaptersResult.dataOrNull ?? const <Chapter>[];
    if (_shouldAbort(token)) return;
    if (chapters.isEmpty) {
      state = state.copyWith(
        comic: comic,
        chapters: chapters,
        loading: false,
        error: '没有可读的章节',
      );
      return;
    }

    // 恢复进度；外部指定章节/页码（详情页喜欢页缩略图跳转）时优先
    var chapterIndex = 0;
    var pageIndex = 0;
    var pagePart = ReadingPagePart.full;
    double? pageFraction;
    var viewportFraction = 0.0;
    final requestedBookmark = initialBookmark?.comicId == comicId
        ? initialBookmark
        : null;
    final requestedChapterId = requestedBookmark != null
        ? requestedBookmark.chapterId
        : initialChapterId;
    if (requestedChapterId != null) {
      final requestedIndex = chapters.indexWhere(
        (c) => c.id == requestedChapterId,
      );
      if (requestedIndex >= 0) {
        chapterIndex = requestedIndex;
        pageIndex = requestedBookmark?.page ?? initialPage ?? 0;
        pagePart = requestedBookmark?.pagePart ?? ReadingPagePart.full;
        pageFraction = ReadingProgress.normalizeFraction(
          requestedBookmark?.pageFraction,
        );
        viewportFraction = pageFraction == null
            ? 0
            : ReadingProgress.normalizeFraction(
                    requestedBookmark?.viewportFraction,
                  ) ??
                  0;
      }
    } else {
      final progress =
          (await ref
                  .read(readingProgressRepositoryProvider)
                  .getProgress(comicId))
              .dataOrNull;
      if (_shouldAbort(token)) return;
      if (progress != null) {
        final savedIndex = chapters.indexWhere(
          (c) => c.id == progress.chapterId,
        );
        if (savedIndex >= 0) {
          chapterIndex = savedIndex;
          pageIndex = progress.page;
          pagePart = progress.pagePart;
          pageFraction = ReadingProgress.normalizeFraction(
            progress.pageFraction,
          );
          viewportFraction =
              ReadingProgress.normalizeFraction(progress.viewportFraction) ?? 0;
        }
      }
    }

    // 喜欢页（以书为单位）：DB 存 (chapterId, page)，转为 UI 用的
    // (chapterPath, page) 键
    final favoriteKeys =
        (await ref.read(comicRepositoryProvider).getFavoritePages(comicId))
            .dataOrNull ??
        <(int, int)>{};
    if (_shouldAbort(token)) return;
    final favoritePages = _favoritePageKeys(chapters, favoriteKeys);

    state = state.copyWith(
      comic: comic,
      chapters: chapters,
      config: saved.config,
      hasComicConfig: saved.hasComicOverride,
      favoritePages: favoritePages,
      clearPreview: true,
    );
    _favoritePagesSubscription = comicRepo.watchFavoritePages(comicId).listen((
      _,
    ) {
      unawaited(_refreshFavoritePages(comicId, token));
    });
    _chapterCatalogSubscription = chapterRepo.watchChapters(comicId).listen((
      updated,
    ) {
      if (_shouldAbort(token) || state.comic?.id != comicId) return;
      final current = state.currentChapter;
      if (current == null) return;
      final nextIndex = updated.indexWhere(
        (chapter) => chapter.id == current.id,
      );
      if (nextIndex < 0) return;
      final next = updated[nextIndex];
      final byId = {for (final chapter in updated) chapter.id: chapter};
      final replacements = <String, String>{
        for (final old in state.chapters)
          if (byId[old.id] case final fresh? when old.path != fresh.path)
            old.path: fresh.path,
      };
      final changedPath = current.path != next.path;
      if (changedPath) _sourceRevisionEpoch++;
      state = state.copyWith(
        chapters: updated,
        chapterIndex: nextIndex,
        favoritePages: {
          for (final key in state.favoritePages)
            (replacements[key.$1] ?? key.$1, key.$2),
        },
      );
      if (!changedPath) return;
      _watchChapterRevision(next);
      if (!state.loading) _scheduleChapterReload(next);
    });
    await _loadChapter(
      chapterIndex,
      initialPage: pageIndex,
      pagePart: pagePart,
      pageFraction: pageFraction,
      viewportFraction: viewportFraction,
      bookmark: requestedChapterId == chapters[chapterIndex].id
          ? requestedBookmark
          : null,
      token: token,
    );
    if (_shouldAbort(token)) return;
    _configSubscription = configStore
        .watch(comicId: comicId)
        .listen(
          (saved) {
            if (_shouldAbort(token) || _pendingConfigWrites > 0) return;
            _applyConfig(saved.config, hasComicConfig: saved.hasComicOverride);
          },
          onError: (Object error, StackTrace stack) {
            AppLogger.w('监听阅读偏好失败', error, stack);
          },
        );
  }

  // ---------------- 章节加载 ----------------

  Future<void> Function()? _retryLoad;

  Future<void> retryOpen(int comicId) => _retryLoad?.call() ?? open(comicId);

  ReaderChapterLoader get _chapterLoader =>
      ReaderChapterLoader(ref, () => state);

  Future<void> _loadChapter(
    int index, {
    int initialPage = 0,
    ReadingPagePart pagePart = ReadingPagePart.full,
    double? pageFraction,
    double viewportFraction = 0,
    Bookmark? bookmark,
    bool fromEnd = false,
    int? token,
  }) async {
    final activeToken = token ?? _lifecycleToken;
    _retryLoad = null;
    final chapterGeneration = ++_chapterGeneration;
    bool superseded() =>
        _shouldAbort(activeToken) || chapterGeneration != _chapterGeneration;
    unawaited(_pairingSubscription?.cancel());
    _pairingSubscription = null;
    _preloader.reset();
    _progress.reset();
    _pageChangeFromViewport = false;
    _previewTimer?.cancel();
    _previewTimer = null;
    _pendingPreviewPage = null;
    _previewWarmUpTimer?.cancel();
    _previewWarmUpTimer = null;
    final chapter = state.chapters[index];
    final startingGeometry = ReaderChapterLoader.geometryOf(state.config);
    _watchChapterRevision(chapter);
    final sourceRevisionEpoch = _sourceRevisionEpoch;
    Future<void> reloadForRevision() {
      final nextIndex = state.chapters.indexWhere(
        (candidate) => candidate.id == chapter.id,
      );
      if (nextIndex < 0) return Future<void>.value();
      return _loadChapter(
        nextIndex,
        initialPage: initialPage,
        pagePart: pagePart,
        pageFraction: pageFraction,
        viewportFraction: viewportFraction,
        bookmark: bookmark,
        fromEnd: fromEnd,
        token: activeToken,
      );
    }

    if (ref.exists(readerPageCacheProvider)) {
      ref.read(readerPageCacheProvider).releaseSession();
    }
    ref.invalidate(readerPageCacheKeyProvider);
    // 换章：丢弃上一章 keepAlive 的页面字节与尺寸预热标记
    ref.invalidate(pageBytesProvider);
    state = state.copyWith(
      loading: true,
      clearError: true,
      chapterIndex: index,
      pages: const [],
      spreads: const [],
      spreadIndexByPage: const [],
      spreadParts: const [],
      widePages: const {},
      pairingStartPages: const {},
      pairingCorrectionCount: 0,
      pageIndex: -1,
      pagePart: ReadingPagePart.full,
      clearPageFraction: true,
      clearBookmarkRegion: true,
      viewportFraction: 0,
      positionRevision: state.positionRevision + 1,
      clearPreview: true,
    );

    try {
      final loader = _chapterLoader;
      final content = await loader.prepare(
        chapter,
        isCurrent: () =>
            !superseded() && sourceRevisionEpoch == _sourceRevisionEpoch,
        initialPage: initialPage,
        fromEnd: fromEnd,
        bookmark: bookmark,
        pageFraction: pageFraction,
      );
      if (superseded()) return;
      if (sourceRevisionEpoch != _sourceRevisionEpoch) {
        await reloadForRevision();
        return;
      }
      if (content == null) return;
      state = loader.layout(
        content,
        startingGeometry: startingGeometry,
        direction: _lastNavigationDirection,
        fromEnd: fromEnd,
        pagePart: pagePart,
        pageFraction: pageFraction,
        viewportFraction: viewportFraction,
      );
      final safePage = content.safePage;
      _pairingSubscription = ref
          .read(readerConfigLocalProvider)
          .watchPairingStarts(chapter.comicId, chapter.id)
          .listen(
            (keys) {
              if (_shouldAbort(activeToken) ||
                  _chapterGeneration != chapterGeneration) {
                return;
              }
              _applyPairingStarts(keys);
            },
            onError: (Object error, StackTrace stack) {
              AppLogger.w('监听双页配对失败', error, stack);
            },
          );
      unawaited(_preloader.visible(state, safePage));
      _progress.schedule();
      unawaited(preloadAround());
    } catch (e, s) {
      if (superseded()) return;
      if (sourceRevisionEpoch != _sourceRevisionEpoch) {
        await reloadForRevision();
        return;
      }
      // A retry must keep an explicit chapter, bookmark or resume anchor.
      _retryLoad = reloadForRevision;
      if (e is AppException) {
        state = state.copyWith(
          loading: false,
          error: e.toFailure().displayMessage,
        );
        return;
      }
      if (e is UnsupportedError) {
        state = state.copyWith(loading: false, error: e.message);
        return;
      }
      AppLogger.e('加载章节失败', e, s);
      // macOS 沙盒授权丢失 → 引导重新授权
      if (SecurityScopedAccess.isPermissionError(e)) {
        state = state.copyWith(
          loading: false,
          error:
              '没有该目录的访问权限（macOS 沙盒限制）。\n'
              '请到「文件」页对该目录执行「重新授权」后重试。',
        );
        return;
      }
      state = state.copyWith(loading: false, error: '加载章节失败：$e');
    }
  }

  Future<void> jumpToChapter(int index) async {
    if (index < 0 || index >= state.chapters.length) return;
    await _loadChapter(index);
  }

  void _watchChapterRevision(Chapter chapter) {
    _sourceRevisionSubscription?.close();
    _sourceRevisionSubscription = ref.listen(
      readerSourceRevisionProvider(chapter.path),
      (previous, next) {
        if (previous?.hasValue != true ||
            !next.hasValue ||
            previous?.valueOrNull == next.valueOrNull) {
          return;
        }
        _sourceRevisionEpoch++;
        _scheduleChapterReload(chapter);
      },
    );
  }

  // 扫描可能同时改变目录顺序和文件版本。等布局采样结束再按当前索引重载。
  void _scheduleChapterReload(Chapter chapter) {
    final token = _lifecycleToken;
    final generation = _chapterGeneration;
    scheduleMicrotask(() {
      if (_shouldAbort(token) ||
          generation != _chapterGeneration ||
          state.loading ||
          state.currentChapter?.id != chapter.id ||
          state.currentChapter?.path != chapter.path) {
        return;
      }
      final position = currentViewportPosition;
      unawaited(
        _loadChapter(
          state.chapterIndex,
          initialPage: position?.pageIndex ?? state.pageIndex,
          pagePart: state.pagePart,
          pageFraction: position?.pageFraction,
          viewportFraction: position?.viewportFraction ?? 0,
        ),
      );
    });
  }

  /// 总览的显式跳转；浏览缩略图不会调用此方法或改写阅读进度。
  Future<void> navigateToPage({required int chapterId, required int page}) =>
      _navigateToPage(chapterId: chapterId, page: page);

  Future<void> _navigateToPage({
    required int chapterId,
    required int page,
    Bookmark? bookmark,
  }) async {
    final comic = state.comic;
    final current = state.currentChapter;
    final index = state.chapters.indexWhere((c) => c.id == chapterId);
    if (comic == null || current == null || index < 0 || page < 0) return;
    if (state.loading || state.pageIndex < 0) return;
    if (chapterId == current.id && page >= state.pages.length) return;
    final request = ++_navigationRequest;
    final viewport = currentViewportPosition;
    state = state.copyWith(
      navigationOrigin:
          state.navigationOrigin ??
          ReadingProgress(
            comicId: comic.id,
            chapterId: current.id,
            page: viewport?.pageIndex ?? state.pageIndex,
            pagePart: state.pagePart,
            pageFraction: viewport?.pageFraction,
            viewportFraction: viewport?.viewportFraction ?? 0,
          ),
    );
    final part = bookmark?.pagePart ?? ReadingPagePart.full;
    final fraction = ReadingProgress.normalizeFraction(bookmark?.pageFraction);
    final viewportFraction =
        ReadingProgress.normalizeFraction(bookmark?.viewportFraction) ?? 0;
    if (chapterId != current.id) {
      await _loadChapter(
        index,
        initialPage: page,
        pagePart: part,
        pageFraction: fraction,
        viewportFraction: viewportFraction,
        bookmark: bookmark,
      );
      return;
    }
    if (bookmark == null) {
      setPage(page);
      return;
    }

    final token = _lifecycleToken;
    final generation = _chapterGeneration;
    final revision = state.positionRevision;
    bool isCurrent() =>
        !_shouldAbort(token) &&
        generation == _chapterGeneration &&
        revision == state.positionRevision &&
        request == _navigationRequest;
    final position = await _chapterLoader.resolveBookmark(
      bookmark,
      current,
      state.pages.length,
      isCurrent: isCurrent,
    );
    if (!isCurrent()) return;
    final targetFraction = position == null
        ? (state.config.isVerticalScroll ? fraction : null)
        : await _chapterLoader.bookmarkFractionFor(current, position);
    if (!isCurrent()) return;
    _setPage(
      position?.page ?? page,
      pagePart: _chapterLoader.bookmarkPagePart(position, fallback: part),
      pageFraction: targetFraction,
      viewportFraction: position == null && targetFraction != null
          ? viewportFraction
          : 0,
      bookmarkRegion: position?.region,
    );
  }

  /// 恢复跳转前的物理页、半区和长图内锚点，换书后不会保留该入口。
  Future<void> returnToNavigationOrigin() async {
    final origin = state.navigationOrigin;
    if (origin == null || origin.comicId != state.comic?.id || state.loading) {
      return;
    }
    final index = state.chapters.indexWhere((c) => c.id == origin.chapterId);
    if (index < 0) return;
    if (state.currentChapter?.id == origin.chapterId) {
      if (origin.page >= state.pages.length) return;
      _setPage(
        origin.page,
        pagePart: origin.pagePart,
        pageFraction: state.config.isVerticalScroll
            ? origin.pageFraction
            : null,
        viewportFraction: state.config.isVerticalScroll
            ? origin.viewportFraction
            : 0,
      );
      state = state.copyWith(clearNavigationOrigin: true);
    } else {
      await _loadChapter(
        index,
        initialPage: origin.page,
        pagePart: origin.pagePart,
        pageFraction: state.config.isVerticalScroll
            ? origin.pageFraction
            : null,
        viewportFraction: state.config.isVerticalScroll
            ? origin.viewportFraction
            : 0,
      );
      if (identical(state.navigationOrigin, origin) &&
          state.currentChapter?.id == origin.chapterId &&
          !state.loading &&
          state.error == null) {
        state = state.copyWith(clearNavigationOrigin: true);
      }
    }
  }

  /// 书签和总览共用返回点，优先显示最终保存的封面选区。
  Future<void> navigateToBookmark(Bookmark bookmark) async {
    if (state.comic?.id != bookmark.comicId) return;
    await _navigateToPage(
      chapterId: bookmark.chapterId,
      page: bookmark.page,
      bookmark: bookmark,
    );
  }

  Future<void> nextChapter() => jumpToChapter(state.chapterIndex + 1);

  Future<void> previousChapter() => jumpToChapter(state.chapterIndex - 1);

  // ---------------- 翻页 ----------------

  /// 下一页（末页自动进入下一章）
  Future<void> nextPage() async {
    if (state.hasNextPage) {
      final next = state.currentSpreadIndex + 1;
      if (next < state.spreads.length) {
        setPagePart(
          state.spreads[next].first,
          state.partForSpread(next),
          animateScroll: true,
        );
      } else {
        setPage(state.visiblePageIndices.last + 1, animateScroll: true);
      }
    } else if (state.hasNextChapter) {
      await nextChapter();
    }
  }

  /// 上一页（首页自动回到上一章末页）
  Future<void> previousPage() async {
    if (state.hasPreviousPage) {
      final previous = state.currentSpreadIndex - 1;
      setPagePart(
        previous >= 0 && previous < state.spreads.length
            ? state.spreads[previous].first
            : state.displayPageIndex - 1,
        state.partForSpread(previous),
        animateScroll: true,
      );
    } else if (state.hasPreviousChapter) {
      await _jumpToPreviousChapterLastSpread();
    }
  }

  Future<void> _jumpToPreviousChapterLastSpread() async {
    _lastNavigationDirection = -1;
    await _loadChapter(state.chapterIndex - 1, fromEnd: true);
  }

  void _rebuildSpreads() {
    final layout = ReaderSpreadLayout.build(
      pageCount: state.pages.length,
      doublePage: state.usesDoublePage,
      coverAlone: state.config.coverAlone,
      widePages: state.widePages,
      pairingStarts: state.pairingStartPages,
      splitWidePages: state.usesSplitPages,
      direction: state.config.direction,
    );
    state = state.copyWith(
      spreads: layout.spreads,
      spreadIndexByPage: layout.spreadIndexByPage,
      spreadParts: layout.spreadParts,
    );
  }

  /// 由实际阅读区域决定自动版式，调整布局不提交或改写物理进度。
  void setWideViewport(bool wide) {
    if (wide == state.wideViewport) return;
    state = state.copyWith(
      wideViewport: wide,
      pagePart: _anchorPart(state.pageIndex, state.pagePart),
      previewPagePart: state.isPreviewing
          ? _anchorPart(state.displayPageIndex, state.previewPagePart)
          : state.previewPagePart,
    );
    if (state.config.mode == ReaderMode.adaptive) _rebuildSpreads();
  }

  ReadingPagePart _anchorPart(int page, ReadingPagePart requested) =>
      requested != ReadingPagePart.full
      ? requested
      : state.partForSpread(state.spreadIndexForPage(page, requested));

  Chapter _pairingChapter(int comicId, int chapterId) {
    final chapter = state.currentChapter;
    if (state.loading ||
        state.isPreviewing ||
        chapter == null ||
        chapter.id != chapterId ||
        chapter.comicId != comicId ||
        (state.comic != null && state.comic!.id != comicId)) {
      throw StateError('当前章节已变化，请重新打开配对菜单');
    }
    return chapter;
  }

  /// 保存命中页面的来源标识；不改全局设置、页码或正在进行的新预览。
  Future<void> setPairingStartAt({
    required int comicId,
    required int chapterId,
    required String sourceKey,
    required bool enabled,
  }) async {
    _pairingChapter(comicId, chapterId);
    final matches = <int>[
      for (var page = 0; page < state.pages.length; page++)
        if (state.pages[page].sourceKey == sourceKey) page,
    ];
    if (sourceKey.isEmpty || matches.length != 1) {
      throw StateError('页面标识缺失或重复，无法保存配对校正');
    }
    final page = matches.single;
    if (enabled && (page == 0 || state.widePages.contains(page))) {
      throw StateError(page == 0 ? '第一页无需重新配对' : '横图保持独立显示');
    }
    final token = _lifecycleToken;
    final keys = await ref
        .read(readerConfigLocalProvider)
        .setPairingStart(comicId, chapterId, sourceKey, enabled);
    if (_shouldAbort(token) ||
        state.currentChapter?.id != chapterId ||
        state.loading) {
      return;
    }
    _applyPairingStarts(keys);
  }

  /// 重置当前章节的手动边界，不影响封面规则或其他章节。
  Future<void> resetChapterPairing({
    required int comicId,
    required int chapterId,
  }) async {
    _pairingChapter(comicId, chapterId);
    final token = _lifecycleToken;
    await ref
        .read(readerConfigLocalProvider)
        .resetPairingStarts(comicId, chapterId);
    if (_shouldAbort(token) ||
        state.currentChapter?.id != chapterId ||
        state.loading) {
      return;
    }
    _applyPairingStarts(const {});
  }

  void _applyPairingStarts(Set<String> keys) {
    final pages = ReaderChapterLoader.resolvePairingStarts(state.pages, keys);
    if (keys.length == state.pairingCorrectionCount &&
        pages.length == state.pairingStartPages.length &&
        pages.containsAll(state.pairingStartPages)) {
      return;
    }
    state = state.copyWith(
      pairingStartPages: pages,
      pairingCorrectionCount: keys.length,
    );
    _rebuildSpreads();
  }

  void _recordPageDimensions((String, int) key, ui.Size size) {
    if (state.currentChapter?.path != key.$1 ||
        key.$2 < 0 ||
        key.$2 >= state.pages.length ||
        size.width <= size.height ||
        state.widePages.contains(key.$2)) {
      return;
    }
    state = state.copyWith(
      widePages: Set.unmodifiable({...state.widePages, key.$2}),
    );
    if (state.usesDoublePage || state.usesSplitPages) _rebuildSpreads();
  }

  /// 页码变化（PageView / 滚动回调统一入口）
  ///
  /// [animateScroll] 仅连续滚动模式的左右点击/快捷键翻页使用；
  /// 进度条、换章、恢复进度保持瞬时跳转。
  void setPage(int pageIndex, {bool animateScroll = false}) =>
      _setPage(pageIndex, animateScroll: animateScroll);

  void _setPage(
    int pageIndex, {
    bool animateScroll = false,
    ReadingPagePart pagePart = ReadingPagePart.full,
    double? pageFraction,
    double viewportFraction = 0,
    ui.Rect? bookmarkRegion,
  }) {
    if (pageIndex < 0 || pageIndex >= state.pages.length) return;
    _previewTimer?.cancel();
    _previewTimer = null;
    _pendingPreviewPage = null;
    _previewWarmUpTimer?.cancel();
    _previewWarmUpTimer = null;
    _pageChangeFromViewport = false;
    _animateNextProgrammaticScroll = animateScroll;
    _progress.clearDraft();
    _lastNavigationDirection = pageIndex >= state.displayPageIndex ? 1 : -1;
    final windowState = ReaderPageWindow.build(
      center: pageIndex,
      pageCount: state.pages.length,
      config: state.config,
      direction: _lastNavigationDirection,
    );
    state = state.copyWith(
      pageIndex: pageIndex,
      pagePart: pagePart,
      pageFraction: pageFraction,
      clearPageFraction: pageFraction == null,
      viewportFraction: viewportFraction,
      bookmarkRegion: bookmarkRegion,
      clearBookmarkRegion: bookmarkRegion == null,
      zoomed: bookmarkRegion == null ? null : false,
      positionRevision: state.positionRevision + 1,
      renderWindowStart: windowState.renderStart,
      renderWindowEnd: windowState.renderEnd,
      preloadPages: windowState.preloadPages,
      clearPreview: true,
    );
    unawaited(_preloader.visible(state, pageIndex));
    _progress.schedule();
    unawaited(preloadAround());
  }

  /// 以物理页和具体半区定位，保留旧 setPage 的首屏语义和调用契约。
  void setPagePart(
    int pageIndex,
    ReadingPagePart part, {
    bool animateScroll = false,
  }) {
    _setPage(pageIndex, pagePart: part, animateScroll: animateScroll);
  }

  /// PageView 的帧回写；拖动预览仅改变预览部位，不能提交正式半页。
  void syncViewportFrame(int pageIndex, ReadingPagePart part) {
    if (pageIndex < 0 || pageIndex >= state.pages.length) return;
    final previewing = state.isPreviewing;
    syncViewportPage(pageIndex);
    state = previewing
        ? state.copyWith(previewPagePart: part)
        : state.copyWith(pagePart: part);
  }

  /// 仅用于拖动预览：更新当前页，但不触发保存。
  ///
  /// 拖动过程中快速经过的页面不读盘；但停顿超过 [_previewWarmUpDelay]
  /// 后会跟随预览页更新渲染窗口并预加载附近页面，避免拖住不放时
  /// 前后页一直停留在 loading 占位符（松手才加载）。
  void previewPage(int pageIndex) {
    if (pageIndex < 0 || pageIndex >= state.pages.length) return;
    if (state.previewPageIndex == pageIndex &&
        state.isPreviewing &&
        state.previewPagePart == ReadingPagePart.full) {
      return;
    }
    // 进度条拖动 = 程序翻页：必须跳转目标行，不能被上一次滚动回写
    // 的标记误判为「视口来源」而跳过跳转（进度条拖动失效的根因）。
    _pageChangeFromViewport = false;
    state = state.copyWith(
      previewPageIndex: pageIndex,
      previewPagePart: ReadingPagePart.full,
      positionRevision: state.positionRevision + 1,
    );
    // 预览草稿冻结在原书页位置，退出不能把预览当作真实进度。
    _progress.retainForPreview();
    _schedulePreviewWarmUp(pageIndex);
  }

  static const _previewWarmUpDelay = Duration(milliseconds: 160);

  /// 预览停顿预热：防抖触发，连续快速拖动时不会执行。
  void _schedulePreviewWarmUp(int pageIndex) {
    _previewWarmUpTimer?.cancel();
    _previewWarmUpTimer = Timer(_previewWarmUpDelay, () {
      _previewWarmUpTimer = null;
      if (!state.isPreviewing || state.previewPageIndex != pageIndex) return;
      final windowState = ReaderPageWindow.build(
        center: pageIndex,
        pageCount: state.pages.length,
        config: state.config,
        direction: _lastNavigationDirection,
      );
      state = state.copyWith(
        renderWindowStart: windowState.renderStart,
        renderWindowEnd: windowState.renderEnd,
        preloadPages: windowState.preloadPages,
      );
      unawaited(preloadAround());
    });
  }

  /// 拖动时节流预览，避免每个像素位移都触发一次阅读器重建。
  void previewPageThrottled(int pageIndex) {
    if (pageIndex < 0 || pageIndex >= state.pages.length) return;
    _pendingPreviewPage = pageIndex;
    if (_previewTimer != null) return;
    _previewTimer = Timer(const Duration(milliseconds: 32), () {
      final target = _pendingPreviewPage;
      _previewTimer = null;
      _pendingPreviewPage = null;
      if (target != null) {
        previewPage(target);
      }
    });
  }

  /// 拖动结束后提交当前预览页。
  void commitCurrentPage() {
    _previewTimer?.cancel();
    _previewTimer = null;
    final pendingPreview = _pendingPreviewPage;
    _pendingPreviewPage = null;
    if (pendingPreview != null) {
      previewPage(pendingPreview);
    }
    // 提交后由正式预热 / 预加载接管，取消可能在 previewPage 中
    // 重新调度的停顿预热。
    _previewWarmUpTimer?.cancel();
    _previewWarmUpTimer = null;
    final target = state.previewPageIndex ?? state.pageIndex;
    final targetPart = state.isPreviewing
        ? state.previewPagePart
        : state.pagePart;
    if (target < 0 || target >= state.pages.length) return;
    // 仅在真正提交预览页时按「预览页相对已提交页」更新方向；
    // 非预览的 idle 提交 target == pageIndex，此前恒判为 1（前进），
    // 会把回看后的窗口/预加载方向错误地偏向前进。
    if (state.isPreviewing) {
      _lastNavigationDirection = target >= state.pageIndex ? 1 : -1;
      _progress.clearDraft();
    }
    final windowState = ReaderPageWindow.build(
      center: target,
      pageCount: state.pages.length,
      config: state.config,
      direction: _lastNavigationDirection,
    );
    // 滚动回写后的 idle 提交通常与 _syncViewportPosition 已写入的
    // 状态完全一致；再 copyWith 一次会通知所有订阅者整树重建，
    // 表现为连续滚动每停顿一下就卡 0.2s。无变化时直接跳过。
    final unchanged =
        !state.isPreviewing &&
        state.pageIndex == target &&
        state.renderWindowStart == windowState.renderStart &&
        state.renderWindowEnd == windowState.renderEnd &&
        _listEquals(state.preloadPages, windowState.preloadPages);
    if (unchanged) {
      unawaited(_preloader.visible(state, target));
      return;
    }
    state = state.copyWith(
      pageIndex: target,
      pagePart: targetPart,
      clearPageFraction: state.isPreviewing,
      clearBookmarkRegion: state.isPreviewing,
      viewportFraction: state.isPreviewing ? 0 : state.viewportFraction,
      renderWindowStart: windowState.renderStart,
      renderWindowEnd: windowState.renderEnd,
      preloadPages: windowState.preloadPages,
      clearPreview: true,
    );
    unawaited(_preloader.visible(state, target));
    _progress.schedule();
    unawaited(preloadAround());
  }

  static bool _listEquals(List<int> a, List<int> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// 统一处理视口回调：拖动预览中只同步预览页，不提交进度。
  void syncViewportPage(int pageIndex) {
    _pageChangeFromViewport = true;
    if (state.isPreviewing) {
      previewPage(pageIndex);
      return;
    }

    if (state.config.isVerticalScroll) {
      _progress.clearDraft(keepPage: pageIndex);
      _syncViewportPosition(pageIndex);
      return;
    }

    setPage(pageIndex);
  }

  /// 连续滚动中的轻量页码同步：只更新当前位置和窗口，不做正式预热/预加载。
  void _syncViewportPosition(int pageIndex) {
    if (pageIndex < 0 || pageIndex >= state.pages.length) return;
    if (pageIndex == state.pageIndex) return;
    _lastNavigationDirection = pageIndex >= state.pageIndex ? 1 : -1;
    final windowState = ReaderPageWindow.build(
      center: pageIndex,
      pageCount: state.pages.length,
      config: state.config,
      direction: _lastNavigationDirection,
    );
    state = state.copyWith(
      pageIndex: pageIndex,
      clearBookmarkRegion: true,
      renderWindowStart: windowState.renderStart,
      renderWindowEnd: windowState.renderEnd,
      preloadPages: windowState.preloadPages,
      clearPreview: true,
    );
    // 滚动回写保持轻量：不在此处预热 / 预加载（性能约定）；
    // 尺寸预热由滚动趋势检测（warmScrollAhead）提前完成。
  }

  void warmScrollAhead(
    int center, {
    required bool backward,
    bool light = true,
  }) => unawaited(
    _preloader.scroll(state, center, backward: backward, ahead: light ? 2 : 4),
  );

  void warmViewportAhead(int center, {required bool backward}) {
    if (readerDragActive.value) return;
    unawaited(
      _preloader.scroll(state, center, backward: backward, ahead: 5, behind: 2),
    );
  }

  // ---------------- 手势 / 动作 ----------------

  /// 手势与快捷键的统一执行入口（Gesture → ReaderAction → Controller）
  ///
  /// 返回值：favoritePage 返回切换后的状态（true = 已喜欢），
  /// 其余动作返回 null（调用方一般忽略）。
  Future<bool?> executeAction(ReaderAction action) async {
    switch (action) {
      case ReaderAction.nextPage:
        await nextPage();
      case ReaderAction.previousPage:
        await previousPage();
      case ReaderAction.nextChapter:
        await nextChapter();
      case ReaderAction.previousChapter:
        await previousChapter();
      case ReaderAction.toggleMenu:
        toggleMenu();
      case ReaderAction.toggleZoom:
        toggleZoom();
      case ReaderAction.favoritePage:
        return await toggleFavoritePage();
      case ReaderAction.none:
        break;
    }
    return null;
  }

  void toggleZoom() {
    state = state.copyWith(zoomed: !state.zoomed);
  }

  /// 快捷标记当前页书签（保留旧动作/API 名称）
  /// （true = 已标记；null = 无有效章节，未执行）
  Future<bool?> toggleFavoritePage() async {
    final comic = state.comic;
    final chapter = state.currentChapter;
    final page = state.displayPageIndex;
    if (comic == null || chapter == null || page < 0) return null;

    final key = (chapter.path, page);
    final nowFavorite = !state.favoritePages.contains(key);
    await setFavoritePageAt(
      comicId: comic.id,
      chapterId: chapter.id,
      pageIndex: page,
      favorite: nowFavorite,
    );
    return nowFavorite;
  }

  /// 幂等设置当前页书签状态（浮窗双向操作 / 撤销用）
  Future<void> setFavoritePage(bool favorite) async {
    final comic = state.comic;
    final chapter = state.currentChapter;
    final page = state.displayPageIndex;
    if (comic == null || chapter == null || page < 0) return;

    await setFavoritePageAt(
      comicId: comic.id,
      chapterId: chapter.id,
      pageIndex: page,
      favorite: favorite,
    );
  }

  /// 使用命中时的物理页身份；翻页后的菜单撤销不能误操作新位置。
  Future<List<Bookmark>> bookmarksAt(
    int comicId,
    int chapterId,
    int page,
  ) async {
    final result = await ref
        .read(bookmarkRepositoryProvider)
        .getAllAt(comicId, chapterId, page);
    if (result.isFailure) {
      throw StateError(result.failureOrNull!.displayMessage);
    }
    return result.dataOrNull!;
  }

  /// 在选择封面前记录命中的页和阅读锚点，不写入书签。
  Bookmark draftBookmarkAt({
    required int comicId,
    required int chapterId,
    required int pageIndex,
    required ReaderViewportPosition? viewport,
    String? entryId,
  }) {
    final now = DateTime.now();
    final sameChapter = state.currentChapter?.id == chapterId;
    final anchor = sameChapter && viewport?.pageIndex == pageIndex
        ? viewport
        : null;
    return Bookmark(
      id: now.microsecondsSinceEpoch,
      entryId: entryId,
      comicId: comicId,
      chapterId: chapterId,
      page: pageIndex,
      pagePart: sameChapter && pageIndex == state.pageIndex
          ? _anchorPart(pageIndex, state.pagePart)
          : ReadingPagePart.full,
      pageFraction: anchor?.pageFraction,
      viewportFraction: anchor?.viewportFraction ?? 0,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// [restoreBookmark] 可以是已选好封面的草稿，或撤销时恢复的完整书签。
  Future<void> setFavoritePageAt({
    required int comicId,
    required int chapterId,
    required int pageIndex,
    required bool favorite,
    Bookmark? restoreBookmark,
  }) async {
    final chapters = state.chapters.where(
      (chapter) => chapter.id == chapterId && chapter.comicId == comicId,
    );
    if (chapters.isEmpty ||
        pageIndex < 0 ||
        (state.comic != null && state.comic!.id != comicId)) {
      return;
    }
    final chapter = chapters.first;

    final token = _lifecycleToken;
    final key = (chapter.path, pageIndex);
    final previous = state.favoritePages.contains(key);
    // A page can remain marked after deleting one of its records.
    if (favorite || restoreBookmark == null) {
      final next = {...state.favoritePages};
      favorite ? next.add(key) : next.remove(key);
      state = state.copyWith(favoritePages: next);
    }
    _favoriteMutationRevision++;
    _favoritePendingWrites[comicId] =
        (_favoritePendingWrites[comicId] ?? 0) + 1;
    try {
      final bookmark = favorite
          ? restoreBookmark == null
                ? draftBookmarkAt(
                    comicId: comicId,
                    chapterId: chapterId,
                    pageIndex: pageIndex,
                    viewport: currentViewportPosition,
                  )
                : Bookmark(
                    id: restoreBookmark.id,
                    entryId: restoreBookmark.entryId,
                    comicId: comicId,
                    chapterId: chapterId,
                    page: pageIndex,
                    note: restoreBookmark.note,
                    category: restoreBookmark.category,
                    color: restoreBookmark.color,
                    snapshot: restoreBookmark.snapshot,
                    coverCrop: restoreBookmark.coverCrop,
                    pagePart: restoreBookmark.pagePart,
                    pageFraction: restoreBookmark.pageFraction,
                    viewportFraction: restoreBookmark.viewportFraction,
                    createdAt: restoreBookmark.createdAt,
                    updatedAt: DateTime.now(),
                  )
          : restoreBookmark;
      final result = await ref
          .read(comicRepositoryProvider)
          .setFavoritePage(
            comicId,
            chapter.id,
            pageIndex,
            favorite,
            bookmark: bookmark,
          );
      if (result.isFailure) {
        if (!_shouldAbort(token) &&
            state.comic?.id == comicId &&
            state.favoritePages.contains(key) == favorite) {
          final restored = {...state.favoritePages};
          previous ? restored.add(key) : restored.remove(key);
          state = state.copyWith(favoritePages: restored);
        }
        throw StateError(result.failureOrNull!.displayMessage);
      }
    } finally {
      final remaining = (_favoritePendingWrites[comicId] ?? 1) - 1;
      if (remaining <= 0) {
        _favoritePendingWrites.remove(comicId);
      } else {
        _favoritePendingWrites[comicId] = remaining;
      }
      if (remaining <= 0) await _refreshFavoritePages(comicId, token);
    }
  }

  static Set<(String, int)> _favoritePageKeys(
    List<Chapter> chapters,
    Set<(int, int)> keys,
  ) {
    if (keys.isEmpty) return {};
    final paths = {for (final chapter in chapters) chapter.id: chapter.path};
    return {
      for (final (chapterId, page) in keys)
        if (paths[chapterId] case final path?) (path, page),
    };
  }

  Future<void> _refreshFavoritePages(int comicId, int token) async {
    if (_shouldAbort(token) ||
        state.comic?.id != comicId ||
        _favoritePendingWrites.containsKey(comicId)) {
      return;
    }
    final request = ++_favoriteRefreshRevision;
    final mutation = _favoriteMutationRevision;
    final result = await ref
        .read(comicRepositoryProvider)
        .getFavoritePages(comicId);
    if (_shouldAbort(token) ||
        state.comic?.id != comicId ||
        request != _favoriteRefreshRevision ||
        mutation != _favoriteMutationRevision ||
        _favoritePendingWrites.containsKey(comicId) ||
        result.isFailure) {
      return;
    }
    state = state.copyWith(
      favoritePages: _favoritePageKeys(state.chapters, result.dataOrNull!),
    );
  }

  // ---------------- 预加载 ----------------

  void setCoverOpening(bool opening) => _preloader.setCoverOpening(opening);

  Future<void> preloadAround({int window = 3}) => _preloader.around(
    state,
    direction: _lastNavigationDirection,
    window: window,
  );

  /// 手动清理页面缓存（设置面板入口）
  Future<void> clearPageCache() async {
    _preloader.reset();
    _activePageCache = ref.read(readerPageCacheProvider);
    await _activePageCache!.clear();
    await ref.read(bookmarkPaletteCacheProvider)?.clear();
    invalidateAllReaderSources();
    if (ref.exists(readerCacheBindingProvider)) {
      PaintingBinding.instance.imageCache.clear();
    }
    ref.invalidate(readerPageCacheKeyProvider);
    ref.invalidate(pageBytesProvider);
    ref.invalidate(pageDimensionsProvider);
    ref.invalidate(autoCropRectProvider);
  }

  /// A failed read or decode can retry the physical source rather than repeatedly
  /// decoding the same bad memory/disk entry. Navigation and progress stay put.
  Future<void> retryPage(String path, int pageIndex) async {
    final key = (path, pageIndex);
    try {
      final descriptor = await ref.read(readerPageCacheKeyProvider(key).future);
      await ref.read(readerPageCacheProvider).remove(descriptor.key);
    } catch (_) {
      // Parsing a damaged archive can fail before a cache key exists.
    }
    invalidateReaderSource(path);
    if (ref.exists(readerCacheBindingProvider)) {
      PaintingBinding.instance.imageCache.clear();
    }
    ref.invalidate(readerPageCacheKeyProvider(key));
    ref.invalidate(pageBytesProvider(key));
    _preloader.forget(path, pageIndex);
    ref.invalidate(pageDimensionsProvider(key));
    ref.invalidate(autoCropRectProvider(key));
  }

  Future<void> skipFailedPage(String path, int pageIndex) async {
    if (state.currentChapter?.path != path ||
        pageIndex < 0 ||
        pageIndex >= state.pages.length) {
      return;
    }
    if (state.config.isVerticalScroll) {
      if (pageIndex + 1 < state.pages.length) {
        setPage(pageIndex + 1);
      } else if (state.hasNextChapter) {
        await nextChapter();
      }
      return;
    }
    var next = state.spreadIndexForPage(pageIndex, state.displayPagePart) + 1;
    while (next < state.spreads.length &&
        state.spreads[next].contains(pageIndex)) {
      next++;
    }
    if (next < state.spreads.length) {
      setPagePart(state.spreads[next].first, state.partForSpread(next));
    } else if (state.hasNextChapter) {
      await nextChapter();
    }
  }

  // ---------------- 进度保存 ----------------

  /// 退出阅读：取消定时器并立即保存
  Future<void> onExit() async {
    if (_controllerDisposed) return;
    final exitingToken = ++_lifecycleToken;
    _chapterGeneration++;
    _preloader.reset();
    _preloader.setCoverOpening(false);
    _previewTimer?.cancel();
    _previewWarmUpTimer?.cancel();
    _previewWarmUpTimer = null;
    _sourceRevisionSubscription?.close();
    _sourceRevisionSubscription = null;
    unawaited(_chapterCatalogSubscription?.cancel());
    _chapterCatalogSubscription = null;
    _stopWatchingConfig();
    _activePageCache?.releaseSession();
    await _progress.flush();
    // Saving the previous route can finish after another document has opened.
    // That completion must not disable the new reader's screen-awake session.
    if (exitingToken == _lifecycleToken) await _setWakelock(false);
  }

  bool _shouldAbort(int token) => token != _lifecycleToken;

  // ---------------- 配置 / 菜单 ----------------

  void _stopWatchingConfig() {
    unawaited(_configSubscription?.cancel());
    _configSubscription = null;
    unawaited(_pairingSubscription?.cancel());
    _pairingSubscription = null;
    _pendingConfigWrites = 0;
  }

  /// 更新配置；[scope] 决定写入层级（默认沿用当前层级）
  Future<void> updateConfig(ReaderConfig config, {ConfigScope? scope}) {
    // 用户切换阅读模式时使用该模式的默认适配；同步进来的配置保留保存值。
    final effectiveConfig = config.mode == state.config.mode
        ? config
        : config.copyWith(fit: ReaderConfig.defaultFitFor(config.mode));
    final effective =
        scope ??
        (state.hasComicConfig ? ConfigScope.comic : ConfigScope.global);
    final comicId = effective == ConfigScope.comic ? state.comic?.id : null;
    final store = ref.read(readerConfigLocalProvider);
    return _saveConfigChange(() {
      if (comicId != null || !state.hasComicConfig) {
        _applyConfig(effectiveConfig, hasComicConfig: comicId != null);
      }
      return store.save(effectiveConfig, comicId: comicId);
    });
  }

  Future<void> _saveConfigChange(Future<void> Function() write) async {
    final token = _lifecycleToken;
    _pendingConfigWrites++;
    _configMutationRevision++;
    try {
      await write();
    } finally {
      if (!_shouldAbort(token) && --_pendingConfigWrites == 0) {
        final revision = _configMutationRevision;
        try {
          final saved = await ref
              .read(readerConfigLocalProvider)
              .loadSnapshot(comicId: state.comic?.id);
          if (!_shouldAbort(token) && revision == _configMutationRevision) {
            _applyConfig(saved.config, hasComicConfig: saved.hasComicOverride);
          }
        } catch (error, stack) {
          AppLogger.w('读取已保存的阅读偏好失败', error, stack);
        }
      }
    }
  }

  /// 应用持久化配置，不重复写入数据库或同步事件。
  void _applyConfig(
    ReaderConfig effectiveConfig, {
    required bool hasComicConfig,
  }) {
    final current = state.config;
    final currentJson = jsonEncode(current.toJson());
    if (identical(state.config, effectiveConfig) ||
        currentJson == jsonEncode(effectiveConfig.toJson())) {
      if (state.hasComicConfig != hasComicConfig) {
        state = state.copyWith(hasComicConfig: hasComicConfig);
      }
      return;
    }
    if (current.colorTuning != effectiveConfig.colorTuning &&
        currentJson ==
            jsonEncode(
              effectiveConfig
                  .copyWith(colorTuning: current.colorTuning)
                  .toJson(),
            )) {
      state = state.copyWith(
        config: effectiveConfig,
        hasComicConfig: hasComicConfig,
      );
      return;
    }
    final geometryChanged =
        ReaderChapterLoader.geometryOf(state.config) !=
        ReaderChapterLoader.geometryOf(effectiveConfig);
    final anchorPart = _anchorPart(state.pageIndex, state.pagePart);
    final previewPart = _anchorPart(
      state.displayPageIndex,
      state.previewPagePart,
    );
    if (geometryChanged) _progress.clearDraft();
    state = state.copyWith(
      config: effectiveConfig,
      hasComicConfig: hasComicConfig,
      pagePart:
          !effectiveConfig.splitWidePages ||
              effectiveConfig.isVerticalScroll ||
              effectiveConfig.rotateQuarterTurns != 0 ||
              effectiveConfig.mode != state.config.mode
          ? ReadingPagePart.full
          : anchorPart,
      previewPagePart:
          !effectiveConfig.splitWidePages ||
              effectiveConfig.isVerticalScroll ||
              effectiveConfig.rotateQuarterTurns != 0 ||
              effectiveConfig.mode != state.config.mode
          ? ReadingPagePart.full
          : previewPart,
      clearPageFraction: geometryChanged,
      clearBookmarkRegion: geometryChanged,
      clearNavigationOrigin: geometryChanged,
      viewportFraction: geometryChanged ? 0 : state.viewportFraction,
      positionRevision: state.positionRevision + (geometryChanged ? 1 : 0),
    );
    _rebuildSpreads();
    if (state.pages.isNotEmpty && state.pageIndex >= 0) {
      final windowState = ReaderPageWindow.build(
        center: state.pageIndex,
        pageCount: state.pages.length,
        config: effectiveConfig,
        direction: _lastNavigationDirection,
      );
      state = state.copyWith(
        renderWindowStart: windowState.renderStart,
        renderWindowEnd: windowState.renderEnd,
        preloadPages: windowState.preloadPages,
      );
      unawaited(_preloader.visible(state, state.pageIndex));
      unawaited(preloadAround());
    }
  }

  /// 旋转 90°
  Future<void> rotate() => updateConfig(
    state.config.copyWith(
      rotateQuarterTurns: (state.config.rotateQuarterTurns + 1) % 4,
    ),
  );

  /// 删除漫画级覆盖，回退全局默认。
  Future<void> resetToGlobalConfig() async {
    final comicId = state.comic?.id;
    if (comicId == null) return;
    final store = ref.read(readerConfigLocalProvider);
    await _saveConfigChange(() => store.resetComic(comicId));
  }

  void toggleMenu() => state = state.copyWith(menuVisible: !state.menuVisible);

  void hideMenu() {
    if (state.menuVisible) state = state.copyWith(menuVisible: false);
  }
}

/// 阅读会话 Provider
final readerControllerProvider =
    AutoDisposeNotifierProvider<ReaderController, ReaderSession>(
      ReaderController.new,
    );
