import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:forui/forui.dart';

import '../../data/local/keys/library_storage_keys.dart';
import 'comic_bookmarks.dart' show BookmarkColumnGroup;

const _minFraction = .28;
const _maxFraction = .72;
const _totalFlex = 1000;
const _columnGap = 20.0;

int _chapterFlex(double fraction) => (fraction * _totalFlex).round();

/// 章节和书签共享一个滚动视口，分栏调整只更新这两列的布局。
class ComicDetailColumns extends ConsumerStatefulWidget {
  const ComicDetailColumns({
    super.key,
    required this.sideBySide,
    required this.viewportWidth,
    required this.chapters,
    required this.bookmarks,
  });

  final bool sideBySide;
  final double viewportWidth;
  final Widget chapters;
  final Widget Function(double width) bookmarks;

  @override
  ConsumerState<ComicDetailColumns> createState() => _ComicDetailColumnsState();
}

class _ComicDetailColumnsState extends ConsumerState<ComicDetailColumns> {
  late final ValueNotifier<double> _chapterFraction;
  late final LocalStorage _storage;
  Timer? _saveSplitTimer;
  Future<void> _splitWrites = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _storage = ref.read(localStorageProvider);
    final saved = _storage.getDouble(LibraryStorageKeys.detailChapterFraction);
    _chapterFraction = ValueNotifier(
      saved != null && saved.isFinite
          ? saved.clamp(_minFraction, _maxFraction)
          : 165 / 265,
    );
  }

  void _resizeColumns(double fraction) {
    final next = fraction.clamp(_minFraction, _maxFraction);
    if (next == _chapterFraction.value) return;
    _chapterFraction.value = next;
    _saveSplitTimer?.cancel();
    _saveSplitTimer = Timer(const Duration(milliseconds: 300), _saveSplit);
  }

  void _saveSplit() {
    _saveSplitTimer?.cancel();
    _saveSplitTimer = null;
    final value = _chapterFraction.value;
    _splitWrites = _splitWrites.then((_) async {
      try {
        final saved = await _storage.setDouble(
          LibraryStorageKeys.detailChapterFraction,
          value,
        );
        if (!saved && mounted) AppToast.error(context, '保存分栏宽度失败');
      } catch (_) {
        if (mounted) AppToast.error(context, '保存分栏宽度失败');
      }
    });
  }

  @override
  void dispose() {
    if (_saveSplitTimer != null) _saveSplit();
    _chapterFraction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.sideBySide) {
      return SliverMainAxisGroup(
        slivers: [
          widget.chapters,
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
          widget.bookmarks(widget.viewportWidth),
        ],
      );
    }
    return _DetailSplitOverlay(
      handle: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _columnGap / 2),
        child: _DetailSplitHandle(
          fraction: _chapterFraction,
          onChanged: _resizeColumns,
        ),
      ),
      sliver: ValueListenableBuilder<double>(
        valueListenable: _chapterFraction,
        builder: (context, fraction, _) {
          final chapterFlex = _chapterFlex(fraction);
          final bookmarkFlex = _totalFlex - chapterFlex;
          final bookmarkWidth =
              (widget.viewportWidth - _columnGap) / _totalFlex * bookmarkFlex;
          return BookmarkColumnGroup(
            slivers: [
              SliverCrossAxisExpanded(
                flex: chapterFlex,
                sliver: widget.chapters,
              ),
              const SliverConstrainedCrossAxis(
                maxExtent: _columnGap,
                sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
              ),
              SliverCrossAxisExpanded(
                flex: bookmarkFlex,
                sliver: widget.bookmarks(bookmarkWidth),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 分隔柄只覆盖两栏当前可见区域，不占据滚动高度或影响列表懒加载。
class _DetailSplitOverlay extends MultiChildRenderObjectWidget {
  _DetailSplitOverlay({required Widget sliver, required Widget handle})
    : super(children: [sliver, handle]);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDetailSplitOverlay();
}

class _DetailSplitParentData extends ParentData
    with ContainerParentDataMixin<RenderObject> {
  Offset paintOffset = Offset.zero;
}

class _RenderDetailSplitOverlay extends RenderSliver
    with
        ContainerRenderObjectMixin<RenderObject, _DetailSplitParentData>,
        RenderSliverHelpers {
  RenderSliver get _content => firstChild! as RenderSliver;
  RenderBox get _handle => lastChild! as RenderBox;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! _DetailSplitParentData) {
      child.parentData = _DetailSplitParentData();
    }
  }

  @override
  void performLayout() {
    assert(constraints.axisDirection == AxisDirection.down);
    assert(constraints.growthDirection == GrowthDirection.forward);
    _content.layout(constraints, parentUsesSize: true);
    geometry = _content.geometry;
    if (geometry!.scrollOffsetCorrection != null) return;

    final height = geometry!.paintExtent.clamp(0.0, 24.0);
    _handle.layout(
      BoxConstraints.tightFor(
        width: constraints.crossAxisExtent,
        height: height,
      ),
      parentUsesSize: true,
    );
    (_handle.parentData! as _DetailSplitParentData).paintOffset = Offset(
      0,
      geometry!.paintOrigin + (geometry!.paintExtent - height) / 2,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!geometry!.visible) return;
    context.paintChild(_content, offset);
    final handleData = _handle.parentData! as _DetailSplitParentData;
    context.paintChild(_handle, offset + handleData.paintOffset);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) =>
      hitTestBoxChild(
        BoxHitTestResult.wrap(result),
        _handle,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      ) ||
      _content.hitTest(
        result,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      );

  @override
  double childMainAxisPosition(RenderObject child) =>
      (child.parentData! as _DetailSplitParentData).paintOffset.dy;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    final offset = (child.parentData! as _DetailSplitParentData).paintOffset;
    transform.translateByDouble(offset.dx, offset.dy, 0, 1);
  }
}

/// 使用组件库分隔柄调整比例；章节和书签仍由外层 sliver 懒加载。
class _DetailSplitHandle extends StatefulWidget {
  const _DetailSplitHandle({required this.fraction, required this.onChanged});

  final ValueNotifier<double> fraction;
  final ValueChanged<double> onChanged;

  @override
  State<_DetailSplitHandle> createState() => _DetailSplitHandleState();
}

class _DetailSplitHandleState extends State<_DetailSplitHandle> {
  late int _initialFlex;
  double? _lastWidth;

  void _resized(List<FResizableRegionData> regions) {
    final first = regions.firstWhere((region) => region.index == 0);
    widget.onChanged(first.extent.current / first.extent.total);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    key: const ValueKey('comic-detail-split-handle'),
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      if (_lastWidth != width) {
        _lastWidth = width;
        _initialFlex = _chapterFlex(widget.fraction.value);
      }
      // Recompute both extents from the same ratio as the sliver columns.
      // Retain the handle's controller and focus when the window is resized.
      final chapterWidth = width * _initialFlex / _totalFlex;
      final minWidth = width * _minFraction;
      return FResizable(
        axis: Axis.horizontal,
        crossAxisExtent: 24,
        hitRegionExtent: 20,
        control: FResizableControl.managed(onResizeUpdate: _resized),
        semanticFormatterCallback: (first, second) =>
            '章节目录 ${(first.extent.current / first.extent.total * 100).round()}%，书签 ${(second.extent.current / second.extent.total * 100).round()}%',
        children: [
          FResizableRegion.fixed(
            extent: chapterWidth,
            minExtent: minWidth,
            builder: (_, _, _) => const SizedBox.shrink(),
          ),
          FResizableRegion.fixed(
            extent: width - chapterWidth,
            minExtent: minWidth,
            builder: (_, _, _) => const SizedBox.shrink(),
          ),
        ],
      );
    },
  );
}
