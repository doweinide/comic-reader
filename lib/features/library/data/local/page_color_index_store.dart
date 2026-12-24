import 'dart:async';
import 'dart:math' as math;
import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/page_ocr_schema.dart';
import '../../domain/contracts/page_color_exchange.dart';
import '../../domain/entities/bookmark_image_palette.dart';
import '../../domain/entities/page_color_index.dart';
import '../../domain/entities/page_ocr.dart';
import 'page_ocr_store.dart';
import 'public_chapter_catalog.dart';

export '../../domain/contracts/page_color_exchange.dart';
export '../../domain/entities/page_color_index.dart';
part 'page_color_exchange_store.dart';
part 'page_color_search.dart';

class PageColorIndexStore extends PublicChapterCatalog
    with _PageColorExchangeStore {
  PageColorIndexStore(super.db);

  static const _catalog = PublicChapterCatalog.sql;
  static const _strong = PublicChapterCatalog.strongRevision;
  static const _live =
      '''
SELECT x.id AS chapter_id,x.comic_id,x.comic_title,x.chapter_title,x.path,x.revision
FROM ($_catalog) x JOIN page_color_chapters m ON m.chapter_id=x.id AND m.revision=x.revision AND m.algorithm=${PageColorEdition.currentAlgorithm}
''';

  Stream<void> watchChanges() =>
      watchTableChanges({...catalogTables, 'page_color_chapters'});

  Future<List<PageColorChapter>> chaptersAfter(
    int afterId, {
    int limit = 64,
    bool onlyPending = false,
    bool retryFailed = false,
  }) async {
    final incomplete = onlyPending
        ? 'AND (m.chapter_id IS NULL OR m.indexed_pages + m.failed_pages < m.page_count'
              '${retryFailed ? ' OR m.failed_pages > 0' : ''})'
        : '';
    final rows = await db
        .customSelect(
          '''
SELECT x.*, COALESCE(m.page_count,x.page_count) AS effective_count
FROM ($_catalog) x LEFT JOIN page_color_chapters m ON m.chapter_id=x.id AND m.revision=x.revision AND m.algorithm=${PageColorEdition.currentAlgorithm}
WHERE x.id>? AND ${_strong.replaceAll('revision', 'x.revision')} $incomplete ORDER BY x.id LIMIT ?''',
          variables: [
            Variable.withInt(afterId),
            Variable.withInt(limit.clamp(1, 512)),
          ],
        )
        .get();
    return [
      for (final r in rows)
        PageColorChapter(
          id: r.read('id'),
          comicId: r.read('comic_id'),
          path: r.read('path'),
          revision: r.read('revision'),
          pageCount: r.read('effective_count'),
          comicTitle: r.read('comic_title'),
          chapterTitle: r.read('chapter_title'),
        ),
    ];
  }

  Future<bool> isCurrent(PageColorChapter c) async =>
      (await db
          .customSelect(
            'SELECT 1 FROM ($_catalog) WHERE id=? AND comic_id=? AND path=? AND revision=? AND $_strong',
            variables: [
              Variable.withInt(c.id),
              Variable.withInt(c.comicId),
              Variable.withString(c.path),
              Variable.withString(c.revision),
            ],
          )
          .getSingleOrNull()) !=
      null;

  // Page count belongs to the source contents. A measured count is valid
  // even if a later palette algorithm has not yet analyzed that edition.
  static const _browseCatalog = '''
SELECT x.*,COALESCE(m.page_count,x.page_count) effective_count
FROM ($_catalog) x LEFT JOIN page_color_chapters m ON m.chapter_id=x.id AND m.revision=x.revision''';

  static String _browseRevision(QueryRow row) {
    final revision = row.readNullable<String>('revision');
    if (revision != null && PageColorEdition.hasContentDigest(revision)) {
      return revision;
    }
    // Locally scoped cache/selection identity until the scanner hashes the
    // source. Never use a catalog stamp to look up or transfer palette data.
    return 'catalog:${row.read<int>('created_at')}:${row.read<int>('page_count')}:'
        '${row.read<int>('file_size')}:${row.readNullable<int>('file_modified_at')}:${revision ?? ''}';
  }

  /// Only the chapter directory is materialized. Widgets can jump to a
  /// physical page by count and fetch a viewport's palettes in a single query.
  Future<List<PageColorChapter>> browseChapters() async {
    final rows = await db.customSelect('''
SELECT * FROM ($_browseCatalog) WHERE effective_count>0
ORDER BY comic_sort_key,comic_id,sort_key,id''').get();
    return [
      for (final row in rows)
        PageColorChapter(
          id: row.read('id'),
          comicId: row.read('comic_id'),
          path: row.read('path'),
          comicTitle: row.read('comic_title'),
          chapterTitle: row.read('chapter_title'),
          revision: _browseRevision(row),
          pageCount: row.read('effective_count'),
        ),
    ];
  }

  Future<bool> isHitCurrent(PageColorHit hit) async {
    if (hit.page < 0) return false;
    final row = await db
        .customSelect(
          'SELECT * FROM ($_browseCatalog) WHERE id=? AND comic_id=? AND path=? AND effective_count>?',
          variables: [
            Variable.withInt(hit.chapterId),
            Variable.withInt(hit.comicId),
            Variable.withString(hit.path),
            Variable.withInt(hit.page),
          ],
        )
        .getSingleOrNull();
    return row != null && _browseRevision(row) == hit.revision;
  }

  Future<PageColorCoverage> coverage() async {
    final r = await db.customSelect(
      '''
SELECT COALESCE(SUM(COALESCE(m.page_count,x.page_count)),0) total,
 COALESCE(SUM(CASE WHEN ${_strong.replaceAll('revision', 'x.revision')} THEN COALESCE(m.page_count,x.page_count) ELSE 0 END),0) eligible,
 COALESCE(SUM(m.indexed_pages),0) done, COALESCE(SUM(m.failed_pages),0) failed,
 COALESCE(SUM(CASE WHEN m.chapter_id IS NULL OR m.indexed_pages+m.failed_pages<m.page_count THEN 1 ELSE 0 END),0) pending
FROM ($_catalog) x LEFT JOIN page_color_chapters m ON m.chapter_id=x.id AND m.revision=x.revision AND m.algorithm=${PageColorEdition.currentAlgorithm}''',
    ).getSingle();
    return PageColorCoverage(
      totalPages: r.read('total'),
      pendingChapters: r.read('pending'),
      eligiblePages: r.read('eligible'),
      indexedPages: r.read('done'),
      failedPages: r.read('failed'),
    );
  }

  void _changed() =>
      db.notifyUpdates({const TableUpdate('page_color_chapters')});

  Future<void> _ensureEdition(PageColorChapter c, int count) async {
    await db.customStatement(
      'DELETE FROM page_color_chapters WHERE chapter_id=? AND (revision<>? OR algorithm<>?)',
      [c.id, c.revision, PageColorEdition.currentAlgorithm],
    );
    await db.customStatement(
      'INSERT OR IGNORE INTO page_color_chapters (chapter_id,revision,page_count,algorithm) VALUES (?,?,?,?)',
      [c.id, c.revision, count, PageColorEdition.currentAlgorithm],
    );
  }

  /// Reuse another public chapter before opening the source. Limit each
  /// transaction to one batch so a pause or catalog change can take effect.
  Future<bool> reuseLocalEdition(
    PageColorChapter chapter, {
    bool Function()? canApply,
  }) async {
    try {
      while (canApply?.call() != false) {
        final complete = await db.transaction<bool?>(() async {
          final donor = await db
              .customSelect(
                '''SELECT MIN(m.chapter_id) id,MIN(m.page_count) page_count
               ${_PageColorExchangeStore._complete} AND m.revision=? AND m.chapter_id<>?
               HAVING MIN(m.page_count)=MAX(m.page_count)''',
                variables: [
                  Variable.withString(chapter.revision),
                  Variable.withInt(chapter.id),
                ],
              )
              .getSingleOrNull();
          if (donor == null || !await isCurrent(chapter)) return false;
          final count = donor.read<int>('page_count');
          await _ensureEdition(chapter, count);
          final target = await db
              .customSelect(
                'SELECT page_count,indexed_pages FROM page_color_chapters WHERE chapter_id=?',
                variables: [Variable.withInt(chapter.id)],
              )
              .getSingle();
          if (target.read<int>('page_count') != count) return false;
          final indexed = target.read<int>('indexed_pages');
          if (indexed == count) return true;
          final pages = await pendingPages(
            chapter,
            afterPage: -1,
            limit: PageColorEdition.maxPagesPerRequest,
            retryFailed: true,
          );
          if (pages.isEmpty) return false;
          final slots = List.filled(pages.length, '?').join(',');
          final source = donor.read<int>('id');
          final id = chapter.id;
          // Missing and failed pages have no postings. Keep successful target
          // pages intact and reuse existing RGB dictionary rows and ordinals.
          await db.customStatement(
            '''UPDATE page_color_chapters SET indexed_pages=indexed_pages+?,
               failed_pages=failed_pages-(SELECT COUNT(*) FROM page_color_pages
                 WHERE chapter_id=? AND failed=1 AND page IN ($slots)),
               next_page=MAX(next_page,?) WHERE chapter_id=?''',
            [pages.length, id, ...pages, pages.last + 1, id],
          );
          await db.customStatement(
            '''INSERT INTO page_color_pages(chapter_id,page,failed)
               SELECT ?,page,0 FROM page_color_pages WHERE chapter_id=? AND page IN ($slots)
               ON CONFLICT(chapter_id,page) DO UPDATE SET failed=0''',
            [id, source, ...pages],
          );
          await db.customStatement(
            '''INSERT INTO page_color_swatches(chapter_id,page,ordinal,rgb,fraction)
               SELECT ?,page,ordinal,rgb,fraction FROM page_color_swatches
               WHERE chapter_id=? AND page IN ($slots)''',
            [id, source, ...pages],
          );
          if (canApply?.call() == false) throw const _ColorImportCancelled();
          _changed();
          return indexed + pages.length == count ? true : null;
        });
        if (complete != null) return complete;
      }
    } on _ColorImportCancelled {
      return false;
    }
    return false;
  }

  Future<bool> setPageCount(
    PageColorChapter c,
    int count,
  ) => db.transaction(() async {
    if (count < 0 || !await isCurrent(c)) return false;
    await _ensureEdition(c, count);
    await db.customStatement(
      'DELETE FROM page_color_pages WHERE chapter_id=? AND page>=?',
      [c.id, count],
    );
    await db.customStatement(
      '''UPDATE page_color_chapters SET page_count=?,next_page=min(next_page,?),
indexed_pages=(SELECT count(*) FROM page_color_pages WHERE chapter_id=? AND failed=0),
failed_pages=(SELECT count(*) FROM page_color_pages WHERE chapter_id=? AND failed=1) WHERE chapter_id=?''',
      [count, count, c.id, c.id, c.id],
    );
    _changed();
    return true;
  });

  @override
  Future<List<int>> pendingPages(
    PageColorChapter c, {
    required int afterPage,
    int limit = 64,
    bool retryFailed = false,
  }) async {
    if (!await isCurrent(c)) return [];
    final meta = await db
        .customSelect(
          'SELECT * FROM page_color_chapters WHERE chapter_id=? AND revision=? AND algorithm=${PageColorEdition.currentAlgorithm}',
          variables: [Variable.withInt(c.id), Variable.withString(c.revision)],
        )
        .getSingleOrNull();
    final count = meta?.read<int>('page_count') ?? c.pageCount;
    final start = math.max(afterPage + 1, meta?.read<int>('next_page') ?? 0);
    final n = limit.clamp(1, 512);
    final failed =
        retryFailed &&
            (meta?.read<int>('failed_pages') ?? 0) > 0 &&
            start > afterPage + 1
        ? await db
              .customSelect(
                'SELECT page FROM page_color_pages WHERE chapter_id=? AND page>? AND page<? AND failed=1 ORDER BY page LIMIT ?',
                variables: [
                  Variable.withInt(c.id),
                  Variable.withInt(afterPage),
                  Variable.withInt(start),
                  Variable.withInt(n),
                ],
              )
              .get()
        : <QueryRow>[];
    final result = [for (final row in failed) row.read<int>('page')];
    if (start >= count || result.length == n) return result;
    final rows = await db
        .customSelect(
          '''
WITH RECURSIVE seq(p) AS (SELECT ? UNION ALL SELECT p+1 FROM seq WHERE p+1<?)
SELECT p FROM seq LEFT JOIN page_color_pages old ON old.chapter_id=? AND old.page=seq.p
AND EXISTS(SELECT 1 FROM page_color_chapters m WHERE m.chapter_id=old.chapter_id AND m.revision=? AND m.algorithm=${PageColorEdition.currentAlgorithm})
WHERE old.page IS NULL ${retryFailed ? 'OR old.failed=1' : ''} LIMIT ?''',
          variables: [
            Variable.withInt(start),
            Variable.withInt(count),
            Variable.withInt(c.id),
            Variable.withString(c.revision),
            Variable.withInt(n - result.length),
          ],
        )
        .get();
    return result..addAll(rows.map((r) => r.read<int>('p')));
  }

  @override
  Future<bool> savePages(
    PageColorChapter c,
    Map<int, BookmarkImagePalette?> pages,
  ) => db.transaction(() async {
    if (!await isCurrent(c)) return false;
    if (pages.isEmpty) return true;
    if (pages.length > 512) throw ArgumentError('每批至多 512 页');
    await _ensureEdition(c, c.pageCount);
    final meta = await db
        .customSelect(
          'SELECT page_count,next_page FROM page_color_chapters WHERE chapter_id=?',
          variables: [Variable.withInt(c.id)],
        )
        .getSingle();
    final count = meta.read<int>('page_count');
    if (pages.keys.any((p) => p < 0 || p >= count)) throw RangeError('章节页码越界');
    final slots = List.filled(pages.length, '?').join(',');
    final vars = [
      Variable.withInt(c.id),
      for (final p in pages.keys) Variable.withInt(p),
    ];
    final previous = await db
        .customSelect(
          'SELECT page,failed FROM page_color_pages WHERE chapter_id=? AND page IN ($slots)',
          variables: vars,
        )
        .get();
    final successes = {
      for (final row in previous)
        if (row.read<int>('failed') == 0) row.read<int>('page'),
    };
    final previousFailures = previous.length - successes.length;
    // A local decoder may have started before a LAN batch filled the page.
    // A transient read error must not replace the current verified result.
    if (pages.entries.every(
      (item) => item.value == null && successes.contains(item.key),
    )) {
      return true;
    }
    var failures = 0;
    await db.batch((batch) {
      for (final item in pages.entries) {
        final palette = item.value;
        if (palette == null && successes.contains(item.key)) continue;
        if (palette == null) failures++;
        batch.customStatement(
          'DELETE FROM page_color_swatches WHERE chapter_id=? AND page=?',
          [c.id, item.key],
        );
        batch.customStatement(
          'INSERT INTO page_color_pages(chapter_id,page,failed) VALUES(?,?,?) ON CONFLICT(chapter_id,page) DO UPDATE SET failed=excluded.failed',
          [c.id, item.key, palette == null ? 1 : 0],
        );
        if (palette == null) continue;
        // Keep one posting per RGB and page. The best per-page distance
        // score uses the largest coverage if two clusters round to one RGB.
        final unique = <int, double>{};
        for (final swatch in palette.swatches) {
          if (swatch.rgb < 0 ||
              swatch.rgb > 0xffffff ||
              !swatch.fraction.isFinite ||
              swatch.fraction < 0 ||
              swatch.fraction > 1) {
            throw ArgumentError('页色或覆盖比例无效');
          }
          unique.update(
            swatch.rgb,
            (old) => math.max(old, swatch.fraction),
            ifAbsent: () => swatch.fraction,
          );
        }
        for (final (ordinal, tone) in unique.entries.indexed) {
          final t = Oklab.fromRgb(tone.key);
          batch.customStatement(
            'INSERT OR IGNORE INTO page_color_tones(rgb,bucket,l,a,b) VALUES(?,?,?,?,?)',
            [tone.key, t.bucket, t.lightness, t.a, t.b],
          );
          batch.customStatement(
            'INSERT INTO page_color_swatches(chapter_id,page,ordinal,rgb,fraction) VALUES(?,?,?,?,?)',
            [c.id, item.key, ordinal, tone.key, tone.value],
          );
        }
      }
    });
    var next = meta.read<int>('next_page');
    while (pages.containsKey(next)) {
      next++;
    }
    await db.customStatement(
      'UPDATE page_color_chapters SET indexed_pages=indexed_pages+?, failed_pages=failed_pages+?, next_page=? WHERE chapter_id=?',
      [
        pages.length - failures - successes.length,
        failures - previousFailures,
        next,
        c.id,
      ],
    );
    _changed();
    return true;
  });

  /// Look up whole-page bookmark covers together, including transparent pages
  /// with an empty palette. A stale or no longer public page is a cache miss.
  Future<Map<IndexedPageColorKey, BookmarkImagePalette>> palettesForPages(
    Set<IndexedPageColorKey> pages,
  ) async {
    if (pages.length > 200) throw ArgumentError('每批至多查询 200 页色板');
    final verified = pages
        .where((page) => PageColorEdition.hasContentDigest(page.revision))
        .toList();
    if (verified.isEmpty) return {};
    final slots = List.filled(verified.length, '(?,?,?)').join(',');
    // Drive the joins from the viewport's explicit keys. Reordering from the
    // edition index would inspect every chapter for a small visible batch.
    final rows = await db
        .customSelect(
          '''
WITH wanted(chapter_id,page,revision) AS (VALUES $slots)
SELECT w.chapter_id,w.page,w.revision,s.rgb,s.fraction
FROM wanted w CROSS JOIN ($_live) l ON l.chapter_id=w.chapter_id AND l.revision=w.revision
CROSS JOIN page_color_pages p ON p.chapter_id=w.chapter_id AND p.page=w.page AND p.failed=0
LEFT JOIN page_color_swatches s ON s.chapter_id=p.chapter_id AND s.page=p.page
ORDER BY w.chapter_id,w.page,s.ordinal''',
          variables: [
            for (final page in verified) ...[
              Variable.withInt(page.chapterId),
              Variable.withInt(page.page),
              Variable.withString(page.revision),
            ],
          ],
        )
        .get();
    final swatches = <IndexedPageColorKey, List<BookmarkImageSwatch>>{};
    for (final row in rows) {
      final key = (
        chapterId: row.read<int>('chapter_id'),
        page: row.read<int>('page'),
        revision: row.read<String>('revision'),
      );
      final colors = swatches.putIfAbsent(key, () => []);
      if (row.readNullable<int>('rgb') case final rgb?) {
        colors.add(
          BookmarkImageSwatch(rgb: rgb, fraction: row.read<double>('fraction')),
        );
      }
    }
    return swatches.map(
      (key, colors) => MapEntry(key, BookmarkImagePalette(colors)),
    );
  }

  Future<void> clear() => db.transaction(() async {
    await db.customStatement('DELETE FROM page_color_chapters');
    await db.customStatement('DELETE FROM page_color_tones');
    _changed();
  });

  Future<List<PageColorHit>> search(
    int rgb, {
    double accuracy = .6,
    int offset = 0,
    int limit = 48,
    String? textQuery,
  }) async {
    if (offset < 0) throw RangeError.value(offset);
    final color = BookmarkImageColorQuery(rgb, accuracy: accuracy);
    final phrase = normalizePageOcrText(textQuery ?? '');
    final count = limit.clamp(1, 200);
    return phrase.isEmpty
        ? _searchPageColors(this, color, offset, count)
        : _searchPageColorsAndText(this, color, phrase, offset, count);
  }
}
