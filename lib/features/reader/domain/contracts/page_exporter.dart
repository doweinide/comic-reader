/// A physical source page. Display rotation/cropping never rewrites an export.
class PageExportRequest {
  const PageExportRequest({
    required this.chapterPath,
    required this.pageIndex,
    required this.title,
  });
  final String chapterPath;
  final int pageIndex;
  final String title;
}

abstract class PageExporter {
  /// The system picker writes the original image bytes; false means canceled.
  Future<bool> save(PageExportRequest request);

  /// An app-owned temporary file suitable for a system share sheet.
  Future<SharedPageFile> prepareShare(PageExportRequest request);
}

class SharedPageFile {
  const SharedPageFile(this.path, this.mimeType);
  final String path;
  final String mimeType;
}
