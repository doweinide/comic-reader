import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../../shared/utils/image_header_size.dart';
import '../domain/entities/reader_config.dart';
import 'providers/reader_controller.dart' show PageDecodeQuality, RectNorm;
import 'reader_image_provider.dart';

const readerResizeSettleDelay = Duration(milliseconds: 250);

double readerImageDecodePixelRatio(double devicePixelRatio) => devicePixelRatio;

/// Smart Fit 按实际显示区域决定；尺寸未就绪时等待，避免解码到错误档位。
BoxFit? readerPageBoxFit(PageFit fit, {Size? displaySize}) {
  return switch (fit) {
    PageFit.screen => BoxFit.contain,
    PageFit.width => BoxFit.fitWidth,
    PageFit.height => BoxFit.fitHeight,
    PageFit.original => BoxFit.none,
    PageFit.smart when displaySize != null =>
      displaySize.width > displaySize.height ? BoxFit.contain : BoxFit.fitWidth,
    PageFit.smart => null,
  };
}

/// 小窗口下仍要保留的最小解码物理像素（约束边）。
const int kReaderMinDecodePhysicalPx = 1280;

/// 按显示尺寸推导解码目标（保持宽高比，禁止视口硬拉伸）。
({int? cacheWidth, int? cacheHeight})? readerDecodeSizeFor({
  required Size layoutSize,
  required double devicePixelRatio,
  required BoxFit fit,
  required PageDecodeQuality quality,
  Size? imageSize,
  RectNorm? crop,
  double zoomScale = 1,
}) {
  if (fit == BoxFit.none) return null;
  if (quality == PageDecodeQuality.original) return null;
  if (layoutSize.width <= 0 || layoutSize.height <= 0) return null;

  final dpr = readerImageDecodePixelRatio(devicePixelRatio);
  final multiplier = switch (quality) {
    PageDecodeQuality.preview => 0.55,
    PageDecodeQuality.normal => 1.0,
    PageDecodeQuality.high => 1.6,
    PageDecodeQuality.original => 1.0,
  };

  final img = imageSize;
  final cropRect = crop;
  final inImageSpace = img != null && cropRect != null;
  final base = inImageSpace
      ? Size(img.width * cropRect.width, img.height * cropRect.height)
      : layoutSize;

  final scale = zoomScale.isFinite ? zoomScale.clamp(1.0, 6.0) : 1.0;
  var targetW = base.width * dpr * multiplier * scale;
  var targetH = base.height * dpr * multiplier * scale;

  if (!inImageSpace) {
    switch (fit) {
      case BoxFit.fitWidth:
        targetW = math.max(targetW, kReaderMinDecodePhysicalPx.toDouble());
      case BoxFit.fitHeight:
        targetH = math.max(targetH, kReaderMinDecodePhysicalPx.toDouble());
      case BoxFit.contain:
      case BoxFit.cover:
      case BoxFit.scaleDown:
        targetW = math.max(targetW, kReaderMinDecodePhysicalPx.toDouble());
        targetH = math.max(targetH, kReaderMinDecodePhysicalPx.toDouble());
      default:
        break;
    }
  } else {
    targetW = targetW.clamp(1.0, img.width);
    targetH = targetH.clamp(1.0, img.height);
  }

  return switch (fit) {
    BoxFit.fitWidth => (cacheWidth: targetW.ceil(), cacheHeight: null),
    BoxFit.fitHeight => (cacheWidth: null, cacheHeight: targetH.ceil()),
    BoxFit.contain || BoxFit.cover || BoxFit.scaleDown => (
      cacheWidth: targetW.ceil(),
      cacheHeight: targetH.ceil(),
    ),
    _ => null,
  };
}

/// 用 [ResizeImagePolicy.fit] 包装，保证宽高比不被 exact 策略拉变形。
ImageProvider<Object> readerImageProvider(
  Uint8List bytes, {
  int? cacheWidth,
  int? cacheHeight,
  bool openingPreview = false,
}) {
  if (openingPreview) {
    const maxEdge = 1024;
    if ((cacheWidth ?? maxEdge + 1) > maxEdge ||
        (cacheHeight ?? maxEdge + 1) > maxEdge) {
      final size = readImageHeaderSize(bytes);
      if (size == null || size.width > maxEdge || size.height > maxEdge) {
        cacheWidth = math.min(cacheWidth ?? maxEdge, maxEdge);
        cacheHeight = math.min(cacheHeight ?? maxEdge, maxEdge);
      }
    }
  }
  final base = ReaderMemoryImage(bytes);
  if (cacheWidth == null && cacheHeight == null) return base;
  return ResizeImage(
    base,
    width: cacheWidth,
    height: cacheHeight,
    policy: ResizeImagePolicy.fit,
    allowUpscaling: false,
  );
}

/// 预解码进 ImageCache：与显示路径使用同一 ImageProvider，命中同一缓存键。
Future<void> precacheReaderImage(
  ImageProvider<Object> provider, {
  ImageConfiguration configuration = const ImageConfiguration(),
}) {
  final completer = Completer<void>();
  final stream = provider.resolve(configuration);
  late ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      info.dispose();
      if (!completer.isCompleted) completer.complete();
      stream.removeListener(listener);
    },
    onError: (error, stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return completer.future;
}
