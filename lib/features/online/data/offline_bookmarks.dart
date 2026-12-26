import 'dart:convert';

import '../../../core/error/exceptions.dart';
import '../../library/data/local/bookmark_local_store.dart';
import '../../library/domain/entities/bookmark.dart';
import '../../library/domain/entities/bookmark_codec.dart';
import '../domain/online_source.dart';
import 'offline_chapters.dart';

class BookmarkMatch {
  BookmarkMatch._(this.source, this.target, this._signature, this._marks);

  final OfflineChapter source, target;
  final String _signature;
  final List<Bookmark> _marks;

  int get count => _marks.length;
}

/// Explicit, local-only copy between equal editions. A preview never opens a
/// book, changes the active catalog, or requests pages from a network source.
class OfflineBookmarks {
  OfflineBookmarks(this._store)
    : _marks = BookmarkLocalStore(_store.library.database);

  final OfflineChapters _store;
  final BookmarkLocalStore _marks;
  static const _changed = CacheException(message: '离线副本或书签已变化，请重新匹配');

  Future<List<BookmarkMatch>> find(OfflineChapter target) async {
    final signature = await _store.contentSignature(target);
    final matches = <BookmarkMatch>[];
    for (final item in (await _store.list()).values) {
      if (item.book.site == target.book.site ||
          item.size != target.size ||
          item.chapter.pages != target.chapter.pages) {
        continue;
      }
      final row = await _store.library.bookmarkChapter(item.book, item.chapter);
      if (row == null) continue;
      final pages = await _marks.getUnifiedLocations(row.comicId);
      final locations = pages.where((p) => p.$1 == row.id);
      if (locations.isEmpty) continue;
      try {
        if (await _store.contentSignature(item) != signature) continue;
      } on CacheException {
        continue;
      } on ParseException {
        continue;
      }
      final entries = <Bookmark>[];
      for (final (_, page) in locations) {
        entries.addAll(await _marks.getAllAt(row.comicId, row.id, page));
      }
      if (entries.isNotEmpty) {
        matches.add(BookmarkMatch._(item, target, signature, entries));
      }
    }
    return matches;
  }

  Future<int> copy(BookmarkMatch match) async {
    final pages = <int>{};
    for (final mark in match._marks) {
      pages.add(mark.page);
      final crop = mark.coverCrop;
      if (crop == null) continue;
      if (!crop.fitsChapter(match.target.chapter.pages)) throw _changed;
      for (var i = 0; i < crop.pageCount; i++) {
        pages.add(crop.pageAt(i, mark.page));
      }
    }
    // Re-read the actual pages covered by annotations, including both ends of
    // multi-page selections. Do not keep the database locked while reading.
    for (final item in [match.source, match.target]) {
      final index = await _store.open(
        onlineChapterPath(item.book, item.chapter),
      );
      if (index == null) throw _changed;
      for (final page in pages) {
        if (page < 0 || page >= index.keys.length) throw _changed;
        await index.read(page);
      }
    }
    final library = _store.library;
    return library.database.transaction(() async {
      for (final item in [match.source, match.target]) {
        if (await _store.contentSignature(item) != match._signature) {
          throw _changed;
        }
      }
      final target = (await library.bookmarkChapter(
        match.target.book,
        match.target.chapter,
        create: true,
      ))!;
      var copied = 0;
      for (final mark in match._marks) {
        final existing = await _marks.getAt(
          target.comicId,
          target.id,
          mark.page,
          entryId: mark.entryId,
        );
        if (existing != null) continue;
        final original = await _marks.getAt(
          mark.comicId,
          mark.chapterId,
          mark.page,
          entryId: mark.entryId,
        );
        final value = BookmarkCodec.toJson(mark);
        if (original == null ||
            jsonEncode(BookmarkCodec.toJson(original)) != jsonEncode(value)) {
          throw _changed;
        }
        await _marks.upsertFromPortable(
          value,
          comicId: target.comicId,
          chapterId: target.id,
          page: mark.page,
        );
        copied++;
      }
      return copied;
    });
  }
}
