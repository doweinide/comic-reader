import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/entities/bookmark_codec.dart';
import 'chapter_row_mapping.dart';
import 'keys/library_storage_keys.dart';

typedef _UnifiedRow = ({
  String key,
  String? value,
  int chapterId,
  int? page,
  DateTime? createdAt,
});

typedef _OverviewRow = ({
  _UnifiedRow annotation,
  ChapterRow chapter,
  String comicTitle,
  String? sourceRevision,
});

/// 旧页标记保留原键，新书签在同一键前缀下按条目独立保存。
class BookmarkLocalStore {
  BookmarkLocalStore(this.db);
  final AppDatabase db;
  static const prefix = LibraryStorageKeys.bookmarkPrefix;
  static String key(int comicId, int chapterId, int page, {String? entryId}) =>
      LibraryStorageKeys.bookmark(comicId, chapterId, page, entryId: entryId);

  Future<List<Bookmark>> getByComic(int comicId) async => _decodeUnified(
    comicId,
    _rows(await _unifiedQuery(comicId, includeFavorites: false).get()),
  );

  Future<List<BookmarkIdentity>> getStoredIdentities() async {
    final rows = await db
        .customSelect(
          'SELECT key FROM app_settings WHERE key >= ? AND key < ?',
          variables: [
            const Variable<String>(prefix),
            Variable<String>('${prefix.substring(0, prefix.length - 1)}`'),
          ],
          readsFrom: {db.appSettings},
        )
        .get();
    return [
      for (final row in rows)
        if (LibraryStorageKeys.parseBookmark(row.read<String>('key'))
            case final location?)
          (
            location.comicId,
            location.chapterId,
            location.page,
            location.entryId,
          ),
    ];
  }

  Stream<List<Bookmark>> watchByComic(int comicId) => db
      .customSelect(
        'SELECT 1',
        readsFrom: {db.appSettings, db.chapters, db.comics},
      )
      .watch()
      .asyncMap((_) => getByComic(comicId));

  /// Legacy favorites and legacy annotations share the page-level slot.
  Future<List<Bookmark>> getUnifiedByComic(int comicId) async =>
      _decodeUnified(comicId, _rows(await _unifiedQuery(comicId).get()));

  Future<Bookmark?> getAt(
    int comicId,
    int chapterId,
    int page, {
    String? entryId,
    bool includeLegacyFavorites = true,
  }) async {
    final query = _unifiedQuery(
      comicId,
      location: (chapterId: chapterId, page: page),
      exactKey: key(comicId, chapterId, page, entryId: entryId),
      includeFavorites: entryId == null && includeLegacyFavorites,
    );
    return _decodeUnified(comicId, _rows(await query.get())).firstOrNull;
  }

  Future<List<Bookmark>> getAllAt(int comicId, int chapterId, int page) async =>
      _decodeUnified(
        comicId,
        _rows(
          await _unifiedQuery(
            comicId,
            location: (chapterId: chapterId, page: page),
          ).get(),
        ),
      );

  Stream<List<Bookmark>> watchUnifiedByComic(int comicId) =>
      _unifiedQuery(comicId)
          .watch()
          .map(_rows)
          .distinct(_sameRows)
          .map((rows) => _decodeUnified(comicId, rows));

  /// Count distinct saved entries without fetching note text or snapshot bytes.
  Stream<int> watchCountByComic(int comicId) =>
      _unifiedQuery(comicId, values: false).watch().map((rows) {
        final entries = <(int, int, String?)>{};
        for (final row in rows.map(_row)) {
          final slot = _slot(comicId, row);
          if (slot != null) {
            entries.add((row.chapterId, slot.page, slot.entryId));
          }
        }
        return entries.length;
      }).distinct();

  /// The global entry point only sees public books, including legacy marks.
  Stream<List<BookmarkOverviewEntry>> watchPublicOverview() => db
      .customSelect(
        '''
WITH bookmark_keys AS (
  SELECT key, value, CAST(substr(key, ?) AS INTEGER) AS comic_id
  FROM app_settings WHERE key >= ? AND key < ?
), annotations AS (
  SELECT key, value, comic_id,
         CAST(substr(key, length(? || comic_id || '_') + 1) AS INTEGER)
           AS chapter_id,
         NULL AS page, NULL AS bookmark_created_at
  FROM bookmark_keys
  UNION ALL
  SELECT '', NULL, comic_id, chapter_id, page, created_at
  FROM comic_favorite_pages
)
SELECT a.key, a.value, a.chapter_id, a.page, a.bookmark_created_at,
       chapter.*, comic.title AS comic_title,
       CASE WHEN NOT EXISTS (
         SELECT 1 FROM app_settings missing
         WHERE missing.key IN (? || comic.id, ? || chapter.id)
       ) THEN (SELECT CASE WHEN COUNT(*) = COUNT(r.file_hash)
                      AND MIN(r.file_hash) = MAX(r.file_hash) THEN MIN(r.file_hash) END
          FROM file_references r WHERE r.chapter_id = chapter.id
            AND r.path = chapter.path) END AS source_revision
FROM annotations a
CROSS JOIN chapters chapter ON chapter.id = a.chapter_id
  AND chapter.comic_id = a.comic_id
CROSS JOIN comics comic ON comic.id = a.comic_id
WHERE comic.is_private = 0 AND (
  a.page IS NOT NULL OR
  substr(a.key, 1, length(? || a.comic_id || '_' || a.chapter_id || '_'))
    = ? || a.comic_id || '_' || a.chapter_id || '_'
)
ORDER BY a.chapter_id, a.key, a.page
''',
        variables: [
          Variable<int>(prefix.length + 1),
          const Variable<String>(prefix),
          Variable<String>('${prefix.substring(0, prefix.length - 1)}`'),
          const Variable<String>(prefix),
          const Variable<String>(LibraryStorageKeys.missingComicSourcePrefix),
          const Variable<String>(LibraryStorageKeys.missingChapterSourcePrefix),
          const Variable<String>(prefix),
          const Variable<String>(prefix),
        ],
        readsFrom: {
          db.appSettings,
          db.chapters,
          db.comics,
          db.comicFavoritePages,
          db.fileReferences,
        },
      )
      .watch()
      .map(
        (rows) => <_OverviewRow>[
          for (final row in rows)
            (
              annotation: _row(row),
              chapter: db.chapters.map(row.data),
              comicTitle: row.read<String>('comic_title'),
              sourceRevision: row.readNullable<String>('source_revision'),
            ),
        ],
      )
      .distinct(_sameRows)
      .asyncMap(_decodeOverviewBatch);

  Future<Set<(int, int)>> getUnifiedLocations(int comicId) async => _locations(
    comicId,
    _rows(await _unifiedQuery(comicId, values: false).get()),
  );

  /// Reading only needs locations, not every saved PNG or note. Neither this
  /// query nor the full list listens to comics.lastReadAt progress updates.
  Stream<Set<(int, int)>> watchUnifiedLocations(int comicId) =>
      _unifiedQuery(comicId, values: false)
          .watch()
          .map(_rows)
          .distinct(_sameRows)
          .map((rows) => _locations(comicId, rows))
          .distinct((a, b) => a.length == b.length && a.containsAll(b));

  Selectable<QueryRow> _unifiedQuery(
    int comicId, {
    bool values = true,
    bool includeFavorites = true,
    ({int chapterId, int page})? location,
    String? exactKey,
  }) {
    final start = '$prefix${comicId}_';
    final pageKey = location == null
        ? null
        : key(comicId, location.chapterId, location.page);
    // Range-seek the settings primary key for this comic, then look up each
    // chapter by its ID. CROSS JOIN fixes that order so a large chapter catalog
    // cannot scan every setting once per chapter. The exact prefix comparison
    // still rejects malformed/ambiguous keys after the numeric cast.
    return db.customSelect(
      '''
SELECT s.key, ${values ? 's.value' : 'NULL'} AS value,
       c.id AS chapter_id, NULL AS page, NULL AS bookmark_created_at
FROM app_settings s CROSS JOIN chapters c
  ON c.id = CAST(substr(s.key, ? + 1) AS INTEGER)
WHERE ${exactKey != null
          ? 's.key=?'
          : pageKey != null
          ? '(s.key=? OR (s.key>=? AND s.key<?))'
          : '(s.key>=? AND s.key<?)'} AND c.comic_id = ?
  AND substr(s.key, 1, length(? || c.id || '_')) = ? || c.id || '_'
UNION ALL
SELECT '' AS key, NULL AS value, c.id AS chapter_id, f.page, f.created_at
FROM comic_favorite_pages f JOIN chapters c ON c.id = f.chapter_id
WHERE f.comic_id = ? AND c.comic_id = ?
  ${includeFavorites ? '' : 'AND 0'}
  ${location == null ? '' : 'AND f.chapter_id=? AND f.page=?'}
ORDER BY chapter_id, key, page
''',
      variables: [
        Variable<int>(start.length),
        if (exactKey != null)
          Variable<String>(exactKey)
        else if (pageKey != null) ...[
          Variable<String>(pageKey),
          Variable<String>('${pageKey}_'),
          Variable<String>('$pageKey`'),
        ] else ...[
          Variable<String>(start),
          Variable<String>('$prefix$comicId`'),
        ],
        Variable<int>(comicId),
        Variable<String>(start),
        Variable<String>(start),
        Variable<int>(comicId),
        Variable<int>(comicId),
        if (location != null) ...[
          Variable<int>(location.chapterId),
          Variable<int>(location.page),
        ],
      ],
      readsFrom: {db.appSettings, db.chapters, db.comicFavoritePages},
    );
  }

  static List<_UnifiedRow> _rows(List<QueryRow> rows) =>
      rows.map(_row).toList();

  static _UnifiedRow _row(QueryRow row) => (
    key: row.read<String>('key'),
    value: row.readNullable<String>('value'),
    chapterId: row.read<int>('chapter_id'),
    page: row.readNullable<int>('page'),
    createdAt: row.readNullable<DateTime>('bookmark_created_at'),
  );

  static bool _sameRows<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static ({int page, String? entryId})? _slot(int comicId, _UnifiedRow row) {
    if (row.page case final page?) {
      return page >= 0 ? (page: page, entryId: null) : null;
    }
    final parsed = LibraryStorageKeys.parseBookmark(row.key);
    if (parsed == null ||
        parsed.comicId != comicId ||
        parsed.chapterId != row.chapterId) {
      return null;
    }
    return (page: parsed.page, entryId: parsed.entryId);
  }

  static Set<(int, int)> _locations(int comicId, List<_UnifiedRow> rows) => {
    for (final row in rows)
      if (_slot(comicId, row)?.page case final page?) (row.chapterId, page),
  };

  List<Bookmark> _decodeUnified(int comicId, List<_UnifiedRow> rows) {
    final merged = <BookmarkIdentity, Bookmark>{};
    for (final row in rows) {
      final bookmark = _decodeRow(comicId, row);
      if (bookmark == null) continue;
      final location = bookmark.identity;
      if (row.page == null || !merged.containsKey(location)) {
        merged[location] = bookmark;
      }
    }
    return merged.values.toList()..sort(_newestFirst);
  }

  static FutureOr<List<BookmarkOverviewEntry>> _decodeOverviewBatch(
    List<_OverviewRow> rows,
  ) {
    // Small, text-only updates cost less to decode inline. Even a short list
    // can contain hundreds of kilobytes of base64-encoded cover snapshots.
    if (rows.length <= 128) {
      var characters = 0;
      for (final row in rows) {
        characters += row.annotation.value?.length ?? 0;
      }
      if (characters <= 64 * 1024) return _decodeOverview(rows);
    }
    return Isolate.run(
      () => _decodeOverview(rows),
      debugName: 'bookmark-overview',
    );
  }

  static List<BookmarkOverviewEntry> _decodeOverview(List<_OverviewRow> rows) {
    final merged = <BookmarkIdentity, BookmarkOverviewEntry>{};
    for (final row in rows) {
      final bookmark = _decodeRow(row.chapter.comicId, row.annotation);
      if (bookmark == null) continue;
      final location = bookmark.identity;
      if (row.annotation.page == null || !merged.containsKey(location)) {
        merged[location] = BookmarkOverviewEntry(
          bookmark: bookmark,
          comicTitle: row.comicTitle,
          chapter: row.chapter.toChapter(),
          sourceRevision: row.sourceRevision,
        );
      }
    }
    return BookmarkOverviewList.fromMerged(
      merged,
      (a, b) => _newestFirst(a.bookmark, b.bookmark),
    );
  }

  static int _newestFirst(Bookmark a, Bookmark b) =>
      (b.updatedAt ?? DateTime(1970)).compareTo(a.updatedAt ?? DateTime(1970));

  static Bookmark? _decodeRow(int comicId, _UnifiedRow row) {
    final slot = _slot(comicId, row);
    if (slot == null) return null;
    final page = slot.page;
    if (row.page != null) {
      return Bookmark(
        id: row.createdAt?.microsecondsSinceEpoch ?? 0,
        comicId: comicId,
        chapterId: row.chapterId,
        page: page,
        createdAt: row.createdAt,
        updatedAt: row.createdAt,
      );
    }
    try {
      final bookmark = BookmarkCodec.fromJson(
        jsonDecode(row.value!) as Map<String, dynamic>,
        comicId: comicId,
        chapterId: row.chapterId,
        page: page,
      );
      return bookmark.entryId == slot.entryId ? bookmark : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<void> validateLocation(
    int comicId,
    int chapterId,
    int page, {
    BookmarkCoverCrop? crop,
  }) async {
    final comic = await db.comicDao.getById(comicId);
    final chapters = await db.chapterDao.getByComic(comicId);
    final chapter = chapters.where((c) => c.id == chapterId).firstOrNull;
    if (comic == null ||
        chapter == null ||
        page < 0 ||
        (chapter.pageCount > 0 && page >= chapter.pageCount) ||
        crop?.fitsChapter(chapter.pageCount) == false) {
      throw const FormatException('书签位置不存在或已失效');
    }
  }

  Future<Bookmark> save(Bookmark bookmark) async {
    await validateLocation(
      bookmark.comicId,
      bookmark.chapterId,
      bookmark.page,
      crop: bookmark.coverCrop,
    );
    final normalized = BookmarkCodec.fromJson(
      BookmarkCodec.toJson(bookmark),
      comicId: bookmark.comicId,
      chapterId: bookmark.chapterId,
      page: bookmark.page,
    );
    await db.appSettingDao.set(
      key(
        bookmark.comicId,
        bookmark.chapterId,
        bookmark.page,
        entryId: bookmark.entryId,
      ),
      jsonEncode(BookmarkCodec.toJson(normalized)),
    );
    return normalized;
  }

  Future<void> remove(
    int comicId,
    int chapterId,
    int page, {
    String? entryId,
  }) =>
      db.appSettingDao.remove(key(comicId, chapterId, page, entryId: entryId));

  Future<void> removeComic(int comicId) =>
      (db.delete(db.appSettings)..where(
            (t) => FunctionCallExpression<String>('substr', [
              t.key,
              const Constant(1),
              Constant('$prefix${comicId}_'.length),
            ]).equals('$prefix${comicId}_'),
          ))
          .go();

  Future<Bookmark> upsertFromPortable(
    Map<String, dynamic> value, {
    required int comicId,
    required int chapterId,
    required int page,
  }) => save(
    BookmarkCodec.fromJson(
      value,
      comicId: comicId,
      chapterId: chapterId,
      page: page,
    ),
  );
}
