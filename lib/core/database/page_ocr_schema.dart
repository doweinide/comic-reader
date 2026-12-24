import 'dart:convert';

import 'package:drift/drift.dart';

import '../../shared/utils/page_ocr_text.dart';

/// The JSON document and its physical page survive independently of the
/// tokenizer. The contentless FTS table only stores postings for that page.
const pageOcrSchema = [
  '''CREATE TABLE IF NOT EXISTS page_ocr_chapters (
       chapter_id INTEGER PRIMARY KEY REFERENCES chapters(id) ON DELETE CASCADE,
       revision TEXT NOT NULL, algorithm INTEGER NOT NULL, page_count INTEGER NOT NULL,
       indexed_pages INTEGER NOT NULL DEFAULT 0, document_start INTEGER NOT NULL
     )''',
  '''CREATE TABLE IF NOT EXISTS page_ocr_pages (
       id INTEGER PRIMARY KEY,
       chapter_id INTEGER NOT NULL REFERENCES page_ocr_chapters(chapter_id) ON DELETE CASCADE,
       page INTEGER NOT NULL, document TEXT NOT NULL, UNIQUE(chapter_id,page)
     )''',
  'CREATE UNIQUE INDEX IF NOT EXISTS idx_page_ocr_document_start ON page_ocr_chapters(document_start)',
  '''CREATE VIRTUAL TABLE IF NOT EXISTS page_ocr_fts USING fts5(
       text, content='', contentless_delete=1, tokenize='trigram'
     )''',
  '''CREATE TRIGGER IF NOT EXISTS page_ocr_insert AFTER INSERT ON page_ocr_pages BEGIN
       UPDATE page_ocr_chapters SET indexed_pages=indexed_pages+1 WHERE chapter_id=new.chapter_id;
     END''',
  '''CREATE TRIGGER IF NOT EXISTS page_ocr_delete AFTER DELETE ON page_ocr_pages BEGIN
       DELETE FROM page_ocr_fts WHERE rowid=old.id;
       UPDATE page_ocr_chapters SET indexed_pages=indexed_pages-1 WHERE chapter_id=old.chapter_id;
     END''',
  // A digest is derived only on demand by the paired-device catalog. Every
  // writer, including cascades, invalidates the affected chapter atomically.
  '''CREATE TABLE IF NOT EXISTS page_ocr_sync_digests (
       chapter_id INTEGER PRIMARY KEY REFERENCES page_ocr_chapters(chapter_id) ON DELETE CASCADE,
       digest TEXT NOT NULL
     )''',
  '''CREATE TRIGGER IF NOT EXISTS page_ocr_digest_insert AFTER INSERT ON page_ocr_pages BEGIN
       DELETE FROM page_ocr_sync_digests WHERE chapter_id=new.chapter_id;
     END''',
  '''CREATE TRIGGER IF NOT EXISTS page_ocr_digest_update AFTER UPDATE OF document,page,chapter_id ON page_ocr_pages BEGIN
       DELETE FROM page_ocr_sync_digests WHERE chapter_id IN (old.chapter_id,new.chapter_id);
     END''',
  '''CREATE TRIGGER IF NOT EXISTS page_ocr_digest_delete AFTER DELETE ON page_ocr_pages BEGIN
       DELETE FROM page_ocr_sync_digests WHERE chapter_id=old.chapter_id;
     END''',
];

/// FTS5 trigram ignores patterns shorter than three Unicode codepoints.
/// Framing each rune with the same separator turns even one rune into a
/// trigram, while a quoted sequence still requires adjacent, ordered runes.
String _frameRunes(String searchKey) {
  const separator = 0x1f;
  final framed = StringBuffer()..writeCharCode(separator);
  for (final rune in searchKey.runes) {
    framed
      ..writeCharCode(rune)
      ..writeCharCode(separator);
  }
  return framed.toString();
}

String pageOcrSearchPostings(String normalizedText) =>
    _frameRunes(pageOcrSearchKey(normalizedText));

String pageOcrMatchTerm(String normalizedQuery) {
  final key = pageOcrSearchKey(normalizedQuery);
  final variants = {key};
  // Older FTS rows indexed the exact width the OCR engine returned.
  // Each alternative remains a whole literal phrase, including its marks.
  if (key.contains('!') || key.contains('?')) {
    variants
      ..add(pageOcrSearchKey(normalizedQuery, preservePunctuationWidth: true))
      ..add(key.replaceAll('!', '！').replaceAll('?', '？'));
    // Repeated or paired marks like "！！" and "？！" can mix widths in one
    // balloon. Cover either position without expanding long queries exponentially.
    final first = key.indexOf(_questionOrExclamation);
    final last = key.lastIndexOf(_questionOrExclamation);
    if (last > first &&
        key.indexOf(_questionOrExclamation, first + 1) == last) {
      for (final i in [first, last]) {
        variants.add(key.replaceRange(i, i + 1, key[i] == '!' ? '！' : '？'));
      }
    }
  }
  return variants
      .map((variant) => '"${_frameRunes(variant).replaceAll('"', '""')}"')
      .join(' OR ');
}

final _questionOrExclamation = RegExp(r'[!?]');

// Documents written before page-level recognition checkpoints used version 1.
const pageOcrDocumentAlgorithm =
    r"COALESCE(json_extract(document,'$.algorithm'),1)";

({String json, String terms}) _pageDocument(
  String rawText, {
  int algorithm = 1,
  int? sourceAlgorithm,
  int refreshedAt = 0,
}) {
  final searchable = normalizePageOcrText(rawText);
  return (
    json: jsonEncode({
      'text': rawText,
      'searchText': searchable,
      if (algorithm != 1) 'algorithm': algorithm,
      if (sourceAlgorithm != null && sourceAlgorithm != algorithm)
        'sourceAlgorithm': sourceAlgorithm,
      if (refreshedAt != 0) 'refreshedAt': refreshedAt,
    }),
    terms: pageOcrSearchPostings(searchable),
  );
}

/// Write the transcript, local search terms and checkpoint in one transaction.
/// A background duplicate keeps the existing checkpoint. Sync and explicit
/// rereads may replace it after the caller resolves the edition and conflict.
Future<void> insertPageOcrDocument(
  DatabaseConnectionUser db,
  int chapterId,
  int page,
  String rawText, {
  int algorithm = 1,
  int? sourceAlgorithm,
  int refreshedAt = 0,
  bool replace = false,
}) async {
  final row = await db
      .customSelect(
        '''SELECT m.algorithm AS active, m.document_start+?2 AS id, p.document
       FROM page_ocr_chapters m LEFT JOIN page_ocr_pages p
         ON p.chapter_id=m.chapter_id AND p.page=?2
       WHERE m.chapter_id=?1 AND ?2 BETWEEN 0 AND m.page_count-1''',
        variables: [Variable.withInt(chapterId), Variable.withInt(page)],
      )
      .getSingleOrNull();
  if (row == null) return;
  final active = row.read<int>('active');
  final id = row.read<int>('id');
  final previousJson = row.readNullable<String>('document');
  final previous = previousJson == null
      ? null
      : jsonDecode(previousJson) as Map;
  final checkpoint = previous == null
      ? null
      : previous['algorithm'] as int? ?? 1;
  if (!replace && checkpoint != null && checkpoint >= algorithm) return;
  // A page may already have searchable dialogue from a different recognizer.
  // An empty reread must not erase that dialogue or claim a new manual edit.
  if (previous != null && rawText.trim().isEmpty) {
    final oldText = previous['text'] as String;
    if (oldText.trim().isNotEmpty) {
      rawText = oldText;
      sourceAlgorithm =
          previous['sourceAlgorithm'] as int? ??
          (checkpoint == 0 ? 1 : checkpoint);
      refreshedAt = previous['refreshedAt'] as int? ?? 0;
    }
  }
  final document = _pageDocument(
    rawText,
    algorithm: algorithm,
    sourceAlgorithm: sourceAlgorithm,
    refreshedAt: refreshedAt,
  );
  await db.customStatement(
    '''INSERT INTO page_ocr_pages(id,chapter_id,page,document) VALUES(?,?,?,?)
       ON CONFLICT(chapter_id,page) DO UPDATE SET document=excluded.document''',
    [id, chapterId, page, document.json],
  );
  if (previous != null) {
    await db.customStatement('DELETE FROM page_ocr_fts WHERE rowid=?', [id]);
  }
  await db.customStatement('INSERT INTO page_ocr_fts(rowid,text) VALUES(?,?)', [
    id,
    document.terms,
  ]);
  // The insertion trigger counts newly created rows. Older imported OCR stays
  // searchable without falsely completing this device's current algorithm.
  final wasCounted = checkpoint == null || checkpoint == active;
  final nowCounted = algorithm == active;
  if (wasCounted != nowCounted) {
    await db.customStatement(
      'UPDATE page_ocr_chapters SET indexed_pages=indexed_pages+? WHERE chapter_id=?',
      [nowCounted ? 1 : -1, chapterId],
    );
  }
}

/// V13 kept cleaned OCR text as a plain string. Re-index it without opening
/// image files. DDL, all backfill batches and user_version share a transaction.
Future<void> upgradePageOcrDocuments(DatabaseConnectionUser db) async {
  final legacy = await db
      .customSelect(
        "SELECT 1 FROM pragma_table_info('page_ocr_pages') WHERE name='text'",
      )
      .getSingleOrNull();
  if (legacy != null) {
    await db.customStatement('DROP TRIGGER IF EXISTS page_ocr_insert');
    await db.customStatement('DROP TRIGGER IF EXISTS page_ocr_delete');
    await db.customStatement('DROP TABLE IF EXISTS page_ocr_fts');
    await db.customStatement(
      'ALTER TABLE page_ocr_pages RENAME TO page_ocr_pages_v13',
    );
  }
  final columns = await db
      .customSelect("SELECT name FROM pragma_table_info('page_ocr_chapters')")
      .get();
  if (columns.isNotEmpty &&
      !columns.any((row) => row.read<String>('name') == 'document_start')) {
    await db.customStatement(
      'ALTER TABLE page_ocr_chapters ADD COLUMN document_start INTEGER NOT NULL DEFAULT 0',
    );
    await db.customStatement('''WITH ranges AS MATERIALIZED (
      SELECT chapter_id,1+COALESCE(SUM(MAX(1,page_count)) OVER (
        ORDER BY chapter_id ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
      ),0) AS start FROM page_ocr_chapters
    ) UPDATE page_ocr_chapters SET document_start=ranges.start FROM ranges
      WHERE page_ocr_chapters.chapter_id=ranges.chapter_id''');
  }
  for (final statement in pageOcrSchema) {
    await db.customStatement(statement);
  }
  if (legacy == null) return;
  await db.customStatement('UPDATE page_ocr_chapters SET indexed_pages=0');
  int? afterId;
  while (true) {
    final rows = await db
        .customSelect(
          'SELECT p.id,m.document_start+p.page AS document_id,p.chapter_id,p.page,p.text '
          'FROM page_ocr_pages_v13 p JOIN page_ocr_chapters m USING(chapter_id) '
          '${afterId == null ? '' : 'WHERE p.id>?'} ORDER BY p.id LIMIT 64',
          variables: [if (afterId != null) Variable.withInt(afterId)],
        )
        .get();
    if (rows.isEmpty) break;
    await db.batch((batch) {
      for (final row in rows) {
        final id = row.read<int>('document_id');
        final document = _pageDocument(row.read<String>('text'));
        batch.customStatement(
          'INSERT INTO page_ocr_pages(id,chapter_id,page,document) VALUES(?,?,?,?)',
          [
            id,
            row.read<int>('chapter_id'),
            row.read<int>('page'),
            document.json,
          ],
        );
        batch.customStatement(
          'INSERT INTO page_ocr_fts(rowid,text) VALUES(?,?)',
          [id, document.terms],
        );
      }
    });
    afterId = rows.last.read<int>('id');
  }
  await db.customStatement('DROP TABLE page_ocr_pages_v13');
}
