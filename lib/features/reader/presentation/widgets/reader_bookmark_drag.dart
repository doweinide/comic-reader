import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../shared/widgets/image_region_picker.dart';

/// The page viewport, outside its crop, rotation and zoom transforms.
class BookmarkSelectionPage extends StatelessWidget {
  const BookmarkSelectionPage({
    super.key,
    required this.page,
    required this.crop,
    required this.quarterTurns,
    required this.nativeSize,
    required this.child,
  });
  final int page, quarterTurns;
  final Rect crop;
  final Size? nativeSize;
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

class _PaintedPage {
  _PaintedPage(
    this.page,
    this.bounds,
    this.toContent,
    this.toImage,
    this.aspect,
    this.quarterTurns,
  );
  final int page;
  final Rect bounds;
  final Matrix4 toContent, toImage;
  final double aspect;
  final int quarterTurns;

  // Use the RenderImage that painted the frame. Its transform already includes
  // cropping, rotation, independent page zoom and pan.
  static ({_PaintedPage geometry, RenderImage image})? from(
    Element element,
    RenderBox canvas,
    double? scrollOffset,
  ) {
    final marker = element.widget as BookmarkSelectionPage;
    final frame = element.findRenderObject();
    if (frame is! RenderBox || !frame.hasSize) return null;
    var pageViewport = MatrixUtils.transformRect(
      frame.getTransformTo(canvas),
      Offset.zero & frame.size,
    );
    if (scrollOffset == null) {
      pageViewport = pageViewport.intersect(Offset.zero & canvas.size);
    } else {
      pageViewport = pageViewport.shift(Offset(0, scrollOffset));
    }
    if (!pageViewport.isFinite || pageViewport.isEmpty) return null;
    RenderImage? image;
    void findImage(RenderObject object) {
      if (object is RenderImage && object.image != null) {
        image = object;
      } else if (image == null) {
        object.visitChildren(findImage);
      }
    }

    findImage(frame);
    final render = image;
    if (render == null || !render.hasSize || render.size.isEmpty) return null;
    final decoded = render.image!;
    final input = Size(
      decoded.width / render.scale,
      decoded.height / render.scale,
    );
    final native = marker.nativeSize ?? input;
    final fit = applyBoxFit(render.fit ?? BoxFit.scaleDown, input, render.size);
    final align = render.alignment.resolve(render.textDirection);
    final src = align.inscribe(fit.source, Offset.zero & input);
    final dst = align.inscribe(fit.destination, Offset.zero & render.size);
    if (src.isEmpty || dst.isEmpty) return null;
    final sx = dst.width / src.width, sy = dst.height / src.height;
    final paintTransform = Matrix4.translationValues(0, scrollOffset ?? 0, 0)
      ..multiply(render.getTransformTo(canvas));
    final toContent = paintTransform.clone()
      ..translateByDouble(
        dst.left - src.left * sx,
        dst.top - src.top * sy,
        0,
        1,
      )
      ..scaleByDouble(input.width * sx, input.height * sy, 1, 1);
    final inverse = Matrix4.tryInvert(toContent);
    if (inverse == null) return null;
    final bounds = MatrixUtils.transformRect(toContent, marker.crop)
        .intersect(MatrixUtils.transformRect(paintTransform, dst))
        .intersect(pageViewport);
    if (!bounds.isFinite || bounds.isEmpty) return null;
    return (
      geometry: _PaintedPage(
        marker.page,
        bounds,
        toContent,
        inverse,
        native.aspectRatio,
        marker.quarterTurns % 4,
      ),
      image: render,
    );
  }

  Rect selected(Rect drag) => MatrixUtils.transformRect(
    toImage,
    bounds.intersect(drag),
  ).intersect(const Rect.fromLTWH(0, 0, 1, 1));
}

Iterable<({_PaintedPage geometry, RenderImage image})> _paintedPages(
  BuildContext tree,
  RenderBox canvas, {
  double? scrollOffset,
}) {
  final pages = <({_PaintedPage geometry, RenderImage image})>[];
  void visit(Element element) {
    if (element.widget is BookmarkSelectionPage) {
      final painted = _PaintedPage.from(element, canvas, scrollOffset);
      if (painted != null) pages.add(painted);
    } else {
      element.visitChildElements(visit);
    }
  }

  tree.visitChildElements(visit);
  return pages;
}

Future<int?> _sampleColor(RenderImage render, Offset point) async {
  final image = render.attached ? render.image : null;
  if (image == null) return null;
  final x = (point.dx * image.width).floor().clamp(0, image.width - 1);
  final y = (point.dy * image.height).floor().clamp(0, image.height - 1);
  // Read one decoded pixel instead of copying the entire page into Dart.
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
    const Rect.fromLTWH(0, 0, 1, 1),
    Paint()..filterQuality = FilterQuality.none,
  );
  final picture = recorder.endRecording();
  ui.Image? pixel;
  try {
    pixel = await picture.toImage(1, 1);
    final rgba = await pixel.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (rgba == null || rgba.getUint8(3) == 0) return null;
    return rgba.getUint8(0) << 16 | rgba.getUint8(1) << 8 | rgba.getUint8(2);
  } finally {
    pixel?.dispose();
    picture.dispose();
  }
}

/// Freeze the hit point on a painted page when its context menu opens.
Future<int?> Function()? readerPageColorSample(
  BuildContext tree,
  RenderBox canvas,
  Offset local,
  int pageIndex,
) {
  for (final painted in _paintedPages(tree, canvas)) {
    final page = painted.geometry;
    if (page.page == pageIndex && page.bounds.contains(local)) {
      final point = MatrixUtils.transformPoint(page.toImage, local);
      return () => _sampleColor(painted.image, point);
    }
  }
  return null;
}

typedef ReaderBookmarkDragResult = ({int page, ImageRegionSelection selection});

/// Upright source pages share one width or height in the cover editor. The
/// two ends determine the crop on that strip; every interior page fills it.
class _StripSelection {
  const _StripSelection(this.first, this.head, this.last, this.tail, this.axis);

  final _PaintedPage first, last;
  final Rect head, tail;
  final Axis axis;

  Rect onPage(int index) {
    if (first.page == last.page) return head;
    if (axis == Axis.vertical) {
      return Rect.fromLTRB(
        math.min(head.left, tail.left),
        index == first.page ? head.top : 0,
        math.max(head.right, tail.right),
        index == last.page ? tail.bottom : 1,
      );
    }
    return Rect.fromLTRB(
      index == first.page ? head.left : 0,
      math.min(head.top, tail.top),
      index == last.page ? tail.right : 1,
      math.max(head.bottom, tail.bottom),
    );
  }

  ImageRegionSelection toCover(Map<int, _PaintedPage> pages) {
    if (first.page == last.page) {
      return (
        firstPage: first.page,
        secondPage: null,
        axis: Axis.vertical,
        rect: head,
        aspectRatio: first.aspect * head.width / head.height,
      );
    }
    final vertical = axis == Axis.vertical;
    double extent(_PaintedPage page) =>
        vertical ? 1 / page.aspect : page.aspect;
    final minPage = math.min(first.page, last.page);
    final maxPage = math.max(first.page, last.page);
    var total = 0.0;
    // Only needed once, on release. Pointer moves never walk the whole strip.
    for (var i = minPage; i <= maxPage; i++) {
      total += extent(pages[i]!);
    }
    final a = onPage(first.page), b = onPage(last.page);
    final rect = vertical
        ? Rect.fromLTRB(
            a.left,
            a.top * extent(first) / total,
            a.right,
            1 - (1 - b.bottom) * extent(last) / total,
          )
        : Rect.fromLTRB(
            a.left * extent(first) / total,
            a.top,
            1 - (1 - b.right) * extent(last) / total,
            a.bottom,
          );
    return (
      firstPage: first.page,
      secondPage: last.page,
      axis: axis,
      rect: rect,
      aspectRatio: (vertical ? 1 / total : total) * rect.width / rect.height,
    );
  }
}

class ReaderBookmarkDrag extends ChangeNotifier {
  ReaderBookmarkDrag({this.pageAxis = Axis.horizontal});

  final Axis pageAxis;
  final canvasKey = GlobalKey();
  Offset? _imageAnchor;
  Offset? origin;

  Offset get _contentOffset => Offset(0, _scrollPosition?.pixels ?? 0);
  List<Rect> highlights = const [];
  _PaintedPage? _start;
  final _pages = <int, _PaintedPage>{};
  int _firstMeasured = 0, _lastMeasured = 0;
  List<_PaintedPage> _laidOut = const [];
  ScrollPosition? _scrollPosition;
  BuildContext? _scrollTree;
  RenderBox? _canvas;
  Size? _canvasSize;
  _StripSelection? _strip;

  Widget buildCanvas(Widget child) => Stack(
    key: canvasKey,
    fit: StackFit.passthrough,
    children: [
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              foregroundPainter: ReaderBookmarkDragPainter(this),
            ),
          ),
        ),
      ),
    ],
  );

  void begin(
    BuildContext context,
    Offset global, {
    BuildContext? pageTree,
    ScrollPosition? scrollPosition,
    bool deferHighlight = false,
  }) {
    clear();
    final canvas = context.findRenderObject() as RenderBox?;
    if (canvas == null || !canvas.hasSize) return;
    final tree = pageTree ?? context;
    final pages = _paintedPages(
      tree,
      canvas,
      scrollOffset: scrollPosition?.pixels,
    ).map((painted) => painted.geometry);
    final local = canvas.globalToLocal(global);
    if (!(Offset.zero & canvas.size).contains(local)) return;
    final point = local + Offset(0, scrollPosition?.pixels ?? 0);
    final start = pages.where((p) => p.bounds.contains(point)).firstOrNull;
    if (start == null) return;
    _canvas = canvas;
    _canvasSize = canvas.size;
    _scrollPosition = scrollPosition;
    _scrollTree = scrollPosition == null ? null : tree;
    _imageAnchor = MatrixUtils.transformPoint(start.toImage, point);
    _start = start;
    _firstMeasured = _lastMeasured = start.page;
    _updatePages(pages);
    if (!deferHighlight) showAnchor();
  }

  void showAnchor() {
    final start = _start;
    if (start == null) return;
    origin =
        MatrixUtils.transformPoint(start.toContent, _imageAnchor!) -
        _contentOffset;
    notifyListeners();
  }

  // Hold only geometry for measured pages. The scrollable can release their
  // images and element trees as soon as they leave the viewport's cache.
  void _updatePages(Iterable<_PaintedPage> measured) {
    final anchor = _start!;
    _laidOut = [
      for (final page in measured)
        if (page.quarterTurns == anchor.quarterTurns) page,
    ];
    for (final page in _laidOut) {
      _pages[page.page] = page;
    }
    _start = _pages[anchor.page]!;
    while (_pages.containsKey(_firstMeasured - 1)) {
      _firstMeasured--;
    }
    while (_pages.containsKey(_lastMeasured + 1)) {
      _lastMeasured++;
    }
  }

  /// Limit each scroll step to where the next unmeasured page will be visible.
  /// Once laid out, that page extends the range and scrolling can continue.
  double limitScrollDelta(double delta) {
    final canvas = _canvas;
    if (canvas == null || delta == 0) return delta;
    final viewport = _contentOffset & canvas.size;
    if (delta > 0) {
      return (_pages[_lastMeasured]!.bounds.bottom - viewport.top).clamp(
        0,
        delta,
      );
    }
    return (_pages[_firstMeasured]!.bounds.top - viewport.bottom).clamp(
      delta,
      0,
    );
  }

  void move(Offset global) {
    final canvas = _canvas;
    if (canvas == null || origin == null) return;
    final tree = _scrollTree;
    if (!canvas.attached ||
        canvas.size != _canvasSize ||
        tree?.mounted == false) {
      clear();
      return;
    }
    if (tree != null) {
      // Use the list that received the press, including newly decoded rows.
      final pages = _paintedPages(
        tree,
        canvas,
        scrollOffset: _scrollPosition!.pixels,
      );
      _updatePages(pages.map((painted) => painted.geometry));
    }
    final start = _start!;
    final local = canvas.globalToLocal(global);
    final endpoint = tree == null
        ? local
        : Offset(
            local.dx.clamp(0, canvas.size.width),
            local.dy.clamp(0, canvas.size.height),
          );
    final anchor = MatrixUtils.transformPoint(start.toContent, _imageAnchor!);
    final previousOrigin = origin!;
    final previousHighlights = highlights;
    origin = anchor - _contentOffset;
    final drag = Rect.fromPoints(anchor, endpoint + _contentOffset);
    _strip = null;
    highlights = const [];
    if (drag.width >= 4 && drag.height >= 4) {
      final end = _endPage(start, drag, anchor, endpoint + _contentOffset);
      final strip = _selectionBetween(start, end, drag);
      _strip = strip;
      if (strip != null) _highlight(strip);
    }
    final viewport = Offset.zero & canvas.size;
    final crosshairMoved =
        highlights.isEmpty &&
        previousOrigin != origin &&
        (viewport.contains(previousOrigin) || viewport.contains(origin!));
    if (crosshairMoved || !listEquals(previousHighlights, highlights)) {
      notifyListeners();
    }
  }

  _PaintedPage _endPage(
    _PaintedPage start,
    Rect drag,
    Offset anchor,
    Offset point,
  ) {
    if (pageAxis == Axis.horizontal) {
      // Paged layouts only contain the current spread. Its visual order may be RTL.
      for (final page in _laidOut) {
        if ((page.page - start.page).abs() == 1 && page.bounds.overlaps(drag)) {
          return page;
        }
      }
      return start;
    }
    // Physical pages run top to bottom in continuous mode. Find the row at
    // the moving end without revisiting every page crossed on previous frames.
    final forward = point.dy >= anchor.dy;
    var low = forward ? start.page : _firstMeasured;
    var high = forward ? _lastMeasured : start.page;
    while (low < high) {
      if (forward) {
        final mid = (low + high + 1) ~/ 2;
        if (_pages[mid]!.bounds.top < point.dy) {
          low = mid;
        } else {
          high = mid - 1;
        }
      } else {
        final mid = (low + high) ~/ 2;
        if (_pages[mid]!.bounds.bottom > point.dy) {
          high = mid;
        } else {
          low = mid + 1;
        }
      }
    }
    // A point in the margin of a narrower end page may miss its image.
    final step = forward ? -1 : 1;
    for (var i = low; i != start.page; i += step) {
      if (_pages[i]!.bounds.overlaps(drag)) return _pages[i]!;
    }
    return start;
  }

  _StripSelection? _selectionBetween(
    _PaintedPage start,
    _PaintedPage end,
    Rect drag,
  ) {
    final startRect = start.selected(drag);
    if (startRect.isEmpty) return null;
    if (end.page == start.page) {
      return _StripSelection(start, startRect, start, startRect, Axis.vertical);
    }
    final endRect = end.selected(drag);
    final across = pageAxis == Axis.horizontal;
    final turns = start.quarterTurns;
    final sourceAxis = turns.isOdd ? flipAxis(pageAxis) : pageAxis;
    final reversed = turns == 2 || turns == (across ? 1 : 3);
    final startLeads = across
        ? start.bounds.center.dx < end.bounds.center.dx
        : start.bounds.center.dy < end.bounds.center.dy;
    return startLeads != reversed
        ? _StripSelection(start, startRect, end, endRect, sourceAxis)
        : _StripSelection(end, endRect, start, startRect, sourceAxis);
  }

  void _highlight(_StripSelection strip) {
    final viewport = _contentOffset & _canvas!.size;
    final minPage = math.min(strip.first.page, strip.last.page);
    final maxPage = math.max(strip.first.page, strip.last.page);
    final visible = <Rect>[];
    for (final page in _laidOut) {
      if (page.page < minPage ||
          page.page > maxPage ||
          !page.bounds.overlaps(viewport)) {
        continue;
      }
      final painted = MatrixUtils.transformRect(
        page.toContent,
        strip.onPage(page.page),
      ).intersect(page.bounds).intersect(viewport);
      if (!painted.isEmpty) visible.add(painted.shift(-_contentOffset));
    }
    highlights = visible;
  }

  ReaderBookmarkDragResult? end(Offset global) {
    move(global);
    final strip = _strip;
    final result = strip == null
        ? null
        : (page: _start!.page, selection: strip.toCover(_pages));
    clear();
    return result;
  }

  void clear() {
    if (_canvas == null) return;
    _canvas = null;
    _canvasSize = null;
    _start = null;
    _pages.clear();
    _laidOut = const [];
    _imageAnchor = null;
    origin = null;
    _scrollPosition = null;
    _scrollTree = null;
    _strip = null;
    highlights = const [];
    notifyListeners();
  }
}

class ReaderBookmarkDragPainter extends CustomPainter {
  ReaderBookmarkDragPainter(this.drag) : super(repaint: drag);
  final ReaderBookmarkDrag drag;
  @override
  void paint(Canvas canvas, Size size) {
    final start = drag.origin;
    if (start == null) return;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white
      ..strokeWidth = 1.5;
    final shadow = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.black87
      ..strokeWidth = 3;
    if (drag.highlights.isEmpty) {
      if (!(Offset.zero & size).contains(start)) return;
      for (final pen in [shadow, edge]) {
        canvas.drawLine(
          start - const Offset(6, 0),
          start + const Offset(6, 0),
          pen,
        );
        canvas.drawLine(
          start - const Offset(0, 6),
          start + const Offset(0, 6),
          pen,
        );
      }
      return;
    }
    final tint = Paint()..color = const Color(0x34339BFF);
    for (final r in drag.highlights) {
      canvas.drawRect(r, tint);
      canvas.drawRect(r, shadow);
      canvas.drawRect(r, edge);
    }
  }

  @override
  bool shouldRepaint(ReaderBookmarkDragPainter oldDelegate) =>
      oldDelegate.drag != drag;
}
