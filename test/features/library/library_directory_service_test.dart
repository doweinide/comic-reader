import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/application/services/library_directory_service.dart';
import 'package:flutter_starter/features/library/domain/directory_move.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';

/// 目录转移服务回归测试：
/// 漫画移入总集 / 隐私文件夹后，物理目录 + 漫画 / 章节 / 引用索引同步更新。
void main() {
  late AppDatabase db;
  late Directory tempDir;
  late Directory baseDir;
  late String comicDir;
  late ComicRepositoryImpl comicRepo;
  late ChapterRepositoryImpl chapterRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tempDir = await Directory.systemTemp.createTemp('dir_service_');
    baseDir = Directory('${tempDir.path}/managed');
    await baseDir.create();

    comicDir = '${tempDir.path}/我的漫画';
    await Directory('$comicDir/ch1').create(recursive: true);
    await Directory('$comicDir/ch2').create(recursive: true);
    await File('$comicDir/ch1/001.png').writeAsBytes(List<int>.filled(8, 1));
    await File('$comicDir/ch1/002.png').writeAsBytes(List<int>.filled(8, 1));
    await File('$comicDir/ch2/001.png').writeAsBytes(List<int>.filled(8, 1));

    final local = LibraryLocalDataSource(db);
    comicRepo = ComicRepositoryImpl(local);
    chapterRepo = ChapterRepositoryImpl(local);
  });

  tearDown(() async {
    await db.close();
    await tempDir.delete(recursive: true);
  });

  Future<int> seedComic() async {
    final comic = (await comicRepo.saveComic(
      Comic(id: 0, title: '我的漫画', sortKey: '我的漫画', sourcePath: comicDir),
    )).dataOrNull!;
    await chapterRepo.saveChapter(
      Chapter(
        id: 0,
        comicId: comic.id,
        title: '第1话',
        path: '$comicDir/ch1',
        sortKey: 'ch1',
      ),
    );
    await chapterRepo.saveChapter(
      Chapter(
        id: 0,
        comicId: comic.id,
        title: '第2话',
        path: '$comicDir/ch2',
        sortKey: 'ch2',
      ),
    );
    return comic.id;
  }

  test('移入总集文件夹：物理目录 + 漫画 / 章节路径同步更新', () async {
    final comicId = await seedComic();
    final service = LibraryDirectoryService(db);

    final result = await service.moveComicToFolder(
      comicId: comicId,
      baseDir: baseDir.path,
      folderName: LibraryDirectoryNames.totalFolderName,
      rootName: LibraryDirectoryNames.totalRootName,
      setPrivate: false,
    );

    expect(result.moved, isTrue);
    expect(result.targetPath, '${baseDir.path}/总集/我的漫画');

    // 物理目录已移动
    expect(Directory('${baseDir.path}/总集/我的漫画/ch1').existsSync(), isTrue);
    expect(Directory(comicDir).existsSync(), isFalse);

    // 漫画索引更新（路径 + 归属根 + 非隐私）
    final comic = (await comicRepo.getComic(comicId)).dataOrNull!;
    expect(comic.sourcePath, '${baseDir.path}/总集/我的漫画');
    expect(comic.isPrivate, isFalse);

    // 总集根目录已登记
    final roots = await db.libraryRootDao.getAll();
    final totalRoot = roots.where((r) => r.name == '总集文件夹').firstOrNull;
    expect(totalRoot, isNotNull);
    expect(comic.libraryRootId, totalRoot!.id);

    // 章节路径前缀替换
    final chapters = await db.chapterDao.getByComic(comicId);
    expect(chapters.map((c) => c.path).toSet(), {
      '${baseDir.path}/总集/我的漫画/ch1',
      '${baseDir.path}/总集/我的漫画/ch2',
    });
  });

  test('移入隐私文件夹：标记隐私并登记隐私根目录', () async {
    final comicId = await seedComic();
    final service = LibraryDirectoryService(db);

    final result = await service.moveComicToFolder(
      comicId: comicId,
      baseDir: baseDir.path,
      folderName: LibraryDirectoryNames.privacyFolderName,
      rootName: LibraryDirectoryNames.privacyRootName,
      setPrivate: true,
    );

    expect(result.moved, isTrue);
    final comic = (await comicRepo.getComic(comicId)).dataOrNull!;
    expect(comic.isPrivate, isTrue);
    expect(comic.sourcePath, '${baseDir.path}/隐私/我的漫画');

    final roots = await db.libraryRootDao.getAll();
    expect(roots.any((r) => r.name == '隐私文件夹'), isTrue);
  });

  test('物理移动失败时回退为仅元数据标记（内容仍可读）', () async {
    final comicId = await seedComic();
    // 源目录被移除 → rename / copy 均失败
    await Directory(comicDir).delete(recursive: true);
    final service = LibraryDirectoryService(db);

    final result = await service.moveComicToFolder(
      comicId: comicId,
      baseDir: baseDir.path,
      folderName: LibraryDirectoryNames.privacyFolderName,
      rootName: LibraryDirectoryNames.privacyRootName,
      setPrivate: true,
    );

    expect(result.moved, isFalse);
    // 隐私标记与根目录归属仍然生效（内容在隐私文件夹可见）
    final comic = (await comicRepo.getComic(comicId)).dataOrNull!;
    expect(comic.isPrivate, isTrue);
    expect(comic.libraryRootId, isNotNull);
  });

  test('移入或移出时按旧位置记录一次变更，迁移有效章节摘要', () async {
    final id = await seedComic();
    final chapter = (await db.chapterDao.getByComic(id)).first;
    final hashes = ComicHashService(db);
    final digest = 'sha256-pages:${'c' * 64}';
    await hashes.saveFingerprint(chapter.id, chapter.path, digest);
    final changes = <bool>[];
    final service = LibraryDirectoryService(
      db,
      onPrivacyChanged: (book, hidden) async {
        final source = (await db.comicDao.getById(book))!;
        expect(source.isPrivate, !hidden);
        expect(await Directory(source.sourcePath).exists(), isTrue);
        final first = (await db.chapterDao.getByComic(book)).first;
        expect(await hashes.savedFingerprint(first.id, first.path), digest);
        changes.add(hidden);
      },
    );
    for (final hidden in [true, true, false]) {
      final result = await service.moveComicToFolder(
        comicId: id,
        baseDir: baseDir.path,
        setPrivate: hidden,
        folderName: hidden ? '隐私' : '总集',
        rootName: hidden ? '隐私文件夹' : '总集文件夹',
      );
      expect(result.moved, isTrue);
    }
    expect(changes, [true, false]);
    final moved = (await db.chapterDao.getByComic(id)).first;
    expect(await hashes.savedFingerprint(moved.id, moved.path), digest);
  });

  test('章节写入失败回滚隐私事件、数据库和已移动的物理文件', () async {
    final id = await seedComic();
    final service = LibraryDirectoryService(
      db,
      onPrivacyChanged: (_, _) =>
          db.appSettingDao.set('test_privacy_event', 'written'),
    );
    await db.customStatement(
      "CREATE TRIGGER reject_move BEFORE UPDATE OF path ON chapters "
      "BEGIN SELECT RAISE(ABORT, 'simulated failure'); END",
    );
    final result = await service.moveComicToFolder(
      comicId: id,
      baseDir: baseDir.path,
      folderName: '隐私',
      rootName: '隐私文件夹',
      setPrivate: true,
    );
    expect(result.rootId, -1);
    expect(await db.appSettingDao.get('test_privacy_event'), isNull);
    expect((await db.comicDao.getById(id))!.isPrivate, isFalse);
    expect((await db.comicDao.getById(id))!.sourcePath, comicDir);
    expect(await File('$comicDir/ch1/001.png').exists(), isTrue);
    expect(await Directory('${baseDir.path}/隐私/我的漫画').exists(), isFalse);
  });

  test('目标同名目录已存在时只更新归属，两侧文件均完整', () async {
    final id = await seedComic();
    final target = Directory('${baseDir.path}/隐私/我的漫画/ch1');
    await target.create(recursive: true);
    final other = await File('${target.path}/001.png').writeAsBytes([42]);
    final result = await LibraryDirectoryService(db).moveComicToFolder(
      comicId: id,
      baseDir: baseDir.path,
      folderName: '隐私',
      rootName: '隐私文件夹',
      setPrivate: true,
    );
    expect(result.moved, isFalse);
    expect((await db.comicDao.getById(id))!.isPrivate, isTrue);
    expect((await db.comicDao.getById(id))!.sourcePath, comicDir);
    expect(
      await File('$comicDir/ch1/001.png').readAsBytes(),
      List.filled(8, 1),
    );
    expect(await other.readAsBytes(), [42]);
    expect(await File('${target.path}/002.png').exists(), isFalse);
  });

  test('远端移出恢复元数据归档前的来源根，保留 SAF 文档且不回写事件', () async {
    final parent =
        'content://storage/tree/primary%3Abooks/document/primary%3Abooks';
    final path =
        'content://storage/tree/primary%3Abooks/document/primary%3Abooks%2Fchapter.zip';
    final sourceId = await db.libraryRootDao.insert(
      LibraryRootsCompanion.insert(path: parent, name: '手机漫画'),
    );
    final comic = (await comicRepo.saveComic(
      Comic(
        id: 0,
        title: 'chapter',
        sortKey: 'chapter',
        sourcePath: path,
        libraryRootId: sourceId,
      ),
    )).dataOrNull!;
    var changes = 0;
    final service = LibraryDirectoryService(
      db,
      onPrivacyChanged: (_, _) async {
        changes++;
      },
    );
    final hidden = await service.moveComicToFolder(
      comicId: comic.id,
      baseDir: baseDir.path,
      folderName: '隐私',
      rootName: '隐私文件夹',
      setPrivate: true,
    );
    expect(hidden.moved, isFalse);
    final before = (await db.comicDao.getById(comic.id))!;
    expect(before.libraryRootId, hidden.rootId);
    expect(await service.applyRemotePrivacy(before, false), isTrue);
    final released = (await db.comicDao.getById(comic.id))!;
    expect(released.isPrivate, isFalse);
    expect(released.libraryRootId, sourceId);
    expect(released.sourcePath, path);
    expect(changes, 1);
  });
}
