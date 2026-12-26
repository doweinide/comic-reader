import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../../../core/database/app_database.dart';
import '../../../core/error/exceptions.dart';
import '../../library/data/datasources/library_local_data_source.dart';
import '../../library/domain/entities/chapter.dart';
import '../domain/online_source.dart';
import 'local/keys/online_keys.dart';
import 'mangadex_source.dart';

/// Shares Drift migrations with the existing schema, with a distinct file
/// and connection. Never let a local repository use this executor.
class OnlineDatabase extends AppDatabase {
  OnlineDatabase(Directory base)
    : super(
        NativeDatabase.createInBackground(
          File('${base.path}/.comic-online.sqlite'),
        ),
      );
  OnlineDatabase.inMemory() : super(NativeDatabase.memory());
}

typedef OnlinePosition = ({int comicId, String chapterPath, int page});
typedef OnlineHistory = ({
  OnlineBook book,
  int comicId,
  String chapter,
  int page,
});

/// Only used with the online database. Neither a filesystem root nor a sync
/// event sink is registered. Keep disappeared editions so their annotations
/// can be recovered if the provider lists them again.
class OnlineLibrary extends LibraryLocalDataSource {
  OnlineLibrary(this.database) : super(database);
  final OnlineDatabase database;
  static const _unlisted = '~';

  @override
  List<Chapter> mapChapters(List<ChapterRow> rows) =>
      super.mapChapters(rows.where((row) => row.sortKey != _unlisted).toList());

  static String pageSignature(List<String> keys) =>
      sha256.convert(utf8.encode(jsonEncode(keys))).toString();

  /// A site may replace or reorder images without changing its chapter ID.
  /// Refuse to bind saved page coordinates to the new edition in that case.
  Future<void> verifyPages(
    String path,
    List<String> keys, {
    bool remember = true,
  }) async {
    final signature = pageSignature(keys);
    final key = OnlineKeys.manifest(path);
    await database.transaction(() async {
      final saved = await database.appSettingDao.get(key);
      if (saved == null) {
        if (remember) await database.appSettingDao.set(key, signature);
      } else if (saved != signature) {
        throw const ParseException(message: '来源更换了章节图片，已保留原记录。请返回目录选择其他版本。');
      }
    });
  }

  Stream<List<OnlineHistory>> history() {
    final db = database;
    final c = db.comics, p = db.readingProgresses, h = db.chapters;
    final query =
        db.select(c).join([
            innerJoin(p, p.comicId.equalsExp(c.id)),
            innerJoin(h, h.id.equalsExp(p.chapterId)),
          ])
          ..where(c.sourcePath.like('online://bt/%').not())
          ..orderBy([OrderingTerm.desc(p.updatedAt)])
          ..limit(100);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          (
            book: _book(row.readTable(c)),
            comicId: row.readTable(c).id,
            chapter: row.readTable(h).title,
            page: row.readTable(p).page,
          ),
      ],
    );
  }

  static OnlineBook _book(ComicRow row) {
    final uri = Uri.parse(row.sourcePath);
    final site = OnlineSite.fromKey(uri.host);
    final id = uri.pathSegments.single;
    return (
      site: site,
      id: id,
      title: row.title,
      subtitle: site == OnlineSite.mangaDex
          ? MangaDexSource.languageLabel(id)
          : '',
      cover: null,
    );
  }

  Future<ComicRow?> _lookup(String path) => (database.select(
    database.comics,
  )..where((c) => c.sourcePath.equals(path))).getSingleOrNull();

  Future<OnlinePosition?> position(OnlineBook book) async {
    final row = await _lookup(onlineBookPath(book));
    if (row == null) return null;
    final p = await database.readingProgressDao.getByComic(row.id);
    if (p == null || p.chapterId == null) return null;
    final chapter =
        await (database.select(database.chapters)..where(
              (c) => c.comicId.equals(row.id) & c.id.equals(p.chapterId!),
            ))
            .getSingleOrNull();
    if (chapter == null) return null;
    return (comicId: row.id, chapterPath: chapter.path, page: p.page);
  }

  /// A confirmed bookmark copy can precede the first read. Leave the current
  /// catalog and position untouched until the reader opens this edition.
  Future<ChapterRow?> bookmarkChapter(
    OnlineBook book,
    OnlineChapter chapter, {
    bool create = false,
  }) async {
    final db = database;
    final path = onlineBookPath(book);
    final comic = await _lookup(path);
    if (comic == null && !create) return null;
    final id =
        comic?.id ??
        await db
            .into(db.comics)
            .insert(
              ComicsCompanion.insert(
                title: book.title,
                sortKey: book.title,
                sourcePath: path,
              ),
            );
    final key = onlineChapterPath(book, chapter);
    final query = db.select(db.chapters)
      ..where((c) => c.comicId.equals(id) & c.path.equals(key));
    final row = await query.getSingleOrNull();
    if (row != null || !create) return row;
    return db
        .into(db.chapters)
        .insertReturning(
          ChaptersCompanion.insert(
            comicId: id,
            path: key,
            title: chapter.title,
            sortKey: _unlisted,
            pageCount: Value(chapter.pages),
          ),
        );
  }

  /// Never replace chapter rows just because a feed was reordered or a new
  /// chapter was inserted before them.
  Future<({int comicId, int chapterId})> open(
    OnlineBook book,
    List<OnlineChapter> chapters,
    OnlineChapter selected,
  ) => database.transaction(() async {
    final db = database;
    final path = onlineBookPath(book);
    final previous = await _lookup(path);
    final comicId = await db
        .into(db.comics)
        .insertOnConflictUpdate(
          ComicsCompanion.insert(
            id: previous == null ? const Value.absent() : Value(previous.id),
            title: book.title,
            sortKey: book.title,
            sourcePath: path,
          ),
        );
    final id = previous?.id ?? comicId;
    final old = {
      for (final row in await db.chapterDao.getByComic(id)) row.path: row,
    };
    final seen = <String>{};
    final changes = <ChaptersCompanion>[];
    for (final (i, chapter) in chapters.indexed) {
      final key = onlineChapterPath(book, chapter);
      if (chapter.id.isEmpty || !seen.add(key)) {
        throw const FormatException('目录中存在无效章节');
      }
      final row = old.remove(key);
      final order = i.toString().padLeft(8, '0');
      final count = chapter.pages == 0 ? row?.pageCount ?? 0 : chapter.pages;
      if (row != null &&
          row.sortKey == order &&
          row.title == chapter.title &&
          row.pageCount == count) {
        continue;
      }
      changes.add(
        ChaptersCompanion.insert(
          id: row == null ? const Value.absent() : Value(row.id),
          comicId: id,
          path: key,
          title: chapter.title,
          sortKey: order,
          pageCount: Value(count),
        ),
      );
    }
    final target = onlineChapterPath(book, selected);
    if (!seen.contains(target)) throw const FormatException('章节已不可用');
    await db.chapterDao.upsertAll(changes);
    final unavailable = old.values
        .where((c) => c.sortKey != _unlisted)
        .map((c) => c.id);
    if (unavailable.isNotEmpty) {
      await (db.update(db.chapters)..where((c) => c.id.isIn(unavailable)))
          .write(const ChaptersCompanion(sortKey: Value(_unlisted)));
    }
    final chapter = await (db.select(
      db.chapters,
    )..where((c) => c.comicId.equals(id) & c.path.equals(target))).getSingle();
    return (comicId: id, chapterId: chapter.id);
  });
}
