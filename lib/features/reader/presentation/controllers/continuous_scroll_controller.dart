import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../domain/entities/reader_config.dart';
import '../providers/reader_controller.dart';
import '../reader_debug_log.dart';
import '../reader_image_utils.dart';
import '../reader_scroll_physics.dart' show readerPageTurnCurve;
import '../reader_viewport_position.dart';

/// [ContinuousScroll] 提供的宿主能力。
///
/// 控制器不持有 BuildContext / WidgetRef / mounted，
/// 全部通过 host 回读，避免 State 与算法双向 import。
abstract interface class ContinuousScrollHost {
  bool get mounted;

  ReaderSession get readerSession;

  ReaderController get reader;

  int get crossAxisCount;

  Size get viewportSize;

  double get devicePixelRatio;

  /// 进行中的拖动 pointerId；-1 表示无。
  int get activeDragPointerId;

  ScrollPosition? get scrollPosition;

  Future<Uint8List> readPageBytes((String chapterPath, int pageIndex) key);

  Future<Size> readPageDimensions((String chapterPath, int pageIndex) key);

  /// 与当前列表真实布局一致的行高；尺寸未知时不采样占位位置。
  double? renderedPageHeight(int pageIndex);

  Future<double?> ensureRenderedPageHeight(int pageIndex);
}

/// 连续滚动的视口同步 / 程序跳转 / 预热 / 重锚定。
///
/// 只负责「页码 ↔ 行」的算法与定时器；
/// 手势识别、ScrollPosition 捕获、列表构建仍在 [ContinuousScrollState]。
class ContinuousScrollController {
  ContinuousScrollController({required this.host});

  final ContinuousScrollHost host;

  final ItemScrollController itemScrollController = ItemScrollController();
  final ItemPositionsListener positionsListener =
      ItemPositionsListener.create();

  Timer? _viewportSyncTimer;
  Timer? _metricsSettleTimer;
  Timer? _warmTimer;
  bool _coverOpening = false;
  bool _metricsChanging = false;
  int? _currentRow;
  int? _lastRequestedRow;
  int? _pendingViewportPage;
  ReaderViewportPosition? _pendingViewportPosition;
  int? _pendingViewportChapter;
  int? _pendingViewportRevision;

  /// 滚动回写的一次性标记：flush 提交的页码由此产生，
  /// 视口本来就是该页码的来源，[syncToPage] 不应再跳转。
  int? _viewportSyncedPage;
  int _boundChapterIndex = -1;
  int _boundPositionRevision = -1;
  int _initialScrollIndex = 0;
  double _initialAlignment = 0;
  int _programmaticScrollEpoch = 0;
  List<List<int>> _singlePageRows = const [];

  int get initialScrollIndex => _initialScrollIndex;
  double get initialAlignment => _initialAlignment;

  /// 列表因元数据重载暂时卸载时，下一次挂载应从最新草稿重新定位。
  void prepareForListRecreation() {
    _programmaticScrollEpoch++;
    _idleWarmEpoch++;
    _warmTimer?.cancel();
    _boundChapterIndex = -1;
    _boundPositionRevision = -1;
    _currentRow = null;
    _lastRequestedRow = null;
    _viewportSyncedPage = null;
    _scheduledProgrammaticRow = null;
    _pendingViewportPage = null;
    _viewportSyncTimer?.cancel();
    _viewportSyncTimer = null;
  }

  /// 首帧直接使用真实行高定位，避免先显示页首再进行第二段跳转。
  void prepareInitialPosition(ReaderSession session) {
    if (_boundChapterIndex == session.chapterIndex || session.pages.isEmpty) {
      return;
    }
    _boundChapterIndex = session.chapterIndex;
    _boundPositionRevision = session.positionRevision;
    final position = session.isPreviewing
        ? null
        : host.reader.currentViewportPosition;
    final page = position?.pageIndex ?? session.displayPageIndex;
    final row = _rowForPage(page, session.pages.length);
    _initialScrollIndex = row < 0 ? 0 : row;
    _initialAlignment = position == null
        ? 0
        : viewportAlignmentFor(
            position: position,
            pageHeight: host.renderedPageHeight(page) ?? 0,
            viewportHeight: host.viewportSize.height,
          );
    _currentRow = _initialScrollIndex;
    _lastRequestedRow = _initialScrollIndex;
    _viewportSyncedPage = null;
    _pendingProgrammaticRow = null;
    _scheduledProgrammaticRow = null;
    _scheduleImageWarmup();
  }

  /// 用户是否正在滚动（拖动 / 惯性滑动中）。
  ///
  /// 滚动期间任何程序跳转（jumpTo）都会与手指竞争、把内容弹走，
  /// 这是「向上回滚跳页」的最后防线：滚动中一律不跳，等停稳再同步。
  bool _userScrolling = false;

  /// 最近一次滚动方向（true = 向上回看），停稳后补齐预热用
  bool _lastScrollBackward = false;

  /// idle 提交去重标记（一帧内多次 idle 通知只提交一次）
  bool _idleCommitScheduled = false;

  /// idle 重活代数：新手指按下时 +1，作废尚未开始的预热/预解码。
  int _idleWarmEpoch = 0;

  /// 滚动中被延迟的程序翻页目标行：停稳（idle）后补执行；
  /// 其后若用户又滚到别的行则作废。
  int? _pendingProgrammaticRow;

  /// 已排入帧末的程序滚动目标行：同一帧内 LayoutBuilder 可能多次
  /// 调用 [syncToPage]，避免第二次把动画覆盖成瞬时 jumpTo。
  int? _scheduledProgrammaticRow;

  bool get metricsChanging => _metricsChanging;

  bool get userScrolling => _userScrolling;

  bool get lastScrollBackward => _lastScrollBackward;

  int? get currentRow => _currentRow;

  void attach() {
    positionsListener.itemPositions.addListener(handlePositionsChanged);
  }

  void dispose() {
    _programmaticScrollEpoch++;
    _idleWarmEpoch++;
    _warmTimer?.cancel();
    positionsListener.itemPositions.removeListener(handlePositionsChanged);
    _viewportSyncTimer?.cancel();
    _metricsSettleTimer?.cancel();
    _singlePageRows = const [];
  }

  /// 行集合：单列 = 每页一行；双列 = spread 配对（封面单独一行）
  List<List<int>> rowsOf(int pageCount) {
    if (host.crossAxisCount == 1) {
      // Position notifications run every scroll frame. Reuse this lightweight
      // page-to-row mapping instead of allocating an entire chapter each time.
      if (_singlePageRows.length != pageCount) {
        _singlePageRows = List.unmodifiable([
          for (var i = 0; i < pageCount; i++) List<int>.unmodifiable([i]),
        ]);
      }
      return _singlePageRows;
    }
    return host.readerSession.spreads;
  }

  int _rowForPage(int page, int pageCount) {
    if (host.crossAxisCount == 1) {
      // Avoid scanning all preceding pages on every progress update. Deep
      // positions in a long chapter must cost the same as its first page.
      return page >= 0 && page < pageCount ? page : -1;
    }
    return rowsOf(pageCount).indexWhere((entry) => entry.contains(page));
  }

  /// 在实际视口尺寸变化、列表应用新行高之前校正。窗口事件由布局合并，
  /// 页面进度与解码目标在尺寸停稳后再同步。
  void resizeViewport({required VoidCallback onSettled}) {
    _programmaticScrollEpoch++;
    _idleWarmEpoch++;
    _metricsChanging = true;
    _viewportSyncTimer?.cancel();
    _viewportSyncTimer = null;
    _pendingViewportPage = null;
    _metricsSettleTimer?.cancel();
    _metricsSettleTimer = Timer(readerResizeSettleDelay, () {
      _metricsSettleTimer = null;
      if (!host.mounted) return;
      _metricsChanging = false;
      handlePositionsChanged();
      onSettled();
    });
    _reanchorViewport();
  }

  /// 尺寸变化后的首帧布局前，把视口重新锚定到当前行。
  ///
  /// 连续模式的行高随视口宽度联动，窗口尺寸变化时旧的像素级滚动偏移
  /// 会被原样留给新布局；偏移远超新的内容范围时，
  /// UnboundedRenderViewport 的布局修正循环（sliver 修正与
  /// applyContentDimensions 修正互相反向）可能无法收敛，抛出
  /// "exceeded its maximum number of layout cycles"。
  /// jumpTo 会把内部偏移归零并以当前行重新居中，消除陈旧偏移。
  void _reanchorViewport() {
    if (!host.mounted || !itemScrollController.isAttached) return;
    // _currentRow 为空说明尚未完成首次布局，不存在陈旧偏移。
    final row = _currentRow;
    if (row == null) return;
    final session = host.readerSession;
    final rows = rowsOf(session.pages.length);
    if (session.pages.isEmpty || row < 0 || row >= rows.length) return;

    final position = session.isPreviewing
        ? null
        : host.reader.currentViewportPosition;
    if (position != null) {
      final positionRow = _rowForPage(position.pageIndex, session.pages.length);
      final height = positionRow < 0
          ? null
          : host.renderedPageHeight(position.pageIndex);
      if (height != null) {
        final alignment = viewportAlignmentFor(
          position: position,
          pageHeight: height,
          viewportHeight: host.viewportSize.height,
        );
        _lastRequestedRow = positionRow;
        itemScrollController.jumpTo(index: positionRow, alignment: alignment);
        return;
      }
    }

    // 用当前行在视口中的相对位置作为锚点，尽量不改变可视内容。
    // 监听器里的 ItemPosition 都与视口相交，itemLeadingEdge < 1。
    final positions = positionsListener.itemPositions.value;
    double? leadingEdgeOf(int index) {
      for (final position in positions) {
        if (position.index == index) return position.itemLeadingEdge;
      }
      return null;
    }

    var anchorRow = row;
    var alignment = 0.0;
    final leadingEdge = leadingEdgeOf(row);
    if (leadingEdge != null && leadingEdge >= 0) {
      alignment = leadingEdge.clamp(0.0, 1.0);
    } else if (leadingEdge != null) {
      // 行首已在视口上方（长页中部）：改用下一行的行首定位，
      // 同样能保留当前位置；下一行不可见时退回行首对齐。
      final nextLeading = leadingEdgeOf(row + 1);
      if (nextLeading != null && nextLeading >= 0 && row + 1 < rows.length) {
        anchorRow = row + 1;
        alignment = nextLeading.clamp(0.0, 1.0);
      }
    }

    _lastRequestedRow = anchorRow;
    readerDebugLog(
      '视口重锚定到第 ${anchorRow + 1} 页 align=${alignment.toStringAsFixed(2)}',
    );
    itemScrollController.jumpTo(index: anchorRow, alignment: alignment);
  }

  /// 程序滚动动画曲线（左右点击 / 快捷键翻一页）。
  /// 时长由 config.pageTurnAnimMs 配置，默认 800ms。
  static const Curve pageTurnCurve = readerPageTurnCurve;

  /// 页码或章节变化时同步滚动位置（进度条拖动 / 章节切换 / 恢复进度）
  void syncToPage(ReaderSession session) {
    prepareInitialPosition(session);
    // 进入同步时读取并清空：早退路径不会残留「带动画」标记。
    final animate = host.reader.consumeAnimateProgrammaticScroll();
    final requested = session.positionRevision != _boundPositionRevision;
    _boundPositionRevision = session.positionRevision;
    final row = _rowForPage(session.displayPageIndex, session.pages.length);

    // 滚动回写：页码变化来自视口滚动，视口本来就在正确位置，
    // 任何 jumpTo 都可能与用户滚动竞争（把刚滚过的内容弹回来）。
    // 只同步行缓存，绝不动滚动位置。
    final syncedFromViewport =
        _viewportSyncedPage != null &&
        session.displayPageIndex == _viewportSyncedPage;
    _viewportSyncedPage = null;
    final fromViewport =
        syncedFromViewport || host.reader.pageChangeFromViewport;
    if (fromViewport && !requested) {
      if (row >= 0) {
        _currentRow = row;
        _lastRequestedRow = row;
      }
      return;
    }

    if (row < 0 ||
        (!requested && (row == _currentRow || row == _lastRequestedRow))) {
      return;
    }

    // 滚动进行中（拖动 / 惯性）：立即 jumpTo 会与滚动竞争把内容弹走。
    // 记下目标行，停稳（idle）后补执行；期间用户若滚到别的行则作废。
    // 进度条拖动预览（isPreviewing）例外：属于程序翻页，必须立即跳转。
    if (_userScrolling &&
        !session.isPreviewing &&
        session.bookmarkRegion == null) {
      _currentRow = row;
      _lastRequestedRow = row;
      // 只有真正的程序翻页才需要停稳后 jumpTo。
      // 若误把「视口行同步」也挂成 pending，idle 时会 jumpTo，
      // 触发 ScrollablePositionedList 主/副列表过渡；过渡期间
      // 下一次拖动完全进不了滚动（日志 pixels=-3339 即副列表指标）。
      return;
    }

    // 程序翻页（左右点击 / 进度条 / 章节切换）：立即跳转目标行，
    // 并取消在途的滚动回写（72ms 防抖），避免迟到的 flush 把
    // 程序翻页覆盖回滚动位置（点击翻页失效的根因）。
    if (_scheduledProgrammaticRow == row && !requested) return;
    _viewportSyncTimer?.cancel();
    _viewportSyncTimer = null;
    _pendingViewportPage = null;
    _pendingProgrammaticRow = null;
    _scheduledProgrammaticRow = row;
    final epoch = ++_programmaticScrollEpoch;
    _scheduleImageWarmup(
      delay: Duration(
        milliseconds: animate
            ? session.config.pageTurnAnimMs.clamp(0, 3000) + 120
            : 120,
      ),
    );
    final revision = session.positionRevision;
    final chapterId = session.currentChapter?.id;
    final position = session.isPreviewing
        ? null
        : host.reader.currentViewportPosition;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (epoch != _programmaticScrollEpoch ||
          _scheduledProgrammaticRow != row) {
        return;
      }
      _scheduledProgrammaticRow = null;
      if (!host.mounted || !itemScrollController.isAttached) return;
      final current = host.readerSession;
      if (current.positionRevision != revision ||
          current.currentChapter?.id != chapterId) {
        return;
      }
      _lastRequestedRow = row;
      // 整页翻换：目标行行首对齐视口顶部（点击左右翻页 / 拖动进度条 /
      // 跨章的预期行为——即使目标行已部分可见也要翻到该页开头）。
      // 滚动回写产生的页码变化已在 fromViewport 分支拦截，不会走到这。
      // 左右点击翻页带动画；进度条 / 换章 / 恢复进度仍瞬时。
      if (animate) {
        final ms = session.config.pageTurnAnimMs.clamp(0, 3000);
        readerDebugLog('程序翻页动画滚动到第 ${row + 1} 行（${ms}ms）');
        if (ms <= 0) {
          itemScrollController.jumpTo(index: row);
        } else {
          unawaited(
            _animateToRow(
              row,
              duration: Duration(milliseconds: ms),
              isCurrent: () =>
                  host.mounted &&
                  epoch == _programmaticScrollEpoch &&
                  host.readerSession.positionRevision == revision &&
                  host.readerSession.currentChapter?.id == chapterId,
            ),
          );
        }
      } else {
        readerDebugLog('程序翻页瞬时跳转到第 ${row + 1} 行');
        final alignment =
            position == null || position.pageIndex != current.pageIndex
            ? 0.0
            : viewportAlignmentFor(
                position: position,
                pageHeight: host.renderedPageHeight(position.pageIndex) ?? 0,
                viewportHeight: host.viewportSize.height,
              );
        if (position != null) {
          // The positions listener can still report the previous viewport
          // until the next layout installs the new image anchor.
          _scheduledProgrammaticRow = row;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (epoch == _programmaticScrollEpoch &&
                _scheduledProgrammaticRow == row) {
              _scheduledProgrammaticRow = null;
            }
          });
        }
        itemScrollController.jumpTo(index: row, alignment: alignment);
      }
    });
  }

  /// Indexed scrollTo cross-fades two lists when its target is not laid out.
  /// Keep page turns on the active list, using visible edges and only the
  /// intervening row heights to find the target's actual pixel position.
  Future<void> _animateToRow(
    int row, {
    required Duration duration,
    required bool Function() isCurrent,
  }) async {
    final offset = await _offsetToRow(row, isCurrent: isCurrent);
    if (!isCurrent() || !itemScrollController.isAttached) return;
    final position = host.scrollPosition;
    if (offset == null || position == null) {
      // A damaged page can have no trustworthy geometry. Preserve navigation
      // without introducing the list package's unrelated fade transition.
      itemScrollController.jumpTo(index: row);
      return;
    }
    if (offset.abs() < 0.5) return;
    await position.animateTo(
      position.pixels + offset,
      duration: duration,
      curve: pageTurnCurve,
    );
  }

  Future<double?> _offsetToRow(
    int row, {
    required bool Function() isCurrent,
  }) async {
    while (isCurrent()) {
      final positions = positionsListener.itemPositions.value.toList()
        ..sort((a, b) => a.index.compareTo(b.index));
      if (positions.isEmpty) return null;
      final viewportHeight = host.viewportSize.height;
      for (final position in positions) {
        if (position.index == row) {
          return position.itemLeadingEdge * viewportHeight;
        }
      }
      final forward = row > positions.last.index;
      final anchor = forward ? positions.last : positions.first;
      var offset =
          (forward ? anchor.itemTrailingEdge : anchor.itemLeadingEdge) *
          viewportHeight;
      final rows = rowsOf(host.readerSession.pages.length);
      final start = forward ? anchor.index + 1 : row;
      final end = forward ? row : anchor.index;
      int? missingPage;
      for (var index = start; index < end; index++) {
        final page = rows[index].first;
        final height = host.renderedPageHeight(page);
        if (height == null) {
          missingPage = page;
          break;
        }
        offset += forward ? height : -height;
      }
      if (missingPage == null) return offset;
      if (await host.ensureRenderedPageHeight(missingPage) == null) return null;
      if (!isCurrent()) return null;
      // The newly resolved geometry may resize visible rows. Recompute from
      // their next layout rather than applying an offset measured beforehand.
      await WidgetsBinding.instance.endOfFrame;
    }
    return null;
  }

  /// 补执行滚动期间被延迟的程序翻页（停稳后调用）。
  void resumePendingProgrammaticJump() {
    final row = _pendingProgrammaticRow;
    _pendingProgrammaticRow = null;
    if (row == null || row < 0 || !host.mounted) return;
    if (!itemScrollController.isAttached) return;
    _lastRequestedRow = row;
    // 延迟补跳用瞬时：拖动停稳后的定位不应再叠一段动画。
    itemScrollController.jumpTo(index: row);
  }

  void updateUserScrolling(bool value) {
    if (value && !_userScrolling) _idleWarmEpoch++;
    _userScrolling = value;
  }

  /// 新手指按下：让 idle 预热立刻让路。
  ///
  /// 慢滑段落之间常有几百毫秒间隔；上一段停稳后的预热/预解码
  /// 若仍在跑，会占满接下来几帧，下一段拖动整段进不了列表。
  void notifyDragStarted() {
    _programmaticScrollEpoch++;
    _idleWarmEpoch++;
  }

  bool _warmYieldedToDrag(int epoch) =>
      !host.mounted ||
      _coverOpening ||
      host.activeDragPointerId != -1 ||
      _userScrolling ||
      epoch != _idleWarmEpoch;

  void setCoverOpening(bool value) {
    if (_coverOpening == value) return;
    _coverOpening = value;
    if (value) {
      _warmTimer?.cancel();
      _idleWarmEpoch++;
    } else {
      _scheduleImageWarmup();
    }
  }

  // 书签页可能只露出很短的页尾。此时按最大可见面积切到下一页，
  // 会清掉章末补白并让列表回弹。滚离选区顶部后恢复常规判断。
  int? _alignedBookmarkRow(
    ReaderSession session,
    Iterable<ItemPosition> positions,
  ) {
    final fraction = session.pageFraction;
    if (session.bookmarkRegion == null ||
        fraction == null ||
        session.viewportFraction != 0 ||
        !session.config.usesContinuousContentHeight) {
      return null;
    }
    final row = _rowForPage(session.pageIndex, session.pages.length);
    for (final item in positions) {
      if (item.index != row) continue;
      final span = item.itemTrailingEdge - item.itemLeadingEdge;
      final top =
          (item.itemLeadingEdge + span * fraction) * host.viewportSize.height;
      return span > 0 && top.abs() <= 2 ? row : null;
    }
    return null;
  }

  void handlePositionsChanged() {
    if (!host.mounted || _metricsChanging) return;
    final session = host.readerSession;
    if (session.pages.isEmpty ||
        session.isPreviewing ||
        _scheduledProgrammaticRow != null ||
        session.positionRevision != _boundPositionRevision) {
      return;
    }
    final positions = positionsListener.itemPositions.value;
    final row =
        _alignedBookmarkRow(session, positions) ??
        currentRowFromPositions(positions);
    if (row == null) return;
    final rows = rowsOf(session.pages.length);
    if (row < 0 || row >= rows.length) return;
    final page = rows[row].first;
    ReaderViewportPosition? anchor;
    for (final position in positions) {
      if (position.index != row) continue;
      final height = host.renderedPageHeight(page);
      final actualHeight =
          (position.itemTrailingEdge - position.itemLeadingEdge) *
          host.viewportSize.height;
      // 异步尺寸已到但占位行尚未重排时，也不能用旧几何覆盖保存锚点。
      if (height == null || (height - actualHeight).abs() > 2) break;
      anchor = viewportPositionForItem(
        pageIndex: page,
        leadingEdge: position.itemLeadingEdge,
        trailingEdge: position.itemTrailingEdge,
      );
      break;
    }
    if (anchor != null) {
      host.reader.stageViewportPosition(
        anchor,
        chapterId: session.currentChapter!.id,
      );
      scheduleViewportSync(page, position: anchor);
    }
    if (row == _currentRow) return;

    // 翻页后用户又滚到了别的行：被延迟的程序翻页作废
    if (_pendingProgrammaticRow != null && row != _pendingProgrammaticRow) {
      _pendingProgrammaticRow = null;
    }

    final backward = _currentRow != null && row < _currentRow!;
    _lastScrollBackward = backward;
    _currentRow = row;
    _lastRequestedRow = row;
    readerDebugLog(
      '翻到第 ${rows[row].first + 1} 页'
      '${backward ? '（向上）' : '（向下）'}',
    );
    // 轻量尺寸预热：图头解析已在后台 Isolate，慢滑跨页时不再抢 UI 线程。
    // 拖动中仍只补最近 2 页；停稳后 idle 提交会走 warmViewportAhead 补齐。
    host.reader.warmScrollAhead(rows[row].first, backward: backward);
    if (anchor == null) scheduleViewportSync(page);
  }

  void scheduleViewportSync(int pageIndex, {ReaderViewportPosition? position}) {
    _pendingViewportPage = pageIndex;
    _pendingViewportPosition = position;
    _pendingViewportChapter = host.readerSession.currentChapter?.id;
    _pendingViewportRevision = host.readerSession.positionRevision;
    // 真防抖：慢滚中最佳行在相邻行间抖动（14→15→14）时，
    // 中间态页码不该被提交（页码/进度条会来回跳），
    // 停稳 72ms 后只提交最后一次；用户停手时 idle 通知兜底 flush。
    _viewportSyncTimer?.cancel();
    _viewportSyncTimer = Timer(
      const Duration(milliseconds: 72),
      flushViewportSync,
    );
  }

  /// 用户停手后的页码提交。
  ///
  /// 行高在滚动中异步就绪（尺寸解码 / 进出渲染窗口）时，
  /// `UnboundedRenderViewport.performLayout → applyContentDimensions`
  /// 会在**布局期间**同步派发 idle 通知；此时直接改 provider state
  /// 会抛「Tried to modify a provider while the widget tree was building」，
  /// 且提交引发的渲染窗口重算会与未完成的布局互相放大（视口弹跳）。
  /// 统一推迟到帧末执行，一帧内多次 idle 只提交一次。
  /// 停稳后补齐窗口周边尺寸预热，并预解码即将进入视口的页面。
  ///
  /// 首次显示大图时的 raster 解码会掉帧；慢速滚动时帧间隔大、
  /// 手指还按在屏上，体感就是「断触」。把解码挪到 idle 完成。
  void scheduleIdleCommit() {
    if (_idleCommitScheduled) return;
    _idleCommitScheduled = true;
    readerDebugLog('手指停稳，提交进度');
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _idleCommitScheduled = false;
      if (!host.mounted || _metricsChanging) return;
      handlePositionsChanged();
      flushViewportSync();
      final controller = host.reader;
      controller.commitCurrentPage();
      _scheduleImageWarmup(warmDimensions: true);
      resumePendingProgrammaticJump();
    });
  }

  void _scheduleImageWarmup({
    bool warmDimensions = false,
    Duration delay = const Duration(milliseconds: 120),
  }) {
    if (_coverOpening) return;
    _warmTimer?.cancel();
    final epoch = ++_idleWarmEpoch;
    _warmTimer = Timer(delay, () {
      if (_warmYieldedToDrag(epoch) || _metricsChanging) return;
      final session = host.readerSession;
      if (session.isPreviewing || session.pageIndex < 0) return;
      if (warmDimensions) {
        host.reader.warmViewportAhead(
          session.pageIndex,
          backward: _lastScrollBackward,
        );
      }
      unawaited(precacheUpcomingPages(session, epoch: epoch));
    });
  }

  /// Prepare the nearest page beyond each visible edge. At a chapter boundary,
  /// both slots go to the available side. The last scroll direction goes first.
  Future<void> precacheUpcomingPages(
    ReaderSession session, {
    required int epoch,
  }) async {
    final chapter = session.currentChapter;
    final config = session.config;
    if (chapter == null ||
        !config.isVerticalScroll ||
        _warmYieldedToDrag(epoch)) {
      return;
    }
    if (config.autoCrop ||
        !config.margins.isZero ||
        config.fit == PageFit.original) {
      return;
    }

    final rows = rowsOf(session.pages.length);
    var first = session.pageIndex;
    var last = first;
    for (final item in positionsListener.itemPositions.value) {
      if (item.itemTrailingEdge <= 0 ||
          item.itemLeadingEdge >= 1 ||
          item.index < 0 ||
          item.index >= rows.length) {
        continue;
      }
      final row = rows[item.index];
      if (row.first < first) first = row.first;
      if (row.last > last) last = row.last;
    }
    final step = _lastScrollBackward ? -1 : 1;
    final ahead = _lastScrollBackward ? first - 1 : last + 1;
    final behind = _lastScrollBackward ? last + 1 : first - 1;
    final viewport = host.viewportSize;
    final dpr = host.devicePixelRatio;
    var prepared = 0;
    for (final index in [ahead, behind, ahead + step, behind - step]) {
      if (_warmYieldedToDrag(epoch)) return;
      if (index < 0 || index >= session.pages.length) continue;
      await precacheOnePage(
        chapterPath: chapter.path,
        pageIndex: index,
        config: config,
        viewport: viewport,
        devicePixelRatio: dpr,
        epoch: epoch,
      );
      if (++prepared == 2) break;
    }
  }

  Future<void> precacheOnePage({
    required String chapterPath,
    required int pageIndex,
    required ReaderConfig config,
    required Size viewport,
    required double devicePixelRatio,
    int epoch = -1,
  }) async {
    // 真正开始占 UI 线程前再让路一次：await 期间手指可能已经按下。
    if (epoch >= 0 && _warmYieldedToDrag(epoch)) return;
    final sw = Stopwatch()..start();
    try {
      final key = (chapterPath, pageIndex);
      final bytes = await host.readPageBytes(key);
      if (epoch >= 0 && _warmYieldedToDrag(epoch)) return;

      final dimensions = config.fit == PageFit.smart
          ? await host.readPageDimensions(key)
          : null;
      if (epoch >= 0 && _warmYieldedToDrag(epoch)) return;
      final boxFit = readerPageBoxFit(config.fit, displaySize: dimensions);
      if (boxFit == null) return;

      final decode = readerDecodeSizeFor(
        layoutSize: viewport,
        devicePixelRatio: devicePixelRatio,
        fit: boxFit,
        quality: PageDecodeQuality.normal,
      );
      final provider = readerImageProvider(
        bytes,
        cacheWidth: decode?.cacheWidth,
        cacheHeight: decode?.cacheHeight,
      );
      await precacheReaderImage(provider);
      final ms = sw.elapsedMilliseconds;
      if (ms >= 80) {
        readerDebugLog('第 ${pageIndex + 1} 页预解码偏慢：${ms}ms');
      }
    } catch (e) {
      readerDebugLog('第 ${pageIndex + 1} 页预解码失败');
    }
  }

  void flushViewportSync() {
    final pageIndex = _pendingViewportPage;
    final position = _pendingViewportPosition;
    final chapterId = _pendingViewportChapter;
    final revision = _pendingViewportRevision;
    _viewportSyncTimer?.cancel();
    _viewportSyncTimer = null;
    _pendingViewportPage = null;
    _pendingViewportPosition = null;
    if (pageIndex == null || !host.mounted) return;
    final session = host.readerSession;
    if (session.isPreviewing ||
        session.currentChapter?.id != chapterId ||
        session.positionRevision != revision) {
      return;
    }
    readerDebugLog('同步阅读位置到第 ${pageIndex + 1} 页');
    // 仅当页码真的会变化时标记：回写后 state 变化触发 build，
    // syncToPage 据此识别「变化来自滚动」并跳过 jumpTo。
    // 若提交页 == 当前页（state 不变、build 不重跑），不标记，
    // 避免残留标记把之后的程序翻页误判成滚动回写。
    if (pageIndex != host.readerSession.displayPageIndex) {
      _viewportSyncedPage = pageIndex;
    }
    if (position == null) {
      host.reader.syncViewportPage(pageIndex);
    } else {
      host.reader.syncViewportPosition(position, chapterId: chapterId!);
    }
  }

  /// 取视口内「可见面积最大」的行作为当前页。
  ///
  /// 中心距离启发式对超长页（行高 > 视口）不稳定：相邻两行中心可能
  /// 同时远离 / 靠近视口中线，向上回滚时最佳行在相邻行间抖动 → 跳页。
  /// 改为按可见面积（clamp 到 [0,1] 的交集高度）判定，页面只在下一行
  /// 真正占据更多视口时切换，回滚时上一页回到过半才切回，不再跳页。
  ///
  /// 另加迟滞（hysteresis）：新行的可见面积必须超过当前行一个明显
  /// 余量（5% 视口）才切换，否则任何微小的布局扰动（行高异步就绪、
  /// 窗口重算）让相邻行面积此消彼长时，提交页码会在相邻行间来回
  /// 抖动（视口 / 进度条跳回后一页）。
  int? currentRowFromPositions(Iterable<ItemPosition> positions) {
    double? bestArea;
    int? bestRow;
    double? currentRowArea;
    final currentRow = _currentRow;

    for (final position in positions) {
      final visibleTop = position.itemLeadingEdge < 0
          ? 0.0
          : position.itemLeadingEdge;
      final visibleBottom = position.itemTrailingEdge > 1
          ? 1.0
          : position.itemTrailingEdge;
      final area = visibleBottom - visibleTop;
      if (area <= 0) continue;
      if (position.index == currentRow) currentRowArea = area;
      if (bestArea == null || area > bestArea) {
        bestArea = area;
        bestRow = position.index;
      }
    }
    if (currentRow != null &&
        bestRow != null &&
        bestRow != currentRow &&
        currentRowArea != null &&
        bestArea! < currentRowArea + 0.05) {
      return currentRow;
    }
    return bestRow;
  }
}
