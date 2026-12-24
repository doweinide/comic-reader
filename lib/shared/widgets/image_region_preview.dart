import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import 'image_region_decoder.dart';
import 'thumbnail_gallery_layout.dart' show thumbnailInViewport;
export 'image_region_decoder.dart'
    show ImageRegionPageSource, decodeImageRegion;

const _fullRegion = Rect.fromLTRB(0, 0, 1, 1);

/// Round up preview decode requests to absorb small changes in layout size.
int previewDecodePixelBucket(double physicalPixels) =>
    math.max(1, (physicalPixels / 32).ceil() * 32);

/// A bounded bitmap with the geometry of the original image.
class RegionImage {
  const RegionImage(this.image, this.originalSize);

  final ui.Image image;
  final Size originalSize;

  void dispose() => image.dispose();
}

Future<RegionImage> decodeRegionImage(
  Uint8List bytes, {
  int maxDimension = 1536,
}) async {
  assert(maxDimension > 0);
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = Size(
      descriptor.width.toDouble(),
      descriptor.height.toDouble(),
    );
    final scale = math.min(
      1.0,
      math.min(
        maxDimension / size.longestSide,
        math.sqrt((2 * 1024 * 1024) / (size.width * size.height)),
      ),
    );
    codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (size.width * scale).floor()),
      targetHeight: math.max(1, (size.height * scale).floor()),
    );
    return RegionImage((await codec.getNextFrame()).image, size);
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

/// Joins images along [axis] with a shared width (vertical) or height (horizontal).
Size regionSourceSize(List<RegionImage> images, Axis axis) {
  if (images.isEmpty) return Size.zero;
  final first = images.first.originalSize;
  final vertical = axis == Axis.vertical;
  final breadth = vertical ? first.width : first.height;
  var length = 0.0;
  for (final image in images) {
    length += _pageLength(image.originalSize, breadth, vertical);
  }
  return vertical ? Size(breadth, length) : Size(length, breadth);
}

double _pageLength(Size size, double breadth, bool vertical) => vertical
    ? breadth * size.height / size.width
    : breadth * size.width / size.height;

/// Paints a rectangle normalized to the joined images. The caller owns [images].
class ImageRegionCanvas extends StatelessWidget {
  const ImageRegionCanvas({
    super.key,
    required this.images,
    required this.axis,
    this.crop = _fullRegion,
  });

  final List<RegionImage> images;
  final Axis axis;
  final Rect crop;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    child: CustomPaint(
      painter: _RegionPainter(
        images,
        axis,
        crop,
        MediaQuery.maybeInvertColorsOf(context) ?? false,
      ),
      child: const SizedBox.expand(),
    ),
  );
}

/// Retains previews of versioned sources across virtualized rows.
class ImageRegionPreviewCache with WidgetsBindingObserver {
  ImageRegionPreviewCache() {
    WidgetsBinding.instance.addObserver(this);
  }

  static const _byteLimit = 16 * 1024 * 1024;
  static const _entryLimit = 128;
  final _images = <Object, ui.Image>{};
  int _bytes = 0;
  int _generation = 0;

  static int _sizeOf(ui.Image image) => image.width * image.height * 4;

  ui.Image? _lookup(Object key) {
    final image = _images.remove(key);
    if (image == null) return null;
    _images[key] = image;
    return image.clone();
  }

  void _store(Object key, ui.Image image, int generation) {
    final size = _sizeOf(image);
    if (generation != _generation || size > _byteLimit) return;
    _evict(key);
    while (_images.length >= _entryLimit || _bytes + size > _byteLimit) {
      _evict(_images.keys.first);
    }
    _images[key] = image.clone();
    _bytes += size;
  }

  void _evict(Object key) {
    final image = _images.remove(key);
    if (image == null) return;
    _bytes -= _sizeOf(image);
    image.dispose();
  }

  @override
  void didHaveMemoryPressure() {
    _generation++;
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _bytes = 0;
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    didHaveMemoryPressure();
  }
}

/// Owns the decoded images for a bounded preview of a saved selection.
class ImageRegionPreview extends StatefulWidget {
  const ImageRegionPreview({
    super.key,
    required this.pages,
    required this.axis,
    required this.crop,
    this.coverAlignment,
    this.maxDimension = 4096,
    this.fallback,
    this.errorFallback,
  }) : source = null,
       cache = null,
       assert(maxDimension > 0);

  const ImageRegionPreview.source({
    super.key,
    required ImageRegionPageSource this.source,
    required this.axis,
    required this.crop,
    this.cache,
    this.coverAlignment,
    this.maxDimension = 4096,
    this.fallback,
    this.errorFallback,
  }) : pages = const [],
       assert(maxDimension > 0);

  final List<Uint8List> pages;
  final ImageRegionPageSource? source;

  /// An optional cache for stable source identities that do not retain bytes.
  final ImageRegionPreviewCache? cache;
  final Axis axis;
  final Rect crop;

  /// Crop to fill the viewport using this alignment. Null shows the selection whole.
  final Alignment? coverAlignment;

  /// Maximum edge of the retained selection, not of the full source page.
  final int maxDimension;
  final Widget? fallback;
  final Widget? errorFallback;

  @override
  State<ImageRegionPreview> createState() => _ImageRegionPreviewState();
}

class _ImageRegionPreviewState extends State<ImageRegionPreview> {
  ui.Image? _image;
  Size? _requestedPixels;
  int _generation = 0;
  bool _failed = false;
  bool _pending = false;

  @override
  void didUpdateWidget(ImageRegionPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedSource =
        oldWidget.source?.identity != widget.source?.identity ||
        oldWidget.source?.pageCount != widget.source?.pageCount ||
        oldWidget.cache != widget.cache ||
        !listEquals(oldWidget.pages, widget.pages) ||
        oldWidget.crop != widget.crop ||
        oldWidget.axis != widget.axis ||
        oldWidget.coverAlignment != widget.coverAlignment;
    if (changedSource || oldWidget.maxDimension != widget.maxDimension) {
      _generation++;
      _requestedPixels = null;
      _pending = false;
      if (changedSource) {
        _image?.dispose();
        _image = null;
      }
    }
  }

  void _request(Size pixels) {
    if (_requestedPixels == pixels) return;
    _requestedPixels = pixels;
    _failed = false;
    _pending = true;
    final generation = ++_generation;
    final source = widget.source;
    final pages = source == null ? List<Uint8List>.of(widget.pages) : null;
    final crop = widget.crop;
    final axis = widget.axis;
    final coverAlignment = widget.coverAlignment;
    final maxDimension = widget.maxDimension;
    final cache = widget.cache;
    final cacheGeneration = cache?._generation;
    final cacheKey = cache == null || source == null
        ? null
        : (
            source.identity,
            source.pageCount,
            crop,
            axis,
            coverAlignment,
            maxDimension,
            pixels,
          );
    final cached = cacheKey == null ? null : cache?._lookup(cacheKey);
    if (cached != null) {
      _image?.dispose();
      _image = cached;
      _pending = false;
      return;
    }
    // A sliver can build and discard intermediate children in one layout.
    // Only a surviving preview may enter the shared bounded decode queue.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      bool canceled() => !mounted || generation != _generation;
      if (canceled()) return;
      final renderBox = context.findRenderObject() as RenderBox?;
      Duration? checkedFrame;
      var inViewport = false;
      bool visible() {
        // Both queues can hand off several times before the next layout.
        final frame = WidgetsBinding.instance.currentSystemFrameTimeStamp;
        if (checkedFrame != frame) {
          checkedFrame = frame;
          inViewport = thumbnailInViewport(renderBox);
        }
        return inViewport;
      }

      unawaited(() async {
        ui.Image? image;
        try {
          image = await decodeImageRegion(
            pages: pages,
            source: source,
            axis: axis,
            crop: crop,
            targetPixels: pixels,
            coverAlignment: coverAlignment,
            maxDimension: maxDimension,
            isCancelled: canceled,
            isVisible: visible,
            readAhead: cache != null,
          );
        } catch (_) {
          // Keep the prior-resolution image or the caller's source fallback.
        }
        if (canceled()) {
          image?.dispose();
          return;
        }
        _pending = false;
        if (image == null) {
          setState(() => _failed = true);
          return;
        }
        final previous = _image;
        if (cache != null && cacheKey != null) {
          cache._store(cacheKey, image, cacheGeneration!);
        }
        setState(() => _image = image);
        previous?.dispose();
      }());
    });
  }

  @override
  void dispose() {
    _generation++;
    _image?.dispose();
    super.dispose();
  }

  Widget _buildPreview(BuildContext context) {
    final image = _image;
    return image == null
        ? (_failed ? widget.errorFallback : null) ??
              widget.fallback ??
              const SizedBox.expand()
        : Semantics(
            image: true,
            child: RawImage(
              image: image,
              fit: widget.coverAlignment == null
                  ? BoxFit.contain
                  : BoxFit.cover,
              alignment: widget.coverAlignment ?? Alignment.center,
              filterQuality: FilterQuality.medium,
              invertColors: MediaQuery.maybeInvertColorsOf(context) ?? false,
            ),
          );
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.hasBoundedWidth &&
            constraints.hasBoundedHeight &&
            !constraints.biggest.isEmpty) {
          double pixels(double logical) => previewDecodePixelBucket(
            logical * dpr,
          ).clamp(1, widget.maxDimension).toDouble();
          final size = constraints.biggest;
          // A cover crop uses the viewport aspect ratio before pixel rounding.
          final target = widget.coverAlignment == null
              ? Size(pixels(size.width), pixels(size.height))
              : size * (pixels(size.longestSide) / size.longestSide);
          // Only unfinished previews watch navigation. An outgoing gallery
          // remains mounted while the next page animates over it.
          if (_pending || target != _requestedPixels) {
            return Builder(
              builder: (context) {
                if ((ModalRoute.isCurrentOf(context) ?? true) &&
                    TickerMode.valuesOf(context).enabled) {
                  _request(target);
                } else if (_pending) {
                  _generation++;
                  _requestedPixels = null;
                  _pending = false;
                }
                return _buildPreview(context);
              },
            );
          }
        }
        return _buildPreview(context);
      },
    );
  }
}

class _RegionPainter extends CustomPainter {
  const _RegionPainter(this.images, this.axis, this.crop, this.invertColors);

  final List<RegionImage> images;
  final Axis axis;
  final Rect crop;
  final bool invertColors;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || images.isEmpty) return;
    final source = regionSourceSize(images, axis);
    final normalized = crop.isFinite
        ? crop.intersect(_fullRegion)
        : _fullRegion;
    if (normalized.isEmpty) return;
    final selection = Rect.fromLTWH(
      normalized.left * source.width,
      normalized.top * source.height,
      normalized.width * source.width,
      normalized.height * source.height,
    );
    final fit = applyBoxFit(BoxFit.contain, selection.size, size);
    final output = Alignment.center.inscribe(
      fit.destination,
      Offset.zero & size,
    );
    final scale = output.width / selection.width;
    final vertical = axis == Axis.vertical;
    final breadth = vertical ? source.width : source.height;
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..invertColors = invertColors;

    var start = 0.0;
    for (final page in images) {
      final length = _pageLength(page.originalSize, breadth, vertical);
      final pageRect = vertical
          ? Rect.fromLTWH(0, start, breadth, length)
          : Rect.fromLTWH(start, 0, length, breadth);
      start += length;
      final visible = pageRect.intersect(selection);
      if (visible.isEmpty) continue;
      final pixelX = page.image.width / pageRect.width;
      final pixelY = page.image.height / pageRect.height;
      canvas.drawImageRect(
        page.image,
        Rect.fromLTWH(
          (visible.left - pageRect.left) * pixelX,
          (visible.top - pageRect.top) * pixelY,
          visible.width * pixelX,
          visible.height * pixelY,
        ),
        Rect.fromLTWH(
          output.left + (visible.left - selection.left) * scale,
          output.top + (visible.top - selection.top) * scale,
          visible.width * scale,
          visible.height * scale,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_RegionPainter oldDelegate) =>
      !listEquals(images, oldDelegate.images) ||
      axis != oldDelegate.axis ||
      crop != oldDelegate.crop ||
      invertColors != oldDelegate.invertColors;
}

/// Pages share a height (horizontal) or width (vertical). Their individual
/// aspect ratios determine their exact share of a spread, including RTL order.
Rect regionPairPageFrame(
  int index,
  double pageAspect,
  double canvasAspect,
  Axis axis,
) {
  if (axis == Axis.vertical) {
    final height = (canvasAspect / pageAspect).clamp(0.0, 1.0);
    return Rect.fromLTWH(0, index == 0 ? 0 : 1 - height, 1, height);
  }
  final width = (pageAspect / canvasAspect).clamp(0.0, 1.0);
  return Rect.fromLTWH(index == 0 ? 0 : 1 - width, 0, width, 1);
}
