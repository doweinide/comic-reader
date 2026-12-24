import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/services/alternate_comic_sources.dart';
import 'package:flutter_starter/features/library/data/services/managed_library_location.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_library_provider.dart';
import 'package:flutter_starter/features/sync/data/local/keys/sync_storage_keys.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory sandbox;
  late Directory builtIn;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('managed_location_test_');
    builtIn = await Directory('${sandbox.path}/built-in').create();
  });

  tearDown(() => sandbox.delete(recursive: true));

  test('仅空目录及已标记的新旧书库可以选为管理目录', () async {
    final empty = await Directory('${sandbox.path}/empty').create();
    final unrelated = await Directory('${sandbox.path}/unrelated').create();
    await File('${unrelated.path}/source.txt').writeAsString('source');
    final export = await Directory('${sandbox.path}/export').create();
    await File('${export.path}/$managedLibraryMigrationManifestName').create();
    final nested = await Directory('${export.path}/nested').create();

    await expectLater(
      prepareManagedLibraryLocation(empty.path, builtIn, allowCreate: false),
      throwsFormatException,
    );
    expect(
      (await prepareManagedLibraryLocation(
        empty.path,
        builtIn,
        allowCreate: true,
      )).path,
      await empty.resolveSymbolicLinks(),
    );
    expect(
      (await prepareManagedLibraryLocation(
        export.path,
        builtIn,
        allowCreate: false,
      )).path,
      await export.resolveSymbolicLinks(),
    );
    for (final invalid in [sandbox, unrelated, builtIn, nested]) {
      await expectLater(
        prepareManagedLibraryLocation(invalid.path, builtIn, allowCreate: true),
        throwsFormatException,
      );
    }
  });

  test('物理改名保留书库身份、原文件和章节，更新名称和路径', () async {
    final first = await Directory('${sandbox.path}/first').create();
    final oldRoot = Directory(await first.resolveSymbolicLinks());
    final oldPath = [
      oldRoot.path,
      'imports',
      'book.cbz',
    ].join(Platform.pathSeparator);
    final book = File(oldPath);
    await book.parent.create();
    await book.writeAsString('漫画素材');

    AppDatabase open(Directory root) => AppDatabase.forTesting(
      NativeDatabase(File('${root.path}/$managedLibraryDatabaseName')),
    );

    final original = open(oldRoot);
    final id = await initializeManagedLibrary(original, oldRoot);
    const oldName = '旧的显示名称';
    await original.appSettingDao.set(
      LibraryStorageKeys.managedLibraryDisplayName,
      oldName,
    );
    final comicId = await original
        .into(original.comics)
        .insert(
          ComicsCompanion.insert(title: '书', sortKey: '书', sourcePath: oldPath),
        );
    await original
        .into(original.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '章',
            sortKey: '0',
            path: oldPath,
          ),
        );
    await original.close();

    const name = '测试 #书库%2F';
    final rename = ManagedLibraryRename(
      sourcePath: oldRoot.path,
      name: name,
      libraryId: id,
      previousName: oldName,
    );
    final moved = await first.rename(rename.destinationPath);
    expect(await first.exists(), isFalse);
    final newRoot = Directory(await moved.resolveSymbolicLinks());
    final current = open(newRoot);
    try {
      await expectLater(
        initializeManagedLibrary(
          current,
          newRoot,
          expectedId: '另一本书库',
          renamedTo: '错误名称',
        ),
        throwsFormatException,
      );
      expect((await current.comicDao.getById(comicId))!.sourcePath, oldPath);
      expect(
        await current.appSettingDao.get(
          LibraryStorageKeys.managedLibraryDisplayName,
        ),
        oldName,
      );

      expect(
        await initializeManagedLibrary(
          current,
          newRoot,
          expectedId: id,
          renamedTo: rename.name,
        ),
        id,
      );
      expect(
        await current.appSettingDao.get(
          LibraryStorageKeys.managedLibraryDisplayName,
        ),
        name,
      );
      final newPath = [
        newRoot.path,
        'imports',
        'book.cbz',
      ].join(Platform.pathSeparator);
      expect((await current.comicDao.getById(comicId))!.sourcePath, newPath);
      expect(
        (await current.chapterDao.getByComic(comicId)).single.path,
        newPath,
      );
      expect(await File(newPath).readAsString(), '漫画素材');
    } finally {
      await current.close();
    }

    final second = await Directory('${sandbox.path}/second').create();
    final independent = open(second);
    try {
      await expectLater(
        initializeManagedLibrary(
          independent,
          second,
          expectedId: id,
          renamedTo: name,
        ),
        throwsFormatException,
      );
      expect(await initializeManagedLibrary(independent, second), isNot(id));
      expect(await independent.comicDao.getAll(), isEmpty);
      expect(
        await independent.appSettingDao.get(
          LibraryStorageKeys.managedLibraryDisplayName,
        ),
        isNull,
      );
    } finally {
      await independent.close();
    }
  });

  test('改名记录保留路径原文并仅接受同级文件夹名', () async {
    final sourcePath = [
      sandbox.path,
      '备份%20#',
      '旧名',
    ].join(Platform.pathSeparator);
    const name = '漫画#100%2F';
    final rename = ManagedLibraryRename(
      sourcePath: sourcePath,
      name: ' $name ',
      libraryId: 'library-id',
      previousName: '曾用 / 显示名称',
    );
    expect(
      rename.destinationPath,
      [sandbox.path, '备份%20#', name].join(Platform.pathSeparator),
    );
    final parsed = ManagedLibraryRename.tryParse(rename.toJson())!;
    expect(parsed.name, name);
    expect(parsed.sourcePath, sourcePath);
    expect(parsed.destinationPath, rename.destinationPath);
    expect(parsed.libraryId, rename.libraryId);
    expect(parsed.previousName, rename.previousName);

    for (final invalid in ['', '  ', '../其他书库', r'上级\下级', 'nul', '名称.']) {
      expect(
        () => ManagedLibraryRename(
          sourcePath: sourcePath,
          name: invalid,
          libraryId: 'library-id',
        ),
        throwsFormatException,
      );
      expect(
        ManagedLibraryRename.tryParse(
          jsonEncode({
            'sourcePath': sourcePath,
            'name': invalid,
            'libraryId': 'library-id',
          }),
        ),
        isNull,
      );
    }
    for (final invalid in [
      null,
      '!',
      '{}',
      '{"sourcePath":"relative","name":"漫画","libraryId":"id"}',
    ]) {
      expect(ManagedLibraryRename.tryParse(invalid), isNull);
    }
  });

  test('跨平台搬库重定位路径、摘要与备用来源', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final old = Directory(r'C:\Users\Reader\Books_%');
    final id = await initializeManagedLibrary(db, old);
    const legacyRoot = r'c:/users/reader/Books_%\migration\roots\2';
    const source = '$legacyRoot/Comic';
    const chapter = '$source/Volume';
    const cover = '$chapter\\01.png';
    const alternate = r'C:\Users\Reader\Books_%\migration\roots\3\Comic';
    const external = r'C:\Users\Reader\Books_%-other\external.cbz';
    final rootId = await db
        .into(db.libraryRoots)
        .insert(LibraryRootsCompanion.insert(path: legacyRoot, name: '原目录'));
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '漫画',
            sortKey: '0',
            sourcePath: source,
            coverPath: const Value(cover),
            libraryRootId: Value(rootId),
          ),
        );
    final chapterId = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '章节',
            sortKey: '0',
            path: chapter,
          ),
        );
    await db
        .into(db.fileReferences)
        .insert(
          FileReferencesCompanion.insert(chapterId: chapterId, path: chapter),
        );
    await db
        .into(db.transferTasks)
        .insert(
          TransferTasksCompanion.insert(
            id: 'pending',
            deviceId: 'peer',
            comicSyncKey: 'comic',
            remoteRef: 'comic',
            fileName: 'chapter.cbz',
            targetPath: r'C:\Users\Reader\Books_%\sync_incoming/chapter.cbz',
          ),
        );
    final fingerprintKey = LibraryStorageKeys.chapterContentIdentity(chapterId);
    final originKey = SyncStorageKeys.chapterOrigin(chapterId);
    final externalOriginKey = SyncStorageKeys.chapterOrigin(chapterId + 1);
    await db.appSettingDao.set(
      fingerprintKey,
      jsonEncode({'path': chapter, 'digest': 'revision'}),
    );
    await db.appSettingDao.set(
      originKey,
      jsonEncode({'path': chapter, 'coverPath': cover, 'pageCount': 2}),
    );
    await db.appSettingDao.set(
      externalOriginKey,
      jsonEncode({'path': external}),
    );
    await saveAlternateComicSource(
      db,
      comicId,
      rootId: rootId,
      sourcePath: alternate,
      coverPath: '$alternate/cover.jpg',
      chapterPaths: {chapterId: '$alternate/chapter.cbz'},
      chapterSortKeys: {chapterId: '0'},
    );
    Future<AppSettingRow> alternateRow() async =>
        (await db.select(db.appSettings).get()).singleWhere(
          (row) => row.key.startsWith('library_alternate_source_'),
        );
    final oldAlternateKey = (await alternateRow()).key;

    final target = await Directory('${sandbox.path}/moved').create();
    String pathFor(String suffix) =>
        '${target.path}${suffix.replaceAll('/', Platform.pathSeparator)}';
    expect(await initializeManagedLibrary(db, target), id);
    final movedBook = (await db.comicDao.getById(comicId))!;
    final movedSource = pathFor('/migration/roots/2/Comic');
    final movedChapter = pathFor('/migration/roots/2/Comic/Volume');
    final movedCover = pathFor('/migration/roots/2/Comic/Volume/01.png');
    expect(movedBook.libraryRootId, rootId);
    expect(movedBook.sourcePath, movedSource);
    expect(movedBook.coverPath, movedCover);
    expect(
      (await db.libraryRootDao.getById(rootId))!.path,
      pathFor('/migration/roots/2'),
    );
    expect((await db.chapterDao.getByComic(comicId)).single.path, movedChapter);
    expect(
      (await db.fileReferenceDao.getByChapter(chapterId)).single.path,
      movedChapter,
    );
    expect(
      (await db.transferTaskDao.getAll()).single.targetPath,
      pathFor('/sync_incoming/chapter.cbz'),
    );
    Future<dynamic> setting(String key) async =>
        jsonDecode((await db.appSettingDao.get(key))!);
    expect(await setting(fingerprintKey), {
      'path': movedChapter,
      'digest': 'revision',
    });
    expect(await setting(originKey), {
      'path': movedChapter,
      'coverPath': movedCover,
      'pageCount': 2,
    });
    expect(await setting(externalOriginKey), {'path': external});
    final movedAlternate = await alternateRow();
    expect(movedAlternate.key, isNot(oldAlternateKey));
    expect(jsonDecode(movedAlternate.value), {
      'rootId': rootId,
      'source': pathFor('/migration/roots/3/Comic'),
      'cover': pathFor('/migration/roots/3/Comic/cover.jpg'),
      'sortKeys': {'$chapterId': '0'},
      'chapters': {
        '$chapterId': pathFor('/migration/roots/3/Comic/chapter.cbz'),
      },
    });
  });

  test('书库显示名称随对应数据库保存，切换期间不接收改名', () async {
    final managed = await Directory('${sandbox.path}/Managed library').create();
    final builtInFile = File('${builtIn.path}/library.sqlite');
    final managedFile = File('${managed.path}/$managedLibraryDatabaseName');

    Future<void> openLibrary(
      File file,
      String? path,
      Future<void> Function(ProviderContainer) check,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase(file));
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          managedLibraryPathProvider.overrideWithValue(path),
        ],
      );
      try {
        await check(container);
      } finally {
        container.dispose();
        await db.close();
      }
    }

    await openLibrary(builtInFile, null, (container) async {
      expect(await container.read(managedLibraryNameProvider.future), '漫画阅读器');
      final rename = container.read(renameManagedLibraryProvider);
      await rename('  应用内 / 周末  ');
      expect(
        await container.read(managedLibraryNameProvider.future),
        '应用内 / 周末',
      );
      await expectLater(rename('  '), throwsFormatException);
      expect(
        await container.read(managedLibraryNameProvider.future),
        '应用内 / 周末',
      );
    });

    await openLibrary(managedFile, managed.path, (container) async {
      expect(
        await container.read(managedLibraryNameProvider.future),
        'Managed library',
      );
      final rename = container.read(renameManagedLibraryProvider);
      final operations = container.read(managedLibraryOperationsProvider);
      operations.beginSwitch();
      await expectLater(rename('不应写入'), throwsStateError);
      operations.endSwitch();
      expect(
        await container.read(managedLibraryNameProvider.future),
        'Managed library',
      );
      await rename('管理书库');
    });

    await openLibrary(builtInFile, null, (container) async {
      expect(
        await container.read(managedLibraryNameProvider.future),
        '应用内 / 周末',
      );
    });
    await openLibrary(managedFile, managed.path, (container) async {
      expect(await container.read(managedLibraryNameProvider.future), '管理书库');
      expect(await managed.exists(), isTrue);
    });
  });

  test('导入与导出按序执行，切换拒绝新写入', () async {
    final operations = ManagedLibraryOperations();
    final waiting = Completer<void>();
    final calls = <int>[];
    final first = operations.run(() async {
      calls.add(1);
      await waiting.future;
      calls.add(2);
    });
    final second = operations.run(() async => calls.add(3));
    expect(operations.beginSwitch, throwsStateError);
    waiting.complete();
    await Future.wait([first, second]);
    expect(calls, [1, 2, 3]);
    operations.beginSwitch();
    await expectLater(operations.run(() async {}), throwsStateError);
    operations.retire();
    operations.endSwitch();
    expect(operations.isActive, isFalse);
    await expectLater(operations.run(() async {}), throwsStateError);
  });
}
