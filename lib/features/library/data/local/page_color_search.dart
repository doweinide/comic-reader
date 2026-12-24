part of 'page_color_index_store.dart';

String _colorDistanceSql(Oklab target) {
  // Interpolate only finite internal Oklab coordinates, never source strings.
  final dl = '(t.l - ${target.lightness})';
  final da = '(t.a - ${target.a})';
  final db = '(t.b - ${target.b})';
  return '($dl*$dl + $da*$da + $db*$db)';
}

String _colorScoreSql(String distance) => '0.85 * (1.0 - sqrt($distance)/0.22)';

PageColorHit _colorHit(QueryRow row, {String? textSnippet}) => PageColorHit(
  chapterId: row.read('chapter_id'),
  comicId: row.read('comic_id'),
  page: row.read('page'),
  comicTitle: row.read('comic_title'),
  chapterTitle: row.read('chapter_title'),
  path: row.read('path'),
  revision: row.read('revision'),
  rgb: row.read<int>('rgb'),
  score: row.read('score'),
  textSnippet: textSnippet,
);

Future<List<PageColorHit>> _withPalettes(
  PageColorIndexStore store,
  List<PageColorHit> hits,
) async {
  final palettes = await store.palettesForPages({
    for (final hit in hits) hit.pageKey,
  });
  return [
    for (final hit in hits)
      hit.withSwatches(palettes[hit.pageKey]?.swatches ?? const []),
  ];
}

/// The text index narrows the candidates before ranking their palettes.
/// Join on the original page and source edition, then apply paging to matches
/// of both filters.
Future<List<PageColorHit>> _searchPageColorsAndText(
  PageColorIndexStore store,
  BookmarkImageColorQuery color,
  String phrase,
  int offset,
  int limit,
) {
  final distance = _colorDistanceSql(color.target);
  final score = _colorScoreSql(distance);
  final live = PageColorIndexStore._live;
  return store.db.transaction(() async {
    final rows = await store.db
        .customSelect(
          '''
SELECT l.*,p.page,p.document,s.rgb,MAX($score+0.15*s.fraction) AS score
FROM ${PageOcrStore.matchingPages}
CROSS JOIN page_ocr_chapters m ON m.chapter_id=p.chapter_id
CROSS JOIN ($live) l ON l.chapter_id=p.chapter_id AND l.revision=m.revision
CROSS JOIN page_color_swatches s ON s.chapter_id=p.chapter_id AND s.page=p.page
CROSS JOIN page_color_tones t ON t.rgb=s.rgb
WHERE page_ocr_fts MATCH ? AND $distance<=?
GROUP BY p.chapter_id,p.page
ORDER BY score DESC,l.chapter_id,p.page LIMIT ? OFFSET ?''',
          variables: [
            Variable.withString(pageOcrMatchTerm(phrase)),
            Variable.withReal(color.radius * color.radius),
            Variable.withInt(limit),
            Variable.withInt(offset),
          ],
        )
        .get();
    final pattern = pageOcrMatchPattern(phrase);
    return _withPalettes(store, [
      for (final row in rows)
        _colorHit(
          row,
          textSnippet: PageOcrStore.snippetForQuery(
            row.read<String>('document'),
            pattern,
          ),
        ),
    ]);
  });
}

/// Each color has its own list of pages ordered by coverage. For a common
/// exact tone (e.g. white paper), the first K public postings already bound
/// the answer; repeated occurrences on a million later pages cost no reads.
Future<List<PageColorHit>> _searchPageColors(
  PageColorIndexStore store,
  BookmarkImageColorQuery q,
  int offset,
  int limit,
) async {
  final k = offset + limit;
  final db = store.db;
  final winners = <(int, int), PageColorHit>{};
  var threshold = double.negativeInfinity;
  int compare(PageColorHit a, PageColorHit b) {
    final score = b.score.compareTo(a.score);
    if (score != 0) return score;
    final chapter = a.chapterId.compareTo(b.chapterId);
    return chapter != 0 ? chapter : a.page.compareTo(b.page);
  }

  List<PageColorHit> ordered() => winners.values.toList()..sort(compare);
  void merge(List<QueryRow> rows) {
    for (final row in rows) {
      final hit = _colorHit(row);
      final key = (hit.chapterId, hit.page);
      final existing = winners[key];
      if (existing == null || hit.score > existing.score) winners[key] = hit;
    }
    if (winners.length >= k) {
      final list = ordered();
      threshold = list[k - 1].score;
      for (final extra in list.skip(k)) {
        winners.remove((extra.chapterId, extra.page));
      }
    }
  }

  final d2 = _colorDistanceSql(q.target);
  final r2 = q.radius * q.radius;
  final live = PageColorIndexStore._live;
  final score = _colorScoreSql(d2);
  return db.transaction(() async {
    for (final cell in q.cells) {
      if (q.bestPossible(cell.squaredDistance) < threshold - 1e-12) break;
      final near = await db
          .customSelect(
            'SELECT t.rgb,$d2 d2 FROM page_color_tones t WHERE t.bucket=? AND $d2<=? ORDER BY d2 LIMIT 17',
            variables: [Variable.withInt(cell.bucket), Variable.withReal(r2)],
          )
          .get();
      if (near.isEmpty) continue;
      final processed = <int>[];
      Future<void> mergeTone(QueryRow row) async {
        final dist = row.read<double>('d2');
        final rgb = row.read<int>('rgb');
        processed.add(rgb);
        final base = q.colorScore(dist);
        final rows = await db
            .customSelect(
              '''
SELECT l.*,s.page,s.rgb,(? + 0.15*s.fraction) score
FROM page_color_swatches s INDEXED BY idx_page_color_postings
CROSS JOIN ($live) l ON l.chapter_id=s.chapter_id
WHERE s.rgb=? AND s.fraction>=? ORDER BY s.fraction DESC,s.chapter_id,s.page LIMIT ?''',
              variables: [
                Variable.withReal(base),
                Variable.withInt(rgb),
                Variable.withReal(
                  threshold.isFinite
                      ? math.max(0, (threshold - base) / .15 - 1e-12)
                      : 0,
                ),
                Variable.withInt(k),
              ],
            )
            .get();
        merge(rows);
      }

      for (final row in near.take(16)) {
        if (q.bestPossible(row.read<double>('d2')) < threshold - 1e-12) break;
        await mergeTone(row);
      }
      if (near.length <= 16 ||
          q.bestPossible(near.last.read<double>('d2')) < threshold - 1e-12) {
        continue;
      }
      // Diverse buckets evaluate remaining eligible tones in one SQL request.
      // Exclude popular lists visited above *before* looking up their pages.
      String excludeVisited() =>
          processed.isEmpty ? '' : 'AND t.rgb NOT IN (${processed.join(',')})';
      double remainingRadiusSquared() {
        if (!threshold.isFinite) return r2;
        final radius = ((1 - threshold + 1e-12) * .22 / .85);
        return math.min(r2, radius * radius);
      }

      // Probe a bounded prefix of each remaining tone's covering index. A
      // frequently repeated tint can be far from the first 16 RGBs in a dense
      // bucket (e.g. millions of white gutters amidst pastel artwork). Read
      // its top K once rather than grouping all copies with unrelated colors.
      final longLists = await db
          .customSelect(
            '''
SELECT t.rgb,$d2 d2 FROM page_color_tones t WHERE bucket=? AND $d2<=?
${excludeVisited()} AND EXISTS (
 SELECT 1 FROM page_color_swatches s INDEXED BY idx_page_color_postings
 WHERE s.rgb=t.rgb LIMIT 1 OFFSET 128
) ORDER BY d2''',
            variables: [
              Variable.withInt(cell.bucket),
              Variable.withReal(remainingRadiusSquared()),
            ],
          )
          .get();
      for (final row in longLists) {
        if (q.bestPossible(row.read<double>('d2')) < threshold - 1e-12) break;
        await mergeTone(row);
      }
      final min = threshold.isFinite ? threshold - 1e-12 : 0.0;
      final excluded = excludeVisited();
      final rows = await db
          .customSelect(
            '''
WITH nearby AS MATERIALIZED (
 SELECT t.rgb, $score AS base FROM page_color_tones t
 WHERE bucket=? AND $d2<=? AND ($score+0.15)>=? $excluded
), best AS (
 SELECT s.chapter_id,s.page,s.rgb,MAX(n.base+0.15*s.fraction) AS score
 FROM nearby n CROSS JOIN page_color_swatches s INDEXED BY idx_page_color_postings
 ON s.rgb=n.rgb AND s.fraction>=((? - n.base)/0.15)
 GROUP BY s.chapter_id,s.page
)
SELECT l.*,p.page,p.rgb,p.score FROM best p CROSS JOIN ($live) l ON l.chapter_id=p.chapter_id
ORDER BY p.score DESC,p.chapter_id,p.page LIMIT ?''',
            variables: [
              Variable.withInt(cell.bucket),
              Variable.withReal(remainingRadiusSquared()),
              Variable.withReal(min),
              Variable.withReal(min),
              Variable.withInt(k),
            ],
          )
          .get();
      merge(rows);
    }
    return _withPalettes(store, ordered().skip(offset).take(limit).toList());
  });
}
