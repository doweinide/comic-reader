import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/database/page_ocr_schema.dart';
import '../../domain/contracts/page_ocr_exchange.dart';
import '../../domain/entities/page_ocr.dart';
import 'public_chapter_catalog.dart';

part 'page_ocr_exchange_store.dart';

typedef OcrChapter = ({int id, int comicId, String path, String revision});

class PageOcrStore extends PublicChapterCatalog with _PageOcrExchangeStore {
  PageOcrStore(super.db);
  static const algorithm = PageOcrEdition.currentAlgorithm;
  static const _pagesTable = 'page_ocr_pages';
  static const _catalog = PublicChapterCatalog.sql;
  static const _source = 'm.chapter_id=x.id AND m.revision=x.revision';
  static const _pending =
      'm.chapter_id IS NULL OR m.algorithm<$algorithm OR m.indexed_pages<m.page_count';
  static final _strong = PublicChapterCatalog.strongRevision.replaceAll(
    'revision',
    'x.revision',
  );

  Future<List<OcrChapter>> pendingChaptersAfter(
    int afterId, {
    int limit = 32,
  }) async {
    final rows = await db
        .customSelect(
          '''
SELECT x.id,x.comic_id,x.path,x.revision
FROM ($_catalog) x LEFT JOIN page_ocr_chapters m ON $_source
WHERE x.id>? AND $_strong AND ($_pending)
ORDER BY x.id LIMIT ?''',
          variables: [Variable.withInt(afterId), Variable.withInt(limit)],
        )
        .get();
    return [
      for (final row in rows)
        (
          id: row.read('id'),
          comicId: row.read('comic_id'),
          path: row.read('path'),
          revision: row.read('revision'),
        ),
    ];
  }

  /// A background worker can ask for an unprocessed page so that a remote
  /// result arriving after its batch snapshot skips the native recognizer.
  Future<bool> isCurrent(OcrChapter c, {int? pendingPage}) async {
    final pageFilter = pendingPage == null
        ? ''
        : '''
      AND NOT EXISTS (
        SELECT 1 FROM page_ocr_pages p
        JOIN page_ocr_chapters m ON m.chapter_id=p.chapter_id
        WHERE p.chapter_id=x.id AND m.revision=x.revision
          AND p.page=? AND $pageOcrDocumentAlgorithm=$algorithm
      )''';
    final row = await db
        .customSelect(
          '''SELECT 1 FROM ($_catalog) x WHERE x.id=? AND x.comic_id=?
         AND x.path=? AND x.revision=? $pageFilter''',
          variables: [
            Variable.withInt(c.id),
            Variable.withInt(c.comicId),
            Variable.withString(c.path),
            Variable.withString(c.revision),
            if (pendingPage != null) Variable.withInt(pendingPage),
          ],
        )
        .getSingleOrNull();
    return row != null;
  }

  Future<OcrChapter?> currentEdition(int comicId, int chapterId) async {
    final row = await db
        .customSelect(
          'SELECT x.path,x.revision FROM ($_catalog) x WHERE x.comic_id=? AND x.id=? AND $_strong',
          variables: [Variable.withInt(comicId), Variable.withInt(chapterId)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (
      id: chapterId,
      comicId: comicId,
      path: row.read<String>('path'),
      revision: row.read<String>('revision'),
    );
  }

  /// Keep saved text searchable while making every current public page pending.
  Future<void> resetCheckpoints() => db.transaction(() async {
    const publicEditions =
        'SELECT m.chapter_id FROM ($_catalog) x JOIN page_ocr_chapters m ON $_source';
    await db.customStatement(
      '''
UPDATE page_ocr_pages SET document=json_set(document,
  '\$.sourceAlgorithm',COALESCE(json_extract(document,'\$.sourceAlgorithm'),$pageOcrDocumentAlgorithm),
  '\$.algorithm',0)
WHERE chapter_id IN ($publicEditions) AND $pageOcrDocumentAlgorithm=$algorithm''',
    );
    await db.customStatement('''
UPDATE page_ocr_chapters SET algorithm=0,indexed_pages=0
WHERE chapter_id IN ($publicEditions)''');
    _changed();
  });

  /// The foreign key removes all obsolete pages and their FTS postings
  /// together when a chapter changes. Measured ZIP page counts can differ
  /// from the scanner's initial estimate.
  @override
  Future<bool> beginChapter(
    OcrChapter c,
    int count,
  ) => db.transaction(() async {
    if (!await isCurrent(c)) return false;
    await db.customStatement(
      'DELETE FROM page_ocr_chapters WHERE chapter_id=? AND (revision<>? OR page_count<>?)',
      [c.id, c.revision, count],
    );
    await db.customStatement(
      // Reserve IDs for the measured chapter, including failed or pending pages.
      // Retrying an earlier physical page then puts it back in reading order.
      '''INSERT INTO page_ocr_chapters(chapter_id,revision,algorithm,page_count,document_start)
         VALUES(?,?,?,?,COALESCE((SELECT document_start+MAX(1,page_count) FROM page_ocr_chapters
           ORDER BY document_start DESC LIMIT 1),1)) ON CONFLICT(chapter_id) DO UPDATE SET
           algorithm=excluded.algorithm,indexed_pages=0 WHERE algorithm<excluded.algorithm''',
      [c.id, c.revision, algorithm, count],
    );
    _changed();
    return true;
  });

  Future<Set<int>> completedInRange(int chapterId, int start, int end) async =>
      (await db
              .customSelect(
                '''SELECT page FROM page_ocr_pages WHERE chapter_id=? AND page>=? AND page<?
                   AND $pageOcrDocumentAlgorithm=$algorithm''',
                variables: [
                  Variable.withInt(chapterId),
                  Variable.withInt(start),
                  Variable.withInt(end),
                ],
              )
              .get())
          .map((r) => r.read<int>('page'))
          .toSet();

  Future<bool> savePage(
    OcrChapter c,
    int page,
    String text, {
    bool Function()? canWrite,
    int? refreshedPageCount,
  }) async {
    try {
      return await db.transaction(() async {
        if (!await isCurrent(c) || canWrite?.call() == false) return false;
        if (refreshedPageCount != null) {
          if (page < 0 || page >= refreshedPageCount) return false;
          if (!await beginChapter(c, refreshedPageCount)) return false;
        }
        final valid = await db
            .customSelect(
              'SELECT 1 FROM page_ocr_chapters WHERE chapter_id=? AND revision=? AND algorithm=$algorithm AND ? BETWEEN 0 AND page_count-1',
              variables: [
                Variable.withInt(c.id),
                Variable.withString(c.revision),
                Variable.withInt(page),
              ],
            )
            .getSingleOrNull();
        if (valid == null || canWrite?.call() == false) {
          throw const _OcrWriteCancelled();
        }
        await insertPageOcrDocument(
          db,
          c.id,
          page,
          text,
          algorithm: algorithm,
          replace: refreshedPageCount != null,
          refreshedAt: refreshedPageCount == null
              ? 0
              : DateTime.now().millisecondsSinceEpoch,
        );
        if (canWrite?.call() == false) throw const _OcrWriteCancelled();
        _changed();
        return true;
      });
    } on _OcrWriteCancelled {
      return false;
    }
  }

  Future<PageOcrPageText> readPageText({
    required int comicId,
    required int chapterId,
    required int page,
  }) async {
    final row = await db
        .customSelect(
          '''
SELECT json_extract(p.document,'\$.text') AS raw_text, $pageOcrDocumentAlgorithm AS version
FROM ($_catalog) x JOIN page_ocr_chapters m ON $_source
JOIN page_ocr_pages p ON p.chapter_id=m.chapter_id
WHERE x.comic_id=? AND x.id=? AND p.page=?''',
          variables: [
            Variable.withInt(comicId),
            Variable.withInt(chapterId),
            Variable.withInt(page),
          ],
        )
        .getSingleOrNull();
    if (row == null) {
      return const PageOcrPageText(status: PageOcrPageStatus.pending);
    }
    final text = row.read<String>('raw_text');
    final version = row.read<int>('version');
    if (version < algorithm) {
      return PageOcrPageText(status: PageOcrPageStatus.outdated, text: text);
    }
    return PageOcrPageText(
      status: text.trim().isEmpty
          ? PageOcrPageStatus.empty
          : PageOcrPageStatus.recognized,
      text: text,
    );
  }

  Future<PageOcrCoverage> coverage({int? comicId}) async {
    // A chapter may be waiting for a refresh while all its old pages still
    // have searchable postings. Only the book dialog needs this indexed probe.
    const savedPages = '''COALESCE(MAX(EXISTS(
      SELECT 1 FROM page_ocr_pages p WHERE p.chapter_id=m.chapter_id
    )),0)''';
    final row = await db
        .customSelect(
          '''
SELECT COALESCE(SUM(COALESCE(m.page_count,x.page_count)),0) total,
 COALESCE(SUM(CASE WHEN m.algorithm=$algorithm THEN m.indexed_pages ELSE 0 END),0) done,
 COUNT(CASE WHEN $_pending THEN 1 END) pending,
 ${comicId == null ? 'NULL' : savedPages} saved
FROM ($_catalog) x LEFT JOIN page_ocr_chapters m ON $_source
${comicId == null ? '' : 'WHERE x.comic_id=?'}''',
          variables: [if (comicId != null) Variable.withInt(comicId)],
        )
        .getSingle();
    return PageOcrCoverage(
      indexedPages: row.read('done'),
      totalPages: row.read('total'),
      pendingChapters: row.read('pending'),
      hasSavedPages: row.readNullable<bool>('saved'),
    );
  }

  static const matchingPages =
      'page_ocr_fts CROSS JOIN page_ocr_pages p ON p.id=page_ocr_fts.rowid';

  // Each matching document has a stable rowid. Traversing FTS in that order
  // lets SQLite stop at LIMIT even when a character occurs on most pages.
  Future<List<PageOcrHit>> search(
    String input, {
    int? comicId,
    int offset = 0,
    int limit = 41,
  }) async {
    final query = normalizePageOcrText(input);
    if (query.isEmpty || offset < 0) return [];
    // A scoped search can seek directly to each chapter's reserved FTS range.
    // A common character in another comic never has to be read or counted.
    final source = comicId == null
        ? '''$matchingPages CROSS JOIN page_ocr_chapters m ON m.chapter_id=p.chapter_id
             CROSS JOIN ($_catalog) x ON $_source'''
        : '''($_catalog) x JOIN page_ocr_chapters m ON $_source
             CROSS JOIN page_ocr_fts ON page_ocr_fts.rowid>=m.document_start
               AND page_ocr_fts.rowid<m.document_start+m.page_count
             CROSS JOIN page_ocr_pages p ON p.id=page_ocr_fts.rowid AND p.chapter_id=m.chapter_id''';
    final rows = await db
        .customSelect(
          '''
SELECT x.comic_id,x.id,x.comic_title,x.chapter_title,x.path,m.revision,p.page,p.document
FROM $source WHERE page_ocr_fts MATCH ?
${comicId == null ? '' : 'AND x.comic_id=?'}
ORDER BY page_ocr_fts.rowid LIMIT ? OFFSET ?''',
          variables: [
            Variable.withString(pageOcrMatchTerm(query)),
            if (comicId != null) Variable.withInt(comicId),
            Variable.withInt(limit.clamp(1, 200)),
            Variable.withInt(offset),
          ],
        )
        .get();
    final pattern = pageOcrMatchPattern(query);
    return [
      for (final row in rows)
        PageOcrHit(
          comicId: row.read('comic_id'),
          chapterId: row.read('id'),
          page: row.read('page'),
          comicTitle: row.read('comic_title'),
          chapterTitle: row.read('chapter_title'),
          revision: row.read('revision'),
          path: row.read('path'),
          snippet: snippetForQuery(row.read<String>('document'), pattern),
        ),
    ];
  }

  static String snippetForQuery(String document, RegExp pattern) {
    final fields = jsonDecode(document) as Map<String, dynamic>;
    final text = pageOcrDisplayText(fields['text'] as String);
    final match = findPageOcrMatch(
      text,
      pattern,
      simplifiedText: fields['searchText'] as String,
    );
    var start = math.max(0, (match?.start ?? 0) - 20);
    var end = math.min(text.length, (match?.end ?? 0) + 42);
    if (start > 0 && _lowSurrogate(text.codeUnitAt(start))) start--;
    if (end < text.length && _lowSurrogate(text.codeUnitAt(end))) end++;
    return '${start > 0 ? "…" : ""}${text.substring(start, end)}${end < text.length ? "…" : ""}';
  }

  static bool _lowSurrogate(int unit) => unit >= 0xdc00 && unit <= 0xdfff;

  Future<bool> isHitCurrent(PageOcrHit hit) async =>
      (await db
          .customSelect(
            '''
SELECT 1 FROM ($_catalog) x JOIN page_ocr_chapters m ON $_source
JOIN page_ocr_pages p ON p.chapter_id=m.chapter_id
WHERE x.comic_id=? AND x.id=? AND m.revision=? AND p.page=?''',
            variables: [
              Variable.withInt(hit.comicId),
              Variable.withInt(hit.chapterId),
              Variable.withString(hit.revision),
              Variable.withInt(hit.page),
            ],
          )
          .getSingleOrNull()) !=
      null;

  @override
  void _changed() => db.notifyUpdates({const TableUpdate(_pagesTable)});

  Stream<void> watchIndexChanges() => db
      .tableUpdates()
      .where((changes) => changes.any((event) => event.table == _pagesTable))
      .map((_) {});

  /// Subscribe before the initial read, so a visibility change during the
  /// first query cannot be lost. New OCR pages can refresh a valid result
  /// afterwards. Changes to the public catalog invalidate the result itself.
  Stream<T> watch<T>(Future<T> Function() read) {
    final relevant = {
      _pagesTable,
      db.comics.actualTableName,
      db.chapters.actualTableName,
      db.fileReferences.actualTableName,
      db.appSettings.actualTableName,
    };
    return Stream<T>.multi((events) {
      var dirty = false;
      var reading = false;
      var cancelled = false;
      var catalogVersion = 0;

      Future<void> refresh() async {
        dirty = true;
        if (reading) return;
        reading = true;
        try {
          while (dirty && !cancelled) {
            dirty = false;
            final version = catalogVersion;
            try {
              final value = await read();
              if (!cancelled && version == catalogVersion) events.add(value);
            } catch (error, stack) {
              if (!cancelled && !dirty) events.addError(error, stack);
            }
          }
        } finally {
          reading = false;
        }
      }

      final subscription = db.tableUpdates().listen(
        (changes) {
          if (changes.any((event) => relevant.contains(event.table))) {
            if (changes.any(
              (event) =>
                  event.table != _pagesTable && relevant.contains(event.table),
            )) {
              catalogVersion++;
            }
            unawaited(refresh());
          }
        },
        onError: events.addError,
        onDone: () {
          cancelled = true;
          events.close();
        },
      );
      events.onCancel = () {
        cancelled = true;
        return subscription.cancel();
      };
      unawaited(refresh());
    });
  }
}

class _OcrWriteCancelled implements Exception {
  const _OcrWriteCancelled();
}
