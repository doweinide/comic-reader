import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

enum ImageRegionPurpose { preview, colorSample }

/// Pages in the order they appear in the joined canvas.
class ImageRegionPageSource {
  const ImageRegionPageSource({
    required this.identity,
    required this.pageCount,
    required this.readPage,
    this.readSize,
  }) : assert(pageCount >= 0);

  /// Includes the content version and ordered page range, so rebuilding a
  /// preview with a new callback does not discard an identical source.
  final Object identity;
  final int pageCount;
  final Future<Uint8List> Function(int index) readPage;
  final Future<Size> Function(int index)? readSize;
}

const _fullRegion = Rect.fromLTRB(0, 0, 1, 1);
const _maximumPreviewSourcePixels = 16 * 1024 * 1024;
const _maximumSampleSourcePixels = 1024 * 1024;
const _maximumPreviewPixels = 2 * 1024 * 1024;

// Keep a small number of encoded covers in flight, including those waiting
// to decode. Only one request may allocate a large source bitmap at a time.
final _coverReads = _RegionQueue(3);
final _decodes = _RegionQueue(1);

@visibleForTesting
bool get hasPendingImageRegionWork =>
    _coverReads._active > 0 || _decodes._active > 0;

class _RegionQueue {
  _RegionQueue(this.limit);

  final int limit;
  int _active = 0;
  final _waiters = <({Completer<void> ready, bool Function() hasPriority})>[];

  Future<ui.Image?> run(
    Future<ui.Image?> Function() work,
    bool Function()? isCancelled,
    bool Function()? isVisible,
  ) async {
    if (_active < limit) {
      _active++;
    } else {
      final ready = Completer<void>();
      _waiters.add((
        ready: ready,
        hasPriority: () =>
            (isCancelled?.call() ?? false) || (isVisible?.call() ?? false),
      ));
      await ready.future;
    }
    try {
      if (isCancelled?.call() == true) return null;
      return await work();
    } finally {
      _release();
    }
  }

  void _release() {
    // Choose at handoff, since the viewport can move while work is pending.
    for (var i = 0; i < _waiters.length;) {
      final request = _waiters[i];
      try {
        if (request.hasPriority()) {
          _waiters.removeAt(i).ready.complete();
          return;
        }
        i++;
      } catch (error, stack) {
        _waiters.removeAt(i).ready.completeError(error, stack);
      }
    }
    if (_waiters.isEmpty) {
      _active--;
    } else {
      _waiters.removeAt(0).ready.complete();
    }
  }
}

/// Returns only the selected region, at the physical size needed by its viewer.
/// The caller owns the returned image. Canceled requests return null.
///
/// Source decoding is serialized and bounded separately from retained previews.
/// Flutter's codec has no source-region API: its internal decode allocations
/// can exceed the requested bitmap size, so this is not a process memory cap.
Future<ui.Image?> decodeImageRegion({
  List<Uint8List>? pages,
  ImageRegionPageSource? source,
  required Axis axis,
  required Rect crop,
  required Size targetPixels,
  Alignment? coverAlignment,
  int maxDimension = 4096,
  ImageRegionPurpose purpose = ImageRegionPurpose.preview,
  bool Function()? isCancelled,
  bool Function()? isVisible,
  bool readAhead = false,
}) {
  assert(maxDimension > 0);
  assert((pages == null) != (source == null));
  Future<ui.Image?> decode(
    List<Uint8List>? bytes,
    ImageRegionPageSource? input,
  ) => _decodes.run(
    () => _decodeSelection(
      pages: bytes,
      source: input,
      axis: axis,
      crop: crop,
      targetPixels: targetPixels,
      coverAlignment: coverAlignment,
      maxDimension: maxDimension,
      purpose: purpose,
      isCancelled: isCancelled,
    ),
    isCancelled,
    isVisible,
  );

  // A short cache miss need not hold the only decode slot during archive I/O.
  // Longer ranges and sources with separate size probes keep streaming.
  if (readAhead &&
      source != null &&
      source.readSize == null &&
      source.pageCount > 0 &&
      source.pageCount <= 2) {
    return _coverReads.run(
      () async {
        final encoded = <Uint8List>[];
        for (var i = 0; i < source.pageCount; i++) {
          if (isCancelled?.call() == true) return null;
          encoded.add(await source.readPage(i));
        }
        if (isCancelled?.call() == true) return null;
        return decode(encoded, null);
      },
      isCancelled,
      isVisible,
    );
  }
  return decode(pages, source);
}

class _EncodedRegionPage {
  _EncodedRegionPage(this.buffer, this.descriptor, this.isJpeg);

  final ui.ImmutableBuffer buffer;
  final ui.ImageDescriptor descriptor;
  final bool isJpeg;
  Size get size =>
      Size(descriptor.width.toDouble(), descriptor.height.toDouble());

  static Future<_EncodedRegionPage> open(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final jpeg =
          bytes.length >= 3 &&
          bytes[0] == 0xff &&
          bytes[1] == 0xd8 &&
          bytes[2] == 0xff;
      return _EncodedRegionPage(buffer, descriptor, jpeg);
    } catch (_) {
      buffer.dispose();
      rethrow;
    }
  }

  void dispose() {
    descriptor.dispose();
    buffer.dispose();
  }
}

Future<ui.Image?> _decodeSelection({
  required List<Uint8List>? pages,
  required ImageRegionPageSource? source,
  required Axis axis,
  required Rect crop,
  required Size targetPixels,
  required Alignment? coverAlignment,
  required int maxDimension,
  required ImageRegionPurpose purpose,
  required bool Function()? isCancelled,
}) async {
  final count = source?.pageCount ?? pages!.length;
  if (count == 0 ||
      !crop.isFinite ||
      !targetPixels.isFinite ||
      targetPixels.isEmpty) {
    return null;
  }
  final normalized = crop.intersect(_fullRegion);
  if (normalized.isEmpty) return null;
  Future<_EncodedRegionPage> openPage(int i) async =>
      _EncodedRegionPage.open(pages?[i] ?? await source!.readPage(i));
  final sizes = <Size>[];
  final retained = <int, _EncodedRegionPage>{};
  var retainedBytes = 0;
  final patches = <(ui.Image, Rect)>[];
  try {
    for (var i = 0; i < count; i++) {
      if (isCancelled?.call() == true) return null;
      final readSize = source?.readSize;
      if (readSize != null) {
        final size = await readSize(i);
        if (!size.isFinite || size.isEmpty) {
          throw const FormatException('页面尺寸无效');
        }
        sizes.add(size);
      } else {
        final page = await openPage(i);
        sizes.add(page.size);
        // Typical short selections can reuse their headers and encoded bytes
        // during painting. Long ranges keep only a bounded prefix of pages.
        if (count <= 2 ||
            (retained.length < 8 &&
                retainedBytes + page.buffer.length <= 8 * 1024 * 1024)) {
          retained[i] = page;
          retainedBytes += page.buffer.length;
        } else {
          page.dispose();
        }
      }
    }
    if (isCancelled?.call() == true) return null;
    final vertical = axis == Axis.vertical;
    final breadth = vertical ? sizes.first.width : sizes.first.height;
    final pageRects = <Rect>[];
    var length = 0.0;
    for (final size in sizes) {
      final extent = vertical
          ? breadth * size.height / size.width
          : breadth * size.width / size.height;
      pageRects.add(
        vertical
            ? Rect.fromLTWH(0, length, breadth, extent)
            : Rect.fromLTWH(length, 0, extent, breadth),
      );
      length += extent;
    }
    final joined = vertical ? Size(breadth, length) : Size(length, breadth);
    var selection = Rect.fromLTWH(
      normalized.left * joined.width,
      normalized.top * joined.height,
      normalized.width * joined.width,
      normalized.height * joined.height,
    );
    if (coverAlignment != null) {
      final fit = applyBoxFit(BoxFit.cover, selection.size, targetPixels);
      selection = coverAlignment.inscribe(fit.source, selection);
    }
    // Joined coordinates use the first page's breadth. Other source pages
    // may have more native pixels at the same breadth.
    var nativeScale = 0.0;
    for (var i = 0; i < count; i++) {
      if (!pageRects[i].intersect(selection).isEmpty) {
        nativeScale = math.max(
          nativeScale,
          sizes[i].width / pageRects[i].width,
        );
      }
    }
    var scale = math.min(
      nativeScale,
      math.min(
        targetPixels.width / selection.width,
        targetPixels.height / selection.height,
      ),
    );
    scale = math.min(scale, maxDimension / selection.size.longestSide);
    scale = math.min(
      scale,
      math.sqrt(_maximumPreviewPixels / (selection.width * selection.height)),
    );
    final outputWidth = math.max(1, (selection.width * scale).floor());
    final outputHeight = math.max(1, (selection.height * scale).floor());
    final outputScaleX = outputWidth / selection.width;
    final outputScaleY = outputHeight / selection.height;

    for (var i = 0; i < count; i++) {
      if (isCancelled?.call() == true) return null;
      final pageRect = pageRects[i];
      final visible = pageRect.intersect(selection);
      if (visible.isEmpty) continue;
      // Snap the shared page boundary once in output space. Painting adjacent
      // fractional rectangles separately leaves partially transparent seams.
      final outputRect = Rect.fromLTRB(
        ((visible.left - selection.left) * outputScaleX).roundToDouble(),
        ((visible.top - selection.top) * outputScaleY).roundToDouble(),
        ((visible.right - selection.left) * outputScaleX).roundToDouble(),
        ((visible.bottom - selection.top) * outputScaleY).roundToDouble(),
      );
      if (outputRect.isEmpty) continue;
      final page = retained.remove(i) ?? await openPage(i);
      try {
        if (page.size != sizes[i]) throw const FormatException('页面尺寸已变化');
        final patch = await _decodePatch(
          page: page,
          pageRect: pageRect,
          visible: visible,
          outputRect: outputRect,
          purpose: purpose,
          isCancelled: isCancelled,
        );
        if (patch == null) return null;
        patches.add((patch, outputRect));
      } finally {
        page.dispose();
      }
    }
    if (isCancelled?.call() == true || patches.isEmpty) return null;
    if (patches.length == 1 &&
        patches.first.$1.width == outputWidth &&
        patches.first.$1.height == outputHeight) {
      return patches.removeLast().$1;
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final (patch, destination) in patches) {
      canvas.drawImageRect(
        patch,
        Rect.fromLTWH(0, 0, patch.width.toDouble(), patch.height.toDouble()),
        destination,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    final picture = recorder.endRecording();
    try {
      final result = await picture.toImage(outputWidth, outputHeight);
      if (isCancelled?.call() == true) {
        result.dispose();
        return null;
      }
      return result;
    } finally {
      picture.dispose();
    }
  } finally {
    for (final (patch, _) in patches) {
      patch.dispose();
    }
    for (final page in retained.values) {
      page.dispose();
    }
  }
}

Future<ui.Image?> _decodePatch({
  required _EncodedRegionPage page,
  required Rect pageRect,
  required Rect visible,
  required Rect outputRect,
  required ImageRegionPurpose purpose,
  required bool Function()? isCancelled,
}) async {
  if (isCancelled?.call() == true) return null;
  final size = page.size;
  final sampling = purpose == ImageRegionPurpose.colorSample;
  final budget = sampling
      ? _maximumSampleSourcePixels
      : _maximumPreviewSourcePixels;
  var sourceScale = math.min(
    1.0,
    math.min(
      16384 / size.longestSide,
      math.sqrt(budget / (size.width * size.height)),
    ),
  );
  if (sampling || page.isJpeg) {
    // Request enough source pixels for the visible crop, including when a
    // small selection fills a large card.
    final cropWidth = size.width * visible.width / pageRect.width;
    final cropHeight = size.height * visible.height / pageRect.height;
    if (sampling) {
      final cropScale = math.max(
        (5 * outputRect.width + 1) / cropWidth,
        (5 * outputRect.height + 1) / cropHeight,
      );
      sourceScale = math.min(
        sourceScale,
        page.isJpeg ? cropScale : math.max(.5, cropScale),
      );
    } else {
      // Native JPEG reductions avoid allocating a full-page bitmap for a
      // thumbnail. Leave at least 2x detail for the final filtered reduction.
      final needed =
          2 *
          math.max(
            outputRect.width / cropWidth,
            outputRect.height / cropHeight,
          );
      var jpegScale = 1.0;
      while (jpegScale > .125 && jpegScale / 2 >= needed) {
        jpegScale /= 2;
      }
      sourceScale = math.min(sourceScale, jpegScale);
    }
  }
  int codecPixels(double length) => math.max(
    1,
    page.isJpeg && !sampling
        ? (length * sourceScale).ceil()
        : (length * sourceScale).floor(),
  );
  final codec = await page.descriptor.instantiateCodec(
    targetWidth: codecPixels(size.width),
    targetHeight: codecPixels(size.height),
  );
  ui.Image? decoded;
  try {
    try {
      if (isCancelled?.call() == true) return null;
      decoded = (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
    if (isCancelled?.call() == true) return null;
    final patchWidth = math.max(1, outputRect.width.ceil());
    final patchHeight = math.max(1, outputRect.height.ceil());
    final sourceRect = Rect.fromLTWH(
      (visible.left - pageRect.left) / pageRect.width * decoded.width,
      (visible.top - pageRect.top) / pageRect.height * decoded.height,
      visible.width / pageRect.width * decoded.width,
      visible.height / pageRect.height * decoded.height,
    );
    final sourceImage = decoded;
    decoded = null; // _resampleRegion owns and releases the source image.
    return await _resampleRegion(
      sourceImage,
      sourceRect,
      patchWidth,
      patchHeight,
      isCancelled,
      filterLevels: !sampling,
    );
  } finally {
    decoded?.dispose();
  }
}

/// Takes ownership of [source], retaining only the current filtered level.
/// Filter aligned image levels before cropping: a fractional source rectangle
/// in the first reduction can alias screen tones even with medium filtering.
/// Each axis shrinks by at most 2x, retaining only the current filtered level.
Future<ui.Image?> _resampleRegion(
  ui.Image source,
  Rect sourceRect,
  int width,
  int height,
  bool Function()? isCancelled, {
  required bool filterLevels,
}) async {
  ui.Image? current = source;
  var region = sourceRect;
  try {
    while (true) {
      if (isCancelled?.call() == true) return null;
      final shrinkX = filterLevels && region.width >= width * 2;
      final shrinkY = filterLevels && region.height >= height * 2;
      final finalStep = !shrinkX && !shrinkY;
      final nextWidth = finalStep
          ? width
          : shrinkX
          ? (current!.width / 2).ceil()
          : current!.width;
      final nextHeight = finalStep
          ? height
          : shrinkY
          ? (current!.height / 2).ceil()
          : current!.height;
      final scaleX = shrinkX ? .5 : 1.0;
      final scaleY = shrinkY ? .5 : 1.0;
      final destination = Rect.fromLTWH(
        0,
        0,
        nextWidth.toDouble(),
        nextHeight.toDouble(),
      );
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      ui.ImageShader? shader;
      ui.Picture? picture;
      ui.Image next;
      try {
        if (finalStep) {
          canvas.drawImageRect(
            current!,
            region,
            destination,
            Paint()..filterQuality = FilterQuality.medium,
          );
        } else {
          // Keep an exact 0.5 scale even for odd source dimensions. Stretching
          // an odd image to ceil(size / 2) changes the sampling phase and can
          // turn dense black/white checks into broad gray bands. Clamp extends
          // the last pixel into the spare half pixel without adding transparency.
          shader = ui.ImageShader(
            current!,
            TileMode.clamp,
            TileMode.clamp,
            Matrix4.diagonal3Values(scaleX, scaleY, 1).storage,
            filterQuality: FilterQuality.medium,
          );
          canvas.drawRect(destination, Paint()..shader = shader);
        }
        picture = recorder.endRecording();
        next = await picture.toImage(nextWidth, nextHeight);
      } finally {
        picture?.dispose();
        shader?.dispose();
      }
      if (!finalStep) {
        region = Rect.fromLTRB(
          region.left * scaleX,
          region.top * scaleY,
          region.right * scaleX,
          region.bottom * scaleY,
        );
      }
      current.dispose();
      current = next;
      if (isCancelled?.call() == true) return null;
      if (finalStep) {
        current = null;
        return next;
      }
    }
  } finally {
    current?.dispose();
  }
}
