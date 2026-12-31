import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/image_header_size.dart';
import 'app_icons.dart';
import 'image_hover_preview.dart';
import 'image_region_preview.dart';
import 'page_thumbnail_display.dart';

final _decodedAspectProvider = FutureProvider.autoDispose
    .family<double, Uint8List>((ref, bytes) async {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          return descriptor.width / descriptor.height;
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    });

double? watchPageThumbnailAspect(WidgetRef ref, Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) return null;
  final size = readImageHeaderSize(bytes);
  return size != null
      ? size.width / size.height
      : ref.watch(_decodedAspectProvider(bytes)).valueOrNull;
}

/// Paints the original-page thumbnail within the bounds of a row or card.
class PageThumbnailImage extends StatelessWidget {
  const PageThumbnailImage({
    super.key,
    required this.thumbnail,
    this.source,
    this.hoverSource,
    this.cache,
    this.display = const PageThumbnailDisplay(),
    this.aspectRatio,
    this.hoverPreviewKey,
    this.hoverImageKey,
    this.previewRegularPages = false,
    this.loading = const SizedBox(),
    this.readError,
  });

  final AsyncValue<Uint8List>? thumbnail;

  /// When the original aspect is known, resolve the bytes only on a bitmap miss.
  final ImageRegionPageSource? source;
  final ImageRegionPageSource? hoverSource;
  final ImageRegionPreviewCache? cache;
  final PageThumbnailDisplay display;
  final double? aspectRatio;

  /// Allow a preview for any page, even if the thumbnail already shows it whole.
  final bool previewRegularPages;
  final Key? hoverPreviewKey, hoverImageKey;
  final Widget loading;
  final Widget? readError;

  @override
  Widget build(BuildContext context) {
    const unavailable = Icon(AppIcons.imageOff);
    final input = source;
    final bytes = thumbnail?.valueOrNull;
    if (input == null && (bytes == null || bytes.isEmpty)) {
      if (thumbnail?.isLoading == true) return loading;
      return thumbnail?.hasError == true
          ? readError ?? unavailable
          : unavailable;
    }
    const fullPage = Rect.fromLTWH(0, 0, 1, 1);
    final isLong = ImageHoverPreview.isLong(aspectRatio);
    final wholePage = display.showsWholePage(isLong: isLong);
    Widget preview({bool hover = false}) {
      final alignment = hover || wholePage ? null : Alignment.topCenter;
      final limit = hover
          ? 2048
          : display.usesOriginalHeight
          ? 4096
          : 768;
      final key = hover ? hoverImageKey : null;
      final pageSource = hover ? hoverSource ?? input : input;
      if (pageSource != null) {
        return ImageRegionPreview.source(
          key: key,
          source: pageSource,
          cache: hover ? null : cache,
          axis: Axis.vertical,
          crop: fullPage,
          coverAlignment: alignment,
          maxDimension: limit,
          fallback: loading,
          errorFallback: readError ?? unavailable,
        );
      }
      return ImageRegionPreview(
        key: key,
        pages: [bytes!],
        axis: Axis.vertical,
        crop: fullPage,
        coverAlignment: alignment,
        maxDimension: limit,
        fallback: const ColoredBox(color: Colors.transparent),
        errorFallback: unavailable,
      );
    }

    final image = preview();
    if (!display.showHoverPreview) return image;
    final size = aspectRatio == null && bytes != null
        ? readImageHeaderSize(bytes)
        : null;
    final aspect =
        aspectRatio ?? (size == null ? null : size.width / size.height);
    if (aspect == null ||
        !aspect.isFinite ||
        aspect <= 0 ||
        (!previewRegularPages && !ImageHoverPreview.isLong(aspect))) {
      return image;
    }
    return ImageHoverPreview(
      aspectRatio: aspect,
      contentIdentity: input?.identity ?? bytes!,
      previewKey: hoverPreviewKey,
      showsWholeImage: !previewRegularPages && wholePage,
      previewBuilder: (_, _) => preview(hover: true),
      child: image,
    );
  }
}
