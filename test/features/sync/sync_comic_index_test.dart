import 'dart:io';

import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        QueryExecutor,
        QueryInterceptor,
        Value,
        driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/sync/data/local/sync_archive_identities.dart';
import 'package:flutter_starter/features/sync/data/local/sync_comic_index.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'metadata_sync_e2e_test.dart' show seedComic, seedChapter;

class _Reads extends QueryInterceptor {
  int largest = 0;
  int indexed = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await super.runSelect(executor, statement, args);
    if (rows.length > largest) largest = rows.length;
    if (statement.contains('k.sync_key IS NULL')) indexed += rows.length;
    return rows;
  }
}

void main() {
  test('查询归档身份及书目只在首次构建时加载全部路径，后续只更新改名、插入和删除的项', () async {
    final reads = _Reads();
    final db = AppDatabase.forTesting(
      NativeDatabase.memory().interceptWith(reads),
    );
    addTearDown(db.close);
    await db.customStatement('''
      WITH RECURSIVE seq(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM seq WHERE i<1000)
      INSERT INTO comics(id,title,sort_key,source_path)
      SELECT i,'Book '||i,'sort','/books/'||i||'.cbz' FROM seq''');
    final chapter = await seedChapter(db, 5, '01');
    await (db.update(db.chapters)..where((c) => c.id.equals(chapter))).write(
      const ChaptersCompanion(path: Value('/books/5.cbz')),
    );
    final digest = 'a' * 64;
    await db
        .into(db.fileReferences)
        .insert(
          FileReferencesCompanion.insert(
            chapterId: chapter,
            path: '/books/5.cbz',
            fileHash: Value('sha256-file:$digest'),
          ),
        );
    Future<int?> find(String key) => db.transaction(
      () async => (await SyncComicIndex.find(db, key, unique: true))?.id,
    );
    Future<int?> byDigest() async => (await SyncArchiveIdentities.load(
      db,
      digest: digest,
      originalKey: 'old.cbz',
    )).byDigest[digest]?.comicId;
    expect(await find('5.cbz'), 5);
    expect(reads.indexed, 1000);
    reads.largest = 0;
    final manifests = ManifestBuilder(db);
    for (var id = 10; id < 20; id++) {
      final key = '$id.cbz';
      expect(await find(key), id);
      expect((await manifests.libraryIndex(onlyKey: key)).entries.keys, [key]);
      expect((await manifests.findComicBySyncKey(key, forWrite: true))?.id, id);
      expect(await byDigest(), 5);
    }
    expect(reads.indexed, 1000);
    expect(reads.largest, lessThanOrEqualTo(2));
    final copy = await seedComic(
      db,
      'content://example/primary%3AComics%2F5.CBZ',
    );
    expect(await find('5.cbz'), isNull);
    await expectLater(
      manifests.findComicBySyncKey('5.cbz', forWrite: true),
      throwsA(isA<SyncHttpException>()),
    );
    expect(await byDigest(), isNull);
    await (db.update(db.comics)..where((t) => t.id.equals(copy))).write(
      const ComicsCompanion(isPrivate: Value(true)),
    );
    expect(
      await db.transaction(() => SyncComicIndex.hasPrivate(db, '5.cbz')),
      isTrue,
    );
    expect(
      await db.transaction(() => SyncComicIndex.find(db, '5.cbz')),
      isNull,
    );
    expect(await byDigest(), isNull);
    expect(
      (await manifests.libraryIndex(onlyKey: '5.cbz')).hidden,
      contains('5.cbz'),
    );
    expect(reads.indexed, 1001);
    await (db.update(db.comics)..where((t) => t.id.equals(copy))).write(
      const ComicsCompanion(sourcePath: Value('/book/6.cbz')),
    );
    expect(await byDigest(), 5);
    expect(await find('6.cbz'), isNull);
    expect(reads.indexed, 1002);
    await db.comicDao.remove(copy);
    expect(await find('6.cbz'), 6);
    await expectLater(
      db.transaction(() async {
        await db.comicDao.remove(6);
        expect(await SyncComicIndex.find(db, '6.cbz'), isNull);
        throw StateError('rollback');
      }),
      throwsStateError,
    );
    expect(await find('6.cbz'), 6);
  });

  test('同库另一连接改名后不沿用本连接旧索引', () async {
    final dir = await Directory.systemTemp.createTemp('sync-comic-index');
    final file = File('${dir.path}/test.sqlite');
    final old = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = AppDatabase.forTesting(NativeDatabase(file));
    final second = AppDatabase.forTesting(NativeDatabase(file));
    try {
      final id = await seedComic(db, '/books/old.cbz');
      Future<int?> find(String key) =>
          db.transaction(() async => (await SyncComicIndex.find(db, key))?.id);
      expect(await find('old.cbz'), id);
      await (second.update(second.comics)..where((t) => t.id.equals(id))).write(
        const ComicsCompanion(sourcePath: Value('/books/new.cbz')),
      );
      expect(await find('old.cbz'), isNull);
      expect(await find('new.cbz'), id);
    } finally {
      await second.close();
      await db.close();
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = old;
      await dir.delete(recursive: true);
    }
  });
}
