import 'dart:typed_data';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../controllers/continuous_scroll_controller.dart';
import '../providers/reader_controller.dart';
import '../reader_debug_log.dart';
import '../reader_scroll_physics.dart';
import '../reader_viewport_position.dart';
import '../widgets/page_image.dart';
import '../widgets/page_loading_placeholder.dart';
import '../widgets/reader_opening_frame.dart';
import '../widgets/tap_zones.dart';
import '../widgets/reader_bookmark_gesture.dart';

/// 连续滚动：纵向长列表
///
/// 滚动算法（视口同步 / 程序跳转 / 预热 / 重锚定）见
/// [ContinuousScrollController]；本类只负责手势、ScrollPosition 捕获与列表构建。
class ContinuousScroll extends ConsumerStatefulWidget {
  const ContinuousScroll({
    super.key,
    required this.crossAxisCount,
    required this.spacing,
    required this.viewportSize,
  });

  final int crossAxisCount;
  final double spacing;
  final Size viewportSize;

  @override
  ConsumerState<ContinuousScroll> createState() => ContinuousScrollState();
}

class ContinuousScrollState extends ConsumerState<ContinuousScroll>
    implements ContinuousScrollHost {
  late final ContinuousScrollController _controller =
      ContinuousScrollController(host: this);

  final Set<int> _activePointers = {};
  final _bookmarkGesture = GlobalKey<ReaderBookmarkGestureState>();
  late Size _decodeViewportSize;
  Set<int>? _openingRows;

  /// 用于程序翻页；触屏拖动只通过 Scrollable 自己的识别器更新位置。
  ScrollPosition? _scrollPosition;

  // ---------------- ContinuousScrollHost ----------------

  @override
  ReaderSession get readerSession => ref.read(readerControllerProvider);

  @override
  ReaderController get reader => ref.read(readerControllerProvider.notifier);

  @override
  int get crossAxisCount => widget.crossAxisCount;

  @override
  Size get viewportSize => widget.viewportSize;

  @override
  double get devicePixelRatio => MediaQuery.devicePixelRatioOf(context);

  @override
  int get activeDragPointerId => _activePointers.firstOrNull ?? -1;

  @override
  ScrollPosition? get scrollPosition {
    // A source reload can replace the list while retaining this State. Resolve
    // its active position for each page turn instead of using a disposed one.
    _scrollPosition = null;
    _tryCaptureScrollPosition();
    return _scrollPosition;
  }

  @override
  Future<Uint8List> readPageBytes((String, int) key) =>
      ref.read(pageBytesProvider(key).future);

  @override
  Future<Size> readPageDimensions((String, int) key) =>
      ref.read(pageDimensionsProvider(key).future);

  @override
  double? renderedPageHeight(int pageIndex) {
    final session = readerSession;
    final config = session.config;
    if (!config.usesContinuousContentHeight) return viewportSize.height;
    final chapter = session.currentChapter;
    if (chapter == null) return null;
    final key = (chapter.path, pageIndex);
    final dimensions = ref.read(pageDimensionsProvider(key)).valueOrNull;
    if (dimensions == null || dimensions.width <= 0 || dimensions.height <= 0) {
      return null;
    }
    var width = dimensions.width;
    var height = dimensions.height;
    if (!config.margins.isZero) {
      width *= 1 - config.margins.left - config.margins.right;
      height *= 1 - config.margins.top - config.margins.bottom;
    } else if (config.autoCrop) {
      final cropState = ref.read(autoCropRectProvider(key));
      if (cropState.isLoading) return null;
      final crop = cropState.valueOrNull;
      if (crop != null) {
        width *= crop.width;
        height *= crop.height;
      }
    }
    return width > 0 ? viewportSize.width * height / width : null;
  }

  @override
  Future<double?> ensureRenderedPageHeight(int pageIndex) async {
    final known = renderedPageHeight(pageIndex);
    if (known != null) return known;
    final session = readerSession;
    final chapter = session.currentChapter;
    if (chapter == null) return null;
    final key = (chapter.path, pageIndex);
    try {
      await Future.wait<Object?>([
        ref.read(pageDimensionsProvider(key).future),
        if (session.config.autoCrop && session.config.margins.isZero)
          ref.read(autoCropRectProvider(key).future),
      ]);
    } catch (_) {
      return null;
    }
    if (!mounted ||
        readerSession.currentChapter != chapter ||
        readerSession.config != session.config) {
      return null;
    }
    return renderedPageHeight(pageIndex);
  }

  // ---------------- lifecycle ----------------

  @override
  void initState() {
    super.initState();
    _decodeViewportSize = viewportSize;
    _controller.attach();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tryCaptureScrollPosition();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final opening = ReaderOpeningFrame.maybeOf(context)?.inFlight ?? false;
    if (opening == (_openingRows != null)) return;
    _controller.setCoverOpening(opening);
    final positions = _controller.positionsListener.itemPositions;
    if (opening) {
      _openingRows = _visibleRows();
      positions.addListener(_updateOpeningRows);
    } else {
      positions.removeListener(_updateOpeningRows);
      _openingRows = null;
    }
  }

  // The saved page is only the anchor. The list reports rows intersecting
  // the actual viewport after layout, including partially visible pages.
  Set<int> _visibleRows() => {
    for (final item in _controller.positionsListener.itemPositions.value)
      if (item.itemTrailingEdge > 0 && item.itemLeadingEdge < 1) item.index,
  };

  void _updateOpeningRows() {
    final visible = _visibleRows();
    if (!setEquals(visible, _openingRows)) {
      setState(() => _openingRows = visible);
    }
  }

  @override
  void dispose() {
    readerDragActive.value = false;
    _controller.positionsListener.itemPositions.removeListener(
      _updateOpeningRows,
    );
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ContinuousScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewportSize != widget.viewportSize) {
      _controller.resizeViewport(
        onSettled: () {
          if (_decodeViewportSize == viewportSize) return;
          setState(() => _decodeViewportSize = viewportSize);
        },
      );
    }
  }

  void _tryCaptureScrollPosition() {
    if (_scrollPosition != null) return;
    final root = context;
    if (root is! Element) return;
    void visit(Element element) {
      if (_scrollPosition != null) return;
      final state = element is StatefulElement ? element.state : null;
      if (state is ScrollableState) {
        _scrollPosition = state.position;
        return;
      }
      element.visitChildren(visit);
    }

    visit(root);
    if (_scrollPosition != null) {
      readerDebugLog('已捕获列表 ScrollPosition');
    }
  }

  void _endPointer(PointerEvent event) {
    if (!_activePointers.remove(event.pointer)) return;
    readerDragActive.value = _activePointers.isNotEmpty;
    if (_activePointers.isNotEmpty) return;
    // 原生拖动/惯性仍在进行时交给 ScrollEnd 收尾，不能提前启动预热。
    if (_scrollPosition?.isScrollingNotifier.value != true) {
      _commitIdleScroll();
    }
  }

  void _commitIdleScroll() {
    _controller.updateUserScrolling(false);
    if (!_controller.metricsChanging) _controller.scheduleIdleCommit();
  }

  // ---------------- build ----------------

  @override
  Widget build(BuildContext context) {
    // 页码变化不必重建列表：视口滚动回写时 rebuild 会与拖动竞争；
    // 程序翻页（左右点击 / 进度条）靠 listen 触发 syncToPage 跳转。
    ref.listen(
      readerControllerProvider.select(
        (s) => (s.displayPageIndex, s.positionRevision),
      ),
      (prev, next) {
        if (prev == next) return;
        _controller.syncToPage(ref.read(readerControllerProvider));
      },
    );

    final config = ref.watch(readerControllerProvider.select((s) => s.config));
    final chapter = ref.watch(
      readerControllerProvider.select((s) => s.currentChapter),
    );
    final pages = ref.watch(readerControllerProvider.select((s) => s.pages));
    final zoomed = ref.watch(readerControllerProvider.select((s) => s.zoomed));
    final bookmark = ref.watch(
      readerControllerProvider.select(
        (s) => s.bookmarkRegion == null || s.isPreviewing
            ? null
            : (
                page: s.pageIndex,
                region: s.bookmarkRegion!,
                revision: s.positionRevision,
              ),
      ),
    );
    if (chapter == null || pages.isEmpty) return const SizedBox.shrink();

    final position = readerSession.isPreviewing
        ? null
        : reader.currentViewportPosition;
    if (position != null && config.usesContinuousContentHeight) {
      final key = (chapter.path, position.pageIndex);
      final dimensions = ref.watch(pageDimensionsProvider(key));
      final crop = config.autoCrop && config.margins.isZero
          ? ref.watch(autoCropRectProvider(key))
          : null;
      if (dimensions.isLoading || (crop?.isLoading ?? false)) {
        _controller.prepareForListRecreation();
        _scrollPosition = null;
        return const PageLoadingPlaceholder();
      }
    }

    // 首帧 / 章节切换后的布局同步仍需要当前 session
    _controller.syncToPage(ref.read(readerControllerProvider));

    final rows = _controller.rowsOf(pages.length);
    final endPadding =
        bookmark == null ||
            !config.usesContinuousContentHeight ||
            position == null
        ? 0.0
        : _bookmarkEndPadding(position, pages.length);

    return Listener(
      onPointerDown: (event) {
        if (event.buttons != kPrimaryButton) return;
        _activePointers.add(event.pointer);
        readerDragActive.value = true;
        if (_activePointers.length == 1) {
          _controller.notifyDragStarted();
        }
      },
      onPointerUp: _endPointer,
      onPointerCancel: _endPointer,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          // ScrollablePositionedList 内部主/副两套列表都会派发通知；
          // 过渡期副列表的 pixels/max 可能严重越界（如 -3339/1465），
          // 不能拿它驱动用户滚动状态，否则会误判「已滚动/未滚动」。
          final m = notification.metrics;
          final metricsSane =
              m.pixels >= m.minScrollExtent - 1 &&
              m.pixels <= m.maxScrollExtent + 1;
          if (metricsSane && _scrollPosition == null) {
            final ctx = notification.context;
            if (ctx != null) {
              final pos = Scrollable.maybeOf(ctx)?.position;
              if (pos != null) _scrollPosition = pos;
            }
          }

          if (!metricsSane) return false;
          if (notification is UserScrollNotification &&
              notification.direction != ScrollDirection.idle) {
            _controller.updateUserScrolling(true);
          } else if (notification is ScrollEndNotification ||
              (notification is UserScrollNotification &&
                  notification.direction == ScrollDirection.idle)) {
            // 布局修正可能在手指按住时派 idle；等所有触点离开再提交。
            if (_activePointers.isEmpty && _controller.userScrolling) {
              _commitIdleScroll();
            }
          }
          return false;
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final usesContentHeight = config.usesContinuousContentHeight;
            return ReaderBookmarkGesture(
              key: _bookmarkGesture,
              continuous: true,
              child: ScrollablePositionedList.builder(
                initialScrollIndex: _controller.initialScrollIndex,
                initialAlignment: _controller.initialAlignment,
                itemScrollController: _controller.itemScrollController,
                itemPositionsListener: _controller.positionsListener,
                padding: EdgeInsets.only(bottom: endPadding),
                addAutomaticKeepAlives: false,
                physics: const PinchAwareScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                itemCount: rows.length,
                itemBuilder: (context, rowIndex) {
                  if (_scrollPosition == null) {
                    SchedulerBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _tryCaptureScrollPosition();
                    });
                  }
                  final spread = rows[rowIndex];
                  final pageIndex = spread.first;
                  // 连续模式同样要有三区域点击：否则菜单显示后
                  // 点内容区无法切换菜单。
                  final child = TapZones(
                    viewportBookmarkGesture: _bookmarkGesture,
                    pageAtPosition: (_, _) => pageIndex,
                    child: Padding(
                      padding: EdgeInsets.zero,
                      child: PageImage(
                        key: bookmark?.page == pageIndex
                            ? ValueKey(bookmark?.revision)
                            : null,
                        chapterPath: chapter.path,
                        pageIndex: pageIndex,
                        visibleOnOpen:
                            _openingRows?.contains(rowIndex) ?? false,
                        bookmarkRegion:
                            !usesContentHeight && bookmark?.page == pageIndex
                            ? bookmark?.region
                            : null,
                        config: config,
                        zoomed: zoomed,
                        // 布局实时跟随窗口，位图目标尺寸等窗口停稳再更新。
                        layoutSize: _decodeViewportSize,
                      ),
                    ),
                  );

                  if (usesContentHeight) return child;
                  return SizedBox(height: constraints.maxHeight, child: child);
                },
              ),
            );
          },
        ),
      ),
    );
  }

  // Provide room for the selected point to reach the top even at chapter end.
  double _bookmarkEndPadding(ReaderViewportPosition position, int pageCount) {
    final height = renderedPageHeight(position.pageIndex);
    if (height == null) return 0;
    var remaining = viewportSize.height - height * (1 - position.pageFraction);
    for (
      var page = position.pageIndex + 1;
      page < pageCount && remaining > 0;
      page++
    ) {
      final nextHeight = renderedPageHeight(page);
      if (nextHeight == null) break;
      remaining -= nextHeight;
    }
    return remaining.clamp(0, viewportSize.height);
  }
}
