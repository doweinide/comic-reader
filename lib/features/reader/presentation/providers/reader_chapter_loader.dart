import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/domain/entities/bookmark.dart';
import '../../../library/domain/entities/chapter.dart';
import '../../../library/domain/entities/reading_progress.dart';
import '../../domain/contracts/comic_source.dart';
import '../../domain/entities/reader_config.dart';
import '../../domain/entities/reader_spread_layout.dart';
import '../reader_bookmark_position.dart';
import 'reader_cache_providers.dart';
import 'reader_page_providers.dart';
import 'reader_page_window.dart';
import 'reader_session.dart';

typedef ReaderChapterContent = ({
  List<PageEntry> pages,
  int targetPage,
  int safePage,
  Set<int> widePages,
  Set<String> pairingKeys,
  ReaderBookmarkPosition? bookmarkPosition,
  double? bookmarkFraction,
});

/// 只准备章节内容和首屏布局。异步读取期间可能换书、换章或替换来源，
/// 由控制器确认请求仍有效后，再用最新窗口及配置生成会话。
class ReaderChapterLoader {
  ReaderChapterLoader(this.ref, this._session);
  final Ref ref;
  final ReaderSession Function() _session;

  Future<ReaderChapterContent?> prepare(
    Chapter chapter, {
    required bool Function() isCurrent,
    required int initialPage,
    required bool fromEnd,
    required Bookmark? bookmark,
    required double? pageFraction,
  }) async {
    final engine = ref.read(readerEngineProvider);
    final source = engine.sourceFor(chapter.path);
    // The first revision invalidates any cached source from a prior session.
    // Load the page list after that invalidation so cold opens list it once.
    await ref.read(readerSourceRevisionProvider(chapter.path).future);
    if (!isCurrent()) return null;
    final pages = await source.getPages(chapter.path);
    if (!isCurrent()) return null;
    if (pages.isEmpty) {
      throw UnsupportedError('章节没有可显示的页面：${chapter.title}');
    }
    final bookmarkPosition = bookmark == null
        ? null
        : await resolveBookmark(
            bookmark,
            chapter,
            pages.length,
            isCurrent: isCurrent,
          );
    if (!isCurrent()) return null;
    final targetPage = bookmarkPosition?.page ?? initialPage;
    final safePage = fromEnd
        ? pages.length - 1
        : targetPage.clamp(0, pages.length - 1);
    final widePages = <int>{};
    if (_session().config.mode == ReaderMode.doublePage ||
        _session().config.mode == ReaderMode.adaptive ||
        _session().usesSplitPages) {
      // 只等目标及相邻页的图头；远处横图由既有预取逐步发现。
      await Future.wait([
        for (
          var page = math.max(0, safePage - 1);
          page <= math.min(pages.length - 1, safePage + 1);
          page++
        )
          ref
              .read(pageDimensionsProvider((chapter.path, page)).future)
              .then<void>((size) {
                if (size.width > size.height) widePages.add(page);
              }, onError: (Object _, StackTrace _) {}),
      ]);
      if (!isCurrent()) return null;
    }
    // 定位跳转 / 进度恢复落在章节中部时，jumpTo 的目标行高度必须
    // 真实（否则解码完成后高度跳变触发视口弹跳）。但只阻塞等待
    // 中心页——真实大图串行解码整窗十几页会黑屏数秒甚至假死；
    // 其余窗口页面后台预热即可。
    double? bookmarkFraction;
    if (_session().config.isVerticalScroll) {
      try {
        await ref.read(pageDimensionsProvider((chapter.path, safePage)).future);
        if (!isCurrent()) return null;
        if (bookmarkPosition != null) {
          bookmarkFraction = await bookmarkFractionFor(
            chapter,
            bookmarkPosition,
          );
        } else if (pageFraction != null && _session().config.autoCrop) {
          await ref.read(autoCropRectProvider((chapter.path, safePage)).future);
        }
      } catch (_) {
        // 尺寸失败不阻塞：按占位高度渲染
      }
      if (!isCurrent()) return null;
    }
    // 最后读取章节修正，等待此前排入存储队列的写入。
    final configStore = ref.read(readerConfigLocalProvider);
    final pairingKeys = await configStore.loadPairingStarts(
      chapter.comicId,
      chapter.id,
    );
    if (!isCurrent()) return null;

    return (
      pages: pages,
      targetPage: targetPage,
      safePage: safePage,
      widePages: widePages,
      pairingKeys: pairingKeys,
      bookmarkPosition: bookmarkPosition,
      bookmarkFraction: bookmarkFraction,
    );
  }

  ReaderSession layout(
    ReaderChapterContent content, {
    required Object startingGeometry,
    required int direction,
    required bool fromEnd,
    required ReadingPagePart pagePart,
    required double? pageFraction,
    required double viewportFraction,
  }) {
    final state = _session();
    final (
      :pages,
      :targetPage,
      :safePage,
      :widePages,
      :pairingKeys,
      :bookmarkPosition,
      :bookmarkFraction,
    ) = content;
    final pairingPages = resolvePairingStarts(pages, pairingKeys);
    final spreadState = ReaderSpreadLayout.build(
      pageCount: pages.length,
      doublePage: state.usesDoublePage,
      coverAlone: state.config.coverAlone,
      widePages: widePages,
      pairingStarts: pairingPages,
      splitWidePages: state.usesSplitPages,
      direction: state.config.direction,
    );
    final windowState = ReaderPageWindow.build(
      center: safePage,
      pageCount: pages.length,
      config: state.config,
      direction: direction,
    );
    final restoreFraction =
        safePage == targetPage && startingGeometry == geometryOf(state.config)
        ? (bookmarkPosition == null ? pageFraction : bookmarkFraction)
        : null;
    final targetPart = bookmarkPagePart(bookmarkPosition, fallback: pagePart);
    return state.copyWith(
      pages: pages,
      spreads: spreadState.spreads,
      spreadIndexByPage: spreadState.spreadIndexByPage,
      spreadParts: spreadState.spreadParts,
      widePages: Set.unmodifiable(widePages),
      pairingStartPages: pairingPages,
      pairingCorrectionCount: pairingKeys.length,
      renderWindowStart: windowState.renderStart,
      renderWindowEnd: windowState.renderEnd,
      preloadPages: windowState.preloadPages,
      pageIndex: safePage,
      pagePart: fromEnd
          ? spreadState.spreadParts.last
          : (safePage == targetPage &&
                    state.usesSplitPages &&
                    widePages.contains(safePage)
                ? targetPart
                : ReadingPagePart.full),
      pageFraction: restoreFraction,
      clearPageFraction: restoreFraction == null,
      viewportFraction: restoreFraction == null || bookmarkPosition != null
          ? 0
          : viewportFraction,
      bookmarkRegion: bookmarkPosition?.region,
      loading: false,
      clearPreview: true,
    );
  }

  Future<ReaderBookmarkPosition?> resolveBookmark(
    Bookmark bookmark,
    Chapter chapter,
    int pageCount, {
    required bool Function() isCurrent,
  }) => resolveReaderBookmarkPosition(
    bookmark,
    pageCount: pageCount,
    readSize: (page) =>
        ref.read(pageDimensionsProvider((chapter.path, page)).future),
    isCurrent: isCurrent,
  );

  Future<double?> bookmarkFractionFor(
    Chapter chapter,
    ReaderBookmarkPosition position,
  ) async {
    final config = _session().config;
    if (!config.usesContinuousContentHeight) return null;
    final key = (chapter.path, position.page);
    // In-chapter jumps also need the target row's real height before layout.
    RectNorm? crop;
    try {
      await ref.read(pageDimensionsProvider(key).future);
      if (!config.margins.isZero) {
        final margins = config.margins;
        crop = RectNorm(
          margins.left,
          margins.top,
          1 - margins.right,
          1 - margins.bottom,
        );
      } else if (config.autoCrop) {
        crop = await ref.read(autoCropRectProvider(key).future);
      }
    } catch (_) {
      return null;
    }
    final top = position.region.top;
    if (crop == null || crop.height <= 0) return top;
    // Keep the anchor inside the row even if the bottom margin hides it.
    return ((top - crop.top) / crop.height).clamp(0.0, 0.999999);
  }

  ReadingPagePart bookmarkPagePart(
    ReaderBookmarkPosition? position, {
    required ReadingPagePart fallback,
  }) {
    if (position == null || !_session().usesSplitPages) return fallback;
    final region = position.region;
    if (region.right <= .5) return ReadingPagePart.left;
    if (region.left >= .5) return ReadingPagePart.right;
    return fallback;
  }

  static Set<int> resolvePairingStarts(
    List<PageEntry> pages,
    Set<String> keys,
  ) {
    if (keys.isEmpty) return const <int>{};
    final counts = <String, int>{};
    for (final page in pages) {
      counts.update(page.sourceKey, (count) => count + 1, ifAbsent: () => 1);
    }
    return Set.unmodifiable({
      for (var index = 0; index < pages.length; index++)
        if (keys.contains(pages[index].sourceKey) &&
            counts[pages[index].sourceKey] == 1)
          index,
    });
  }

  static Object geometryOf(ReaderConfig config) => (
    config.mode,
    config.fit,
    config.rotateQuarterTurns,
    config.autoCrop,
    config.margins.left,
    config.margins.top,
    config.margins.right,
    config.margins.bottom,
  );
}
