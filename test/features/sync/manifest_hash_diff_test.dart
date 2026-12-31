import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/saf_file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/library/data/local/page_color_index_store.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/library/data/services/library_index_identity_store.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/domain/entities/manifest.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/transfer/data/file_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_task_local_data_source.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';

import 'file_sync_test.dart' show MemoryTokenStore, FixedIdentityStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late Directory temp;
  late Directory source;
  late Directory incoming;
  late _ContentClient client;
  late _LocalManifest manifest;
  late FileSyncServiceImpl sync;
  late TransferTaskLocalDataSource taskStore;
  late int comicId;
  late int chapterId;
  final peer = Device(
    deviceId: 'server-device',
    name: 'remote',
    platform: DevicePlatform.macOS,
    pairStatus: PairStatus.paired,
    address: 'localhost:1',
  );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    temp = await Directory.systemTemp.createTemp('manifest_hash_diff');
    source = Directory('${temp.path}/local/comic-x/001')
      ..createSync(recursive: true);
    incoming = Directory('${temp.path}/incoming');
    await File('${source.path}/001.jpg').writeAsBytes([1, 2, 3]);
    await File('${source.path}/002.jpg').writeAsBytes([4, 5, 6]);
    for (final file in source.listSync().whereType<File>()) {
      await file.setLastModified(DateTime.fromMillisecondsSinceEpoch(100000));
    }
    comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Comic X',
            sortKey: 'comic x',
            sourcePath: source.parent.path,
          ),
        );
    chapterId = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '001',
            path: source.path,
            sortKey: '001',
            pageCount: const Value(2),
          ),
        );
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final tokens = MemoryTokenStore();
    await tokens.write(peer.deviceId, 'token');
    final devices = DeviceRepositoryImpl(DeviceLocalDataSource(db));
    await devices.upsertDevice(peer);
    final identity = FixedIdentityStore(storage);
    client = _ContentClient();
    manifest = _LocalManifest(db);
    taskStore = TransferTaskLocalDataSource(db);
    sync = FileSyncServiceImpl(
      db,
      client,
      tokens,
      devices,
      identity,
      taskStore,
      TransferServiceImpl(taskStore, client, tokens, devices, identity),
      manifest,
      incoming,
      chapterIdentity: LibraryIndexIdentityStore(db, ComicHashService(db)),
    );
  });

  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  test('图片使用名称、大小和修改时间，只有变更的页进入队列', () async {
    expect((await sync.diffWithRemote(peer, 'comic-x')).isEmpty, isTrue);
    await File(
      '${source.path}/001.jpg',
    ).setLastModified(DateTime.fromMillisecondsSinceEpoch(200000));
    final diff = await sync.diffWithRemote(peer, 'comic-x');
    expect(diff.toDownload.single.$2.name, '001.jpg');
    expect(client.hashRequests, isEmpty);
  });

  test('同名同大小 ZIP 匹配时不读内容、不请求对端 Hash，兼容旧端', () async {
    final file = File('${source.parent.path}/comic.cbz');
    await file.writeAsBytes([3, 2, 1]);
    await (db.update(db.chapters)..where((c) => c.id.equals(chapterId))).write(
      ChaptersCompanion(path: Value(file.path)),
    );
    client.archive = true;
    client.files
      ..clear()
      ..['comic.cbz'] = [1, 2, 3];
    await file.setLastModified(DateTime.fromMillisecondsSinceEpoch(300000));
    expect((await sync.diffWithRemote(peer, 'comic-x')).isEmpty, isTrue);
    await file.writeAsBytes([1]);
    expect(
      (await sync.diffWithRemote(peer, 'comic-x')).toDownload.single.$2.name,
      'comic.cbz',
    );
    expect(client.hashRequests, isEmpty);
  });

  test('已索引的同名等长压缩包摘要不同时显式拉取，不重算完整 Hash', () async {
    final file = await File(
      '${source.parent.path}/comic.cbz',
    ).writeAsBytes([3, 2, 1]);
    final stat = await file.stat();
    await (db.update(db.chapters)..where((c) => c.id.equals(chapterId))).write(
      ChaptersCompanion(path: Value(file.path), fileSize: Value(stat.size)),
    );
    await db
        .into(db.fileReferences)
        .insert(
          FileReferencesCompanion.insert(
            chapterId: chapterId,
            path: file.path,
            fileHash: Value('sha256-file:${'a' * 64}'),
          ),
        );
    client.archive = true;
    client.archiveDigest = 'b' * 64;
    client.files
      ..clear()
      ..['comic.cbz'] = [1, 2, 3];
    expect(
      (await sync.diffWithRemote(peer, 'comic-x')).toDownload.single.$2.name,
      'comic.cbz',
    );
    expect(client.hashRequests, isEmpty);
  });

  test('目录元数据进入文件清单，但不把无关文件暴露给同步端点', () async {
    final xml = await File(
      '${source.path}/ComicInfo.xml',
    ).writeAsString('<ComicInfo><Series>Test</Series></ComicInfo>');
    await File('${source.path}/private.txt').writeAsString('unrelated');
    final local = await manifest.localManifest('comic-x');
    expect(
      local!.chapters.single.files.map((file) => file.name),
      contains('ComicInfo.xml'),
    );
    expect(
      await manifest.resolveFileRef(
        ManifestBuilder.encodeFileRef(chapterId, 'ComicInfo.xml'),
      ),
      xml.path,
    );
    expect(
      await manifest.resolveFileRef(
        ManifestBuilder.encodeFileRef(chapterId, 'private.txt'),
      ),
      isNull,
    );
  });

  test('缺失和大小不同项无需同步前 Hash 请求', () async {
    await File('${source.path}/001.jpg').delete();
    await File('${source.path}/002.jpg').writeAsBytes([1]);
    final diff = await sync.diffWithRemote(peer, 'comic-x');
    expect(diff.toDownload, hasLength(2));
    expect(client.hashRequests, isEmpty);
  });

  test('接收后保留毫秒修改时间，重复同步无任务，同秒修改仍能识别', () async {
    client.modifiedAtMs = 100123;
    expect(
      await sync.planSync(
        peer: peer,
        strategy: FileSyncStrategy.wholeComic,
        comicSyncKey: 'comic-x',
      ),
      2,
    );
    expect(await sync.runPending(), (2, 0));
    expect((await sync.diffWithRemote(peer, 'comic-x')).isEmpty, isTrue);
    client.modifiedAtMs = 100456;
    expect(
      (await sync.diffWithRemote(peer, 'comic-x')).toDownload,
      hasLength(2),
    );
  });

  test('章节齐套检查只读取同书同章，任一任务暂停时阻止入库', () async {
    Future<void> add(
      String id,
      String book,
      String chapter,
      SyncTaskState state,
    ) => taskStore.insert(
      SyncTask(
        id: id,
        deviceId: peer.deviceId,
        type: SyncTaskType.fileTransfer,
        comicSyncKey: book,
        chapterSortKey: chapter,
        remoteRef: id,
        fileName: '$id.jpg',
        targetPath: '${incoming.path}/$id.jpg',
        state: state,
      ),
    );
    await add('a', 'x', '01', SyncTaskState.completed);
    await add('b', 'x', '01', SyncTaskState.paused);
    await add('c', 'y', '01', SyncTaskState.running);
    await add('d', 'x', '02', SyncTaskState.pending);
    expect(await taskStore.readyChapter('x', '01'), isEmpty);
    await taskStore.update(
      (await taskStore.getById('b'))!.copyWith(state: SyncTaskState.merging),
    );
    expect((await taskStore.readyChapter('x', '01')).map((t) => t.id), [
      'a',
      'b',
    ]);
  });

  test('内容更新保留源文件、未改页、章节 ID 与阅读进度', () async {
    await File('${source.path}/001.jpg').writeAsBytes([8, 8, 8]);
    await db.readingProgressDao.upsert(
      ReadingProgressesCompanion.insert(
        comicId: comicId,
        chapterId: Value(chapterId),
        page: const Value(1),
      ),
    );
    expect(
      await sync.planSync(
        peer: peer,
        strategy: FileSyncStrategy.wholeComic,
        comicSyncKey: 'comic-x',
      ),
      1,
    );
    expect(await sync.runPending(), (1, 0));
    final chapter = (await db.chapterDao.getByComic(comicId)).single;
    expect(chapter.id, chapterId);
    expect(chapter.path, '${incoming.path}/comic-x/001');
    expect(chapter.pageCount, 2);
    expect(await File('${chapter.path}/001.jpg').readAsBytes(), [1, 2, 3]);
    expect(await File('${chapter.path}/002.jpg').readAsBytes(), [4, 5, 6]);
    expect(await File('${source.path}/001.jpg').readAsBytes(), [8, 8, 8]);
    String revision(List<List<int>> pages) {
      final digests = [for (final p in pages) sha256.convert(p).toString()];
      return 'sha256-pages:${sha256.convert(utf8.encode(jsonEncode(digests)))}';
    }

    final receivedRevision = revision([
      [1, 2, 3],
      [4, 5, 6],
    ]);
    expect(
      (await PageColorIndexStore(db).chaptersAfter(0)).single.revision,
      receivedRevision,
    );
    expect(
      await ComicHashService(db).savedFingerprint(chapterId, chapter.path),
      receivedRevision,
    );
    final progress = await db.readingProgressDao.getByComic(comicId);
    expect(progress?.chapterId, chapterId);
    expect(progress?.page, 1);
    expect((await sync.diffWithRemote(peer, 'comic-x')).isEmpty, isTrue);
    await sync.clearFinishedTasks();
    expect(await taskStore.getAll(), isEmpty);
    await sync.clearAllTasks();
    final restored = (await db.chapterDao.getByComic(comicId)).single;
    expect(restored.id, chapterId);
    expect(restored.path, source.path);
    expect(
      (await PageColorIndexStore(db).chaptersAfter(0)).single.revision,
      revision([
        [8, 8, 8],
        [4, 5, 6],
      ]),
    );
    expect(await File('${source.path}/001.jpg').readAsBytes(), [8, 8, 8]);
    expect(
      (await db.readingProgressDao.getByComic(comicId))?.chapterId,
      chapterId,
    );
  });

  test('接收复合后缀 TAR.GZ 保留原文件并登记漫画页数与摘要', () async {
    final local = File('${incoming.path}/comic-x/chapter.TAR.GZ');
    await local.parent.create(recursive: true);
    final png = img.encodePng(img.Image(width: 2, height: 2));
    final tar = Archive()
      ..addFile(ArchiveFile.bytes('1.png', png))
      ..addFile(ArchiveFile.bytes('2.png', png));
    final bytes = gzip.encode(TarEncoder().encode(tar));
    await local.writeAsBytes(bytes);
    await taskStore.insert(
      SyncTask(
        id: 'tgz-merge',
        deviceId: peer.deviceId,
        type: SyncTaskType.fileTransfer,
        comicSyncKey: 'comic-x',
        chapterSortKey: 'chapter',
        remoteRef: 'remote',
        fileName: 'chapter.TAR.GZ',
        targetPath: local.path,
        state: SyncTaskState.merging,
      ),
    );
    await sync.runPending();
    expect(
      (await taskStore.getById('tgz-merge'))?.state,
      SyncTaskState.completed,
    );
    final chapter = (await PageColorIndexStore(db).chaptersAfter(0)).single;
    expect(chapter.path, local.path);
    expect(chapter.pageCount, 2);
    expect(chapter.revision, 'sha256-file:${sha256.convert(bytes)}');
  });

  test('接收 PDF 按单文件登记摘要，并从本机副本读取物理页数', () async {
    const channel = MethodChannel('comic_reader/pdf');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final local = File('${incoming.path}/comic-x/chapter.pdf');
    await local.parent.create(recursive: true);
    await local.writeAsString('mock pdf');
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pageCount');
      expect(call.arguments['path'], local.path);
      return 17;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await taskStore.insert(
      SyncTask(
        id: 'pdf-merge',
        deviceId: peer.deviceId,
        type: SyncTaskType.fileTransfer,
        comicSyncKey: 'comic-x',
        chapterSortKey: 'chapter',
        remoteRef: 'remote',
        fileName: 'chapter.pdf',
        targetPath: local.path,
        state: SyncTaskState.merging,
      ),
    );
    await sync.runPending();
    expect(
      (await taskStore.getById('pdf-merge'))?.state,
      SyncTaskState.completed,
    );
    final chapter = (await PageColorIndexStore(db).chaptersAfter(0)).single;
    expect(chapter.path, local.path);
    expect(chapter.pageCount, 17);
    expect(
      chapter.revision,
      'sha256-file:${sha256.convert(await local.readAsBytes())}',
    );
  });

  test('中断合并恢复后压缩包直接使用与扫描器一致的章节指纹', () async {
    final bytes = ZipEncoder().encodeBytes(
      Archive()..addFile(
        ArchiveFile.bytes(
          '001.png',
          img.encodePng(
            img.Image(width: 1, height: 1)..clear(img.ColorRgb8(51, 136, 255)),
          ),
        ),
      ),
    );
    final remote = File('${source.parent.path}/chapter.cbz');
    await remote.writeAsBytes(bytes);
    final local = File('${incoming.path}/comic-x/chapter.cbz');
    await local.parent.create(recursive: true);
    await remote.copy(local.path);
    await taskStore.insert(
      SyncTask(
        id: 'archive-merge',
        deviceId: peer.deviceId,
        type: SyncTaskType.fileTransfer,
        comicSyncKey: 'comic-x',
        chapterSortKey: 'chapter',
        remoteRef: 'old-transfer',
        fileName: 'chapter.cbz',
        targetPath: local.path,
        state: SyncTaskState.merging,
      ),
    );

    await sync.runPending();

    final task = await taskStore.getById('archive-merge');
    expect(task?.state, SyncTaskState.completed);
    expect(task?.error, isNull);
    final expected = await ComicHashService(db).fingerprintPath(remote.path);
    final colors = PageColorIndexStore(db);
    final chapter = (await colors.chaptersAfter(0)).single;
    expect(chapter.path, local.path);
    expect(chapter.revision, 'sha256-file:${sha256.convert(bytes)}');
    expect(chapter.revision, expected);
    expect(chapter.pageCount, 1);
    final edition = PageColorEdition(revision: expected!, pageCount: 1);
    expect(await colors.missingColorPages(edition, afterPage: -1), [0]);
    expect(
      await colors.importColorPages(edition, {
        0: BookmarkImagePalette(const [
          BookmarkImageSwatch(rgb: 0x3388ff, fraction: 1),
        ]),
      }),
      1,
    );
    expect(await colors.listColorEditions(), [edition]);
  });

  test('队列回收中断校验与未知旧状态，跳过其他设备的终态任务', () async {
    for (final name in client.files.keys) {
      await File('${source.path}/$name').writeAsBytes([8, 8, 8]);
    }
    expect(
      await sync.planSync(
        peer: peer,
        strategy: FileSyncStrategy.wholeComic,
        comicSyncKey: 'comic-x',
      ),
      2,
    );
    final tasks = await taskStore.getAll();
    final legacy = tasks.singleWhere((task) => task.fileName == '001.jpg');
    final verifying = tasks.singleWhere((task) => task.fileName == '002.jpg');
    await db.transferTaskDao.updateState(legacy.id, state: 'legacy-state');
    await taskStore.update(verifying.copyWith(state: SyncTaskState.verifying));
    await taskStore.insert(
      SyncTask(
        id: 'history',
        deviceId: 'other-peer',
        type: SyncTaskType.fileTransfer,
        comicSyncKey: 'history',
        remoteRef: 'history',
        fileName: 'history.cbz',
        targetPath: '${temp.path}/history.cbz',
        state: SyncTaskState.completed,
      ),
    );

    final pending = await taskStore.getByStates(const {SyncTaskState.pending});
    expect(pending.single.id, legacy.id);
    expect(pending.single.state, SyncTaskState.pending);
    expect(await taskStore.getPendingDeviceIds(), {peer.deviceId});
    expect(await sync.runPending(), (2, 0));
    expect(await taskStore.getPendingDeviceIds(), isEmpty);
    expect(
      (await taskStore.getById('history'))?.state,
      SyncTaskState.completed,
    );
    final chapter = (await db.chapterDao.getByComic(comicId)).single;
    expect(await File('${chapter.path}/001.jpg').readAsBytes(), [1, 2, 3]);
    expect(await File('${chapter.path}/002.jpg').readAsBytes(), [4, 5, 6]);
  });

  test('清空同步缓存保留上传任务的用户源文件', () async {
    final file = File('${source.path}/001.jpg');
    await taskStore.insert(
      SyncTask(
        id: 'upload',
        deviceId: peer.deviceId,
        type: SyncTaskType.fileTransfer,
        direction: TransferDirection.upload,
        comicSyncKey: 'comic-x',
        chapterSortKey: '001',
        fileName: '001.jpg',
        remoteRef: 'upload-ref',
        targetPath: file.path,
      ),
    );
    await sync.clearAllTasks();
    expect(await file.readAsBytes(), [1, 2, 3]);
    expect(await taskStore.getAll(), isEmpty);
    expect(await db.chapterDao.getByComic(comicId), hasLength(1));
  });

  test('清理队列保留仅同步入库的漫画、页文件、书签和阅读进度', () async {
    await db.comicDao.remove(comicId);
    await sync.planSync(
      peer: peer,
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'comic-x',
    );
    expect(await sync.runPending(), (2, 0));
    final comic = (await db.comicDao.getAll()).single;
    final chapter = (await db.chapterDao.getByComic(comic.id)).single;
    final bookmarks = BookmarkLocalStore(db);
    final mark = await bookmarks.save(
      Bookmark(
        id: 0,
        comicId: comic.id,
        chapterId: chapter.id,
        page: 0,
        entryId: Bookmark.newEntryId(),
        note: '保留我的笔记',
      ),
    );
    await db.comicFavoritePageDao.addPage(
      comicId: comic.id,
      chapterId: chapter.id,
      page: 1,
    );
    await db.readingProgressDao.upsert(
      ReadingProgressesCompanion.insert(
        comicId: comic.id,
        chapterId: Value(chapter.id),
        page: const Value(1),
      ),
    );
    final part = await File('${chapter.path}/003.jpg.part').writeAsBytes([1]);
    final unindexed = File('${incoming.path}/staged/book.cbz');
    await unindexed.create(recursive: true);
    await taskStore.insert(
      SyncTask(
        id: 'staged',
        deviceId: peer.deviceId,
        type: SyncTaskType.fileTransfer,
        comicSyncKey: 'staged',
        chapterSortKey: '0',
        fileName: 'book.cbz',
        remoteRef: 'staged',
        targetPath: unindexed.path,
        state: SyncTaskState.failed,
      ),
    );
    await sync.clearAllTasks();
    await sync.clearAllTasks();
    expect(await taskStore.getAll(), isEmpty);
    expect(await part.exists(), isFalse);
    expect(await unindexed.parent.exists(), isFalse);
    expect((await db.comicDao.getAll()).single.id, comic.id);
    expect((await db.chapterDao.getByComic(comic.id)).single.id, chapter.id);
    expect(
      (await bookmarks.getAt(
        comic.id,
        chapter.id,
        0,
        entryId: mark.entryId,
      ))?.note,
      '保留我的笔记',
    );
    expect(
      (await db.comicFavoritePageDao.getByComic(comic.id)).single.chapterId,
      chapter.id,
    );
    expect(
      (await db.readingProgressDao.getByComic(comic.id))?.chapterId,
      chapter.id,
    );
    expect(await File('${chapter.path}/001.jpg').readAsBytes(), [1, 2, 3]);
    expect(await File('${chapter.path}/002.jpg').readAsBytes(), [4, 5, 6]);
  });

  test('原目录缺少部分页时，清理队列保留合并版本及其章节 ID', () async {
    await File('${source.path}/002.jpg').delete();
    await sync.planSync(
      peer: peer,
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'comic-x',
    );
    expect(await sync.runPending(), (1, 0));
    final path = (await db.chapterDao.getByComic(comicId)).single.path;
    await sync.clearFinishedTasks();
    await sync.clearAllTasks();
    final chapter = (await db.chapterDao.getByComic(comicId)).single;
    expect(chapter.id, chapterId);
    expect(chapter.path, path);
    expect(await File('$path/002.jpg').readAsBytes(), [4, 5, 6]);
  });

  test('不可随机读的 SAF 压缩包保留冲突，不物化或读取完整文件', () async {
    const channel = MethodChannel('comic_reader/saf');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return null;
    });
    try {
      final builder = ManifestBuilder(db, SafFileSystemService());
      await expectLater(
        builder.sampleHashPath('content://documents/book.cbz'),
        throwsA(
          isA<SyncHttpException>().having((e) => e.statusCode, 'status', 409),
        ),
      );
      expect(methods, ['sampleHashFile']);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test('真实 SAF 服务内容校验使用强制读取通道，绕过旧元数据缓存', () async {
    const channel = MethodChannel('comic_reader/saf');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      expect(call.arguments['uri'], 'content://documents/current.jpg');
      return sha256.convert([9, 8, 7]).toString();
    });
    try {
      final builder = ManifestBuilder(db, SafFileSystemService());
      expect(
        await builder.hashPath('content://documents/current.jpg'),
        sha256.convert([9, 8, 7]).toString(),
      );
      expect(methods, ['hashFile']);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test('远端缺失章仅报告，保留本地数据', () async {
    client.emptyRemote = true;
    final diff = await sync.diffWithRemote(peer, 'comic-x');
    expect(diff.remoteMissing, ['001']);
    expect(await File('${source.path}/001.jpg').exists(), isTrue);
    expect(await db.chapterDao.getByComic(comicId), hasLength(1));
  });

  test('远端文件路径穿越在写任务前整批拒绝', () async {
    client.unsafeName = '../outside.jpg';
    await expectLater(
      sync.planSync(
        peer: peer,
        strategy: FileSyncStrategy.wholeComic,
        comicSyncKey: 'comic-x',
      ),
      throwsStateError,
    );
    expect(await taskStore.getAll(), isEmpty);
  });

  test('SAF 内容通过 cacheFile 流式计算，不能把 Uri 直接传给 File', () async {
    final uri = 'content://documents/comic/001.jpg';
    final fs = _CachedSafFileSystem(uri, '${source.path}/001.jpg');
    await (db.update(db.chapters)..where((t) => t.id.equals(chapterId))).write(
      ChaptersCompanion(path: Value(uri)),
    );
    final hash = await ManifestBuilder(
      db,
      fs,
    ).chapterFileHashes('comic-x', '001', {'001.jpg'});
    expect(hash['001.jpg'], sha256.convert([1, 2, 3]).toString());
    expect(fs.cacheCalls, 1);
  });
}

class _LocalManifest extends ManifestBuilder {
  _LocalManifest(super.db);

  @override
  Future<String> hashPath(String path) async {
    fail('规划阶段读取了完整文件: $path');
  }
}

class _ContentClient extends SyncClient {
  int modifiedAtMs = 100000;
  bool archive = false;
  String? archiveDigest;
  bool emptyRemote = false;
  String? unsafeName;
  final hashRequests = <String>[];
  final files = <String, List<int>>{
    '001.jpg': [1, 2, 3],
    '002.jpg': [4, 5, 6],
  };

  @override
  Future<ComicManifest> fetchManifest({
    required String address,
    required String token,
    required String selfDeviceId,
    required String comicSyncKey,
    String? privacyPassword,
  }) async => ComicManifest(
    syncKey: comicSyncKey,
    title: 'Comic X',
    chapters: emptyRemote
        ? []
        : [
            ChapterManifestEntry(
              sortKey: '001',
              title: '001',
              isDirectory: !archive,
              files: [
                for (final entry in files.entries)
                  FileManifestEntry(
                    name: unsafeName ?? entry.key,
                    size: entry.value.length,
                    modifiedAtMs: modifiedAtMs,
                    ref: entry.key,
                    indexedArchiveDigest: archiveDigest,
                  ),
              ],
            ),
          ],
  );

  @override
  Future<String> fetchFileHash({
    required String address,
    required String token,
    required String selfDeviceId,
    required String ref,
    String? privacyPassword,
  }) async {
    hashRequests.add(ref);
    fail('规划阶段请求了完整文件 Hash: $ref');
  }

  @override
  Future<DownloadStreamResult> downloadStream({
    required String address,
    required String token,
    required String selfDeviceId,
    required String ref,
    int start = 0,
    String? privacyPassword,
    CancelToken? cancelToken,
  }) async => DownloadStreamResult(
    statusCode: start > 0 ? 206 : 200,
    totalSize: files[ref]!.length,
    bytes: Stream.value(Uint8List.fromList(files[ref]!.sublist(start))),
  );
}

class _CachedSafFileSystem extends FileSystemServiceImpl {
  _CachedSafFileSystem(this.uri, this.localPath);
  final String uri;
  final String localPath;
  int cacheCalls = 0;

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async => [
    FileEntry(name: '001.jpg', path: uri, type: FileEntryType.image, size: 3),
  ];

  @override
  Future<FileEntry?> stat(String path) async =>
      FileEntry(name: '001.jpg', path: uri, type: FileEntryType.image, size: 3);

  @override
  Future<String> cacheFile(String path) async {
    expect(path, uri);
    cacheCalls++;
    return localPath;
  }
}
