export '../../../../shared/utils/page_ocr_text.dart';

enum PageOcrPageStatus { pending, empty, recognized, outdated }

class PageOcrPageText {
  const PageOcrPageText({required this.status, this.text = ''});

  final PageOcrPageStatus status;
  final String text;
}

class PageOcrHit {
  const PageOcrHit({
    required this.comicId,
    required this.chapterId,
    required this.page,
    required this.comicTitle,
    required this.chapterTitle,
    required this.snippet,
    required this.revision,
    required this.path,
  });
  final int comicId, chapterId, page;
  final String comicTitle, chapterTitle, snippet, revision, path;
}

class PageOcrCoverage {
  const PageOcrCoverage({
    required this.indexedPages,
    required this.totalPages,
    this.pendingChapters = 0,
    this.hasSavedPages,
  });
  final int indexedPages, totalPages, pendingChapters;

  /// Book searches also check for saved results from previous OCR versions.
  final bool? hasSavedPages;
}
