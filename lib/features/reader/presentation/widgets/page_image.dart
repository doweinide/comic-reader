import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../library/presentation/providers/bookmark_thumb_bytes.dart';
import '../../../library/domain/entities/reading_progress.dart';
import '../../domain/contracts/comic_source.dart';
import '../../domain/entities/reader_config.dart';
import '../providers/reader_controller.dart';
import '../providers/reader_cache_providers.dart';
import '../reader_image_utils.dart';
import 'cropped_image.dart';
import 'favorite_page_overlay.dart';
import 'page_loading_placeholder.dart';
import 'zoomable_image.dart';
import 'reader_page_error.dart';
import 'reader_bookmark_drag.dart';
import 'reader_opening_frame.dart';
import 'reader_page_raster.dart';

/// 页面图片：Smart Fit + 裁切 + 旋转 + 缩放（移动端双指捏合）
class PageImage extends ConsumerStatefulWidget {
  const PageImage({
    super.key,
    required this.chapterPath,
    required this.pageIndex,
    required this.config,
    required this.zoomed,
    this.visibleOnOpen = false,
    this.layoutSize,
    this.pagePart = ReadingPagePart.full,
    this.bookmarkRegion,
  });

  final String chapterPath;
  final int pageIndex;
  final ReaderConfig config;
  final bool zoomed;

  /// A continuous row can share the first screen without being the anchor.
  final bool visibleOnOpen;

  /// 原图的显示半区；物理页字节和尺寸仍由同一个 provider 缓存。
  final ReadingPagePart pagePart;
  final Rect? bookmarkRegion;

  /// 双页等局部视口的解码目标，避免每张图都按整屏分辨率解码。
  final Size? layoutSize;

  @override
  ConsumerState<PageImage> createState() => PageImageState();
}

class PageImageState extends ConsumerState<PageImage> {
  Uint8List? _failedBytes;
  Uint8List? _pendingFailureBytes;
  int _decodeGeneration = 0;
  bool _fadeOpeningFrame = false;
  bool _openingPreviewRequested = false;
  bool _openingPreviewReady = false;

  @override
  void didUpdateWidget(covariant PageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapterPath != widget.chapterPath ||
        oldWidget.pageIndex != widget.pageIndex) {
      _decodeGeneration++;
      _failedBytes = null;
      _pendingFailureBytes = null;
      _fadeOpeningFrame = false;
      _openingPreviewRequested = false;
      _openingPreviewReady = false;
    }
  }

  Widget _error(Size? size, String message) => PageLoadingPlaceholder(
    size: size,
    child: ReaderPageError(
      path: widget.chapterPath,
      pageIndex: widget.pageIndex,
      message: message,
      onRetry: () async {
        setState(() {
          _decodeGeneration++;
          _failedBytes = null;
          _pendingFailureBytes = null;
          _openingPreviewRequested = false;
          _openingPreviewReady = false;
        });
        await ref
            .read(readerControllerProvider.notifier)
            .retryPage(widget.chapterPath, widget.pageIndex);
      },
    ),
  );

  Widget _decodeFailure(Uint8List bytes) {
    if (!identical(_pendingFailureBytes, bytes)) {
      _pendingFailureBytes = bytes;
      final generation = _decodeGeneration;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            generation != _decodeGeneration ||
            !identical(_pendingFailureBytes, bytes)) {
          return;
        }
        setState(() => _failedBytes = bytes);
      });
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final pageKey = (widget.chapterPath, widget.pageIndex);
    final renderHint = ref.watch(pageRenderHintProvider(pageKey));
    final opening = ReaderOpeningFrame.maybeOf(context);
    final inFlight = opening?.inFlight ?? false;
    final onOpeningFrame = renderHint.isPrimary ? opening?.onReady : null;
    if ((renderHint.isPrimary && opening?.isPending() == true) ||
        (inFlight && widget.visibleOnOpen)) {
      _fadeOpeningFrame = true;
    }
    final shouldKeepDimensions =
        widget.bookmarkRegion != null ||
        widget.pagePart != ReadingPagePart.full ||
        config.mode == ReaderMode.continuous ||
        config.fit == PageFit.width ||
        config.fit == PageFit.smart ||
        config.autoCrop ||
        !config.margins.isZero;
    final dimensions = shouldKeepDimensions
        ? ref.watch(pageDimensionsProvider(pageKey))
        : null;
    final dims = dimensions?.valueOrNull;
    final baseCrop = _effectiveCrop();
    final bookmarkCrop = _bookmarkCrop(baseCrop);
    final crop = bookmarkCrop ?? baseCrop;
    final displaySize = _croppedPlaceholderSize(dims, crop);
    if (crop != null && (crop.width <= 0 || crop.height <= 0)) {
      onOpeningFrame?.call();
      return Center(
        child: Text(
          widget.pagePart == ReadingPagePart.full ? '裁切区域没有内容' : '此半页无内容',
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      );
    }
    if (inFlight && !renderHint.isPrimary && !widget.visibleOnOpen) {
      // Reserve the exact row height without animating loaders in cached rows.
      return PageLoadingPlaceholder(
        size: displaySize,
        child: const SizedBox.shrink(),
      );
    }
    if (!inFlight &&
        !renderHint.isPrimary &&
        config.isVerticalScroll &&
        !renderHint.inRenderWindow &&
        !renderHint.inPreloadWindow) {
      return PageLoadingPlaceholder(size: displaySize);
    }
    final bytesAsync = _pageBytes(pageKey, inFlight, renderHint.isPrimary);
    if (ref.exists(readerPageCacheProvider)) {
      ref.watch(readerCacheBindingProvider);
    }
    // 当前页已喜欢时显示角标（select：仅该布尔值变化才重建）
    final favorited =
        renderHint.isPrimary &&
        ref.watch(
          readerControllerProvider.select(
            (s) => s.favoritePages.contains(pageKey),
          ),
        );

    return bytesAsync.when(
      loading: () => PageLoadingPlaceholder(size: displaySize),
      error: (error, _) {
        onOpeningFrame?.call();
        return _error(
          displaySize,
          error is PagePending ? '等待下载，完成后自动显示' : '无法读取',
        );
      },
      data: (Uint8List bytes) {
        if (identical(_failedBytes, bytes)) {
          onOpeningFrame?.call();
          return _error(displaySize, '图片无法解码');
        }
        if (widget.pagePart != ReadingPagePart.full && dims == null) {
          if (dimensions?.hasError == true) {
            onOpeningFrame?.call();
            return _error(displaySize, '无法读取尺寸');
          }
          return const PageLoadingPlaceholder();
        }
        Widget content = ZoomableImage.builder(
          zoomed: widget.zoomed,
          shortcutZoomScale: config.shortcutZoomScale,
          scrollVertically: config.isVerticalScroll,
          builder: (context, scale) {
            var image = _buildImage(
              context,
              bytes,
              config,
              renderHint,
              dims,
              crop,
              displaySize,
              scale,
              bookmarkCrop == null
                  ? null
                  : switch (config.rotateQuarterTurns % 4) {
                      1 => Alignment.centerLeft,
                      2 => Alignment.bottomCenter,
                      3 => Alignment.centerRight,
                      _ => Alignment.topCenter,
                    },
              opening,
            );
            if (config.rotateQuarterTurns != 0) {
              image = RotatedBox(
                quarterTurns: config.rotateQuarterTurns,
                child: image,
              );
            }
            return image;
          },
        );
        if (favorited) {
          content = FavoritePageOverlay(child: content);
        }

        // 内容高模式（连续滚动适应宽度 / 智能）：Image 在编解码
        // 完成前按 0×0 布局，行高一旦塌陷，视口上方内容瞬间"消失"，
        // UnboundedRenderViewport 会钳制滚动偏移把视口弹回后面的页
        // （向上回滚跳页的布局根因）。用与占位符完全一致的行高兜底，
        // 解码完成前后行高不变。
        if (config.usesContinuousContentHeight) {
          final size = displaySize;
          final screenWidth = MediaQuery.sizeOf(context).width;
          final height = size != null && size.width > 0 && size.height > 0
              ? screenWidth * size.height / size.width
              : 300.0;
          content = SizedBox(
            width: double.infinity,
            height: height,
            child: content,
          );
        }
        return BookmarkSelectionPage(
          page: widget.pageIndex,
          crop: crop == null
              ? const Rect.fromLTWH(0, 0, 1, 1)
              : Rect.fromLTRB(crop.left, crop.top, crop.right, crop.bottom),
          quarterTurns: config.rotateQuarterTurns,
          nativeSize: dims,
          child: content,
        );
      },
    );
  }

  // Keep a small first frame during slow jumps, then let gapless playback
  // replace it. Never request an extra preview for an already warm page.
  AsyncValue<Uint8List> _pageBytes(
    (String, int) key,
    bool opening,
    bool primary,
  ) {
    if (!ComicFileRules.isPdfPath(key.$1) ||
        widget.config.fit == PageFit.original) {
      return ref.watch(pageBytesProvider(key));
    }
    final scrubbing = ref.watch(
      readerControllerProvider.select((s) => s.isPreviewing),
    );
    final previewOnly = opening || scrubbing;
    final full = previewOnly ? null : ref.watch(pageBytesProvider(key));
    if (full != null &&
        ((!primary && !_openingPreviewRequested) ||
            !full.isLoading ||
            full.hasValue)) {
      return full;
    }
    final preview = watchReaderPdfPreview(
      ref,
      key.$1,
      key.$2,
      primary: primary,
    );
    if (preview.hasError ||
        (_failedBytes != null &&
            identical(preview.valueOrNull, _failedBytes))) {
      return full ?? ref.watch(pageBytesProvider(key));
    }
    return preview;
  }

  /// A fixed-height viewport starts at the selection and shows the rest of
  /// the physical page, keeping its normal paging gestures.
  RectNorm? _bookmarkCrop(RectNorm? crop) {
    final region = widget.bookmarkRegion;
    if (region == null) return null;
    final base = crop ?? const RectNorm(0, 0, 1, 1);
    final visible = region.intersect(
      Rect.fromLTRB(base.left, base.top, base.right, base.bottom),
    );
    if (visible.isEmpty) return null;
    return switch (widget.config.rotateQuarterTurns % 4) {
      1 => RectNorm(visible.left, base.top, base.right, base.bottom),
      2 => RectNorm(base.left, base.top, base.right, visible.bottom),
      3 => RectNorm(base.left, base.top, visible.right, base.bottom),
      _ => RectNorm(base.left, visible.top, base.right, base.bottom),
    };
  }

  /// 手动边距优先于自动裁边，再与原图半区求交；不以裁边后的中线重分。
  RectNorm? _effectiveCrop() {
    RectNorm? crop;
    final config = widget.config;
    // 与 _buildImage 一致：手动边距优先，其次自动裁白边
    if (!config.margins.isZero) {
      crop = RectNorm(
        config.margins.left,
        config.margins.top,
        1 - config.margins.right,
        1 - config.margins.bottom,
      );
    } else if (config.autoCrop) {
      crop = ref
          .watch(autoCropRectProvider((widget.chapterPath, widget.pageIndex)))
          .valueOrNull;
    }
    final part = switch (widget.pagePart) {
      ReadingPagePart.full => null,
      ReadingPagePart.left => const RectNorm(0, 0, 0.5, 1),
      ReadingPagePart.right => const RectNorm(0.5, 0, 1, 1),
    };
    if (part == null) return crop;
    if (crop == null) return part;
    return RectNorm(
      math.max(crop.left, part.left),
      math.max(crop.top, part.top),
      math.min(crop.right, part.right),
      math.min(crop.bottom, part.bottom),
    );
  }

  /// 占位与真实裁区共用尺寸，避免连续列表解码前后行高变化。
  Size? _croppedPlaceholderSize(Size? dims, RectNorm? crop) {
    if (dims == null) return null;
    return Size(
      dims.width * (crop?.width ?? 1),
      dims.height * (crop?.height ?? 1),
    );
  }

  Widget _buildImage(
    BuildContext context,
    Uint8List bytes,
    ReaderConfig config,
    ReaderPageRenderHint renderHint,
    Size? dims,
    RectNorm? crop,
    Size? displaySize,
    double zoomScale,
    Alignment? bookmarkAlignment,
    ReaderOpeningFrame? opening,
  ) {
    final boxFit = bookmarkAlignment == null
        ? readerPageBoxFit(config.fit, displaySize: displaySize)
        : BoxFit.contain;
    if (boxFit == null) return const PageLoadingPlaceholder();
    final inFlight = opening?.inFlight ?? false;
    // An uncropped original-size page must keep its native display scale.
    if (inFlight && boxFit == BoxFit.none && crop == null) {
      return PageLoadingPlaceholder(size: displaySize);
    }
    if (crop != null && dims == null) {
      return const PageLoadingPlaceholder();
    }
    // Let a preview that was already requested finish. Starting a second
    // decode while it is still pending competes for the same raster resources.
    _openingPreviewRequested |= inFlight;
    final openingPreview =
        inFlight || (_openingPreviewRequested && !_openingPreviewReady);
    final previewPending = _openingPreviewRequested && !_openingPreviewReady;
    final onFirstFrame =
        opening == null || (!renderHint.isPrimary && !previewPending)
        ? null
        : () {
            if (renderHint.isPrimary) opening.onReady();
            if (!_openingPreviewRequested || _openingPreviewReady) return;
            _openingPreviewReady = true;
            if (inFlight) return;
            final generation = _decodeGeneration;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && generation == _decodeGeneration) setState(() {});
            });
          };

    final quality =
        zoomScale > 1 && renderHint.quality == PageDecodeQuality.preview
        ? PageDecodeQuality.normal
        : renderHint.quality;
    // 分档升级，平移或同一倍率档内捏合复用位图，不逐帧创建解码任务。
    final decodeScale = zoomScale <= 1
        ? 1.0
        : zoomScale <= 2
        ? 2.0
        : zoomScale <= 4
        ? 4.0
        : 6.0;

    // 手动/自动裁边先在原图坐标中与半区求交，再按有效区域显示。
    if (crop != null) {
      return CroppedImage(
        bytes: bytes,
        imageSize: dims!,
        crop: crop,
        alignment: bookmarkAlignment ?? Alignment.center,
        fit: boxFit,
        quality: quality,
        zoomScale: decodeScale,
        tuning: config.colorTuning,
        previewChapterPath: widget.chapterPath,
        openingPreview: openingPreview,
        onFirstFrame: onFirstFrame,
        fadeIn: _fadeOpeningFrame,
        errorBuilder: (_, _, _) => _decodeFailure(bytes),
      );
    }

    final decodeTarget = _decodeTarget(context, boxFit, quality, decodeScale);

    return ReaderPageRaster(
      image: readerImageProvider(
        bytes,
        cacheWidth: decodeTarget?.cacheWidth,
        cacheHeight: decodeTarget?.cacheHeight,
        openingPreview: openingPreview,
      ),
      fit: boxFit,
      alignment: Alignment.center,
      tuning: config.colorTuning,
      previewChapterPath: widget.chapterPath,
      onFirstFrame: onFirstFrame,
      fadeIn: _fadeOpeningFrame,
      errorBuilder: (_, _, _) => _decodeFailure(bytes),
    );
  }

  ({int? cacheWidth, int? cacheHeight})? _decodeTarget(
    BuildContext context,
    BoxFit fit,
    PageDecodeQuality quality,
    double zoomScale,
  ) {
    final viewport = widget.layoutSize ?? MediaQuery.sizeOf(context);
    return readerDecodeSizeFor(
      layoutSize: viewport,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      fit: fit,
      quality: quality,
      zoomScale: zoomScale,
    );
  }
}
