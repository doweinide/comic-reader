import 'dart:ui' as ui;

import '../../../library/domain/entities/chapter.dart';
import '../../../library/domain/entities/comic.dart';
import '../../../library/domain/entities/reading_progress.dart';
import '../../domain/contracts/comic_source.dart';
import '../../domain/entities/reader_config.dart';
import '../reader_viewport_position.dart';

enum PageDecodeQuality { preview, normal, high, original }

class ReaderPageRenderHint {
  const ReaderPageRenderHint({
    required this.quality,
    required this.isPrimary,
    required this.inRenderWindow,
    required this.inPreloadWindow,
  });

  final PageDecodeQuality quality;
  final bool isPrimary;
  final bool inRenderWindow;
  final bool inPreloadWindow;
}

// ============================================================
// 阅读会话状态
// ============================================================

/// 阅读会话（一次打开到退出的完整生命周期）
class ReaderSession {
  const ReaderSession({
    this.comic,
    this.chapters = const [],
    this.chapterIndex = -1,
    this.pages = const [],
    this.spreads = const [],
    this.spreadIndexByPage = const [],
    this.spreadParts = const [],
    this.wideViewport = false,
    this.widePages = const {},
    this.pairingStartPages = const {},
    this.pairingCorrectionCount = 0,
    this.renderWindowStart = 0,
    this.renderWindowEnd = -1,
    this.preloadPages = const [],
    this.pageIndex = -1,
    this.pagePart = ReadingPagePart.full,
    this.pageFraction,
    this.viewportFraction = 0,
    this.bookmarkRegion,
    this.positionRevision = 0,
    this.previewPageIndex,
    this.previewPagePart = ReadingPagePart.full,
    this.loading = false,
    this.error,
    this.config = const ReaderConfig(),
    this.menuVisible = false,
    this.hasComicConfig = false,
    this.zoomed = false,
    this.favoritePages = const {},
    this.navigationOrigin,
  });

  final Comic? comic;
  final List<Chapter> chapters;

  /// 当前章节下标（-1 未打开）
  final int chapterIndex;

  /// 当前章节页面列表
  final List<PageEntry> pages;

  /// 当前有效版式的分组；成员始终为升序物理页码。
  final List<List<int>> spreads;

  /// pageIndex -> spreadIndex 的 O(1) 索引
  final List<int> spreadIndexByPage;
  final List<ReadingPagePart> spreadParts;

  final bool wideViewport;

  /// 当前章节已解析的横向原图；不整章读取字节来识别。
  final Set<int> widePages;

  /// 当前章节中已唯一匹配来源标识的手动分组边界。
  final Set<int> pairingStartPages;

  /// 包含暂未匹配的持久化修正，便于用户完整重置本章。
  final int pairingCorrectionCount;

  bool get usesDoublePage =>
      config.mode == ReaderMode.doublePage ||
      (config.mode == ReaderMode.adaptive && wideViewport);

  bool get usesSplitPages =>
      config.splitWidePages &&
      !config.isVerticalScroll &&
      config.rotateQuarterTurns == 0;

  /// 连续模式当前渲染窗口（只用于资源决策，不直接裁剪 widget 树）
  final int renderWindowStart;
  final int renderWindowEnd;

  /// 当前预加载顺序列表（已按优先级排序）
  final List<int> preloadPages;

  /// 当前物理页码（从 0 开始）；恢复/预览允许锚定双页组内第二页。
  final int pageIndex;
  final ReadingPagePart pagePart;

  final double? pageFraction;
  final double viewportFraction;

  /// Original-image region of an explicit bookmark jump on [pageIndex].
  final ui.Rect? bookmarkRegion;

  /// 显式定位请求；同页回到页首也必须驱动视口。
  final int positionRevision;

  /// 进度条拖动时的预览页码；为空表示没有处于预览态。
  final int? previewPageIndex;
  final ReadingPagePart previewPagePart;

  final bool loading;
  final String? error;
  final ReaderConfig config;
  final bool menuVisible;

  /// 是否存在漫画级配置覆盖（设置面板展示层级状态）
  final bool hasComicConfig;

  /// 双击缩放状态（UI 层 InteractiveViewer 同步）
  final bool zoomed;

  /// 统一书签位置（兼容旧喜欢页；键：章节路径 + 页码），不含笔记快照
  final Set<(String, int)> favoritePages;

  /// 页面总览定位前的位置，仅在当前阅读会话保留。
  final ReadingProgress? navigationOrigin;

  /// 当前页是否已标记书签
  bool isPageFavorite(String chapterPath, int pageIndex) =>
      favoritePages.contains((chapterPath, pageIndex));

  Chapter? get currentChapter =>
      chapterIndex >= 0 && chapterIndex < chapters.length
      ? chapters[chapterIndex]
      : null;

  bool get hasPreviousChapter => chapterIndex > 0;
  bool get hasNextChapter => chapterIndex < chapters.length - 1;
  bool get isPreviewing => previewPageIndex != null;

  /// 当前用于驱动界面的页码：预览态优先，否则回退到已提交页码。
  int get displayPageIndex => previewPageIndex ?? pageIndex;
  ReadingPagePart get displayPagePart =>
      isPreviewing ? previewPagePart : pagePart;

  ReadingPagePart partForSpread(int index) =>
      index >= 0 && index < spreadParts.length
      ? spreadParts[index]
      : ReadingPagePart.full;

  int spreadIndexForPage(int page, ReadingPagePart part) {
    if (page < 0 || page >= spreadIndexByPage.length) return 0;
    final first = spreadIndexByPage[page];
    for (
      var index = first;
      index < spreads.length && spreads[index].contains(page);
      index++
    ) {
      if (partForSpread(index) == part) return index;
    }
    return first;
  }

  ReadingPagePart get visiblePagePart => partForSpread(currentSpreadIndex);

  List<int> get visiblePageIndices {
    final page = displayPageIndex;
    if (page < 0 || page >= pages.length) return const [];
    if (page < spreadIndexByPage.length) {
      final spread = currentSpreadIndex;
      if (spread < spreads.length) return spreads[spread];
    }
    return [page];
  }

  bool get hasPreviousPage =>
      visiblePageIndices.isNotEmpty &&
      (spreads.isEmpty ? visiblePageIndices.first > 0 : currentSpreadIndex > 0);
  bool get hasNextPage =>
      visiblePageIndices.isNotEmpty &&
      (spreads.isEmpty
          ? visiblePageIndices.last < pages.length - 1
          : currentSpreadIndex < spreads.length - 1);

  bool isInRenderWindow(int pageIndex) =>
      pageIndex >= renderWindowStart && pageIndex <= renderWindowEnd;

  ReaderPageRenderHint renderHintForPage(int pageIndex) {
    final inPreload = preloadPages.contains(pageIndex);
    final isPrimary = visiblePageIndices.contains(pageIndex);
    final inRender = isInRenderWindow(pageIndex);
    return ReaderPageRenderHint(
      // 清晰度不能随页面焦点降级：在滚动/翻页时相邻页已经可见，
      // 以 preview 尺寸解码会使它们明显变糊。性能预算由渲染/预加载窗口
      // 控制，而不是通过降低实际显示页面的像素密度来换取。
      quality: PageDecodeQuality.normal,
      isPrimary: isPrimary,
      inRenderWindow: inRender,
      inPreloadWindow: inPreload,
    );
  }

  /// 当前页所在 spread 下标
  int get currentSpreadIndex {
    return spreadIndexForPage(displayPageIndex, displayPagePart);
  }

  /// 只保存已提交的物理页。连续模式优先使用离开前的最新视口锚点。
  ReadingProgress? progressAt(ReaderViewportPosition? viewport, DateTime time) {
    final book = comic;
    final chapter = currentChapter;
    if (book == null || chapter == null || pageIndex < 0) return null;
    final position = config.isVerticalScroll ? viewport : null;
    var part = ReadingPagePart.full;
    if (usesSplitPages && widePages.contains(pageIndex)) {
      part = pagePart == ReadingPagePart.full
          ? partForSpread(spreadIndexForPage(pageIndex, pagePart))
          : pagePart;
    }
    return ReadingProgress(
      comicId: book.id,
      chapterId: chapter.id,
      page: position?.pageIndex ?? pageIndex,
      pageFraction: position?.pageFraction,
      viewportFraction: position?.viewportFraction ?? 0,
      pagePart: part,
      updatedAt: time,
    );
  }

  ReaderSession copyWith({
    Comic? comic,
    List<Chapter>? chapters,
    int? chapterIndex,
    List<PageEntry>? pages,
    List<List<int>>? spreads,
    List<int>? spreadIndexByPage,
    List<ReadingPagePart>? spreadParts,
    bool? wideViewport,
    Set<int>? widePages,
    Set<int>? pairingStartPages,
    int? pairingCorrectionCount,
    int? renderWindowStart,
    int? renderWindowEnd,
    List<int>? preloadPages,
    int? pageIndex,
    ReadingPagePart? pagePart,
    double? pageFraction,
    bool clearPageFraction = false,
    double? viewportFraction,
    ui.Rect? bookmarkRegion,
    bool clearBookmarkRegion = false,
    int? positionRevision,
    int? previewPageIndex,
    ReadingPagePart? previewPagePart,
    bool clearPreview = false,
    bool? loading,
    String? error,
    bool clearError = false,
    ReaderConfig? config,
    bool? menuVisible,
    bool? hasComicConfig,
    bool? zoomed,
    Set<(String, int)>? favoritePages,
    ReadingProgress? navigationOrigin,
    bool clearNavigationOrigin = false,
  }) => ReaderSession(
    comic: comic ?? this.comic,
    chapters: chapters ?? this.chapters,
    chapterIndex: chapterIndex ?? this.chapterIndex,
    pages: pages ?? this.pages,
    spreads: spreads ?? this.spreads,
    spreadIndexByPage: spreadIndexByPage ?? this.spreadIndexByPage,
    spreadParts: spreadParts ?? this.spreadParts,
    wideViewport: wideViewport ?? this.wideViewport,
    widePages: widePages ?? this.widePages,
    pairingStartPages: pairingStartPages ?? this.pairingStartPages,
    pairingCorrectionCount:
        pairingCorrectionCount ?? this.pairingCorrectionCount,
    renderWindowStart: renderWindowStart ?? this.renderWindowStart,
    renderWindowEnd: renderWindowEnd ?? this.renderWindowEnd,
    preloadPages: preloadPages ?? this.preloadPages,
    pageIndex: pageIndex ?? this.pageIndex,
    pagePart: pagePart ?? this.pagePart,
    pageFraction: clearPageFraction
        ? null
        : (pageFraction ?? this.pageFraction),
    viewportFraction: viewportFraction ?? this.viewportFraction,
    bookmarkRegion: clearBookmarkRegion
        ? null
        : (bookmarkRegion ?? this.bookmarkRegion),
    positionRevision: positionRevision ?? this.positionRevision,
    previewPageIndex: clearPreview
        ? null
        : (previewPageIndex ?? this.previewPageIndex),
    previewPagePart: clearPreview
        ? ReadingPagePart.full
        : (previewPagePart ?? this.previewPagePart),
    loading: loading ?? this.loading,
    error: clearError ? null : (error ?? this.error),
    config: config ?? this.config,
    menuVisible: menuVisible ?? this.menuVisible,
    hasComicConfig: hasComicConfig ?? this.hasComicConfig,
    zoomed: zoomed ?? this.zoomed,
    favoritePages: favoritePages ?? this.favoritePages,
    navigationOrigin: clearNavigationOrigin
        ? null
        : (navigationOrigin ?? this.navigationOrigin),
  );
}
