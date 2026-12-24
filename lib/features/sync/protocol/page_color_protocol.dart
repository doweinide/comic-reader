import '../../library/domain/contracts/page_color_exchange.dart';
import '../../library/domain/entities/bookmark_image_palette.dart';

/// Only whole-page palettes and portable content identities cross the wire.
class PageColorProtocol {
  static const path = '/sync/page-colors';
  static const header = 'x-sync-page-colors';
  static const catalogBatch = 64;
  static const pageBatch = PageColorEdition.maxPagesPerRequest;
  static const maxBytes = 256 * 1024;

  static Map<String, Object> edition(PageColorEdition value) => {
    'revision': value.revision,
    'pageCount': value.pageCount,
    'algorithm': value.algorithm,
  };

  static PageColorEdition readEdition(Object? value) {
    if (value case {
      'revision': final String revision,
      'pageCount': final int count,
      'algorithm': final int algorithm,
    }) {
      final edition = PageColorEdition(revision: revision, pageCount: count);
      if (edition.supported && algorithm >= 1) {
        return PageColorEdition(
          revision: revision,
          pageCount: count,
          algorithm: algorithm,
        );
      }
    }
    throw const FormatException('索引版本描述无效');
  }

  static List<PageColorEdition> readEditions(Object? value, {String? after}) {
    if (value is! List || value.length > catalogBatch) {
      throw const FormatException('索引清单超过批次限制');
    }
    final result = <PageColorEdition>[];
    for (final entry in value) {
      final edition = readEdition(entry);
      if (after != null && edition.revision.compareTo(after) <= 0) {
        throw const FormatException('索引清单顺序无效');
      }
      result.add(edition);
      after = edition.revision;
    }
    return result;
  }

  static List<int> readPages(
    Object? value,
    PageColorEdition edition, {
    int after = -1,
  }) {
    if (value is! List || value.length > pageBatch) {
      throw const FormatException('索引页码批次无效');
    }
    final pages = <int>[];
    for (final page in value) {
      if (page is! int || page <= after || page >= edition.pageCount) {
        throw const FormatException('索引页码无效');
      }
      pages.add(page);
      after = page;
    }
    return pages;
  }

  static List<Object> palettes(Map<int, BookmarkImagePalette> data) => [
    for (final page in data.entries)
      [
        page.key,
        [
          for (final swatch in page.value.swatches)
            [swatch.rgb, swatch.fraction],
        ],
      ],
  ];

  static Map<int, BookmarkImagePalette> readPalettes(
    Object? value,
    PageColorEdition edition,
  ) {
    if (value is! List || value.length > pageBatch) {
      throw const FormatException('页面色板批次无效');
    }
    final result = <int, BookmarkImagePalette>{};
    for (final entry in value) {
      if (entry case [final int page, final List colors]
          when page >= 0 &&
              page < edition.pageCount &&
              !result.containsKey(page) &&
              colors.length <= PageColorEdition.maxSwatches) {
        final swatches = <BookmarkImageSwatch>[];
        final seen = <int>{};
        var total = 0.0;
        for (final color in colors) {
          if (color case [final int rgb, final num fraction]
              when rgb >= 0 &&
                  rgb <= 0xffffff &&
                  fraction.isFinite &&
                  fraction > 0 &&
                  fraction <= 1 &&
                  seen.add(rgb)) {
            total += fraction;
            swatches.add(
              BookmarkImageSwatch(rgb: rgb, fraction: fraction.toDouble()),
            );
          } else {
            throw const FormatException('页面主色或占比无效');
          }
        }
        if (total > 1.000001) throw const FormatException('页面主色占比之和无效');
        result[page] = BookmarkImagePalette(swatches);
      } else {
        throw const FormatException('页面色板格式无效');
      }
    }
    return result;
  }
}
