import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/domain/entities/reading_progress.dart';
import '../../domain/entities/reader_config.dart';
import '../../domain/entities/reader_spread_layout.dart';
import '../providers/reader_controller.dart';
import '../reader_image_utils.dart';
import '../reader_scroll_physics.dart';
import '../widgets/page_image.dart';
import '../widgets/reader_opening_frame.dart';
import '../widgets/tap_zones.dart';

/// 分页阅读：PageView 按屏幕分组，进度和收藏始终使用物理页码。
class SinglePageView extends ConsumerStatefulWidget {
  const SinglePageView({super.key});

  @override
  ConsumerState<SinglePageView> createState() => SinglePageViewState();
}

class SinglePageViewState extends ConsumerState<SinglePageView> {
  PageController? _controller;
  final _retiredControllers = <PageController>[];
  List<List<int>> _spreads = const [];
  List<ReadingPagePart> _spreadParts = const [];
  String? _chapterPath;
  (int, ReadingPagePart)? _lastPosition;
  int _viewGeneration = 0;
  int _navigationRevision = 0;
  int? _programmaticTarget;
  (int, ReaderMode, bool)? _pendingViewport;
  Size? _layoutViewport;
  Size? _decodeViewport;
  Timer? _decodeResizeTimer;

  void _replaceController(int initialSpread) {
    final old = _controller;
    _controller = PageController(initialPage: initialSpread);
    _viewGeneration++;
    _navigationRevision++;
    _programmaticTarget = null;
    if (old == null) return;
    _retiredControllers.add(old);
    // 等旧 PageView 卸载后释放，异步回调由 generation 丢弃。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_retiredControllers.remove(old)) old.dispose();
    });
  }

  @override
  void dispose() {
    _decodeResizeTimer?.cancel();
    _controller?.dispose();
    for (final controller in _retiredControllers) {
      controller.dispose();
    }
    _retiredControllers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opening = ReaderOpeningFrame.maybeOf(context)?.inFlight ?? false;
    final session = ref.watch(readerControllerProvider);
    final chapter = session.currentChapter;
    if (chapter == null || session.pages.isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final decodeViewport = _decodeViewportFor(constraints.biggest);
        final wide =
            constraints.maxWidth >= 840 &&
            constraints.maxWidth > constraints.maxHeight;
        _reportViewport(session, wide);
        final config = session.config;
        // 独立构造的测试/嵌入会话可能没有缓存，仍使用相同分组规则。
        final layout = session.spreadIndexByPage.length == session.pages.length
            ? null
            : ReaderSpreadLayout.build(
                pageCount: session.pages.length,
                doublePage: session.usesDoublePage,
                coverAlone: config.coverAlone,
                widePages: session.widePages,
                pairingStarts: session.pairingStartPages,
                splitWidePages: session.usesSplitPages,
                direction: config.direction,
              );
        final spreads = layout?.spreads ?? session.spreads;
        final indices = layout?.spreadIndexByPage ?? session.spreadIndexByPage;
        final parts = layout?.spreadParts ?? session.spreadParts;
        final physical = session.displayPageIndex.clamp(
          0,
          session.pages.length - 1,
        );
        final part = session.displayPagePart;
        var spreadIndex = indices[physical];
        for (
          var index = spreadIndex;
          index < spreads.length && spreads[index].contains(physical);
          index++
        ) {
          if (_partAt(parts, index) == part) {
            spreadIndex = index;
            break;
          }
        }
        if (_controller == null ||
            _chapterPath != chapter.path ||
            !_sameSpreads(_spreads, spreads) ||
            !_sameParts(_spreadParts, parts)) {
          _chapterPath = chapter.path;
          _spreads = spreads;
          _spreadParts = parts;
          _lastPosition = (physical, part);
          _replaceController(spreadIndex);
        } else if (_lastPosition != (physical, part)) {
          _lastPosition = (physical, part);
          final animate = ref
              .read(readerControllerProvider.notifier)
              .consumeAnimateProgrammaticScroll();
          if (_controller!.hasClients &&
              (_controller!.page != spreadIndex.toDouble() ||
                  (_programmaticTarget != null &&
                      _programmaticTarget != spreadIndex))) {
            _goToSpread(spreadIndex, config.pageTurnAnimMs, animate: animate);
          }
        }

        final generation = _viewGeneration;
        final rtl = config.direction == ReadingDirection.rtl;
        return PageView.builder(
          key: ValueKey((chapter.path, generation)),
          controller: _controller,
          scrollDirection: config.direction == ReadingDirection.vertical
              ? Axis.vertical
              : Axis.horizontal,
          reverse: rtl,
          physics: const PinchAwareScrollPhysics(parent: PageScrollPhysics()),
          // 展开后再预布局前后各一屏，开书时只构建当前整屏（含双页）。
          allowImplicitScrolling: !opening,
          itemCount: spreads.length,
          onPageChanged: (index) {
            if (generation != _viewGeneration || _programmaticTarget != null) {
              return;
            }
            final page = spreads[index].first;
            final part = _partAt(parts, index);
            _lastPosition = (page, part);
            ref
                .read(readerControllerProvider.notifier)
                .syncViewportFrame(page, part);
          },
          itemBuilder: (context, index) {
            final spread = spreads[index];
            final part = _partAt(parts, index);
            final visualPages = rtl ? spread.reversed.toList() : spread;
            final decodeSize = Size(
              decodeViewport.width / visualPages.length,
              decodeViewport.height,
            );
            return TapZones(
              pageAtPosition: (position, size) =>
                  visualPages[(position.dx / size.width * visualPages.length)
                      .floor()
                      .clamp(0, visualPages.length - 1)],
              child: Row(
                textDirection: TextDirection.ltr,
                children: [
                  for (final page in visualPages)
                    Expanded(
                      key: ValueKey((chapter.path, page, part)),
                      child: PageImage(
                        key: ValueKey((
                          chapter.path,
                          page,
                          part,
                          page == session.pageIndex &&
                                  session.bookmarkRegion != null &&
                                  !session.isPreviewing
                              ? session.positionRevision
                              : null,
                        )),
                        chapterPath: chapter.path,
                        pageIndex: page,
                        pagePart: part,
                        bookmarkRegion:
                            page == session.pageIndex && !session.isPreviewing
                            ? session.bookmarkRegion
                            : null,
                        config: config,
                        zoomed: session.zoomed,
                        layoutSize: decodeSize,
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Size _decodeViewportFor(Size viewport) {
    if (_layoutViewport != viewport) {
      _layoutViewport = viewport;
      _decodeViewport ??= viewport;
      _decodeResizeTimer?.cancel();
      // 页面实时布局，停稳后用最终尺寸更新位图解码目标。
      if (_decodeViewport != viewport) {
        _decodeResizeTimer = Timer(readerResizeSettleDelay, () {
          _decodeResizeTimer = null;
          setState(() => _decodeViewport = viewport);
        });
      }
    }
    return _decodeViewport!;
  }

  void _reportViewport(ReaderSession session, bool wide) {
    if (session.wideViewport == wide) {
      _pendingViewport = null;
      return;
    }
    final report = (session.currentChapter!.id, session.config.mode, wide);
    if (_pendingViewport == report) return;
    _pendingViewport = report;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingViewport != report) return;
      _pendingViewport = null;
      final current = ref.read(readerControllerProvider);
      if (current.currentChapter?.id != report.$1 ||
          current.config.mode != report.$2) {
        return;
      }
      ref.read(readerControllerProvider.notifier).setWideViewport(report.$3);
    });
  }

  void _goToSpread(int index, int animationMs, {required bool animate}) {
    final generation = _viewGeneration;
    final revision = ++_navigationRevision;
    _programmaticTarget = index;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted ||
          generation != _viewGeneration ||
          revision != _navigationRevision) {
        return;
      }
      final controller = _controller;
      if (controller == null || !controller.hasClients) {
        _programmaticTarget = null;
        return;
      }
      final ms = animationMs.clamp(0, 3000);
      try {
        if (animate && ms > 0) {
          await controller.animateToPage(
            index,
            duration: Duration(milliseconds: ms),
            curve: readerPageTurnCurve,
          );
        } else {
          controller.jumpToPage(index);
        }
      } finally {
        if (mounted &&
            generation == _viewGeneration &&
            revision == _navigationRevision) {
          _programmaticTarget = null;
          // 动画被拖动打断时，实际落点可能是此前忽略的中间组。
          // 成功到目标时不改组内物理锚页（滑条可定位第二页）。
          final actual = controller.hasClients
              ? controller.page?.round()
              : null;
          if (actual != null &&
              actual != index &&
              actual >= 0 &&
              actual < _spreads.length) {
            final page = _spreads[actual].first;
            final part = _partAt(_spreadParts, actual);
            _lastPosition = (page, part);
            ref
                .read(readerControllerProvider.notifier)
                .syncViewportFrame(page, part);
          }
        }
      }
    });
  }

  static bool _sameSpreads(List<List<int>> a, List<List<int>> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].length != b[i].length) return false;
      for (var j = 0; j < a[i].length; j++) {
        if (a[i][j] != b[i][j]) return false;
      }
    }
    return true;
  }

  static ReadingPagePart _partAt(List<ReadingPagePart> parts, int index) =>
      index >= 0 && index < parts.length ? parts[index] : ReadingPagePart.full;

  static bool _sameParts(List<ReadingPagePart> a, List<ReadingPagePart> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
