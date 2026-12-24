import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/services/alternate_comic_sources.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/sync/data/local/keys/sync_storage_keys.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/app/sync_library_duplicate_repair.dart';

class _NoFileReads implements FileSystemService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('unexpected file read: ${invocation.memberName}');
}

void main() {
  late AppDatabase db;
  late Directory temp;
  final bytes = [10, 21, 32];
  late String digest, named, imported;
  late (int, int) original, copy;
  final rebound = <String>[];

  Future<(int, int)> add(
    String path,
    String sortKey, {
    bool private = false,
    String? source,
  }) async {
    await File(path).create(recursive: true);
    await File(path).writeAsBytes(bytes);
    final id = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '同一本',
            sortKey: 'comic',
            sourcePath: source ?? path,
            isPrivate: Value(private),
          ),
        );
    final chapter = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: id,
            title: '同一本',
            path: path,
            sortKey: sortKey,
          ),
        );
    await db.fileReferenceDao.upsert(
      FileReferencesCompanion.insert(chapterId: chapter, path: path),
    );
    await ComicHashService(
      db,
    ).saveFingerprint(chapter, path, 'sha256-file:$digest');
    return (id, chapter);
  }

  Future<int> repair({int? registeredComicId}) => repairSyncLibrary(
    db: db,
    fs: const FileSystemServiceImpl(),
    incomingDirectory: '${temp.path}/sync_incoming',
    importsDirectory: '${temp.path}/imports',
    restoreAnnotations: (key) async => rebound.add(key),
    registeredComicId: registeredComicId,
  );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    temp = await Directory.systemTemp.createTemp('archive_duplicate_repair');
    digest = sha256.convert(bytes).toString();
    named = '${temp.path}/library/Comic.zip';
    imported = '${temp.path}/imports/$digest/$digest.cbz';
    rebound.clear();
    copy = await add(imported, '0');
    original = await add(named, 'comic.zip');
  });
  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  test('已导入和已扫描的同内容书合为一本，保留书签及删除记录', () async {
    final oldKey = '$digest.cbz';
    await db.appSettingDao.set(
      LibraryStorageKeys.bookmark(copy.$1, copy.$2, 3),
      '{"note":"导入前"}',
    );
    await db.appSettingDao.set(
      LibraryStorageKeys.bookmark(original.$1, original.$2, 9),
      '{"note":"扫描后"}',
    );
    await db
        .into(db.syncEvents)
        .insert(
          SyncEventsCompanion.insert(
            eventId: 'deleted',
            deviceId: 'A',
            entityType: 'bookmark',
            entityId: SyncKeys.pageAnnotationId(oldKey, '0', 15),
            operation: 'delete',
            timestamp: DateTime.utc(2026, 11, 1),
            payload: Value(
              jsonEncode({
                'comicSyncKey': oldKey,
                'chapterSortKey': '0',
                'page': 15,
              }),
            ),
          ),
        );

    final oldAddress = SyncKeys.pageAnnotationId(oldKey, '0', 15);
    await db.syncConflictDao.log(
      SyncConflictsCompanion.insert(
        entityType: 'bookmark',
        entityId: oldAddress,
        resolution: 'skipped',
      ),
    );
    await db.appSettingDao.set(SyncStorageKeys.eventPageGeneration, 'old');
    expect(await repair(), 1);
    expect(await repair(), 0);
    expect(rebound, ['comic.zip']);
    expect((await db.comicDao.getAll()).single.id, original.$1);
    expect(
      await db.appSettingDao.get(
        LibraryStorageKeys.bookmark(original.$1, original.$2, 3),
      ),
      '{"note":"导入前"}',
    );
    expect(
      await db.appSettingDao.get(
        LibraryStorageKeys.bookmark(original.$1, original.$2, 9),
      ),
      '{"note":"扫描后"}',
    );
    final tombstone = await db.select(db.syncEvents).getSingle();
    expect(
      tombstone.entityId,
      SyncKeys.pageAnnotationId('comic.zip', 'comic.zip', 15),
    );
    expect(tombstone.operation, 'delete');
    expect(
      (await db.syncConflictDao.getAll()).single.entityId,
      tombstone.entityId,
    );
    expect(
      await db.appSettingDao.get(SyncStorageKeys.eventPageGeneration),
      isNull,
    );
    expect(await File(named).readAsBytes(), bytes);
    expect(await File(imported).readAsBytes(), bytes);
  });
  test('启动时没有跨书籍的相同摘要直接结束，漫画文件零读取', () async {
    await db.comicDao.remove(copy.$1);
    expect(
      await repairSyncLibrary(
        db: db,
        fs: _NoFileReads(),
        importsDirectory: '${temp.path}/imports',
        incomingDirectory: '${temp.path}/sync_incoming',
        restoreAnnotations: (_) async => fail('unexpected replay'),
      ),
      0,
    );
  });
  test('当前文件已变但缓存摘要和大小仍相等时，保留两本', () async {
    await File(named).writeAsBytes(bytes.reversed.toList());
    expect(await repair(), 0);
    expect(await db.comicDao.getAll(), hasLength(2));
  });
  test('原本为空的手机收到两个地址的副本时保留原名及两侧书签', () async {
    await db.comicDao.remove(original.$1);
    await db.comicDao.remove(copy.$1);
    final root = '${temp.path}/sync_incoming';
    final normal = await add(
      '$root/comic.zip/Comic.zip',
      'comic.zip',
      source: '$root/comic.zip',
    );
    final hash = await add(
      '$root/$digest.cbz/$digest.cbz',
      '0',
      source: '$root/$digest.cbz',
    );
    await db.appSettingDao.set(
      LibraryStorageKeys.bookmark(normal.$1, normal.$2, 3),
      '{"note":"桌面"}',
    );
    await db.appSettingDao.set(
      LibraryStorageKeys.bookmark(hash.$1, hash.$2, 9),
      '{"note":"手机"}',
    );
    await db
        .into(db.transferTasks)
        .insert(
          TransferTasksCompanion.insert(
            id: 'other',
            deviceId: 'peer',
            comicSyncKey: '$digest.cbz',
            chapterSortKey: const Value('other chapter'),
            remoteRef: 'other',
            fileName: 'other.zip',
            targetPath: '$root/$digest.cbz/other.zip',
          ),
        );
    expect(await repair(registeredComicId: hash.$1), 0);
    await db.delete(db.transferTasks).go();
    expect(await repair(registeredComicId: hash.$1), 1);
    expect((await db.comicDao.getAll()).single.id, normal.$1);
    for (final page in [3, 9]) {
      expect(
        await db.appSettingDao.get(
          LibraryStorageKeys.bookmark(normal.$1, normal.$2, page),
        ),
        isNotNull,
      );
    }
  });
  test('第三个同名私有来源阻止事件改绑', () async {
    await add('${temp.path}/private/Comic.zip', 'other', private: true);
    expect(await repair(), 0);
    expect(await db.comicDao.getAll(), hasLength(3));
  });
  test('待交换的隐私决定保留关联书籍', () async {
    final key = SyncStorageKeys.privacyPending(copy.$1);
    await db.appSettingDao.set(key, '{"private":false}');
    expect(await repair(), 0);
    expect(await db.appSettingDao.get(key), '{"private":false}');
    expect(await db.comicDao.getAll(), hasLength(2));
  });
  test('两个普通来源与导入副本合并书签和两个夹，删除主来源可使用另一份原文件', () async {
    final path = '${temp.path}/other/Edition.cbz';
    final duplicate = await add(path, 'edition');
    for (final (id, dir) in [
      (original.$1, 'library'),
      (duplicate.$1, 'other'),
    ]) {
      final root = await db.libraryRootDao.insert(
        LibraryRootsCompanion.insert(path: '${temp.path}/$dir', name: dir),
      );
      await (db.update(db.comics)..where((c) => c.id.equals(id))).write(
        ComicsCompanion(libraryRootId: Value(root)),
      );
    }
    final groups = <int>[];
    for (final (book, group) in [(original, '主书架'), (duplicate, '《喜欢》')]) {
      final id = await db.collectionDao.insert(
        CollectionsCompanion.insert(name: group),
      );
      groups.add(id);
      await db.collectionDao.addComic(id, book.$1);
      await db.appSettingDao.set(
        LibraryStorageKeys.bookmark(book.$1, book.$2, 3),
        jsonEncode({'note': group}),
      );
    }
    expect(await repair(), 2);
    expect(await repair(), 0);
    expect((await db.comicDao.getAll()).single.id, original.$1);
    for (final group in groups) {
      expect(await db.collectionDao.getComicIds(group), [original.$1]);
    }
    await File(named).delete();
    expect(
      await promoteAlternateComicSource(
        db,
        const FileSystemServiceImpl(),
        original.$1,
        excluded: (p) => p == named,
        onRebound: (oldPath, newPath, keys) async {
          expect(oldPath, named);
          expect(newPath, path);
          expect(keys, {'comic.zip': 'edition'});
        },
      ),
      isTrue,
    );
    expect((await db.comicDao.getAll()).single.sourcePath, path);
    expect(
      (await db.chapterDao.getByComic(original.$1)).single.id,
      original.$2,
    );
    expect(await File(path).readAsBytes(), bytes);
  });
  test('多章目录按阅读顺序逐章校验；章节顺序不同的版本独立保留', () async {
    await db.comicDao.remove(original.$1);
    await db.comicDao.remove(copy.$1);
    Future<(int, List<int>)> series(String name, List<int> contents) async {
      final source = Directory('${temp.path}/$name/series-$name');
      await source.create(recursive: true);
      final root = await db.libraryRootDao.insert(
        LibraryRootsCompanion.insert(path: source.parent.path, name: name),
      );
      final id = await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: name,
              sortKey: name,
              sourcePath: source.path,
              libraryRootId: Value(root),
            ),
          );
      final chapterIds = <int>[];
      for (var i = 0; i < contents.length; i++) {
        final file = await File(
          '${source.path}/$i.cbz',
        ).writeAsBytes([contents[i]]);
        final chapter = await db
            .into(db.chapters)
            .insert(
              ChaptersCompanion.insert(
                comicId: id,
                title: '$i',
                path: file.path,
                sortKey: '$i',
              ),
            );
        await db.fileReferenceDao.upsert(
          FileReferencesCompanion.insert(chapterId: chapter, path: file.path),
        );
        await ComicHashService(db).ensureChapterHash(chapter, file.path);
        chapterIds.add(chapter);
      }
      return (id, chapterIds);
    }

    final a = await series('A', [1, 2]);
    final b = await series('B', [1, 2]);
    final c = await series('C', [2, 1]);
    await db.appSettingDao.set(
      LibraryStorageKeys.bookmark(b.$1, b.$2.last, 1),
      '{"note":"第2章"}',
    );
    expect(await repair(), 1);
    expect(
      (await db.comicDao.getAll()).map((book) => book.id),
      unorderedEquals([a.$1, c.$1]),
    );
    expect(
      await db.appSettingDao.get(
        LibraryStorageKeys.bookmark(a.$1, a.$2.last, 1),
      ),
      '{"note":"第2章"}',
    );
    expect(await repair(), 0);
  });
}
