part of 'page_color_index_store.dart';

mixin _PageColorExchangeStore implements PageColorExchange {
  AppDatabase get db;
  Future<List<int>> pendingPages(
    PageColorChapter chapter, {
    required int afterPage,
    int limit = 64,
    bool retryFailed = false,
  });
  Future<bool> savePages(
    PageColorChapter chapter,
    Map<int, BookmarkImagePalette?> pages,
  );

  static const _complete =
      '''
FROM page_color_chapters m JOIN (${PageColorIndexStore._catalog}) x
 ON x.id=m.chapter_id AND x.revision=m.revision
WHERE m.algorithm=${PageColorEdition.currentAlgorithm}
 AND m.indexed_pages=m.page_count AND m.failed_pages=0
 AND m.page_count BETWEEN 1 AND ${PageColorEdition.maxPageCount}''';

  @override
  Future<List<PageColorEdition>> listColorEditions({
    String? afterRevision,
    int limit = 64,
  }) async {
    final rows = await db
        .customSelect(
          '''
SELECT m.revision,MIN(m.page_count) page_count $_complete AND m.revision>?
AND ${PageColorIndexStore._strong.replaceAll('revision', 'm.revision')}
GROUP BY m.revision HAVING MIN(m.page_count)=MAX(m.page_count)
ORDER BY m.revision LIMIT ?''',
          variables: [
            Variable.withString(afterRevision ?? ''),
            Variable.withInt(
              limit.clamp(1, PageColorEdition.maxEditionsPerRequest),
            ),
          ],
        )
        .get();
    return [
      for (final row in rows)
        PageColorEdition(
          revision: row.read('revision'),
          pageCount: row.read('page_count'),
        ),
    ];
  }

  /// Resolve through the hash index before checking the full set of references
  /// for that chapter. This also excludes ambiguous or invalidated references.
  /// Catalog page_count may be an estimate (especially after importing a ZIP).
  /// Only a count recorded together with this exact revision is authoritative.
  Future<List<PageColorChapter>> _targets(PageColorEdition e) async {
    final rows = await db
        .customSelect(
          '''
SELECT DISTINCT x.id,x.comic_id,x.path,x.chapter_title,x.comic_title
FROM file_references r
CROSS JOIN (${PageColorIndexStore._catalog}) x ON x.id=r.chapter_id AND x.path=r.path
LEFT JOIN page_color_chapters m ON m.chapter_id=x.id AND m.revision=x.revision
 AND m.algorithm=?
WHERE r.file_hash=? AND x.revision=?
 AND (m.chapter_id IS NULL OR (m.page_count=? AND m.indexed_pages<m.page_count))''',
          variables: [
            Variable.withInt(e.algorithm),
            Variable.withString(e.revision),
            Variable.withString(e.revision),
            Variable.withInt(e.pageCount),
          ],
        )
        .get();
    return [
      for (final row in rows)
        PageColorChapter(
          id: row.read('id'),
          comicId: row.read('comic_id'),
          path: row.read('path'),
          comicTitle: row.read('comic_title'),
          chapterTitle: row.read('chapter_title'),
          revision: e.revision,
          pageCount: e.pageCount,
        ),
    ];
  }

  @override
  Future<List<int>> missingColorPages(
    PageColorEdition edition, {
    required int afterPage,
    int limit = 128,
  }) async {
    if (!edition.supported || afterPage >= edition.pageCount - 1) return [];
    final n = limit.clamp(1, PageColorEdition.maxPagesPerRequest);
    return db.transaction(() async {
      final union = <int>{};
      for (final chapter in await _targets(edition)) {
        union.addAll(
          await pendingPages(
            chapter,
            afterPage: math.max(afterPage, -1),
            limit: n,
            retryFailed: true,
          ),
        );
      }
      return (union.toList()..sort()).take(n).toList();
    });
  }

  static void _checkPages(PageColorEdition e, Iterable<int> pages) {
    if (pages.length > PageColorEdition.maxPagesPerRequest ||
        pages.any((page) => page < 0 || page >= e.pageCount) ||
        pages.toSet().length != pages.length) {
      throw const FormatException('颜色索引页码或批次大小无效');
    }
  }

  @override
  Future<Map<int, BookmarkImagePalette>?> exportColorPages(
    PageColorEdition edition,
    List<int> pages,
  ) async {
    if (!edition.supported) return null;
    _checkPages(edition, pages);
    if (pages.isEmpty) return {};
    final slots = List.filled(pages.length, '?').join(',');
    final rows = await db
        .customSelect(
          '''
WITH donor AS (SELECT m.chapter_id $_complete AND m.revision=? AND m.page_count=? LIMIT 1)
SELECT p.page,s.rgb,s.fraction FROM donor d JOIN page_color_pages p ON p.chapter_id=d.chapter_id
LEFT JOIN page_color_swatches s ON s.chapter_id=p.chapter_id AND s.page=p.page
WHERE p.failed=0 AND p.page IN ($slots) ORDER BY p.page,s.ordinal''',
          variables: [
            Variable.withString(edition.revision),
            Variable.withInt(edition.pageCount),
            for (final page in pages) Variable.withInt(page),
          ],
        )
        .get();
    final colors = <int, List<BookmarkImageSwatch>>{};
    for (final row in rows) {
      final swatches = colors.putIfAbsent(row.read<int>('page'), () => []);
      if (row.readNullable<int>('rgb') case final rgb?) {
        swatches.add(
          BookmarkImageSwatch(rgb: rgb, fraction: row.read('fraction')),
        );
      }
    }
    if (colors.length != pages.length) return null;
    return colors.map(
      (page, swatches) => MapEntry(page, BookmarkImagePalette(swatches)),
    );
  }

  @override
  Future<int> importColorPages(
    PageColorEdition edition,
    Map<int, BookmarkImagePalette> pages, {
    bool Function()? canApply,
  }) async {
    if (!edition.supported || pages.isEmpty || canApply?.call() == false) {
      return 0;
    }
    _checkPages(edition, pages.keys);
    for (final palette in pages.values) {
      final colors = <int>{};
      var total = 0.0;
      if (palette.swatches.length > PageColorEdition.maxSwatches) {
        throw const FormatException('颜色索引色块过多');
      }
      for (final swatch in palette.swatches) {
        if (swatch.rgb < 0 ||
            swatch.rgb > 0xffffff ||
            !colors.add(swatch.rgb) ||
            !swatch.fraction.isFinite ||
            swatch.fraction <= 0 ||
            swatch.fraction > 1) {
          throw const FormatException('颜色索引色块或比例无效');
        }
        total += swatch.fraction;
      }
      if (total > 1.000001) throw const FormatException('颜色索引占比总和无效');
    }
    final slots = List.filled(pages.length, '?').join(',');
    try {
      return await db.transaction(() async {
        var imported = 0;
        for (final chapter in await _targets(edition)) {
          if (canApply?.call() == false) throw const _ColorImportCancelled();
          final ready = await db
              .customSelect(
                '''
SELECT p.page FROM page_color_pages p JOIN page_color_chapters m USING(chapter_id)
WHERE p.chapter_id=? AND m.revision=? AND m.algorithm=? AND p.failed=0 AND p.page IN ($slots)''',
                variables: [
                  Variable.withInt(chapter.id),
                  Variable.withString(edition.revision),
                  Variable.withInt(edition.algorithm),
                  for (final page in pages.keys) Variable.withInt(page),
                ],
              )
              .get();
          final missing = Map.of(pages);
          for (final row in ready) {
            missing.remove(row.read<int>('page'));
          }
          if (missing.isNotEmpty && await savePages(chapter, missing)) {
            imported += missing.length;
          }
        }
        if (canApply?.call() == false) throw const _ColorImportCancelled();
        return imported;
      });
    } on _ColorImportCancelled {
      return 0;
    }
  }
}

class _ColorImportCancelled implements Exception {
  const _ColorImportCancelled();
}
