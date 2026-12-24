import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/library_root_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/library_root.dart';
import 'package:flutter_starter/features/library/application/usecases/scan_library.dart';
import 'package:flutter_starter/shared/utils/natural_sort.dart';

/// 回归测试：文件同步入库后，自动重扫（watcher 触发）不得清空漫画标题
///
/// 历史 bug：FileSystemServiceImpl 用 Directory.uri.pathSegments.last
/// 取目录名，目录 uri 以 / 结尾导致目录名恒为空字符串，
/// 扫描器把漫画标题覆盖成空标题（用户看到"漫画名变成空"）。
void main() {
  late AppDatabase db;
  late LibraryLocalDataSource local;
  late ComicRepositoryImpl comicRepo;
  late ChapterRepositoryImpl chapterRepo;
  late LibraryRootRepositoryImpl rootRepo;
  late LibraryScanner scanner;
  late Directory tempDir;
  late String incomingPath;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    local = LibraryLocalDataSource(db);
    comicRepo = ComicRepositoryImpl(local);
    chapterRepo = ChapterRepositoryImpl(local);
    rootRepo = LibraryRootRepositoryImpl(local);
    tempDir = await Directory.systemTemp.createTemp('rescan_repro');
    incomingPath = '${tempDir.path}/sync_incoming';
    await Directory(incomingPath).create(recursive: true);
    scanner = LibraryScanner(
      fileSystem: const FileSystemServiceImpl(),
      comicRepository: comicRepo,
      chapterRepository: chapterRepo,
      libraryRootRepository: rootRepo,
    );
  });

  tearDown(() async {
    await db.close();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<LibraryRoot> addIncomingRoot() async {
    final added = await rootRepo.addRoot(incomingPath);
    return added.dataOrNull!;
  }

  /// 模拟 FileSyncServiceImpl._ensureComicRow + _finalizeChapterIfComplete
  /// 的 ZIP 章节落库行为（title 为空时 fallback 去 .zip 扩展名，
  /// 漫画行挂到 incoming 根目录，sourcePath = $incoming/$syncKey）
  Future<void> insertSyncedZipComic({
    required String syncKey,
    required String fileName,
    String remoteTitle = '',
  }) async {
    final fallbackTitle = remoteTitle.isNotEmpty
        ? remoteTitle
        : syncKey.toLowerCase().endsWith('.zip')
            ? syncKey.substring(0, syncKey.length - 4)
            : syncKey;
    final comicDir = Directory('$incomingPath/$syncKey')
      ..createSync(recursive: true);
    final zipFile = File('${comicDir.path}/$fileName')
      ..writeAsBytesSync(List.filled(1024, 1));

    final rootId = (await db.libraryRootDao.getAll())
            .where((r) => r.path == incomingPath)
            .firstOrNull
            ?.id ??
        (await db
                .into(db.libraryRoots)
                .insertReturning(
                  LibraryRootsCompanion.insert(
                      path: incomingPath, name: '同步漫画'),
                ))
            .id;

    final comicId = await db.into(db.comics).insert(
          ComicsCompanion.insert(
            title: fallbackTitle,
            sortKey: fallbackTitle,
            sourcePath: comicDir.path,
            libraryRootId: Value(rootId),
          ),
        );
    await db.into(db.chapters).insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: fileName,
            path: zipFile.path,
            sortKey: naturalSortKey(fileName),
            pageCount: const Value(0),
            fileSize: Value(1024),
          ),
        );
  }

  test('重扫不得清空同步漫画标题（目录名空字符串回归）', () async {
    const zipName =
        '[OrangeMaru (YD)] 紫の夢 (アイドルマスター シャイニーカラーズ) [汉化] [DL版].zip';
    const syncKey =
        '[orangemaru (yd)] 紫の夢 (アイドルマスター シャイニーカラーズ) [汉化] [dl版].zip';

    final root = await addIncomingRoot();
    await insertSyncedZipComic(syncKey: syncKey, fileName: zipName);

    // 同步刚完成时：标题 = fallback（去 .zip）
    var comics = await db.comicDao.getAll();
    expect(comics, hasLength(1));
    expect(
        comics.first.title, '[orangemaru (yd)] 紫の夢 (アイドルマスター シャイニーカラーズ) [汉化] [dl版]');

    // 自动重扫（incoming 目录变化触发）
    await for (final _ in scanner.scan(root)) {}

    comics = await db.comicDao.getAll();
    expect(comics, hasLength(1), reason: '重扫不应插入重复漫画行');
    expect(comics.first.title, isNotEmpty,
        reason: '重扫不得把标题覆盖成空字符串');
    expect(
        comics.first.title, '[orangemaru (yd)] 紫の夢 (アイドルマスター シャイニーカラーズ) [汉化] [dl版]');
  });

  test('远端原始标题（含大小写）在重扫后保持不变', () async {
    const zipName = 'My Comic.zip';
    const syncKey = 'my comic.zip';
    const remoteTitle = 'My Comic';

    final root = await addIncomingRoot();
    await insertSyncedZipComic(
      syncKey: syncKey,
      fileName: zipName,
      remoteTitle: remoteTitle,
    );

    await for (final _ in scanner.scan(root)) {}

    final comics = await db.comicDao.getAll();
    expect(comics, hasLength(1));
    expect(comics.first.title, remoteTitle,
        reason: '仅大小写差异（syncKey 小写化）不应覆盖远端标题');
  });

  test('重扫时目录内只有 .part 文件：漫画行不被误删 / 不产生空标题行', () async {
    final root = await addIncomingRoot();
    await insertSyncedZipComic(
      syncKey: 'mycomic.zip',
      fileName: 'MyComic.zip',
      remoteTitle: '我的漫画',
    );
    // 模拟另一次传输进行中：同根目录下有 .part 文件
    final partFile = File('$incomingPath/other/001.jpg.part');
    await partFile.create(recursive: true);
    partFile.writeAsBytesSync(List.filled(512, 1));

    await for (final _ in scanner.scan(root)) {}

    final comics = await db.comicDao.getAll();
    expect(comics, hasLength(1), reason: '.part 临时目录不应产生漫画行');
    // 扫描器是根目录内标题的最终来源：与文件名无关的远端标题
    // 会被目录名推导的标题替换（去 .zip），但绝不为空
    expect(comics.first.title, 'mycomic');

    // 章节元数据更新成功（updateChapter 缺 path 字段的回归）
    final chapters = await db.chapterDao.getByComic(comics.first.id);
    expect(chapters, hasLength(1));
    expect(chapters.first.title, 'MyComic');
    expect(chapters.first.pageCount, 0);
    expect(chapters.first.fileSize, 1024);
  });
}
