import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/online_source.dart';
import 'local/keys/online_keys.dart';
import 'online_library.dart';

typedef OnlineFollow = ({
  OnlineBook book,
  Set<String> known,
  Set<String> updates,
  DateTime checked,
});

/// A saved book only needs a local label and the versioned source ID.
/// In particular, opening the shelf should never fetch remote covers.
Map<String, Object> bookLabel(OnlineBook book) => {
  'site': book.site.key,
  'siteName': book.site.name,
  'id': book.id,
  'title': book.title,
  'subtitle': book.subtitle,
};

OnlineBook savedBook(Map<String, dynamic> json) => (
  site: OnlineSite.fromKey(
    json['site'] as String,
    name: json['siteName'] as String?,
  ),
  id: json['id'] as String,
  title: json['title'] as String,
  subtitle: json['subtitle'] as String,
  cover: null,
);

class OnlineShelf {
  OnlineShelf(this.db);
  final OnlineDatabase db;

  Future<bool> autoCheckEnabled() async =>
      await db.appSettingDao.get(OnlineKeys.autoCheck) == '1';

  Future<void> setAutoCheck(bool enabled) =>
      db.appSettingDao.set(OnlineKeys.autoCheck, enabled ? '1' : '0');

  String _key(OnlineBook book) => OnlineKeys.following + onlineBookPath(book);

  OnlineFollow _decode(String value) {
    final json = jsonDecode(value) as Map<String, dynamic>;
    return (
      book: savedBook(json),
      known: (json['known'] as List).cast<String>().toSet(),
      updates: (json['updates'] as List).cast<String>().toSet(),
      checked: DateTime.fromMillisecondsSinceEpoch(json['checked'] as int),
    );
  }

  Future<void> _write(OnlineFollow item) => db.appSettingDao.set(
    _key(item.book),
    jsonEncode({
      ...bookLabel(item.book),
      'known': item.known.toList(),
      'updates': item.updates.toList(),
      'checked': item.checked.millisecondsSinceEpoch,
    }),
  );

  Future<List<OnlineFollow>> list() async {
    final rows =
        await (db.select(db.appSettings)..where(
              (s) => s.key.isBetweenValues(
                OnlineKeys.following,
                '${OnlineKeys.following}\u007f',
              ),
            ))
            .get();
    return rows.map((r) => _decode(r.value)).toList()..sort((a, b) {
      if (a.updates.isEmpty != b.updates.isEmpty) {
        return a.updates.isEmpty ? 1 : -1;
      }
      return a.book.title.compareTo(b.book.title);
    });
  }

  Future<void> follow(OnlineBook book, List<OnlineChapter> chapters) =>
      db.transaction(() async {
        if (await db.appSettingDao.get(_key(book)) != null) return;
        await _write((
          book: book,
          known: chapters.map((c) => c.id).toSet(),
          updates: <String>{},
          checked: DateTime.now(),
        ));
      });

  Future<void> unfollow(OnlineBook book) async {
    await db.appSettingDao.remove(_key(book));
  }

  /// Compare IDs, not counts or sort positions. Only successful checks change
  /// the baseline. A late response cannot refollow a removed book.
  Future<int> check(OnlineFollow previous, List<OnlineChapter> chapters) =>
      db.transaction(() async {
        final raw = await db.appSettingDao.get(_key(previous.book));
        if (raw == null) return 0;
        final current = _decode(raw);
        if (current.checked != previous.checked) return 0;
        final ids = chapters.map((c) => c.id).toSet();
        final added = ids.difference(current.known);
        await _write((
          book: current.book,
          known: current.known.union(ids),
          updates: current.updates.intersection(ids).union(added),
          checked: DateTime.now(),
        ));
        return added.length;
      });

  Future<void> markSeen(OnlineBook book, List<OnlineChapter> chapters) =>
      db.transaction(() async {
        final raw = await db.appSettingDao.get(_key(book));
        if (raw == null) return;
        final current = _decode(raw);
        final ids = chapters.map((c) => c.id).toSet();
        final known = current.known.union(ids);
        final updates = current.updates.difference(ids);
        if (updates.length == current.updates.length &&
            known.length == current.known.length) {
          return;
        }
        await _write((
          book: current.book,
          known: known,
          updates: updates,
          checked: DateTime.now(),
        ));
      });
}
