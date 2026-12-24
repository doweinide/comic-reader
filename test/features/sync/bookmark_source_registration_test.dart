import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/application/models/scan_models.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late AppDatabase db;
  late ProviderContainer container;
  final page = img.encodePng(img.Image(width: 2, height: 3));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('bookmark-source-');
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        managedStorageBaseDirProvider.overrideWithValue(temp),
        syncStorageBaseDirProvider.overrideWithValue(temp),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
    await temp.delete(recursive: true);
  });

  Future<void> receive(
    String comic,
    String chapter,
    String entry,
    int revision, {
    String? note,
    String? archiveDigest,
  }) async {
    final time = DateTime.utc(2026, 11, 1, 0, 0, revision);
    final event = SyncEvent(
      eventId: '$entry-$revision',
      deviceId: 'other',
      entityType: 'bookmark_entry',
      entityId: SyncKeys.pageAnnotationId(comic, chapter, 0, entryId: entry),
      operation: note == null ? SyncOperation.delete : SyncOperation.update,
      timestamp: time,
      payload: {
        'comicSyncKey': comic,
        'chapterSortKey': chapter,
        'page': 0,
        'entryId': entry,
        'archiveSha256': ?archiveDigest,
        'note': note,
        'changedAt': time.toIso8601String(),
      },
    );
    expect(
      await container.read(metadataSyncServiceProvider).applyRemoteEvent(event),
      isFalse,
    );
  }

  test('目录首次扫描重放缺失书签，包括乱序到达的更新和删除', () async {
    const name = '书 & 海';
    final kept = Bookmark.newEntryId();
    final deleted = Bookmark.newEntryId();
    await receive(name, name, kept, 2, note: '保留修改');
    await receive(name, name, kept, 1, note: '初版');
    await receive(name, name, deleted, 2);
    await receive(name, name, deleted, 1, note: '已移除');
    final root =
        (await container.read(libraryRootRepositoryProvider).addRoot(temp.path))
            .dataOrNull!;
    final book = await Directory('${temp.path}/$name').create();
    await File('${book.path}/1.png').writeAsBytes(page);
    final scan = await container.read(libraryScannerProvider).scan(root).last;
    expect(scan.phase, ScanPhase.completed, reason: scan.error);
    final comic = (await db.comicDao.getAll()).single;
    final marks =
        (await container.read(bookmarkRepositoryProvider).getByComic(comic.id))
            .dataOrNull!;
    expect(marks.map((mark) => (mark.entryId, mark.note)), [(kept, '保留修改')]);
    expect(await container.read(syncEventStoreProvider).countAll(), 4);
  });

  test('文件任务从合并中恢复，登记新章节并应用书签后才完成', () async {
    final comicDir = Directory(
      '${container.read(syncIncomingDirProvider).path}/series',
    );
    final dir = await Directory(
      '${comicDir.path}/next',
    ).create(recursive: true);
    final file = await File('${dir.path}/p.png').writeAsBytes(page);
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Series',
            sortKey: 'series',
            sourcePath: comicDir.path,
          ),
        );
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: 'First',
            sortKey: 'first',
            path: '${comicDir.path}/first',
          ),
        );
    final entry = Bookmark.newEntryId();
    await receive('series', 'next', entry, 1, note: '新章书签');
    final tasks = container.read(transferTaskStoreProvider);
    await tasks.insert(
      SyncTask(
        id: 'chapter-file',
        deviceId: 'other',
        type: SyncTaskType.fileTransfer,
        comicSyncKey: 'series',
        chapterSortKey: 'next',
        remoteRef: 'ref',
        fileName: 'p.png',
        targetPath: file.path,
        totalBytes: page.length,
        transferredBytes: page.length,
        state: SyncTaskState.merging,
      ),
    );
    await container.read(fileSyncServiceProvider).runPending();
    expect(
      (await tasks.getById('chapter-file'))?.state,
      SyncTaskState.completed,
    );
    final marks =
        (await container.read(bookmarkRepositoryProvider).getByComic(comicId))
            .dataOrNull!;
    expect(marks.single.entryId, entry);
    expect(marks.single.note, '新章书签');
  });

  test('同步的压缩包用本机页数显示进度，旧索引可在书架补齐', () async {
    const key = 'series.cbz';
    const chapterKey = 'edition';
    final dir = await Directory(
      '${container.read(syncIncomingDirProvider).path}/$key',
    ).create(recursive: true);
    final archive = Archive();
    for (var i = 1; i <= 4; i++) {
      archive.addFile(ArchiveFile.bytes('$i.png', page));
    }
    archive.addFile(ArchiveFile.bytes('.preview.png', page));
    final file = await File(
      '${dir.path}/$key',
    ).writeAsBytes(ZipEncoder().encodeBytes(archive));
    final metadata = container.read(metadataSyncServiceProvider);
    expect(
      await metadata.applyRemoteEvent(
        SyncEvent(
          eventId: 'archive-reading-position',
          deviceId: 'other',
          entityType: 'reading_progress',
          entityId: key,
          operation: SyncOperation.update,
          timestamp: DateTime.utc(2026, 11, 1),
          payload: const {'chapterSortKey': chapterKey, 'page': 1},
        ),
      ),
      isFalse,
    );

    await container
        .read(transferTaskStoreProvider)
        .insert(
          SyncTask(
            id: 'archive-file',
            deviceId: 'other',
            type: SyncTaskType.fileTransfer,
            comicSyncKey: key,
            chapterSortKey: chapterKey,
            remoteRef: 'ref',
            fileName: key,
            targetPath: file.path,
            state: SyncTaskState.merging,
          ),
        );
    await container.read(fileSyncServiceProvider).runPending();

    final repo = container.read(comicRepositoryProvider);
    final item = (await repo.watchComicList().first).single;
    expect(item.readingFraction, .5);
    final chapter = (await db.chapterDao.getByComic(item.comic.id)).single;
    final progress = await db.readingProgressDao.getByComic(item.comic.id);
    expect(chapter.pageCount, 4);
    expect(progress?.chapterId, chapter.id);
    expect(progress?.page, 1);

    // Simulate a book already received by a version that stored zero pages.
    await (db.update(db.chapters)..where((row) => row.id.equals(chapter.id)))
        .write(const ChaptersCompanion(pageCount: Value(0)));
    expect((await repo.watchComicList().first).single.readingFraction, isNull);
    final repair = container.listen(
      repairIncomingArchivePageCountsProvider,
      (_, _) {},
    );
    try {
      final repaired = await repo.watchComicList().firstWhere(
        (items) => items.single.readingFraction == .5,
      );
      expect(repaired.single.comic.id, item.comic.id);
      expect(await db.readingProgressDao.getByComic(item.comic.id), progress);
      expect(await container.read(syncEventStoreProvider).countAll(), 1);
    } finally {
      repair.close();
    }
  });

  test('单文件导入后马上显示在导入前收到的书签', () async {
    final archive = Archive()
      ..addFile(ArchiveFile('page.png', page.length, page));
    final bytes = ZipEncoder().encode(archive);
    final file = await File('${temp.path}/book.cbz').writeAsBytes(bytes);
    final key = '${sha256.convert(bytes)}.cbz';
    final entry = Bookmark.newEntryId();
    final scannedEntry = Bookmark.newEntryId();
    await receive(key, '0', entry, 1, note: '先到的书签');
    await receive(
      'book.cbz',
      'book',
      scannedEntry,
      1,
      note: '桌面扫描版书签',
      archiveDigest: sha256.convert(bytes).toString(),
    );
    final imported = await container.read(openComicFileProvider)(file.path);
    expect(
      imported.isSuccess,
      isTrue,
      reason: imported.failureOrNull?.displayMessage,
    );
    final marks =
        (await container
                .read(bookmarkRepositoryProvider)
                .getByComic(imported.dataOrNull!.id))
            .dataOrNull!;
    expect(
      {for (final mark in marks) mark.entryId: mark.note},
      {entry: '先到的书签', scannedEntry: '桌面扫描版书签'},
    );
    expect(await container.read(syncEventStoreProvider).countAll(), 2);
  });
}
