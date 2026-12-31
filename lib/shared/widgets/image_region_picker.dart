import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import 'app_icons.dart';
import 'app_slider.dart';
import 'app_ui.dart';
import 'image_region_preview.dart';

part 'image_region_picker_strip.dart';

typedef ImageRegionSelection = ({
  Rect rect,
  double? aspectRatio, // Older saved crops can omit their aspect ratio.
  int firstPage,
  int? secondPage,
  Axis axis,
});

typedef _CropLayout = ({int lower, int upper, Axis axis});
typedef _CropDraft = ({Rect region, bool changed, bool reverse});
typedef _CropSource = ({
  Rect region,
  List<int> pages,
  Axis axis,
  double? canvasAspect,
  List<Size>? sizes,
});

typedef _RegionEditor = ({
  String title,
  String saveLabel,
  Widget details,
  Future<String?> Function(ImageRegionSelection?) onSave,
  bool requireSelection,
});

const _fullRegion = Rect.fromLTWH(0, 0, 1, 1);
const _selectionCorners = [
  Alignment.topLeft,
  Alignment.topRight,
  Alignment.bottomLeft,
  Alignment.bottomRight,
];

/// Selects a normalized rectangle over the complete source page or page pair.
Future<ImageRegionSelection?> showImageRegionPicker({
  required BuildContext context,
  required int page,
  required Future<Uint8List> Function(int page) readPage,
  Future<Size> Function(int page)? readPageSize,
  int? pageCount,
  bool hasPrevious = false,
  bool hasNext = false,
  bool reverseHorizontal = false,
  ImageRegionSelection? initial,
}) => showUiDialog<ImageRegionSelection>(
  context: context,
  enableDrag: false,
  builder: (_) => _ImageRegionPicker(
    page: page,
    readPage: readPage,
    readPageSize: readPageSize,
    pageCount: pageCount,
    hasPrevious: hasPrevious,
    hasNext: hasNext,
    reverseHorizontal: reverseHorizontal,
    initial: initial,
  ),
);

class _ImageRegionPicker extends StatefulWidget {
  const _ImageRegionPicker({
    required this.page,
    required this.readPage,
    this.readPageSize,
    this.pageCount,
    required this.hasPrevious,
    required this.hasNext,
    required this.reverseHorizontal,
    required this.initial,
    this.editor,
  });

  final int page;
  final int? pageCount;
  final Future<Uint8List> Function(int page) readPage;
  final Future<Size> Function(int page)? readPageSize;
  final bool hasPrevious, hasNext, reverseHorizontal;
  final ImageRegionSelection? initial;
  final _RegionEditor? editor;

  @override
  State<_ImageRegionPicker> createState() => _ImageRegionPickerState();
}

/// Edits a source selection and related fields in a single dialog.
class ImageRegionEditor extends StatelessWidget {
  const ImageRegionEditor({
    super.key,
    required this.page,
    required this.readPage,
    this.readPageSize,
    this.pageCount,
    this.hasPrevious = false,
    this.hasNext = false,
    this.reverseHorizontal = false,
    this.initial,
    required this.title,
    required this.saveLabel,
    required this.details,
    required this.onSave,
    this.requireSelection = false,
  });

  final int page;
  final int? pageCount;
  final Future<Uint8List> Function(int page) readPage;
  final Future<Size> Function(int page)? readPageSize;
  final bool hasPrevious, hasNext, reverseHorizontal;
  final ImageRegionSelection? initial;
  final String title, saveLabel;
  final Widget details;

  /// A null selection uses the default cover. Return an error to keep editing.
  final Future<String?> Function(ImageRegionSelection?) onSave;
  final bool requireSelection;

  @override
  Widget build(BuildContext context) => _ImageRegionPicker(
    page: page,
    readPage: readPage,
    readPageSize: readPageSize,
    pageCount: pageCount,
    hasPrevious: hasPrevious,
    hasNext: hasNext,
    reverseHorizontal: reverseHorizontal,
    initial: initial,
    editor: (
      title: title,
      saveLabel: saveLabel,
      details: details,
      onSave: onSave,
      requireSelection: requireSelection,
    ),
  );
}

class _ImageRegionPickerState extends State<_ImageRegionPicker>
    with TickerProviderStateMixin {
  double get _maxZoom {
    if (_pages.length <= 2 || _stageImage.isEmpty) return 16.0;
    // A whole chapter may fit as a very thin strip at 1×. Individual pages
    // must remain editable at reading size however many the cover contains.
    final breadthScale = _axis == Axis.vertical
        ? _stageSize.width / _stageImage.width
        : _stageSize.height / _stageImage.height;
    return math.max(16.0, breadthScale * 2);
  }

  static const _stageInset = 12.0;
  static const _focusDelay = Duration(milliseconds: 1200);

  final _transform = TransformationController();
  late final AnimationController _focusAnimation;
  Timer? _focusTimer;
  Timer? _detailTimer;
  late Matrix4Tween _focusTween;
  final _sources = <int, Future<RegionImage>>{};
  final _sourceBytes = <int, Uint8List>{};
  // Single-page and manual two-page layouts reuse the same three nearby
  // bitmaps. Extended ranges retain only geometry and viewport previews.
  final _measured = <int, Future<Size>>{};
  final _basePages = <int, RegionImage>{};
  (int, Uint8List)? _lastMeasuredPage;
  _PickerStrip? _strip;
  List<Size>? _sizes;
  List<RegionImage>? _images;
  ui.Image? _detailImage;
  Rect _detailRegion = Rect.zero;
  int _detailGeneration = 0;
  double _pixelRatio = 1;
  Size _stageSize = Size.zero;
  Rect _stageImage = Rect.zero;
  int _loadGeneration = 0;
  bool _failed = false;
  bool _closing = false;
  bool _showDetails = false;
  bool _saving = false;
  bool _cropChanged = false;
  String? _saveError;
  late ImageRegionSelection? _fallbackCrop = widget.initial;
  late ImageRegionSelection? _lastAvailableCrop = widget.initial;
  final _drafts = <_CropLayout, _CropDraft>{};
  // Keep the source of a projection until the destination images are ready.
  // Rapid menu changes can skip a layout before it ever has valid geometry.
  _CropSource? _pendingProjection;
  late List<int> _pages;
  bool get _paired => _pages.length > 1;
  bool get _reversePair => _pages.first > _pages.last;
  int get _lower => math.min(_pages.first, _pages.last);
  int get _upper => math.max(_pages.first, _pages.last);
  bool _adjustingSelection = true;
  Axis _axis = Axis.vertical;
  Ticker? _edgeTicker;
  Duration _lastEdgeTick = Duration.zero;
  int _dragGeneration = 0;
  int? _loadingEdge, _failedEdge;
  Offset? _dragPointer;
  late List<int> _dragStartPages;
  late List<Size> _dragStartSizes;
  late Offset _dragStartPoint;
  late Rect _dragStartRegion;
  late Axis _dragStartAxis;
  late Matrix4 _dragStartTransform;
  Rect _region = _fullRegion;
  ({Rect region, Offset origin, Alignment? corner})? _selectionDrag;
  MouseCursor _selectionCursor = SystemMouseCursors.basic;

  @override
  void initState() {
    super.initState();
    _focusAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_applyFocusFrame);
    _transform.addListener(_scheduleDetail);
    _pages = [widget.page];
    if (widget.initial case final initial?) {
      final first = initial.firstPage;
      final last = initial.secondPage ?? first;
      if (first >= 0 &&
          last >= 0 &&
          widget.page >= math.min(first, last) &&
          widget.page <= math.max(first, last) &&
          (widget.pageCount == null ||
              math.max(first, last) < widget.pageCount!)) {
        _pages = _PickerPageRange(first, last);
        _axis = initial.axis;
        _region = _boundedRegion(initial.rect);
      }
    }
    _drafts[_layout] = _draft;
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    if (_pixelRatio == pixelRatio) return;
    _pixelRatio = pixelRatio;
    _scheduleDetail();
  }

  @override
  void dispose() {
    _edgeTicker?.dispose();
    _focusTimer?.cancel();
    _cancelDetail();
    _detailImage?.dispose();
    _sourceBytes.clear();
    _lastMeasuredPage = null;
    _basePages.clear();
    _measured.clear();
    _focusAnimation.dispose();
    _transform.dispose();
    for (final source in _sources.values) {
      unawaited(source.then<void>((image) => image.dispose(), onError: (_) {}));
    }
    _sources.clear();
    super.dispose();
  }

  _CropLayout get _layout =>
      (lower: _lower, upper: _upper, axis: _paired ? _axis : Axis.vertical);

  _CropDraft get _draft =>
      (region: _region, changed: _cropChanged, reverse: _reversePair);

  Future<RegionImage> _read(int page) => _sources.putIfAbsent(page, () async {
    try {
      final bytes = await Future.sync(() => widget.readPage(page));
      if (!mounted) throw StateError('Image region picker is closed');
      final image = await decodeRegionImage(bytes, maxDimension: 3072);
      if (mounted) {
        _sourceBytes[page] = bytes;
        _basePages[page] = image;
      }
      return image;
    } catch (_) {
      _sources.remove(page);
      rethrow;
    }
  });

  Future<Size> _measurePage(int page) => _measured.putIfAbsent(page, () async {
    try {
      final cached = _sources[page];
      if (cached != null) return (await cached).originalSize;
      final readSize = widget.readPageSize;
      if (readSize != null) {
        try {
          final size = await readSize(page);
          if (size.isFinite && !size.isEmpty) return size;
        } catch (_) {
          // The editor may still have a readable fallback snapshot.
        }
      }
      if (!mounted || _closing) {
        throw StateError('Image region picker is closed');
      }
      final bytes = await Future.sync(() => widget.readPage(page));
      if (mounted && bytes.length <= 8 * 1024 * 1024) {
        _lastMeasuredPage = (page, bytes);
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          return Size(
            descriptor.width.toDouble(),
            descriptor.height.toDouble(),
          );
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (_) {
      _measured.remove(page);
      rethrow;
    }
  });

  Size _sourceSize(List<Size> sizes, Axis axis) {
    final strip = _strip;
    if (strip != null && identical(sizes, strip.sizes) && strip.axis == axis) {
      return strip.size;
    }
    return _PickerStrip(sizes, axis).size;
  }

  ImageRegionPageSource _stripSource(
    List<int> pages,
    _PickerStrip strip,
    int first,
    int last,
  ) {
    final startPage = pages[first];
    final step = pages.first <= pages.last ? 1 : -1;
    return ImageRegionPageSource(
      identity: (this, startPage, pages[last]),
      pageCount: last - first + 1,
      readPage: (index) async {
        if (!mounted || _closing) {
          throw StateError('Image region picker is closed');
        }
        final page = startPage + index * step;
        final recent = _lastMeasuredPage;
        return _sourceBytes[page] ??
            (recent?.$1 == page ? recent!.$2 : await widget.readPage(page));
      },
      readSize: (index) async => strip.sizes[first + index],
    );
  }

  Widget _stripCanvas(Rect image, Size stageSize) {
    final strip = _strip!;
    final pages = _pages;
    return _PickerStripCanvas(
      strip: strip,
      image: image,
      stageSize: stageSize,
      transform: _transform,
      source: (first, last) => _stripSource(pages, strip, first, last),
      cachedImage: (index) => _basePages[pages[index]],
    );
  }

  // Called inside setState after the new ordered range is assigned. Geometry
  // and handles update together while the visible pages decode independently.
  void _installExtendedPages(List<Size> sizes) {
    _cancelDetail();
    _detailImage?.dispose();
    _detailImage = null;
    _images = null;
    _sizes = sizes;
    _strip = _PickerStrip(sizes, _axis);
    _failed = false;
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    final pages = _pages;
    final axis = _axis;
    final projection = _pendingProjection;
    bool stale() => !mounted || _closing || generation != _loadGeneration;
    try {
      List<RegionImage>? images;
      final sizes = <Size>[];
      if (pages.length <= 2) {
        images = await Future.wait(pages.map(_read), eagerError: true);
        sizes.addAll(images.map((image) => image.originalSize));
      } else {
        for (final page in pages) {
          if (stale()) return;
          sizes.add(await _measurePage(page));
        }
      }
      if (stale()) return;
      Rect? projected;
      if (projection != null) {
        var previousSizes = projection.sizes;
        try {
          // With a saved pair aspect, the common page alone is sufficient
          // to reconstruct its frame even if its old neighbor is unavailable.
          if (previousSizes == null &&
              projection.pages.length > 1 &&
              (projection.pages.length > 2 ||
                  projection.canvasAspect == null)) {
            previousSizes = <Size>[];
            for (final page in projection.pages) {
              if (stale()) return;
              previousSizes.add(await _measurePage(page));
            }
          }
          projected = _projectRegion(
            projection,
            previousSizes,
            pages,
            sizes,
            axis,
          );
        } catch (_) {
          // A damaged old layout does not block switching to a readable one.
        }
      }
      if (stale()) return;
      setState(() {
        _images = images;
        _sizes = sizes;
        _strip = _PickerStrip(sizes, axis);
        if (_pendingProjection == projection && projected != null) {
          _region = projected;
        }
        _pendingProjection = null;
      });
      _scheduleDetail();
    } catch (_) {
      if (!stale()) setState(() => _failed = true);
    }
  }

  _CropSource? get _projectionSource {
    if (_pendingProjection != null) return _pendingProjection;
    if (_region == _fullRegion) return null;
    final pages = _pages;
    final sizes = _sizes;
    final initial = widget.initial;
    double? aspect;
    if (sizes != null) {
      aspect = _sourceSize(sizes, _axis).aspectRatio;
    } else if (initial != null &&
        initial.aspectRatio != null &&
        pages.length == 2 &&
        pages.first == initial.firstPage &&
        pages.last == initial.secondPage &&
        _axis == initial.axis) {
      aspect = initial.aspectRatio! * initial.rect.height / initial.rect.width;
    }
    return (
      region: _region,
      pages: pages,
      axis: _axis,
      canvasAspect: aspect,
      sizes: sizes,
    );
  }

  void _changePages({
    bool? paired,
    _CropLayout? range,
    int? neighbor,
    Axis? axis,
    bool reset = false,
  }) {
    _stopEdgeScroll();
    final projection = _projectionSource;
    if (reset) {
      _drafts.clear();
      _lastAvailableCrop = null;
    } else if (_sizes != null) {
      _drafts[_layout] = _draft;
      _lastAvailableCrop = _cropChanged ? _selection() : _fallbackCrop;
    }
    _stopAutoFocus();
    _cancelDetail();
    _detailImage?.dispose();
    _detailImage = null;
    setState(() {
      final other = paired == true ? neighbor ?? widget.page : widget.page;
      final lower = range?.lower ?? math.min(widget.page, other);
      final upper = range?.upper ?? math.max(widget.page, other);
      _axis = lower == upper ? Axis.vertical : range?.axis ?? axis ?? _axis;
      final draft = _drafts[(lower: lower, upper: upper, axis: _axis)];
      final reverse =
          draft?.reverse ??
          (_axis == Axis.horizontal && widget.reverseHorizontal);
      _pages = _PickerPageRange(
        reverse ? upper : lower,
        reverse ? lower : upper,
      );
      _region = draft?.region ?? _fullRegion;
      _cropChanged = draft?.changed ?? !reset;
      _pendingProjection = reset || draft != null ? null : projection;
      _selectionDrag = null;
      _adjustingSelection = true;
      _selectionCursor = SystemMouseCursors.basic;
      _images = null;
      _sizes = null;
      _failed = false;
      if (reset) _drafts[_layout] = _draft;
    });
    _transform.value = Matrix4.identity();
    unawaited(_load());
  }

  void _cancelDetail() {
    _detailTimer?.cancel();
    _detailTimer = null;
    _detailGeneration++;
  }

  void _scheduleDetail() {
    _cancelDetail();
    if (!mounted || _closing || _sizes == null) return;
    // Animating or dragging only restarts this timer; no decode runs per frame.
    _detailTimer = Timer(const Duration(milliseconds: 200), () {
      _detailTimer = null;
      unawaited(_loadDetail(_detailGeneration));
    });
  }

  Future<void> _loadDetail(int generation) async {
    final images = _images;
    final strip = _strip;
    if (strip == null ||
        _sizes == null ||
        _stageImage.isEmpty ||
        _stageSize.isEmpty) {
      return;
    }
    bool cancelled() => !mounted || _closing || generation != _detailGeneration;
    final viewportImage = _imageInViewport(_stageImage);
    final vertical = _axis == Axis.vertical;
    final neededBreadth =
        (vertical ? viewportImage.width : viewportImage.height) * _pixelRatio;
    final needsDetail = images == null
        ? _transform.value.getMaxScaleOnAxis() > 1.01 ||
              viewportImage.size.longestSide * _pixelRatio > 2048
        : images.any(
            (page) =>
                (vertical ? page.image.width : page.image.height) <
                    (vertical
                        ? page.originalSize.width
                        : page.originalSize.height) &&
                (vertical ? page.image.width : page.image.height) <
                    neededBreadth * .95,
          );
    if (!needsDetail) {
      if (_detailImage != null) {
        setState(() {
          _detailImage!.dispose();
          _detailImage = null;
        });
      }
      return;
    }
    final visible = viewportImage.intersect(Offset.zero & _stageSize);
    if (visible.isEmpty) return;
    final crop = _boundedRegion(
      Rect.fromLTWH(
        (visible.left - viewportImage.left) / viewportImage.width,
        (visible.top - viewportImage.top) / viewportImage.height,
        visible.width / viewportImage.width,
        visible.height / viewportImage.height,
      ),
    );
    final bounds = images == null ? strip.visiblePages(crop) : null;
    final pages = _pages;
    final source = bounds == null
        ? null
        : _stripSource(pages, strip, bounds.first, bounds.last);
    final bytes = images == null
        ? null
        : [for (final page in pages) _sourceBytes[page]!];
    ui.Image? detail;
    try {
      detail = await decodeImageRegion(
        pages: bytes,
        source: source,
        axis: _axis,
        crop: bounds == null
            ? crop
            : strip.localCrop(crop, bounds.first, bounds.last),
        targetPixels: visible.size * _pixelRatio,
        isCancelled: cancelled,
        isVisible: () => !cancelled(),
      );
      if (detail == null || cancelled()) return;
      setState(() {
        _detailImage?.dispose();
        _detailImage = detail;
        _detailRegion = crop;
      });
    } catch (_) {
      // A failed optional upgrade keeps the original page and selection usable.
    } finally {
      if (!identical(_detailImage, detail)) detail?.dispose();
    }
  }

  void _zoomTo(double scale) {
    _stopAutoFocus();
    if (_stageSize.isEmpty || scale <= 1) {
      _transform.value = Matrix4.identity();
      return;
    }
    final pivot = _stageSize.center(Offset.zero);
    final source = _transform.toScene(pivot);
    final dx = (pivot.dx - source.dx * scale).clamp(
      _stageSize.width * (1 - scale),
      0.0,
    );
    final dy = (pivot.dy - source.dy * scale).clamp(
      _stageSize.height * (1 - scale),
      0.0,
    );
    _transform.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _stopAutoFocus() {
    _focusTimer?.cancel();
    _focusTimer = null;
    if (_focusAnimation.isAnimating) _focusAnimation.stop();
  }

  void _focusSelection() {
    _focusTimer = null;
    if (!mounted ||
        !_adjustingSelection ||
        _stageImage.isEmpty ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final selection = _regionInImage(_region, _stageImage);
    final scale = math
        .min(
          (_stageSize.width - _stageInset * 2) / selection.width,
          (_stageSize.height - _stageInset * 2) / selection.height,
        )
        .clamp(1.0, _maxZoom);
    final translation =
        _stageSize.center(Offset.zero) - selection.center * scale;
    final target = Matrix4.identity()
      ..translateByDouble(translation.dx, translation.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    if (_transform.value == target) return;
    // Animate only the viewport. The rectangle remains in source coordinates.
    if (MediaQuery.disableAnimationsOf(context)) {
      _transform.value = target;
      return;
    }
    _focusTween = Matrix4Tween(begin: _transform.value.clone(), end: target);
    _focusAnimation.forward(from: 0);
  }

  void _applyFocusFrame() {
    _transform.value = _focusTween.transform(
      Curves.easeOutCubic.transform(_focusAnimation.value),
    );
  }

  Rect _imageInViewport(Rect image) =>
      MatrixUtils.transformRect(_transform.value, image);

  void _setSelectionCursor(MouseCursor cursor) {
    if (mounted && _selectionCursor != cursor) {
      setState(() => _selectionCursor = cursor);
    }
  }

  void _hoverSelection(Offset point, Rect image) {
    final selection = _regionInImage(_region, _imageInViewport(image));
    final corner = _selectionHandleAt(point, selection);
    _setSelectionCursor(switch (corner) {
      Alignment.topLeft ||
      Alignment.bottomRight => SystemMouseCursors.resizeUpLeftDownRight,
      Alignment.topRight ||
      Alignment.bottomLeft => SystemMouseCursors.resizeUpRightDownLeft,
      Alignment.topCenter ||
      Alignment.bottomCenter => SystemMouseCursors.resizeUpDown,
      Alignment.centerLeft ||
      Alignment.centerRight => SystemMouseCursors.resizeLeftRight,
      _ =>
        selection.contains(point)
            ? SystemMouseCursors.move
            : SystemMouseCursors.basic,
    });
  }

  void _startSelectionDrag(Offset point, Rect image) {
    final viewportImage = _imageInViewport(image);
    final selection = _regionInImage(_region, viewportImage);
    final corner = _selectionHandleAt(point, selection);
    if (corner == null && !selection.contains(point)) return;
    _stopEdgeScroll();
    _dragStartPages = _pages;
    _dragStartSizes = _sizes!;
    _dragStartAxis = _axis;
    _dragStartPoint = point;
    _dragStartRegion = _region;
    _dragStartTransform = _transform.value.clone();
    _selectionDrag = (
      region: _region,
      origin: _fractionInImage(point, viewportImage),
      corner: corner,
    );
  }

  void _updateSelectionDrag(Offset point, Rect image, Size sourceSize) {
    _dragPointer = point;
    _resizeTo(point, image, sourceSize);
    _updateEdgeScroll();
  }

  void _resizeTo(Offset point, Rect image, Size sourceSize) {
    final drag = _selectionDrag;
    if (drag == null) return;
    final viewportImage = _imageInViewport(image);
    final delta = _fractionInImage(point, viewportImage) - drag.origin;
    final start = drag.region;
    final corner = drag.corner;
    final Rect next;
    if (corner == null) {
      next = Rect.fromLTWH(
        (start.left + delta.dx).clamp(0.0, 1 - start.width),
        (start.top + delta.dy).clamp(0.0, 1 - start.height),
        start.width,
        start.height,
      );
    } else {
      // Keep an operable selection at this zoom, without enlarging a tiny saved
      // crop when the user grabs one of its corners.
      final minWidth = math.min(
        start.width,
        math.max(1 / sourceSize.width, 8 / viewportImage.width),
      );
      final minHeight = math.min(
        start.height,
        math.max(1 / sourceSize.height, 8 / viewportImage.height),
      );
      final left = corner.x < 0
          ? (start.left + delta.dx).clamp(0.0, start.right - minWidth)
          : start.left;
      final top = corner.y < 0
          ? (start.top + delta.dy).clamp(0.0, start.bottom - minHeight)
          : start.top;
      final right = corner.x > 0
          ? (start.right + delta.dx).clamp(start.left + minWidth, 1.0)
          : start.right;
      final bottom = corner.y > 0
          ? (start.bottom + delta.dy).clamp(start.top + minHeight, 1.0)
          : start.bottom;
      next = Rect.fromLTRB(left, top, right, bottom);
    }
    if (_region != next) setState(() => _region = next);
  }

  double _axisSpeed(
    double position,
    double origin,
    double extent,
    double start,
    double end,
  ) {
    // Focus may have placed a corner in the edge band before the drag.
    // Scroll only on axes where the pointer moved toward that edge.
    final band = math.min(36.0, extent / 5);
    if (position < origin - 1 &&
        position < start + band &&
        position < (start + end) / 2) {
      return -750 * ((start + band - position) / band).clamp(0.0, 1.0);
    }
    if (position > origin + 1 && position > end - band) {
      return 750 * ((position - end + band) / band).clamp(0.0, 1.0);
    }
    return 0;
  }

  Offset get _edgeSpeed {
    final point = _dragPointer;
    final corner = _selectionDrag?.corner;
    if (point == null || corner == null || _stageSize.isEmpty) {
      return Offset.zero;
    }
    final image = _imageInViewport(_stageImage);
    return Offset(
      corner.x == 0
          ? 0
          : _axisSpeed(
              point.dx,
              _dragStartPoint.dx,
              _stageSize.width,
              _stageInset,
              _stageSize.width - _stageInset,
            ),
      corner.y == 0
          ? 0
          : _axisSpeed(
              point.dy,
              _dragStartPoint.dy,
              _stageSize.height,
              math.max(_stageInset, image.top),
              math.min(_stageSize.height - _stageInset, image.bottom),
            ),
    );
  }

  void _updateEdgeScroll() {
    final speed = _edgeSpeed;
    if (speed == Offset.zero || (_loadingEdge != null && speed.dx == 0)) {
      _edgeTicker?.stop();
    } else if (_edgeTicker?.isActive != true) {
      _lastEdgeTick = Duration.zero;
      (_edgeTicker ??= createTicker(_scrollEdge)).start();
    }
  }

  void _scrollEdge(Duration elapsed) {
    final pointer = _dragPointer;
    final drag = _selectionDrag;
    final speed = _edgeSpeed;
    final dt = elapsed - _lastEdgeTick;
    _lastEdgeTick = elapsed;
    if (pointer == null || drag?.corner == null || speed == Offset.zero) {
      _edgeTicker?.stop();
      return;
    }
    if (dt == Duration.zero) return;
    final seconds = dt.inMicroseconds.clamp(0, 50000) / 1000000;
    final image = _imageInViewport(_stageImage);
    // Reveal only the hidden width of this canvas. Only vertical drags can
    // append pages, even when a corner reaches both boundaries at once.
    final horizontal = speed.dx > 0
        ? image.right - (_stageSize.width - _stageInset)
        : _stageInset - image.left;
    final down = speed.dy > 0;
    final y = pointer.dy.clamp(_stageInset, _stageSize.height - _stageInset);
    final vertical = down ? image.bottom - y : y - image.top;
    double stepFor(double velocity, double remaining) => remaining > .01
        ? (velocity * seconds).clamp(-remaining, remaining)
        : 0.0;
    final dx = stepFor(speed.dx, horizontal);
    final dy = stepFor(speed.dy, vertical);
    if (dx != 0 || dy != 0) {
      final matrix = _transform.value.clone();
      matrix.setEntry(0, 3, matrix.entry(0, 3) - dx);
      matrix.setEntry(1, 3, matrix.entry(1, 3) - dy);
      _transform.value = matrix;
      _resizeTo(pointer, _stageImage, _sourceSize(_sizes!, _axis));
    } else {
      _edgeTicker?.stop();
    }
    if (speed.dy == 0 || vertical > .01) return;
    // The active edge can pass the chapter seam. The opposite edge stays
    // attached to the same original pixels throughout the gesture.
    if ((drag!.corner!.y > 0) != down) return;
    final step = _reversePair ? -1 : 1;
    final candidate = down ? _pages.last + step : _pages.first - step;
    final count = widget.pageCount;
    if (candidate < 0 ||
        (count != null && candidate >= count) ||
        (count == null && candidate > _upper && !widget.hasNext) ||
        (count == null && candidate < _lower && !widget.hasPrevious) ||
        _failedEdge == candidate ||
        _loadingEdge != null) {
      return;
    }
    unawaited(_extendEdge(candidate, down));
  }

  Future<void> _extendEdge(int candidate, bool down) async {
    final generation = _dragGeneration;
    _loadingEdge = candidate;
    try {
      final nextSize = await _measurePage(candidate);
      if (!mounted ||
          generation != _dragGeneration ||
          _selectionDrag == null ||
          (down ? _edgeSpeed.dy <= 0 : _edgeSpeed.dy >= 0)) {
        return;
      }
      final drag = _selectionDrag!;
      final oldFrame = _imageInViewport(_stageImage);
      final sizes = _sizes!;
      final newSizes = down ? [...sizes, nextSize] : [nextSize, ...sizes];
      final newPages = _PickerPageRange(
        down ? _pages.first : candidate,
        down ? candidate : _pages.last,
      );
      final newStrip = _PickerStrip(newSizes, Axis.vertical);
      final oldPart = newStrip.frame(
        down ? 0 : 1,
        down ? sizes.length - 1 : sizes.length,
      );
      final fitted = _fittedImage(_stageSize, newStrip.size);
      final pointer = _dragPointer!;
      final double displayWidth;
      final double left;
      final double top;
      final Offset reference;
      final Rect referenceRegion;
      Rect project(Rect region) {
        if (_axis == Axis.vertical) return _regionInImage(region, oldPart);
        return _projectRegion(
          (
            region: region,
            pages: _pages,
            axis: _axis,
            canvasAspect: _sourceSize(sizes, _axis).aspectRatio,
            sizes: sizes,
          ),
          sizes,
          newPages,
          newSizes,
          Axis.vertical,
        );
      }

      final region = project(_region);
      if (_axis == Axis.vertical) {
        referenceRegion = project(drag.region);
        reference = Offset(
          drag.origin.dx,
          oldPart.top + drag.origin.dy * oldPart.height,
        );
        displayWidth = oldFrame.width;
        left = oldFrame.left;
        top =
            oldFrame.top -
            oldPart.top * (displayWidth / newStrip.size.aspectRatio);
      } else {
        // Pulling vertically beyond a horizontal spread continues it as a
        // vertical strip. Keep the handle beneath the pointer during reflow.
        final pageFrame = _strip!.frame(
          down ? sizes.length - 1 : 0,
          down ? sizes.length - 1 : 0,
        );
        displayWidth = oldFrame.width * pageFrame.width;
        final anchor = drag.corner!.withinRect(region);
        referenceRegion = region;
        reference = anchor;
        left = pointer.dx - anchor.dx * displayWidth;
        top = pointer.dy - anchor.dy * displayWidth / newStrip.size.aspectRatio;
      }
      final scale = displayWidth / fitted.width;
      setState(() {
        _pages = newPages;
        _axis = Axis.vertical;
        _region = region;
        _stageImage = fitted;
        _installExtendedPages(newSizes);
        _transform.value = Matrix4.identity()
          ..translateByDouble(
            left - fitted.left * scale,
            top - fitted.top * scale,
            0,
            1,
          )
          ..scaleByDouble(scale, scale, 1, 1);
        _selectionDrag = (
          region: referenceRegion,
          corner: drag.corner,
          origin: reference,
        );
      });
      _resizeTo(pointer, fitted, newStrip.size);
    } catch (_) {
      if (mounted && generation == _dragGeneration) _failedEdge = candidate;
    } finally {
      if (mounted && generation == _dragGeneration) {
        _loadingEdge = null;
        _updateEdgeScroll();
      }
    }
  }

  void _stopEdgeScroll() {
    _edgeTicker?.stop();
    _dragGeneration++;
    _loadingEdge = null;
    _failedEdge = null;
    _dragPointer = null;
  }

  void _cancelSelectionDrag() {
    _stopEdgeScroll();
    if (_selectionDrag == null) return;
    _selectionDrag = null;
    setState(() {
      if (!identical(_pages, _dragStartPages)) {
        _pages = _dragStartPages;
        _axis = _dragStartAxis;
        _installExtendedPages(_dragStartSizes);
      }
      _transform.value = _dragStartTransform;
      _region = _dragStartRegion;
    });
  }

  void _finishSelectionDrag() {
    _stopEdgeScroll();
    final drag = _selectionDrag;
    _selectionDrag = null;
    if (drag != null &&
        (_dragStartRegion != _region || !identical(_pages, _dragStartPages))) {
      if (!_cropChanged) setState(() => _cropChanged = true);
      _focusTimer?.cancel();
      _focusTimer = Timer(_focusDelay, _focusSelection);
    }
  }

  void _setSelectionMode(bool adjusting) {
    _stopEdgeScroll();
    _stopAutoFocus();
    setState(() {
      _adjustingSelection = adjusting;
      _selectionCursor = SystemMouseCursors.basic;
      _selectionDrag = null;
    });
  }

  void _showWholePage({required bool cropChanged}) {
    _stopEdgeScroll();
    setState(() {
      _region = _fullRegion;
      _cropChanged = cropChanged;
      _selectionDrag = null;
    });
    _zoomTo(1);
  }

  void _restoreDefault() {
    _fallbackCrop = null;
    if (_paired) {
      _changePages(paired: false, reset: true);
    } else {
      _drafts.clear();
      _lastAvailableCrop = null;
      _pendingProjection = null;
      _showWholePage(cropChanged: false);
      _drafts[_layout] = _draft;
    }
  }

  ImageRegionSelection? _selection() {
    final sizes = _sizes;
    if (sizes == null) return null;
    final size = _sourceSize(sizes, _axis);
    final pages = _pages;
    return (
      rect: _region,
      aspectRatio: _region.width * size.width / (_region.height * size.height),
      firstPage: pages.first,
      secondPage: _paired ? pages.last : null,
      axis: _paired ? _axis : Axis.vertical,
    );
  }

  void _close([ImageRegionSelection? selection]) {
    _stopEdgeScroll();
    _stopAutoFocus();
    _closing = true;
    _cancelDetail();
    Navigator.pop(context, selection);
  }

  void _cancel() {
    if (!_saving) _close();
  }

  bool _canSave(_RegionEditor editor) =>
      !_saving &&
      (_sizes != null ||
          (!editor.requireSelection && (!_cropChanged || _failed)));

  Future<void> _save(_RegionEditor editor) async {
    if (!_canSave(editor)) return;
    if (_selectionDrag != null) _finishSelectionDrag();
    final selection = _cropChanged || editor.requireSelection
        ? _selection() ?? _lastAvailableCrop
        : _fallbackCrop;
    FocusScope.of(context).unfocus();
    _stopAutoFocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    String? error;
    try {
      error = await editor.onSave(selection);
    } catch (_) {
      error = '保存失败，请重试。';
    }
    if (!mounted) return;
    if (error == null) {
      _close();
    } else {
      setState(() {
        _saving = false;
        _saveError = error;
        _showDetails = true;
      });
    }
  }

  void _selectPanel({required bool details}) {
    FocusScope.of(context).unfocus();
    _stopAutoFocus();
    setState(() => _showDetails = details);
  }

  Widget _toggle(String label, bool selected, VoidCallback change, {Key? key}) {
    final colors = context.theme.colors;
    return Semantics(
      key: key,
      selected: selected,
      child: UiButton.ghost(
        height: 0,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        backgroundColor: selected ? colors.card : null,
        foregroundColor: selected ? colors.foreground : colors.mutedForeground,
        borderRadius: BorderRadius.circular(6),
        onPressed: () {
          if (!selected) change();
        },
        child: Text(label),
      ),
    );
  }

  Widget _group(List<Widget> controls) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.theme.colors.muted,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.all(2),
      child: Row(mainAxisSize: MainAxisSize.min, children: controls),
    ),
  );

  Widget _actions() {
    final editor = widget.editor;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      children: [
        UiButton.ghost(
          height: 0,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          onPressed: _saving ? null : _cancel,
          child: const Text('取消'),
        ),
        UiButton(
          height: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          onPressed: editor == null
              ? (_sizes == null ? null : () => _close(_selection()))
              : (_canSave(editor) ? () => _save(editor) : null),
          child: Text(_saving ? '正在保存…' : editor?.saveLabel ?? '使用此区域'),
        ),
      ],
    );
  }

  Widget _header({required bool stackActions}) {
    final typography = Theme.of(context).textTheme;
    final title = Wrap(
      spacing: 12,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          widget.editor?.title ?? '选择书签封面',
          style: typography.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        Text(
          _pages.length > 2
              ? '第 ${_pages.first + 1}–${_pages.last + 1} 页'
              : '第 ${_pages.map((p) => p + 1).join('、')} 页',
          style: typography.bodySmall?.copyWith(
            color: context.theme.colors.mutedForeground,
          ),
        ),
      ],
    );
    if (stackActions) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [title, _actions()],
      );
    }
    return Row(
      spacing: 8,
      children: [
        Expanded(child: title),
        _actions(),
      ],
    );
  }

  Rect _fittedImage(Size stage, Size source) => Alignment.center.inscribe(
    applyBoxFit(
      BoxFit.contain,
      source,
      Size(
        math.max(0, stage.width - _stageInset * 2),
        math.max(0, stage.height - _stageInset * 2),
      ),
    ).destination,
    Offset.zero & stage,
  );

  Widget _buildStage() {
    final images = _images;
    final sizes = _sizes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: ColoredBox(
        color: sizes == null
            ? context.theme.colors.muted
            : (Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xff191a1c)
                  : const Color(0xffe7e7e9)),
        child: sizes == null
            ? Center(
                child: _failed
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          const Text('无法读取页面图片'),
                          if (widget.editor?.requireSelection == false)
                            Text(
                              (_cropChanged
                                          ? _lastAvailableCrop
                                          : _fallbackCrop) ==
                                      null
                                  ? '保存后会使用默认封面。'
                                  : '保存后会保留上次可用的封面选区。',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: context.theme.colors.mutedForeground,
                              ),
                            ),
                          UiButton.outline(
                            onPressed: () {
                              setState(() => _failed = false);
                              unawaited(_load());
                            },
                            child: const Text('重试'),
                          ),
                        ],
                      )
                    : const UiLoading(),
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  final stageSize = constraints.biggest;
                  final sourceSize = _sourceSize(sizes, _axis);
                  final image = _fittedImage(stageSize, sourceSize);
                  final fitted = image.size;
                  if (image != _stageImage && _focusAnimation.isAnimating) {
                    _stopAutoFocus();
                  }
                  if (_stageImage != image || _stageSize != stageSize) {
                    _stageImage = image;
                    _stageSize = stageSize;
                    _scheduleDetail();
                  }
                  if (fitted.isEmpty) return const SizedBox.shrink();
                  final guide = CustomPaint(
                    painter: _RegionGuide(
                      image: image,
                      region: _region,
                      transform: _transform,
                      handlesVisible: _adjustingSelection,
                    ),
                  );
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      MouseRegion(
                        cursor: _adjustingSelection
                            ? MouseCursor.defer
                            : SystemMouseCursors.grab,
                        child: InteractiveViewer(
                          transformationController: _transform,
                          maxScale: _maxZoom,
                          panEnabled: !_adjustingSelection,
                          scaleEnabled: !_adjustingSelection,
                          child: Center(
                            child: SizedBox.fromSize(
                              key: const ValueKey(
                                'image-region-picker-viewport',
                              ),
                              size: fitted,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (images != null)
                                    ImageRegionCanvas(
                                      images: images,
                                      axis: _axis,
                                    )
                                  else
                                    _stripCanvas(image, stageSize),
                                  if (_detailImage case final detail?)
                                    Positioned.fromRect(
                                      rect: _regionInImage(
                                        _detailRegion,
                                        Offset.zero & fitted,
                                      ),
                                      child: RawImage(
                                        key: const ValueKey(
                                          'image-region-picker-detail',
                                        ),
                                        image: detail,
                                        fit: BoxFit.fill,
                                        filterQuality: FilterQuality.medium,
                                        invertColors:
                                            MediaQuery.maybeInvertColorsOf(
                                              context,
                                            ) ??
                                            false,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_adjustingSelection)
                        MouseRegion(
                          hitTestBehavior: HitTestBehavior.deferToChild,
                          cursor: _selectionCursor,
                          onHover: (event) =>
                              _hoverSelection(event.localPosition, image),
                          onExit: (_) =>
                              _setSelectionCursor(SystemMouseCursors.basic),
                          child: GestureDetector(
                            dragStartBehavior: DragStartBehavior.down,
                            onPanStart: (details) => _startSelectionDrag(
                              details.localPosition,
                              image,
                            ),
                            onPanUpdate: (details) => _updateSelectionDrag(
                              details.localPosition,
                              image,
                              sourceSize,
                            ),
                            onPanEnd: (_) => _finishSelectionDrag(),
                            onPanCancel: _cancelSelectionDrag,
                            child: guide,
                          ),
                        )
                      else
                        IgnorePointer(child: guide),
                    ],
                  );
                },
              ),
      ),
    );
  }

  List<int> get _sourceNeighbors {
    final page = widget.page;
    // An existing cover remains editable when the chapter count is unknown.
    final initial = widget.initial;
    final pair = widget.editor != null && initial?.secondPage != null
        ? {initial!.firstPage, initial.secondPage!}
        : const <int>{};
    return [
      if (page > 0 &&
          (widget.pageCount != null ||
              widget.hasPrevious ||
              pair.containsAll([page, page - 1])))
        page - 1,
      if ((widget.pageCount != null && page + 1 < widget.pageCount!) ||
          widget.hasNext ||
          pair.containsAll([page, page + 1]))
        page + 1,
    ];
  }

  Widget _sourceControls(List<int> neighbors) {
    String layout(Axis axis) => axis == Axis.vertical ? '上下拼接' : '左右拼接';
    String relative(int neighbor) => neighbor < widget.page ? '上一页' : '下一页';
    return Align(
      alignment: Alignment.centerLeft,
      child: UiMenu(
        menuAnchor: Alignment.topLeft,
        childAnchor: Alignment.bottomLeft,
        maxHeight: math.max(
          100,
          math.min(300, MediaQuery.sizeOf(context).height - 92),
        ),
        items: [
          UiMenuItem(
            key: const ValueKey('image-region-source-single'),
            leading: const Icon(AppIcons.rectangleVertical),
            child: Text('单页 · 第 ${widget.page + 1} 页'),
            selected: !_paired,
            onPressed: () {
              if (_paired) _changePages(paired: false);
            },
          ),
          for (final range in _drafts.keys.where(
            (key) => key.upper - key.lower > 1,
          ))
            UiMenuItem(
              leading: const Icon(AppIcons.bookOpen),
              selected: _layout == range,
              child: Text(
                '第 ${range.lower + 1}–${range.upper + 1} 页 · ${layout(range.axis)}',
              ),
              onPressed: () {
                if (_layout != range) _changePages(range: range);
              },
            ),
          for (final neighbor in neighbors)
            for (final axis in [Axis.vertical, Axis.horizontal])
              UiMenuItem(
                key: ValueKey(
                  'image-region-source-${neighbor < widget.page ? 'previous' : 'next'}-${axis.name}',
                ),
                dividerBefore: axis == Axis.vertical,
                leading: Icon(
                  axis == Axis.vertical
                      ? AppIcons.arrowUpDown
                      : AppIcons.arrowLeftRight,
                ),
                child: Text(
                  '${layout(axis)} · ${relative(neighbor)}（第 ${neighbor + 1} 页）',
                  maxLines: 3,
                  softWrap: true,
                ),
                selected:
                    _pages.length == 2 &&
                    _pages.contains(neighbor) &&
                    _axis == axis,
                onPressed: () {
                  if (_pages.length != 2 ||
                      !_pages.contains(neighbor) ||
                      _axis != axis) {
                    _changePages(paired: true, neighbor: neighbor, axis: axis);
                  }
                },
              ),
        ],
        builder: (_, menu) => UiButton.outline(
          key: const ValueKey('image-region-source-menu'),
          height: 0,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          leading: Icon(
            _paired ? AppIcons.bookOpen : AppIcons.rectangleVertical,
            size: 15,
          ),
          trailing: const Icon(AppIcons.chevronDown, size: 11),
          onPressed: menu.toggle,
          child: Text(
            !_paired
                ? '单页'
                : '${_pages.length == 2 ? '双页' : '${_pages.length} 页'} · ${layout(_axis)}',
          ),
        ),
      ),
    );
  }

  Widget _canvasTools(bool canReset) {
    final tools = _group([
      _toggle('框选', _adjustingSelection, () => _setSelectionMode(true)),
      _toggle('移动图片', !_adjustingSelection, () => _setSelectionMode(false)),
    ]);
    final zoom = ValueListenableBuilder<Matrix4>(
      valueListenable: _transform,
      builder: (context, matrix, _) {
        final scale = matrix.getMaxScaleOnAxis().clamp(1.0, _maxZoom);
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              AppIcons.search,
              size: 14,
              color: context.theme.colors.mutedForeground,
            ),
            SizedBox(
              width: 108,
              child: AppSlider(
                key: const ValueKey('image-region-picker-zoom'),
                min: 1,
                max: _maxZoom,
                value: scale,
                label: '封面缩放',
                showTooltip: false,
                onChanged: _zoomTo,
              ),
            ),
            UiSelectionArea(
              child: Text(
                '${(100 * scale).round()}%',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ],
        );
      },
    );
    return Wrap(
      spacing: 8,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_sizes != null) ...[
          tools,
          zoom,
          UiButton.ghost(
            height: 0,
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
            onPressed: () => _showWholePage(cropChanged: true),
            child: const Text('整页'),
          ),
        ],
        if (canReset)
          UiButton.ghost(
            height: 0,
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
            foregroundColor: context.theme.colors.mutedForeground,
            onPressed: _restoreDefault,
            child: const Text('恢复默认封面'),
          ),
      ],
    );
  }

  Widget _coverPanel() => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final neighbors = _sourceNeighbors;
      final canReset =
          widget.editor?.requireSelection == false &&
          (_fallbackCrop != null || _cropChanged);
      final compact = constraints.maxWidth < 470 * scale;
      final scroll =
          constraints.maxHeight < 100 + scale * (100 + (compact ? 70 : 0));
      final body = Column(
        mainAxisSize: scroll ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (neighbors.isNotEmpty) _sourceControls(neighbors),
          if (scroll)
            SizedBox(height: 180, child: _buildStage())
          else
            Expanded(child: _buildStage()),
          if (_sizes != null || canReset) _canvasTools(canReset),
        ],
      );
      return scroll ? SingleChildScrollView(child: body) : body;
    },
  );

  Widget _workspace(_RegionEditor? editor) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final wide = editor != null && constraints.maxWidth >= 735 * scale;
      final stackActions = constraints.maxWidth < 290 * scale;
      final veryShort = constraints.maxHeight < 170 * scale;
      final colors = context.theme.colors;
      Widget panels() {
        if (editor == null) return _coverPanel();
        if (!wide) {
          return _showDetails
              ? UiSelectionArea(
                  child: SingleChildScrollView(child: editor.details),
                )
              : _coverPanel();
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _coverPanel()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: VerticalDivider(
                width: 1,
                thickness: 1,
                color: colors.border,
              ),
            ),
            SizedBox(
              width: math.min(282 * scale, constraints.maxWidth * .31),
              child: UiSelectionArea(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 16),
                        child: Text(
                          '书签信息',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      editor.details,
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      }

      final body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        mainAxisSize: veryShort ? MainAxisSize.min : MainAxisSize.max,
        children: [
          UiSelectionArea(child: _header(stackActions: stackActions)),
          Divider(height: 1, thickness: 1, color: colors.border),
          if (editor != null && !wide)
            Align(
              alignment: Alignment.centerLeft,
              child: _group([
                _toggle(
                  '封面',
                  !_showDetails,
                  () => _selectPanel(details: false),
                  key: const ValueKey('image-region-editor-cover-tab'),
                ),
                _toggle(
                  '书签信息',
                  _showDetails,
                  () => _selectPanel(details: true),
                  key: const ValueKey('image-region-editor-details-tab'),
                ),
              ]),
            ),
          if (_saveError case final error?)
            Text(error, style: TextStyle(color: colors.destructive)),
          if (veryShort)
            SizedBox(height: 220, child: panels())
          else
            Expanded(child: panels()),
        ],
      );
      return veryShort ? SingleChildScrollView(child: body) : body;
    },
  );

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final editor = widget.editor;
    return SafeArea(
      child: Material(
        type: MaterialType.transparency,
        child: PopScope(
          canPop: !_saving,
          child: UiDialog.custom(
            selectable: false,
            constraints: BoxConstraints.tightFor(
              width: math.min(screen.width, editor == null ? 820 : 1040),
              height: math.min(screen.height, 710),
            ),
            child: AbsorbPointer(
              absorbing: _saving,
              child: Listener(
                onPointerDown: (_) => _stopAutoFocus(),
                onPointerPanZoomStart: (_) => _stopAutoFocus(),
                onPointerSignal: (_) => _stopAutoFocus(),
                child: _workspace(editor),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Rect _boundedRegion(Rect rect) {
  if (!rect.isFinite) return _fullRegion;
  final bounded = rect.intersect(_fullRegion);
  return bounded.isEmpty ? _fullRegion : bounded;
}

Offset _fractionInImage(Offset point, Rect image) => Offset(
  (point.dx - image.left) / image.width,
  (point.dy - image.top) / image.height,
);

Rect _regionInImage(Rect region, Rect image) => Rect.fromLTWH(
  image.left + region.left * image.width,
  image.top + region.top * image.height,
  region.width * image.width,
  region.height * image.height,
);

/// Maps the visible part of each shared physical page to the new arrangement.
/// A crop spanning a seam still needs one rectangular cover after rotation.
Rect _projectRegion(
  _CropSource source,
  List<Size>? previousSizes,
  List<int> pages,
  List<Size> sizes,
  Axis axis,
) {
  final destination = _PickerStrip(sizes, axis);
  final previous = previousSizes == null
      ? null
      : _PickerStrip(previousSizes, source.axis);
  final direction = source.pages.first <= source.pages.last ? 1 : -1;
  Rect? result;
  for (var i = 0; i < pages.length; i++) {
    final index = (pages[i] - source.pages.first) * direction;
    if (index < 0 || index >= source.pages.length) continue;
    final page =
        previous?.frame(index, index) ??
        (source.pages.length == 1
            ? _fullRegion
            : regionPairPageFrame(
                index,
                sizes[i].aspectRatio,
                source.canvasAspect!,
                source.axis,
              ));
    final intersect = source.region.intersect(page);
    if (intersect.isEmpty) continue;
    final local = Rect.fromPoints(
      _fractionInImage(intersect.topLeft, page),
      _fractionInImage(intersect.bottomRight, page),
    );
    final projected = _regionInImage(local, destination.frame(i, i));
    result = result?.expandToInclude(projected) ?? projected;
  }
  return result == null ? _fullRegion : _boundedRegion(result);
}

Alignment? _selectionHandleAt(Offset point, Rect selection) {
  const radius = 20.0;
  final inside = selection.contains(point);
  // Leave a draggable interior even when the handles are close together.
  final hitWidth = inside ? math.min(radius, selection.width / 3) : radius;
  final hitHeight = inside ? math.min(radius, selection.height / 3) : radius;
  Alignment? nearest;
  var nearestDistance = double.infinity;
  for (final corner in _selectionCorners) {
    final delta = corner.withinRect(selection) - point;
    if (delta.dx.abs() <= hitWidth &&
        delta.dy.abs() <= hitHeight &&
        delta.distanceSquared < nearestDistance) {
      nearest = corner;
      nearestDistance = delta.distanceSquared;
    }
  }
  if (nearest != null) return nearest;
  if (point.dx >= selection.left && point.dx <= selection.right) {
    final top = (point.dy - selection.top).abs();
    final bottom = (point.dy - selection.bottom).abs();
    if (math.min(top, bottom) <= math.min(10, hitHeight)) {
      return top < bottom ? Alignment.topCenter : Alignment.bottomCenter;
    }
  }
  if (point.dy >= selection.top && point.dy <= selection.bottom) {
    final left = (point.dx - selection.left).abs();
    final right = (point.dx - selection.right).abs();
    if (math.min(left, right) <= math.min(10, hitWidth)) {
      return left < right ? Alignment.centerLeft : Alignment.centerRight;
    }
  }
  return null;
}

class _RegionGuide extends CustomPainter {
  _RegionGuide({
    required this.image,
    required this.region,
    required this.transform,
    required this.handlesVisible,
  }) : super(repaint: transform);

  final Rect image;
  final Rect region;
  final TransformationController transform;
  final bool handlesVisible;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = MatrixUtils.transformRect(transform.value, image);
    final box = _regionInImage(region, bounds);
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(bounds)
        ..addRect(box),
      Paint()..color = Colors.black54,
    );
    canvas.drawRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white,
    );
    if (handlesVisible) {
      final outline = Paint()..color = Colors.black87;
      final fill = Paint()..color = Colors.white;
      for (final edge in [
        if (box.width >= 40) ...[Alignment.topCenter, Alignment.bottomCenter],
        if (box.height >= 40) ...[Alignment.centerLeft, Alignment.centerRight],
      ]) {
        final bar = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: edge.withinRect(box),
            width: edge.x == 0 ? 20 : 4,
            height: edge.y == 0 ? 20 : 4,
          ),
          const Radius.circular(2),
        );
        canvas.drawRRect(bar.inflate(1), outline);
        canvas.drawRRect(bar, fill);
      }
      for (final corner in _selectionCorners) {
        final point = corner.withinRect(box);
        canvas.drawCircle(point, 5, outline);
        canvas.drawCircle(point, 4, fill);
      }
    }
  }

  @override
  bool hitTest(Offset position) {
    final bounds = MatrixUtils.transformRect(transform.value, image);
    final box = _regionInImage(region, bounds);
    return box.contains(position) || _selectionHandleAt(position, box) != null;
  }

  @override
  bool shouldRepaint(_RegionGuide oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.region != region ||
      oldDelegate.transform != transform ||
      oldDelegate.handlesVisible != handlesVisible;
}
