import '../entities/bookmark_image_palette.dart';

/// Identity shared by peers. The revision covers the archive contents or the
/// ordered page contents; IDs and filesystem locations are device-specific.
class PageColorEdition {
  const PageColorEdition({
    required this.revision,
    required this.pageCount,
    this.algorithm = currentAlgorithm,
  });

  /// 64×64 straight-RGBA whole-page sample and the v1 palette extractor.
  /// A future incompatible change must also invalidate earlier local editions.
  static const currentAlgorithm = 1;
  static const maxEditionsPerRequest = 128;
  static const maxPagesPerRequest = 128;
  static const maxPageCount = 10000000;
  static const maxSwatches = 8;
  static final _digest = RegExp(r'^sha256-(?:file|pages):[0-9a-f]{64}$');
  static bool hasContentDigest(String revision) => _digest.hasMatch(revision);

  final String revision;
  final int pageCount;
  final int algorithm;

  bool get supported =>
      algorithm == currentAlgorithm &&
      pageCount > 0 &&
      pageCount <= maxPageCount &&
      hasContentDigest(revision);

  @override
  bool operator ==(Object other) =>
      other is PageColorEdition &&
      algorithm == other.algorithm &&
      revision == other.revision &&
      pageCount == other.pageCount;

  @override
  int get hashCode => Object.hash(revision, pageCount, algorithm);
}

/// Each operation rechecks current public sources. Pages are physical and
/// zero-based. An empty palette is a successfully sampled transparent image.
abstract interface class PageColorExchange {
  Future<List<PageColorEdition>> listColorEditions({
    String? afterRevision,
    int limit = 64,
  });
  Future<List<int>> missingColorPages(
    PageColorEdition edition, {
    required int afterPage,
    int limit = 128,
  });
  Future<Map<int, BookmarkImagePalette>?> exportColorPages(
    PageColorEdition edition,
    List<int> pages,
  );
  Future<int> importColorPages(
    PageColorEdition edition,
    Map<int, BookmarkImagePalette> pages, {
    bool Function()? canApply,
  });
}
