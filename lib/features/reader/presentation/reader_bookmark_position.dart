import 'dart:ui';

import '../../library/domain/entities/bookmark.dart';

typedef ReaderBookmarkPosition = ({int page, Rect region});

/// Locate the selected region in the original image, using the same common
/// width/height as the cover editor when the selection spans several pages.
Future<ReaderBookmarkPosition?> resolveReaderBookmarkPosition(
  Bookmark bookmark, {
  required int pageCount,
  required Future<Size> Function(int page) readSize,
  required bool Function() isCurrent,
}) async {
  final crop = bookmark.coverCrop;
  if (crop == null || !crop.fitsChapter(pageCount)) return null;
  final bounds = Rect.fromLTWH(crop.left, crop.top, crop.width, crop.height);
  const full = Rect.fromLTWH(0, 0, 1, 1);
  if (!bounds.isFinite) return null;
  final region = bounds.intersect(full);
  if (region.isEmpty) return null;
  final first = crop.firstPage ?? bookmark.page;
  if (first < 0 || first >= pageCount || (crop.secondPage ?? first) < 0) {
    return null;
  }
  if (crop.pageCount == 1) return (page: first, region: region);

  final vertical = crop.layout == BookmarkCoverLayout.vertical;
  final ends = <double>[0];
  try {
    for (var index = 0; index < crop.pageCount; index++) {
      if (!isCurrent()) return null;
      final size = await readSize(crop.pageAt(index, bookmark.page));
      if (!size.isFinite || size.isEmpty) return null;
      ends.add(
        ends.last + (vertical ? 1 / size.aspectRatio : size.aspectRatio),
      );
    }
  } catch (_) {
    return null;
  }

  ReaderBookmarkPosition? firstMatch;
  for (var index = 0; index < crop.pageCount; index++) {
    final start = ends[index] / ends.last;
    final end = ends[index + 1] / ends.last;
    final frame = vertical
        ? Rect.fromLTRB(0, start, 1, end)
        : Rect.fromLTRB(start, 0, end, 1);
    final selected = region.intersect(frame);
    if (selected.isEmpty) continue;
    final page = crop.pageAt(index, bookmark.page);
    final localRegion = Rect.fromLTRB(
      (selected.left - frame.left) / frame.width,
      (selected.top - frame.top) / frame.height,
      (selected.right - frame.left) / frame.width,
      (selected.bottom - frame.top) / frame.height,
    );
    final result = (page: page, region: localRegion);
    if (vertical || page == bookmark.page) return result;
    firstMatch ??= result;
  }
  return firstMatch;
}
