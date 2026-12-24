part of 'page_ocr_store.dart';

mixin _PageOcrExchangeStore on PublicChapterCatalog implements PageOcrExchange {
  Future<bool> beginChapter(OcrChapter chapter, int count);
  void _changed();

  // Resolve through the hash index, then require agreement among every file
  // reference and recheck public visibility, missing sources and local counts.
  static const _editions =
      '''
FROM file_references r CROSS JOIN (${PublicChapterCatalog.sql}) x
 ON x.id=r.chapter_id AND x.path=r.path AND x.revision=r.file_hash
LEFT JOIN page_ocr_chapters m ON m.chapter_id=x.id AND m.revision=x.revision''';
  static const _sourceVersion =
      r"COALESCE(json_extract(document,'$.sourceAlgorithm'),NULLIF(json_extract(document,'$.algorithm'),0),1)";

  @override
  Future<List<PageOcrEdition>> listOcrEditions({
    String? afterRevision,
    int limit = 64,
  }) async {
    final strong = PublicChapterCatalog.strongRevision.replaceAll(
      'revision',
      'r.file_hash',
    );
    final rows = await db
        .customSelect(
          '''SELECT r.file_hash,COALESCE(MAX(m.page_count),0) AS page_count,
                COUNT(m.chapter_id)-COUNT(d.digest) AS stale,
                CASE WHEN COUNT(x.id)=COUNT(m.chapter_id) AND MIN(d.digest)=MAX(d.digest)
                     THEN MIN(d.digest) END AS digest
         $_editions LEFT JOIN page_ocr_sync_digests d ON d.chapter_id=m.chapter_id
         WHERE r.file_hash>? AND $strong GROUP BY r.file_hash
         HAVING (MAX(m.page_count) IS NULL OR MIN(m.page_count)=MAX(m.page_count))
           AND COALESCE(MAX(m.page_count),0)<=${PageOcrEdition.maxPageCount}
         ORDER BY r.file_hash LIMIT ?''',
          variables: [
            Variable.withString(afterRevision ?? ''),
            Variable.withInt(
              limit.clamp(1, PageOcrEdition.maxEditionsPerRequest),
            ),
          ],
        )
        .get();
    final editions = <PageOcrEdition>[];
    for (final row in rows) {
      final revision = row.read<String>('file_hash');
      final count = row.read<int>('page_count');
      final digest = count > 0 && row.read<int>('stale') != 0
          ? await _refreshEditionDigest(revision, count)
          : row.readNullable<String>('digest');
      editions.add(
        PageOcrEdition(revision: revision, pageCount: count, digest: digest),
      );
    }
    return editions;
  }

  Future<String?> _refreshEditionDigest(
    String revision,
    int count,
  ) => db.transaction(() async {
    final rows = await db
        .customSelect(
          '''SELECT DISTINCT x.id,x.comic_id,x.path,m.page_count,d.digest $_editions
          LEFT JOIN page_ocr_sync_digests d ON d.chapter_id=m.chapter_id
          WHERE r.file_hash=?''',
          variables: [Variable.withString(revision)],
        )
        .get();
    final digests = <String>{};
    var unmeasured = false;
    for (final row in rows) {
      final pages = row.readNullable<int>('page_count');
      if (pages == null) {
        unmeasured = true;
        continue;
      }
      if (pages != count) return null;
      final id = row.read<int>('id');
      final cached = row.readNullable<String>('digest');
      if (cached != null) {
        digests.add(cached);
        continue;
      }
      final chapter = (
        id: id,
        comicId: row.read<int>('comic_id'),
        path: row.read<String>('path'),
        revision: revision,
      );
      // Independent of device IDs, filenames, cache format and SQL IDs.
      // Bind every physical ordinal, including blank recognized pages.
      final result = _OcrDigestSink();
      final hash = sha256.startChunkedConversion(result);
      var after = -1;
      const batch = 128;
      while (true) {
        final pages = await _chapterRows(
          chapter,
          afterPage: after,
          limit: batch,
        );
        for (final entry in pages.entries) {
          final stamp = entry.value.record.stamp(entry.key);
          hash.add(
            ascii.encode(
              '${stamp.page}:${stamp.algorithm}:${stamp.refreshedAt}:${stamp.digest}\n',
            ),
          );
          after = entry.key;
        }
        if (pages.length < batch) break;
      }
      hash.close();
      final digest = result.digest.toString();
      await db.customStatement(
        'INSERT INTO page_ocr_sync_digests(chapter_id,digest) VALUES(?,?) ON CONFLICT(chapter_id) DO NOTHING',
        [id, digest],
      );
      digests.add(digest);
    }
    // If public duplicate copies disagree, compare their best individual
    // pages rather than advertising a digest for only one of the copies.
    return !unmeasured && digests.length == 1 ? digests.single : null;
  });

  Future<List<OcrChapter>> _ocrTargets(PageOcrEdition edition) async {
    if (!edition.supported || edition.pageCount == 0) return [];
    final rows = await db
        .customSelect(
          '''SELECT DISTINCT x.id,x.comic_id,x.path,m.page_count $_editions WHERE r.file_hash=?''',
          variables: [Variable.withString(edition.revision)],
        )
        .get();
    if (rows.any(
      (r) =>
          r.readNullable<int>('page_count') != null &&
          r.read<int>('page_count') != edition.pageCount,
    )) {
      return [];
    }
    return [
      for (final r in rows)
        (
          id: r.read<int>('id'),
          comicId: r.read<int>('comic_id'),
          path: r.read<String>('path'),
          revision: edition.revision,
        ),
    ];
  }

  static void _checkPageNumbers(PageOcrEdition edition, Iterable<int> pages) {
    if (pages.length > PageOcrEdition.maxPagesPerRequest ||
        pages.toSet().length != pages.length ||
        pages.any((p) => p < 0 || p >= edition.pageCount)) {
      throw const FormatException('台词页码或批次大小无效');
    }
  }

  Future<Map<int, ({int checkpoint, PageOcrRecord record})>> _chapterRows(
    OcrChapter chapter, {
    List<int>? pages,
    int afterPage = -1,
    int limit = PageOcrEdition.maxPagesPerRequest,
    bool exportable = true,
  }) async {
    if (pages != null && pages.isEmpty) return {};
    // Apply the bounds before LIMIT so a skipped local oversize page cannot
    // terminate the cursor early and hide later, transferable pages.
    final pageFilter = pages == null
        ? 'p.page>?'
        : "p.page IN (${List.filled(pages.length, '?').join(',')})";
    final rows = await db
        .customSelect(
          '''SELECT p.page, $pageOcrDocumentAlgorithm AS checkpoint,
         $_sourceVersion AS model, json_extract(document,'\$.text') AS text,
         COALESCE(json_extract(document,'\$.refreshedAt'),0) AS refreshed
         FROM page_ocr_pages p JOIN page_ocr_chapters m USING(chapter_id)
         WHERE p.chapter_id=? AND m.revision=? AND $pageFilter
         ${exportable ? 'AND LENGTH(CAST(text AS BLOB))<=${PageOcrEdition.maxTextBytes} AND model BETWEEN 1 AND ${PageOcrEdition.currentAlgorithm}' : ''}
         ORDER BY p.page LIMIT ?''',
          variables: [
            Variable.withInt(chapter.id),
            Variable.withString(chapter.revision),
            if (pages == null)
              Variable.withInt(afterPage)
            else
              for (final p in pages) Variable.withInt(p),
            Variable.withInt(limit),
          ],
        )
        .get();
    return {
      for (final row in rows)
        row.read<int>('page'): (
          checkpoint: row.read<int>('checkpoint'),
          record: PageOcrRecord(
            algorithm: row.read('model'),
            text: row.read('text'),
            refreshedAt: row.read('refreshed'),
          ),
        ),
    };
  }

  /// Identical archives may exist in multiple public sources. For each physical
  /// page advertise and export the same deterministic winner across all copies.
  Future<Map<int, PageOcrRecord>?> _ocrRecords(
    PageOcrEdition edition, {
    List<int>? pages,
    int afterPage = -1,
    int limit = PageOcrEdition.maxPagesPerRequest,
  }) => db.transaction(() async {
    final chapters = await _ocrTargets(edition);
    if (chapters.isEmpty) return null;
    final best = <int, PageOcrRecord>{};
    for (final chapter in chapters) {
      final rows = await _chapterRows(
        chapter,
        pages: pages,
        afterPage: afterPage,
        limit: limit,
      );
      for (final entry in rows.entries) {
        final previous = best[entry.key];
        final record = entry.value.record;
        if (previous == null ||
            record.stamp(entry.key).compareQuality(previous.stamp(entry.key)) >
                0) {
          best[entry.key] = record;
        }
      }
    }
    if (pages == null && chapters.length > 1 && best.isNotEmpty) {
      // The peer may already have the union of these copies. In that case it
      // sends no documents. Fill the local gaps during this matched edition's
      // paginated comparison so every public copy is searchable in its book.
      final physical = best.keys.toList()..sort();
      await importOcrPages(edition, {
        for (final page in physical.take(limit)) page: best[page]!,
      });
    }
    return best;
  });

  @override
  Future<List<PageOcrStamp>> listOcrStamps(
    PageOcrEdition edition, {
    required int afterPage,
    int limit = 32,
  }) async {
    final n = limit.clamp(1, PageOcrEdition.maxPagesPerRequest);
    final records = await _ocrRecords(edition, afterPage: afterPage, limit: n);
    if (records == null) return [];
    final pages = records.keys.toList()..sort();
    return [for (final p in pages.take(n)) records[p]!.stamp(p)];
  }

  @override
  Future<Map<int, PageOcrRecord>?> exportOcrPages(
    PageOcrEdition edition,
    List<int> pages,
  ) async {
    _checkPageNumbers(edition, pages);
    return _ocrRecords(edition, pages: pages);
  }

  @override
  Future<int> importOcrPages(
    PageOcrEdition edition,
    Map<int, PageOcrRecord> pages, {
    bool Function()? canApply,
  }) async {
    if (!edition.supported || edition.pageCount == 0 || pages.isEmpty) return 0;
    _checkPageNumbers(edition, pages.keys);
    for (final record in pages.values) {
      if (record.algorithm < 1 ||
          record.algorithm > PageOcrEdition.currentAlgorithm ||
          record.refreshedAt < 0 ||
          record.refreshedAt > PageOcrEdition.maxRefreshedAt ||
          record.text.length > PageOcrEdition.maxTextBytes ||
          utf8.encode(record.text).length > PageOcrEdition.maxTextBytes) {
        throw const FormatException('台词原文长度或识别版本无效');
      }
    }
    try {
      return await db.transaction(() async {
        final applied = <int>{};
        final keys = pages.keys.toList();
        for (final chapter in await _ocrTargets(edition)) {
          final locals = await _chapterRows(
            chapter,
            pages: keys,
            exportable: false,
          );
          var ready = false;
          for (final entry in pages.entries) {
            if (canApply?.call() == false) throw const _OcrWriteCancelled();
            final page = entry.key;
            final record = entry.value;
            final local = locals[page];
            if (local != null &&
                record.stamp(page).compareQuality(local.record.stamp(page)) <=
                    0) {
              continue;
            }
            if (!ready) {
              ready = await beginChapter(chapter, edition.pageCount);
              if (!ready) break;
            }
            // Respect an explicit full reread. Imported text becomes searchable
            // immediately while the marked physical page remains locally queued.
            final checkpoint = local?.checkpoint == 0
                ? 0
                : math.max(local?.checkpoint ?? 0, record.algorithm);
            await insertPageOcrDocument(
              db,
              chapter.id,
              page,
              record.text,
              algorithm: checkpoint,
              sourceAlgorithm: record.algorithm,
              refreshedAt: record.refreshedAt,
              replace: true,
            );
            applied.add(page);
          }
        }
        if (canApply?.call() == false) throw const _OcrWriteCancelled();
        if (applied.isNotEmpty) _changed();
        return applied.length;
      });
    } on _OcrWriteCancelled {
      return 0;
    }
  }
}

class _OcrDigestSink implements Sink<Digest> {
  late Digest digest;

  @override
  void add(Digest data) => digest = data;

  @override
  void close() {}
}
