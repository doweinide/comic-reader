import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/saf_file_system_service.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/data/repositories/library_root_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/services/alternate_comic_sources.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/library/data/services/local_source_removal.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late AppDatabase db;
  late LibraryLocalDataSource library;
  late LocalSourceRemoval removal;
  late bool unlocked;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('source-removal');
    db = AppDatabase.forTesting(NativeDatabase.memory());
    library = LibraryLocalDataSource(db);
    unlocked = false;
    removal = LocalSourceRemoval(
      db,
      const FileSystemServiceImpl(),
      managedDirectory: '${temp.path}/managed',
      incomingDirectory: '${temp.path}/managed/sync_incoming',
      privacyUnlocked: () => unlocked,
    );
  });
  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  Future<Comic> book(String path, int? rootId, {bool hidden = false}) =>
      library.insertComic(
        Comic(
          id: 0,
          title: 'book',
          sortKey: '0',
          sourcePath: path,
          libraryRootId: rootId,
          isPrivate: hidden,
        ),
      );

  Future<File> makeFile(String path) async {
    final file = File(path);
    await file.create(recursive: true);
    return file.writeAsString('book content');
  }

  test('删除单本时仅删除所选文件及其索引，不发出同步墓碑', () async {
    final root = await library.insertRoot(temp.path, '外部');
    final target = await makeFile('${temp.path}/first.zip');
    final sibling = await makeFile('${temp.path}/second.zip');
    final selected = await book(target.path, root.id);
    final survivor = await book(sibling.path, root.id);
    final localPreference = 'reader_config_comic_${selected.id}';
    await db.appSettingDao.set(localPreference, '{}');
    await removal.deleteComic(selected);
    expect(await db.appSettingDao.get(localPreference), isNull);
    expect(await target.exists(), false);
    expect(await sibling.exists(), true);
    expect(await library.getComic(selected.id), isNull);
    expect(await library.getComic(survivor.id), isNotNull);
    expect(await library.getRoot(root.id), isNotNull);
    expect(await db.select(db.syncEvents).get(), isEmpty);
  });

  test('整目录删除包括非漫画文件，保留目录外的漫画和目录', () async {
    final dir = '${temp.path}/来源';
    final root = await library.insertRoot(dir, '来源');
    final external = await library.insertRoot('$dir-其他', '其他');
    final nested = await library.insertRoot('$dir/分册', '分册');
    final file = await makeFile('${nested.path}/book.zip');
    await makeFile('$dir/note.txt');
    final inside = await book(file.path, nested.id);
    final outside = await book(
      (await makeFile('${external.path}/other.zip')).path,
      root.id,
    );
    await removal.deleteRoot(root);
    expect(await Directory(dir).exists(), false);
    expect(await library.getRoot(nested.id), isNull);
    expect(await library.getComic(inside.id), isNull);
    expect((await library.getComic(outside.id))!.libraryRootId, isNull);
    expect(await File(outside.sourcePath).exists(), true);
    expect(await library.getRoot(external.id), isNotNull);
  });

  test('文件删除失败回滚书签和索引，共用章节或锁定的隐私阻止操作', () async {
    final dir = '${temp.path}/来源';
    final root = await library.insertRoot(dir, '来源');
    final target = await book(
      (await makeFile('$dir/target.zip')).path,
      root.id,
    );
    final outside = await book('${temp.path}/outside', null);
    final chapter = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: outside.id,
            path: target.sourcePath,
            title: '0',
            sortKey: '0',
          ),
        );
    await expectLater(removal.deleteComic(target), throwsStateError);
    expect(await File(target.sourcePath).exists(), true);
    await library.deleteComic(outside.id);
    await library.setComicPrivate(target.id, true);
    await expectLater(removal.deleteRoot(root), throwsStateError);
    expect(await Directory(dir).exists(), true);
    unlocked = true;
    await File(target.sourcePath).delete();
    final bookmarkKey = BookmarkLocalStore.key(target.id, chapter, 0);
    await db.appSettingDao.set(bookmarkKey, '{}');
    await expectLater(
      removal.deleteComic(target),
      throwsA(isA<FileSystemException>()),
    );
    expect(await library.getComic(target.id), isNotNull);
    expect(await db.appSettingDao.get(bookmarkKey), '{}');
  });

  test('另一个真实副本可接续原书、章号及书签', () async {
    final a = await library.insertRoot('${temp.path}/a', 'a');
    final b = await library.insertRoot('${temp.path}/b', 'b');
    final first = await makeFile('${a.path}/a.cbz');
    final second = await makeFile('${b.path}/b.cbz');
    final selected = await book(first.path, a.id);
    final chapter = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: selected.id,
            path: first.path,
            title: '0',
            sortKey: '0',
          ),
        );
    final hash = ComicHashService(
      db,
      fileSystem: const FileSystemServiceImpl(),
    );
    await db.fileReferenceDao.upsert(
      FileReferencesCompanion.insert(chapterId: chapter, path: first.path),
    );
    await hash.saveFingerprint(
      chapter,
      first.path,
      (await hash.fingerprintPath(first.path))!,
    );
    await saveAlternateComicSource(
      db,
      selected.id,
      rootId: b.id,
      sourcePath: second.path,
      coverPath: null,
      chapterPaths: {chapter: second.path},
    );
    final key = BookmarkLocalStore.key(selected.id, chapter, 3);
    await db.appSettingDao.set(key, '{}');
    await removal.deleteRoot(a);
    expect(await first.exists(), false);
    expect(await second.exists(), true);
    expect((await library.getComic(selected.id))!.sourcePath, second.path);
    expect((await db.chapterDao.getByComic(selected.id)).single.id, chapter);
    expect(await db.appSettingDao.get(key), '{}');
  });

  test('来源确认区分用户同名目录和应用目录，过期的书籍路径不能删除新文件', () async {
    final managed = await library.insertRoot('${temp.path}/managed', '不重要');
    final parent = await library.insertRoot(temp.path, '父目录');
    final external = await library.insertRoot(
      '${temp.path}/sync_incoming',
      '同步漫画',
    );
    expect(removal.canDeleteRoot(managed), false);
    expect(removal.canDeleteRoot(parent), false);
    expect(removal.canDeleteRoot(external), true);
    final original = await makeFile('${external.path}/book.zip');
    final changed = await makeFile('${external.path}/changed.zip');
    final selected = await book(original.path, external.id);
    await library.updateComic(
      Comic(
        id: selected.id,
        title: 'b',
        sortKey: '0',
        sourcePath: changed.path,
        libraryRootId: external.id,
      ),
    );
    await expectLater(removal.deleteComic(selected), throwsStateError);
    expect(await changed.exists(), true);
    await LibraryRootRepositoryImpl(
      library,
      syncIncomingRoot: '${managed.path}/sync_incoming',
    ).removeRoot(external.id);
    expect(await original.exists(), true);
    expect(await changed.exists(), true);
  });

  test('索引删除只清理应用同步根目录直接拥有的书籍文件', () async {
    final inbox = '${temp.path}/managed/sync_incoming';
    final external = await makeFile('${temp.path}/sync_incoming/book.cbz');
    final own = await makeFile('$inbox/book.cbz');
    final repo = ComicRepositoryImpl(library, syncIncomingRoot: inbox);
    final a = await book(external.path, null);
    final b = await book(own.path, null);
    await repo.deleteComic(a.id);
    await repo.deleteComic(b.id);
    expect(await external.exists(), true);
    expect(await own.exists(), false);
  });

  test('中间符号链接不能绕过应用目录或另一漫画的共享引用保护', () async {
    final protected = await Directory(
      '${temp.path}/managed/db',
    ).create(recursive: true);
    final external = await Directory('${temp.path}/external').create();
    final alias = await Link('${temp.path}/alias').create(temp.path);
    final fakeRoot = await library.insertRoot('${alias.path}/managed/db', '漫画');
    await expectLater(removal.deleteRoot(fakeRoot), throwsStateError);
    expect(await protected.exists(), true);
    final important = await makeFile('${protected.path}/metadata.sqlite');
    final invalid = await book(
      '${alias.path}/managed/db/metadata.sqlite',
      null,
    );
    await expectLater(removal.deleteComic(invalid), throwsStateError);
    expect(await important.exists(), true);
    final file = await makeFile('${external.path}/page.cbz');
    final selected = await book('${alias.path}/external/page.cbz', null);
    final owner = await book(file.path, null);
    await expectLater(removal.deleteComic(selected), throwsStateError);
    expect(await file.exists(), true);
    await library.deleteComic(owner.id);
    await removal.deleteComic(selected);
    expect(await file.exists(), false);
  }, skip: Platform.isWindows);

  test('删除末端链接只解除链接，保留目标和同卷不同大小写的共享引用', () async {
    final file = await makeFile('${temp.path}/kept.cbz');
    final owner = await book(file.path, null);
    final link = await Link('${temp.path}/link.cbz').create(file.path);
    final selected = await book(link.path, null);
    await removal.deleteComic(selected);
    expect(await link.exists(), false);
    expect(await file.exists(), true);
    expect(await library.getComic(owner.id), isNotNull);
    final alias = File('${temp.path}/KEPT.CBZ');
    if (!await alias.exists()) return;
    final other = await book(alias.path, null);
    await expectLater(removal.deleteComic(other), throwsStateError);
    expect(await file.exists(), true);
  }, skip: Platform.isWindows);

  test('进行中的传输先暂停，删除后撤销该目录内的续传', () async {
    final dir = await Directory('${temp.path}/book').create();
    final selected = await book(dir.path, null);
    await db
        .into(db.transferTasks)
        .insert(
          TransferTasksCompanion.insert(
            id: 'download',
            deviceId: 'peer',
            comicSyncKey: 'book',
            remoteRef: 'ref',
            fileName: 'page',
            targetPath: '${dir.path}/page',
          ),
        );
    await expectLater(removal.deleteComic(selected), throwsStateError);
    expect(await dir.exists(), true);
    await db.customUpdate("UPDATE transfer_tasks SET state = 'paused'");
    await removal.deleteComic(selected);
    expect(await dir.exists(), false);
    expect((await db.select(db.transferTasks).getSingle()).state, 'canceled');
  });

  test('不同授权树下的嵌套 SAF 目录使用实际子文档关系', () async {
    const outer = 'content://provider/tree/040';
    const nested = 'content://provider/tree/059';
    const child = '$nested/document/file-A';
    const channel = MethodChannel('comic_reader/saf');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? deleted;
    Map<String, Object> entry(String name, String uri, bool directory) => {
      'name': name,
      'uri': uri,
      'isDirectory': directory,
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      final uri = (call.arguments as Map)['uri'];
      switch (call.method) {
        case 'stat':
          return entry('outer', outer, true);
        case 'list':
          if (uri == outer) return [entry('sub', '$outer/document/059', true)];
          if (uri == '$outer/document/059') {
            return [entry('file', '$outer/document/file-A', false)];
          }
          return [];
        case 'deleteSource':
          deleted = uri as String;
          return null;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = LocalSourceRemoval(
      db,
      SafFileSystemService(),
      managedDirectory: temp.path,
      incomingDirectory: '${temp.path}/incoming',
      privacyUnlocked: () => false,
    );
    final a = await library.insertRoot(outer, '目录');
    final b = await library.insertRoot(nested, '嵌套目录');
    final selected = await book(child, b.id);
    await service.deleteRoot(a);
    expect(deleted, outer);
    expect(await library.getComic(selected.id), isNull);
    expect(await library.getRoot(b.id), isNull);
  });

  test('SAF 使用原始文档 URI，拒绝写权限时保留所有索引', () async {
    const rootUri =
        'content://com.android.externalstorage.documents/tree/primary%3AComics';
    const comicUri = '$rootUri/document/primary%3AComics%2F%E6%9C%AC.zip';
    final channel = const MethodChannel('comic_reader/saf');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final deleted = <String>[];
    var deny = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'deleteSource');
      deleted.add((call.arguments as Map)['uri'] as String);
      if (deny) throw PlatformException(code: 'PERMISSION');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final service = LocalSourceRemoval(
      db,
      SafFileSystemService(),
      managedDirectory: temp.path,
      incomingDirectory: '${temp.path}/incoming',
      privacyUnlocked: () => false,
    );
    final root = await library.insertRoot(rootUri, '授权目录');
    final selected = await book(comicUri, root.id);
    await expectLater(
      service.deleteComic(selected),
      throwsA(isA<PlatformException>()),
    );
    expect(await library.getComic(selected.id), isNotNull);
    deny = false;
    await service.deleteRoot(root);
    expect(deleted, [comicUri, rootUri]);
    expect(await library.getComic(selected.id), isNull);
    expect(await library.getRoot(root.id), isNull);
  });
}
