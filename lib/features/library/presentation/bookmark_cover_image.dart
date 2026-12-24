import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../shared/widgets/image_region_decoder.dart';
import '../domain/entities/bookmark.dart';

/// Samples the saved cover, including the same snapshot fallback used by its
/// preview. A missing cover has no sample. Bytes use straight RGBA.
Future<Uint8List?> loadBookmarkImageSample(
  Bookmark bookmark, {
  required Future<Uint8List> Function(int page) readPage,
  bool Function()? isCancelled,
  void Function()? onSnapshotFallback,
}) => _loadBookmarkCover(
  bookmark,
  readPage: readPage,
  targetSize: 64,
  purpose: ImageRegionPurpose.colorSample,
  format: ui.ImageByteFormat.rawStraightRgba,
  isCancelled: isCancelled,
  allowUncroppedFallback: true,
  onSnapshotFallback: onSnapshotFallback,
);

/// Renders the saved selection at source size within the region decoder's bounds.
Future<Uint8List?> encodeBookmarkCover(
  Bookmark bookmark, {
  required Future<Uint8List> Function(int page) readPage,
  bool Function()? isCancelled,
}) => _loadBookmarkCover(
  bookmark,
  readPage: readPage,
  targetSize: 4096,
  purpose: ImageRegionPurpose.preview,
  format: ui.ImageByteFormat.png,
  isCancelled: isCancelled,
);

Future<Uint8List?> _loadBookmarkCover(
  Bookmark bookmark, {
  required Future<Uint8List> Function(int page) readPage,
  required int targetSize,
  required ImageRegionPurpose purpose,
  required ui.ImageByteFormat format,
  bool Function()? isCancelled,
  bool allowUncroppedFallback = false,
  void Function()? onSnapshotFallback,
}) async {
  bool cancelled() => isCancelled?.call() ?? false;
  if (cancelled()) return null;
  final crop = bookmark.coverCrop;
  final snapshot = bookmark.snapshot;
  final firstPage = crop?.firstPage ?? bookmark.page;

  Future<Uint8List?> render(
    BookmarkCoverCrop? selection, {
    List<Uint8List>? pages,
    ImageRegionPageSource? source,
  }) async {
    final image = await decodeImageRegion(
      pages: pages,
      source: source,
      axis: selection?.layout == BookmarkCoverLayout.horizontal
          ? Axis.horizontal
          : Axis.vertical,
      crop: selection == null
          ? const Rect.fromLTWH(0, 0, 1, 1)
          : Rect.fromLTWH(
              selection.left,
              selection.top,
              selection.width,
              selection.height,
            ),
      targetPixels: Size.square(targetSize.toDouble()),
      maxDimension: targetSize,
      purpose: purpose,
      readAhead: purpose == ImageRegionPurpose.colorSample,
      isCancelled: cancelled,
      isVisible: purpose == ImageRegionPurpose.preview ? () => true : null,
    );
    if (image == null) return null;
    try {
      if (cancelled()) return null;
      final data = await image.toByteData(format: format);
      return data == null || cancelled() ? null : Uint8List.sublistView(data);
    } finally {
      image.dispose();
    }
  }

  if (crop != null || snapshot == null) {
    try {
      final bytes = await render(
        crop,
        source: ImageRegionPageSource(
          identity: bookmark.identity,
          pageCount: crop?.pageCount ?? 1,
          readPage: (index) =>
              readPage(crop?.pageAt(index, bookmark.page) ?? bookmark.page),
        ),
      );
      if (bytes != null) return bytes;
    } catch (_) {
      // Missing pages and bad image data can still have a local snapshot.
    }
  }

  if (snapshot == null || cancelled()) return null;
  // The snapshot is of the bookmarked page, never of a joined canvas.
  final snapshotCrop = firstPage == bookmark.page && crop?.secondPage == null
      ? crop
      : null;
  if (crop != null) {
    if (snapshotCrop == null && !allowUncroppedFallback) return null;
    onSnapshotFallback?.call();
  }
  try {
    return await render(snapshotCrop, pages: [snapshot]);
  } catch (_) {
    return null;
  }
}
