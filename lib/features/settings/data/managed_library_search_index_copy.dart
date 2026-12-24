import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/page_ocr_schema.dart';
import '../../../core/database/public_chapter_query.dart';
import '../../../shared/utils/page_ocr_text.dart';
import '../../library/domain/contracts/page_color_exchange.dart';
import '../../library/domain/contracts/page_ocr_exchange.dart';

const _batchSize = 64;
typedef _ReadRows =
    Future<List<QueryRow>> Function(String sql, List<Variable<Object>> values);

const _chapterRevision =
    '''
SELECT c.id,c.comic_id,b.is_private,
       ${PublicChapterQuery.revisionForChapter} AS revision
FROM chapters c JOIN comics b ON b.id=c.comic_id
WHERE c.id=?1
''';

/// Carries reusable search indexes into a fresh database whose chapter catalog
/// and file references have already been restored with their old IDs.
Future<void> copyManagedLibrarySearchIndexes({
  required AppDatabase source,
  required AppDatabase destination,
  required Map<int, ({String digest, int pageCount})> chapters,
}) {
  final callerZone = Zone.current;
  return source.transaction(() {
    // Drift resolves one database transaction per zone. Read from the source
    // snapshot while allowing the caller to stage the destination atomically.
    final sourceZone = Zone.current;
    Future<List<QueryRow>> readSource(
      String sql,
      List<Variable<Object>> values,
    ) =>
        sourceZone.run(() => source.customSelect(sql, variables: values).get());
    return callerZone.run(
      () => _copyIndexes(readSource, destination, chapters),
    );
  });
}

Future<void> _copyIndexes(
  _ReadRows readSource,
  AppDatabase destination,
  Map<int, ({String digest, int pageCount})> chapters,
) => destination.transaction(() async {
  for (final MapEntry(key: id, value: chapter) in chapters.entries) {
    if (!PageColorEdition.hasContentDigest(chapter.digest)) continue;
    final rows = await readSource(
      '''
SELECT x.comic_id,x.is_private,
       c.page_count AS color_count, c.algorithm AS color_algorithm,
       c.next_page, c.indexed_pages AS color_indexed, c.failed_pages,
       o.page_count AS ocr_count, o.algorithm AS ocr_algorithm,
       o.document_start, o.indexed_pages AS ocr_indexed
FROM ($_chapterRevision) x
LEFT JOIN page_color_chapters c ON c.chapter_id=x.id AND c.revision=?2
LEFT JOIN page_ocr_chapters o ON o.chapter_id=x.id AND o.revision=?2
WHERE x.revision=?2 AND (c.chapter_id IS NOT NULL OR o.chapter_id IS NOT NULL)
''',
      [Variable.withInt(id), Variable.withString(chapter.digest)],
    );
    final row = rows.singleOrNull;
    if (row == null) continue;
    final target = await destination
        .customSelect(
          '''
SELECT 1 FROM ($_chapterRevision) x
WHERE x.revision=?2 AND x.comic_id=?3 AND x.is_private=?4
''',
          variables: [
            Variable.withInt(id),
            Variable.withString(chapter.digest),
            Variable.withInt(row.read('comic_id')),
            Variable.withBool(row.read('is_private')),
          ],
        )
        .getSingleOrNull();
    if (target == null) continue;
    final colorCount = row.readNullable<int>('color_count');
    if (colorCount != null &&
        row.read<int>('color_algorithm') == PageColorEdition.currentAlgorithm &&
        (chapter.pageCount == 0 || colorCount == chapter.pageCount)) {
      await _copyColors(
        readSource,
        destination,
        id,
        chapter.digest,
        colorCount,
        row,
      );
    }
    final ocrCount = row.readNullable<int>('ocr_count');
    final ocrAlgorithm = row.readNullable<int>('ocr_algorithm');
    if (ocrCount != null &&
        ocrAlgorithm != null &&
        ocrAlgorithm >= 0 &&
        ocrAlgorithm <= PageOcrEdition.currentAlgorithm &&
        (chapter.pageCount == 0 || ocrCount == chapter.pageCount)) {
      await _copyOcr(
        readSource,
        destination,
        id,
        chapter.digest,
        ocrCount,
        row,
      );
    }
  }
});

Future<void> _copyColors(
  _ReadRows readSource,
  AppDatabase destination,
  int id,
  String digest,
  int count,
  QueryRow metadata,
) async {
  await destination.customStatement(
    '''
INSERT INTO page_color_chapters
  (chapter_id,revision,page_count,next_page,indexed_pages,failed_pages,algorithm)
VALUES (?,?,?,?,?,?,?)
''',
    [
      id,
      digest,
      count,
      metadata.read<int>('next_page'),
      metadata.read<int>('color_indexed'),
      metadata.read<int>('failed_pages'),
      metadata.read<int>('color_algorithm'),
    ],
  );
  var after = -1;
  while (true) {
    final rows = await readSource(
      '''
WITH pages AS MATERIALIZED (
  SELECT page,failed FROM page_color_pages
  WHERE chapter_id=?1 AND page>?2 ORDER BY page LIMIT ?3
)
SELECT p.page,p.failed,s.ordinal,s.rgb,s.fraction,t.bucket,t.l,t.a,t.b
FROM pages p
LEFT JOIN page_color_swatches s ON s.chapter_id=?1 AND s.page=p.page
LEFT JOIN page_color_tones t ON t.rgb=s.rgb
ORDER BY p.page,s.ordinal
''',
      [
        Variable.withInt(id),
        Variable.withInt(after),
        Variable.withInt(_batchSize),
      ],
    );
    if (rows.isEmpty) return;
    await destination.batch((batch) {
      final tones = <int>{};
      for (final row in rows) {
        final page = row.read<int>('page');
        if (page != after) {
          batch.customStatement(
            'INSERT INTO page_color_pages(chapter_id,page,failed) VALUES(?,?,?)',
            [id, page, row.read<int>('failed')],
          );
          after = page;
        }
        final rgb = row.readNullable<int>('rgb');
        if (rgb == null) continue;
        if (row.readNullable<int>('bucket') case final bucket?
            when tones.add(rgb)) {
          batch.customStatement(
            'INSERT OR IGNORE INTO page_color_tones(rgb,bucket,l,a,b) VALUES(?,?,?,?,?)',
            [
              rgb,
              bucket,
              row.read<double>('l'),
              row.read<double>('a'),
              row.read<double>('b'),
            ],
          );
        }
        batch.customStatement(
          'INSERT INTO page_color_swatches(chapter_id,page,ordinal,rgb,fraction) VALUES(?,?,?,?,?)',
          [
            id,
            page,
            row.read<int>('ordinal'),
            rgb,
            row.read<double>('fraction'),
          ],
        );
      }
    });
  }
}

Future<void> _copyOcr(
  _ReadRows readSource,
  AppDatabase destination,
  int id,
  String digest,
  int count,
  QueryRow metadata,
) async {
  final start = metadata.read<int>('document_start');
  await destination.customStatement(
    '''
INSERT INTO page_ocr_chapters(chapter_id,revision,algorithm,page_count,document_start)
VALUES (?,?,?,?,?)
''',
    [id, digest, metadata.read<int>('ocr_algorithm'), count, start],
  );
  var after = -1;
  while (true) {
    final rows = await readSource(
      r'''
SELECT page,document,json_extract(document,'$.text') AS raw_text
FROM page_ocr_pages WHERE chapter_id=? AND page>? ORDER BY page LIMIT ?
''',
      [
        Variable.withInt(id),
        Variable.withInt(after),
        Variable.withInt(_batchSize),
      ],
    );
    if (rows.isEmpty) break;
    await destination.batch((batch) {
      for (final row in rows) {
        final page = row.read<int>('page');
        final documentId = start + page;
        batch.customStatement(
          'INSERT INTO page_ocr_pages(id,chapter_id,page,document) VALUES(?,?,?,?)',
          [documentId, id, page, row.read<String>('document')],
        );
        batch.customStatement(
          'INSERT INTO page_ocr_fts(rowid,text) VALUES(?,?)',
          [
            documentId,
            pageOcrSearchPostings(normalizePageOcrText(row.read('raw_text'))),
          ],
        );
        after = page;
      }
    });
  }
  // The page insert trigger counts all documents. Older OCR transcripts and
  // pages queued for manual re-recognition remain searchable but pending.
  await destination.customStatement(
    'UPDATE page_ocr_chapters SET indexed_pages=? WHERE chapter_id=?',
    [metadata.read<int>('ocr_indexed'), id],
  );
}
