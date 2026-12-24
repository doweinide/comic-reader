import 'bookmark_image_palette.dart';

typedef IndexedPageColorKey = ({int chapterId, int page, String revision});

class PageColorChapter {
  const PageColorChapter({
    required this.id,
    required this.comicId,
    required this.path,
    required this.revision,
    required this.pageCount,
    required this.comicTitle,
    required this.chapterTitle,
  });
  final int id, comicId, pageCount;
  final String path, revision, comicTitle, chapterTitle;

  PageColorHit browseHit(
    int page, {
    List<BookmarkImageSwatch> swatches = const [],
  }) {
    if (page < 0 || page >= pageCount) {
      throw RangeError.index(page, this, 'page', null, pageCount);
    }
    return PageColorHit(
      comicId: comicId,
      chapterId: id,
      page: page,
      comicTitle: comicTitle,
      chapterTitle: chapterTitle,
      path: path,
      revision: revision,
      swatches: swatches,
    );
  }
}

class PageColorHit {
  const PageColorHit({
    required this.comicId,
    required this.chapterId,
    required this.page,
    required this.comicTitle,
    required this.chapterTitle,
    required this.path,
    required this.revision,
    this.rgb,
    this.score = 0,
    this.swatches = const [],
    this.textSnippet,
  });
  final int comicId, chapterId, page;

  /// Matched color for a filtered result. Browsing has no target color.
  final int? rgb;
  final String? textSnippet;
  final String comicTitle, chapterTitle, path, revision;
  final double score;
  final List<BookmarkImageSwatch> swatches;

  IndexedPageColorKey get pageKey =>
      (chapterId: chapterId, page: page, revision: revision);

  PageColorHit withSwatches(List<BookmarkImageSwatch> colors) => PageColorHit(
    comicId: comicId,
    chapterId: chapterId,
    page: page,
    comicTitle: comicTitle,
    chapterTitle: chapterTitle,
    path: path,
    revision: revision,
    rgb: rgb,
    score: score,
    swatches: colors,
    textSnippet: textSnippet,
  );
}

class PageColorCoverage {
  const PageColorCoverage({
    required this.totalPages,
    required this.eligiblePages,
    required this.indexedPages,
    required this.failedPages,
    this.pendingChapters = 0,
  });
  final int totalPages,
      eligiblePages,
      indexedPages,
      failedPages,
      pendingChapters;
}
