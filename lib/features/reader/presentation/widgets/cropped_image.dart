import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../domain/entities/reader_color_tuning.dart';
import '../providers/reader_controller.dart';
import '../reader_image_utils.dart';
import 'reader_page_raster.dart';

/// 裁切显示：归一化裁切区域 + 原始尺寸渲染 + ClipRect
///
/// 解码发生在**原图坐标系**：Image 先铺满 imageSize，再 clip 到 crop，
/// 最后由 FittedBox 缩到视口。位图仍包含整张源图，解码预算按完整源坐标
/// 计算；否则半区预算会再次缩小整个源图，丢失细节，两个半页也无法共用缓存。
class CroppedImage extends StatelessWidget {
  const CroppedImage({
    super.key,
    required this.bytes,
    required this.imageSize,
    required this.crop,
    required this.fit,
    required this.quality,
    this.alignment = Alignment.center,
    this.errorBuilder,
    this.zoomScale = 1,
    this.tuning = const ReaderColorTuning(),
    this.previewChapterPath,
    this.onFirstFrame,
    this.openingPreview = false,
    this.fadeIn = false,
  });

  final Uint8List bytes;
  final Size imageSize;
  final RectNorm crop;
  final BoxFit fit;
  final PageDecodeQuality quality;
  final Alignment alignment;
  final ImageErrorWidgetBuilder? errorBuilder;
  final double zoomScale;
  final ReaderColorTuning tuning;
  final String? previewChapterPath;
  final VoidCallback? onFirstFrame;
  final bool openingPreview;
  final bool fadeIn;

  @override
  Widget build(BuildContext context) {
    final cropSize = Size(
      imageSize.width * crop.width,
      imageSize.height * crop.height,
    );
    if (cropSize.width <= 0 ||
        cropSize.height <= 0 ||
        imageSize.width <= 0 ||
        imageSize.height <= 0) {
      return const Center(child: Text('裁切区域没有内容'));
    }
    final decode = readerDecodeSizeFor(
      layoutSize: imageSize,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      // 显示方式只控制 FittedBox；同一物理源的半区共享固定解码键。
      fit: fit == BoxFit.none ? BoxFit.none : BoxFit.contain,
      quality: quality,
      zoomScale: zoomScale,
      imageSize: imageSize,
      crop: const RectNorm(0, 0, 1, 1),
    );

    return Align(
      alignment: alignment,
      child: FittedBox(
        fit: fit == BoxFit.none ? BoxFit.contain : fit,
        child: SizedBox.fromSize(
          size: cropSize,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: imageSize.width,
              maxWidth: imageSize.width,
              minHeight: imageSize.height,
              maxHeight: imageSize.height,
              child: Transform.translate(
                offset: Offset(
                  -crop.left * imageSize.width,
                  -crop.top * imageSize.height,
                ),
                child: SizedBox(
                  width: imageSize.width,
                  height: imageSize.height,
                  child: ReaderPageRaster(
                    image: readerImageProvider(
                      bytes,
                      cacheWidth: decode?.cacheWidth,
                      cacheHeight: decode?.cacheHeight,
                      openingPreview: openingPreview,
                    ),
                    // fill：让解码位图铺满 imageSize 盒子，
                    // 保证 clip 到的 crop 区域有完整图像内容。
                    fit: BoxFit.fill,
                    alignment: Alignment.topLeft,
                    tuning: tuning,
                    previewChapterPath: previewChapterPath,
                    onFirstFrame: onFirstFrame,
                    fadeIn: fadeIn,
                    errorBuilder: errorBuilder,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
