import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' as codec;
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/sync/application/library_merge_service.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/data/sync_round_coordinator.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/transfer/data/file_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_task_local_data_source.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';

import 'metadata_sync_e2e_test.dart' show SyncNode, createNode;

/// Both real HTTP handlers are reached through Dio without binding LAN ports.
class _Peers implements HttpClientAdapter {
  final routes = <String, Router>{};
  bool legacy = false;
  bool dropRoundAnnouncements = false;
  bool disconnectDuringDownload = false;
  bool omitFileHash = false;
  Completer<void>? holdHash;
  var downloadRequests = 0;
  var libraryRequests = 0;
  var fullHashRequests = 0;
  final downloadRanges = <String?>[];
  final resumeStatuses = <int>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    if (options.uri.path == '/file/download') {
      downloadRanges.add(options.headers['range'] as String?);
    }
    if (options.uri.path == '/sync/library') libraryRequests++;
    if (options.uri.path == '/file/hash' &&
        options.uri.queryParameters['mode'] != 'sampled') {
      fullHashRequests++;
    }
    if (options.uri.path == '/file/hash' && holdHash != null) {
      holdHash!.complete();
      await cancel;
      throw StateError('校验请求已被中止');
    }
    if (options.uri.path == '/file/download') downloadRequests++;
    if (omitFileHash && options.uri.path == '/file/hash') {
      return ResponseBody.fromString(
        '{"hash":""}',
        200,
        headers: {
          'content-type': ['application/json'],
        },
      );
    }
    if (legacy && options.uri.path == '/sync/library/receive') {
      return ResponseBody.fromString('Not Found', 404);
    }
    if (dropRoundAnnouncements && options.uri.path == '/sync/round') {
      return ResponseBody.fromString('Service Unavailable', 503);
    }
    final response = await routes[options.uri.host]!.call(
      shelf.Request(
        options.method,
        options.uri,
        headers: options.headers.map((k, v) => MapEntry(k, '$v')),
        body: body,
      ),
    );
    if (options.uri.path == '/sync/transfers/resume') {
      resumeStatuses.add(response.statusCode);
    }
    final stream =
        disconnectDuringDownload && options.uri.path == '/file/download'
        ? response
              .read()
              .map((bytes) => Uint8List.fromList(bytes.take(2).toList()))
              .take(1)
        : response.read().map(Uint8List.fromList);
    return ResponseBody(
      stream,
      response.statusCode,
      headers: response.headers.map((k, v) => MapEntry(k, [v])),
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SyncNode a;
  late SyncNode b;
  late Directory temp;
  late FileSyncServiceImpl filesA;
  late FileSyncServiceImpl filesB;
  late _Peers transport;
  final centers =
      <
        String,
        ({
          SyncClient client,
          SyncActivityStore history,
          LibraryMergeService merge,
        })
      >{};

  Device peer(SyncNode node) => Device(
    deviceId: node.deviceId,
    address: '${node.deviceId}:1234',
    name: node.deviceId,
    platform: DevicePlatform.macOS,
    pairStatus: PairStatus.paired,
  );

  Future<FileSyncServiceImpl> wire(SyncNode self, SyncNode other) async {
    await self.tokenStore.write(other.deviceId, 'token');
    await self.deviceRepository.upsertDevice(peer(other));
    final dio = Dio(BaseOptions(validateStatus: (_) => true))
      ..httpClientAdapter = transport;
    addTearDown(() => dio.close(force: true));
    final client = SyncClient(dio: dio);
    final tasks = TransferTaskLocalDataSource(self.db);
    final manifests = ManifestBuilder(self.db);
    final incoming = Directory('${temp.path}/${self.deviceId}/incoming');
    final files = FileSyncServiceImpl(
      self.db,
      client,
      self.tokenStore,
      self.deviceRepository,
      self.identity,
      tasks,
      TransferServiceImpl(
        tasks,
        client,
        self.tokenStore,
        self.deviceRepository,
        self.identity,
        maxRetries: 0,
      ),
      manifests,
      incoming,
    );
    final history = SyncActivityStore();
    final rounds = SyncRoundCoordinator(
      history,
      tasks.rotateHistory,
      (peerId, notice) => client.publishRound(
        address: peer(other).address!,
        token: 'token',
        selfDeviceId: self.deviceId,
        notice: notice,
      ),
    );
    final metadata = MetadataSyncServiceImpl(
      self.db,
      self.eventStore,
      self.tokenStore,
      self.deviceRepository,
      self.identity,
      client,
      200,
      null,
      null,
      history,
    );
    addTearDown(metadata.dispose);
    addTearDown(history.dispose);
    addTearDown(rounds.dispose);
    centers[self.deviceId] = (
      client: client,
      history: history,
      merge: LibraryMergeService(
        metadata: metadata,
        files: files,
        activities: history,
        rounds: rounds,
      ),
    );
    final router = Router();
    SyncRoutes(
      db: self.db,
      eventStore: self.eventStore,
      tokenStore: self.tokenStore,
      syncService: metadata,
      activityStore: history,
      rounds: rounds,
      manifestBuilder: manifests,
      incomingDir: incoming,
      localStorage: LocalStorage(await SharedPreferences.getInstance()),
      receiveMissingComic: files.receiveMissingComic,
      resumeTransfers: (peer) =>
          files.resumePeerTransfers(peer, includePaused: true),
    ).mount(router);
    transport.routes[self.deviceId] = router;
    return files;
  }

  Future<void> seed(
    SyncNode node,
    String key,
    Map<String, Map<String, int>> chapters, {
    bool private = false,
  }) async {
    final root = Directory('${temp.path}/${node.deviceId}/source/$key');
    final comic = await node.db
        .into(node.db.comics)
        .insert(
          ComicsCompanion.insert(
            title: key,
            sortKey: key,
            sourcePath: root.path,
            isPrivate: Value(private),
          ),
        );
    for (final chapter in chapters.entries) {
      final dir = await Directory(
        '${root.path}/${chapter.key}',
      ).create(recursive: true);
      for (final page in chapter.value.entries) {
        final file = await File(
          '${dir.path}/${page.key}.png',
        ).writeAsBytes([page.value]);
        await file.setLastModified(
          DateTime.fromMillisecondsSinceEpoch(100000 * page.value),
        );
      }
      await node.db
          .into(node.db.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: comic,
              title: chapter.key,
              sortKey: chapter.key,
              path: dir.path,
            ),
          );
    }
  }

  Future<File> archive(
    SyncNode node,
    String filename,
    String chapterKey,
    List<int> bytes, {
    String? indexedDigest,
    String directory = 'archives',
    bool private = false,
  }) async {
    final dir = await Directory(
      '${temp.path}/${node.deviceId}/$directory',
    ).create(recursive: true);
    final file = await File('${dir.path}/$filename').writeAsBytes(bytes);
    final comicId = await node.db
        .into(node.db.comics)
        .insert(
          ComicsCompanion.insert(
            title: filename,
            sortKey: filename,
            sourcePath: file.path,
            isPrivate: Value(private),
          ),
        );
    final chapterId = await node.db
        .into(node.db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: filename,
            sortKey: chapterKey,
            path: file.path,
            fileSize: Value(bytes.length),
          ),
        );
    final digest = indexedDigest ?? sha256.convert(bytes).toString();
    await node.db.fileReferenceDao.upsert(
      FileReferencesCompanion.insert(
        chapterId: chapterId,
        path: file.path,
        fileSize: Value(bytes.length),
        fileHash: Value('sha256-file:$digest'),
      ),
    );
    return file;
  }

  Future<Map<String, int>> contents(SyncNode node, String key) async {
    final comic = (await node.db.comicDao.getAll()).singleWhere(
      (row) => row.title == key,
    );
    final result = <String, int>{};
    for (final chapter in await node.db.chapterDao.getByComic(comic.id)) {
      await for (final file in Directory(chapter.path).list()) {
        if (file is File && file.path.endsWith('.png')) {
          result['${chapter.sortKey}/${file.uri.pathSegments.last}'] =
              (await file.readAsBytes()).single;
        }
      }
    }
    return result;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    a = await createNode('first', withServer: false);
    b = await createNode('second', withServer: false);
    temp = await Directory.systemTemp.createTemp('two-way-comic-merge');
    transport = _Peers();
    filesA = await wire(a, b);
    filesB = await wire(b, a);
  });
  tearDown(() async {
    await a.syncService.dispose();
    await b.syncService.dispose();
    await a.close();
    await b.close();
    await temp.delete(recursive: true);
  });

  test('首次配对同步在续传轮次未送达时仍自动交换阅读数据和双向文件', () async {
    await a.local().insertCollection('首次同步收藏夹');
    await seed(a, 'from-first', {
      '1': {'a': 1},
    });
    await seed(b, 'from-second', {
      '1': {'b': 2},
    });
    transport.dropRoundAnnouncements = true;

    await centers[a.deviceId]!.merge.syncNewPairing(
      b.deviceId,
      () async => peer(b),
    );

    expect(transport.resumeStatuses, [409]);
    expect(await b.db.collectionDao.getByName('首次同步收藏夹'), isNotNull);
    await Future.wait([
      for (final node in [a, b])
        TransferTaskLocalDataSource(node.db)
            .watchAll()
            .firstWhere(
              (tasks) => tasks.singleOrNull?.state == SyncTaskState.completed,
            )
            .timeout(const Duration(seconds: 3)),
    ]);
    expect(transport.downloadRequests, 2);
  });

  test(
    'a dropped response persists its partial file and automatic recovery requests only the remaining bytes',
    () async {
      await archive(b, 'volume.zip', '0', [3, 5, 7, 9, 11, 13]);
      await filesA.planSync(
        peer: peer(b),
        strategy: FileSyncStrategy.wholeComic,
        comicSyncKey: 'volume.zip',
      );
      transport.disconnectDuringDownload = true;
      await filesA.runPending();
      final store = TransferTaskLocalDataSource(a.db);
      final partial = (await store.getAll()).single;
      expect(partial.state, SyncTaskState.paused);
      expect(partial.error, SyncTask.waitingForConnection);
      expect(await File('${partial.targetPath}.part').readAsBytes(), [3, 5]);
      transport.disconnectDuringDownload = false;
      expect(await filesA.resumePeerTransfers(b.deviceId), 1);
      await filesA.runPending();
      final done = (await store.getAll()).single;
      expect(done.id, partial.id);
      expect(done.state, SyncTaskState.completed);
      expect(await File(done.targetPath).readAsBytes(), [3, 5, 7, 9, 11, 13]);
      expect(transport.downloadRanges, [null, 'bytes=2-']);
      expect(transport.libraryRequests, 0);
    },
  );

  test(
    'either device can continue both queues using the original task IDs and offsets without a library request',
    () async {
      final originals = <String>[];
      for (final (owner, other, files) in [(a, b, filesA), (b, a, filesB)]) {
        final name = '${other.deviceId}.zip';
        await archive(other, name, '0', [10, 20, 30, 40, owner == a ? 50 : 60]);
        expect(
          await files.planSync(
            peer: peer(other),
            strategy: FileSyncStrategy.wholeComic,
            comicSyncKey: name,
          ),
          1,
        );
        final store = TransferTaskLocalDataSource(owner.db);
        final task = (await store.getAll()).single;
        originals.add(task.id);
        final part = File('${task.targetPath}.part');
        await part.parent.create(recursive: true);
        await part.writeAsBytes([10, 20]);
        await store.update(
          task.copyWith(state: SyncTaskState.paused, transferredBytes: 2),
        );
      }
      final catalogs = transport.libraryRequests;
      expect(
        await filesB.resumePeerTransfers(
          a.deviceId,
          includePaused: true,
          notifyPeer: true,
        ),
        2,
      );
      await Future.wait([filesA.runPending(), filesB.runPending()]);
      for (final (i, node) in [a, b].indexed) {
        final task = (await TransferTaskLocalDataSource(
          node.db,
        ).getAll()).single;
        expect(task.id, originals[i]);
        expect(task.state, SyncTaskState.completed);
        expect(await File(task.targetPath).readAsBytes(), [
          10,
          20,
          30,
          40,
          node == a ? 50 : 60,
        ]);
      }
      expect(transport.downloadRanges, ['bytes=2-', 'bytes=2-']);
      expect(transport.libraryRequests, catalogs);
    },
  );

  test(
    'reconnection resumes network pauses and leaves an explicit pause untouched',
    () async {
      final store = TransferTaskLocalDataSource(a.db);
      for (final name in ['network.zip', 'manual.zip']) {
        await archive(b, name, '0', [1, 2, 3]);
        await filesA.planSync(
          peer: peer(b),
          strategy: FileSyncStrategy.wholeComic,
          comicSyncKey: name,
        );
      }
      await filesA.pauseAll(networkInterrupted: true);
      final manual = (await store.getAll()).singleWhere(
        (t) => t.comicSyncKey == 'manual.zip',
      );
      await store.update(manual.copyWith(clearError: true));
      expect(await filesA.resumePeerTransfers(b.deviceId), 1);
      await filesA.runPending();
      final tasks = await store.getAll();
      expect(
        tasks.singleWhere((t) => t.id == manual.id).state,
        SyncTaskState.paused,
      );
      expect(
        tasks.singleWhere((t) => t.id != manual.id).state,
        SyncTaskState.completed,
      );
      expect(transport.libraryRequests, 0);
    },
  );

  test(
    'one full merge preserves both libraries, including chapters and pages unique to either peer',
    () async {
      await seed(a, 'only-a', {
        '1': {'a': 10},
      });
      await seed(b, 'only-b', {
        '1': {'b': 11},
      });
      await seed(a, 'private-a', {
        '1': {'hidden': 12},
      }, private: true);
      await seed(b, 'private-b', {
        '1': {'hidden': 13},
      }, private: true);
      await seed(a, 'shared', {
        '1': {'a': 1, 'common': 2},
        '2': {'a': 3},
      });
      await seed(b, 'shared', {
        '1': {'b': 4, 'common': 5},
        '3': {'b': 6},
      });

      expect(
        await filesA.planSync(
          peer: peer(b),
          strategy: FileSyncStrategy.allComics,
        ),
        7,
      );
      await Future.wait([filesA.runPending(), filesB.runPending()]);
      for (final node in [a, b]) {
        expect(
          (await node.db.comicDao.getAll()).map((c) => c.title),
          unorderedEquals([
            'shared',
            'only-a',
            'only-b',
            node == a ? 'private-a' : 'private-b',
          ]),
        );
        expect(await contents(node, 'only-a'), {'1/a.png': 10});
        expect(await contents(node, 'only-b'), {'1/b.png': 11});
        expect(await contents(node, 'shared'), {
          '1/a.png': 1,
          '1/common.png': 5,
          '2/a.png': 3,
          '1/b.png': 4,
          '3/b.png': 6,
        });
      }
      expect(
        await filesB.planSync(
          peer: peer(a),
          strategy: FileSyncStrategy.allComics,
        ),
        0,
      );
      expect(
        await filesA.planSync(
          peer: peer(b),
          strategy: FileSyncStrategy.allComics,
        ),
        0,
      );
    },
  );

  test('远端计算摘要期间断网会中止请求，恢复后无需重传文件', () async {
    await archive(b, '等待校验.zip', '0', [5]);
    await filesA.planSync(peer: peer(b), strategy: FileSyncStrategy.allComics);
    final waiting = transport.holdHash = Completer<void>();
    final transfer = filesA.runPending();
    await waiting.future.timeout(const Duration(seconds: 5));
    await filesA.pauseAll(networkInterrupted: true);
    await transfer.timeout(const Duration(seconds: 5));
    final store = TransferTaskLocalDataSource(a.db);
    final task = (await store.getAll()).single;
    expect(task.error, SyncTask.waitingForConnection);
    expect(await File('${task.targetPath}.part').readAsBytes(), [5]);
    transport.holdHash = null;
    await filesA.resumePeerTransfers(b.deviceId);
    await filesA.runPending();
    expect((await store.getById(task.id))!.state, SyncTaskState.completed);
    expect(transport.downloadRequests, 1);
  });

  test('文件已经收完而摘要暂缺时保留断点，重试只校验并入库', () async {
    final original = await archive(b, '来自手机.zip', '0', [7]);
    transport.omitFileHash = true;
    expect(
      await filesA.planSync(
        peer: peer(b),
        strategy: FileSyncStrategy.allComics,
      ),
      1,
    );
    await filesA.runPending();
    final store = TransferTaskLocalDataSource(a.db);
    final task = (await store.getAll()).single;
    expect(task.state.name, 'failed');
    expect(await File('${task.targetPath}.part').readAsBytes(), [7]);
    expect(await a.db.comicDao.getAll(), isEmpty);
    expect(transport.downloadRequests, 1);

    transport.omitFileHash = false;
    await filesA.resumeAll();
    await filesA.runPending();
    expect((await store.getById(task.id))!.state.name, 'completed');
    expect(
      await File(task.targetPath).readAsBytes(),
      await original.readAsBytes(),
    );
    expect(transport.downloadRequests, 1);
  });

  test(
    'desktop sync receives a mobile collection and keeps each book’s newer progress',
    () async {
      final phone = centers[a.deviceId]!;
      final desktop = centers[b.deviceId]!;
      await seed(a, 'from-phone', {
        '1': {'a': 1},
      });
      await seed(b, 'from-desktop', {
        '1': {'b': 2},
      });
      final first = await phone.merge.merge([peer(b)]);
      expect(first.failedDevices, isEmpty);
      expect(first.createdTasks, 2);
      await Future.wait([filesA.runPending(), filesB.runPending()]);
      final firstRound = phone.history.roundByDevice[b.deviceId];
      expect(firstRound, isNotNull);
      expect(desktop.history.roundByDevice[a.deviceId], firstRound);
      for (final (node, other) in [(a, b), (b, a)]) {
        final files = await centers[node.deviceId]!.client.fetchTransferStatus(
          address: peer(other).address!,
          token: 'token',
          selfDeviceId: node.deviceId,
          roundId: firstRound,
        );
        final local = await TransferTaskLocalDataSource(other.db).getAll();
        expect(files!.single.id, local.single.id);
        expect(files.single.state.name, 'completed');
      }
      final previous = {
        ...phone.history.activities,
        ...desktop.history.activities,
      }.map((r) => r.id).toSet();
      final earlier = DateTime.utc(2026, 11, 25, 4, 0, 0, 100);
      final later = DateTime.utc(2026, 11, 25, 4, 0, 0, 200);
      final folder = await a.local().insertCollection('周末阅读');
      for (final node in [a, b]) {
        for (final comic in await node.db.comicDao.getAll()) {
          final readHereLater = (comic.title == 'from-phone') == (node == a);
          final chapter = (await node.db.chapterDao.getByComic(
            comic.id,
          )).single;
          await node.local().saveProgress(
            ReadingProgress(
              comicId: comic.id,
              chapterId: chapter.id,
              page: readHereLater ? 2 : 5,
              updatedAt: readHereLater ? later : earlier,
            ),
          );
          if (node == a) {
            await a.local().addComicToCollection(folder.id, comic.id);
          }
        }
      }
      final second = await desktop.merge.merge([peer(a)]);
      expect(second.failedDevices, isEmpty);
      expect(second.createdTasks, 0);
      final next = desktop.history.roundByDevice[a.deviceId];
      expect(next, isNot(firstRound));
      expect(phone.history.roundByDevice[b.deviceId], next);
      for (final history in [phone.history, desktop.history]) {
        expect(history.activities.any((r) => previous.contains(r.id)), isFalse);
        expect(
          history.activities.any(
            (r) =>
                r.kind == SyncActivityKind.merge &&
                r.phase == SyncActivityPhase.completed,
          ),
          isTrue,
        );
      }
      for (final node in [a, b]) {
        final folder = await node.db.collectionDao.getByName('周末阅读');
        expect(folder, isNotNull);
        final comics = await node.db.comicDao.getAll();
        expect(
          await node.db.collectionDao.getComicIds(folder!.id),
          unorderedEquals(comics.map((comic) => comic.id)),
        );
        for (final comic in comics) {
          final progress = await node.db.readingProgressDao.getByComic(
            comic.id,
          );
          expect(progress?.page, 2, reason: '${node.deviceId}/${comic.title}');
        }
        expect(
          await TransferTaskLocalDataSource(node.db).watchVisible().first,
          isEmpty,
        );
        expect(await contents(node, 'from-phone'), {'1/a.png': 1});
        expect(await contents(node, 'from-desktop'), {'1/b.png': 2});
      }
    },
  );

  test(
    'identical scanned and imported archives keep each local book and chapter ID',
    () async {
      final bytes = [13, 23, 31];
      final digest = sha256.convert(bytes).toString();
      await archive(a, 'Coloured pages.zip', 'coloured pages.zip', bytes);
      await archive(b, '$digest.cbz', '0', bytes);
      await seed(a, 'desktop only', {
        '1': {'page': 1},
      });
      await seed(b, 'mobile only', {
        '1': {'page': 2},
      });

      final scanned = (await a.db.comicDao.getAll()).first;
      final imported = (await b.db.comicDao.getAll()).first;
      for (final (files, other, count) in [(filesA, b, 2), (filesB, a, 0)]) {
        expect(
          await files.planSync(
            peer: peer(other),
            strategy: FileSyncStrategy.allComics,
          ),
          count,
        );
        await Future.wait([filesA.runPending(), filesB.runPending()]);
      }
      for (final (node, original, key) in [
        (a, scanned, 'coloured pages.zip'),
        (b, imported, '0'),
      ]) {
        expect(
          (await node.db.comicDao.getAll()).map((book) => book.title),
          unorderedEquals([original.title, 'desktop only', 'mobile only']),
        );
        final chapter = (await node.db.chapterDao.getByComic(
          original.id,
        )).single;
        expect(chapter.sortKey, key);
        expect(chapter.path, original.sourcePath);
      }
      final catalogs = transport.libraryRequests;
      expect(
        await filesB.planSync(
          peer: peer(a),
          strategy: FileSyncStrategy.wholeComic,
          comicSyncKey: 'coloured pages.zip',
        ),
        0,
      );
      expect(transport.libraryRequests, catalogs);
      expect(transport.fullHashRequests, 0);
    },
  );

  test('异名 ZIP 先匹配，再将进度写到本机原书和章节，重复同步不传文件', () async {
    await archive(a, '原书名.zip', '001', [1, 5, 9]);
    await archive(b, 'imported.cbz', '0', [1, 5, 9]);
    final source = (await a.db.comicDao.getAll()).single;
    final target = (await b.db.comicDao.getAll()).single;
    final localChapter = (await b.db.chapterDao.getByComic(target.id)).single;
    await a.local().saveProgress(
      ReadingProgress(
        comicId: source.id,
        chapterId: (await a.db.chapterDao.getByComic(source.id)).single.id,
        page: 7,
        updatedAt: DateTime.utc(2026, 12, 2),
      ),
    );
    for (var i = 0; i < 2; i++) {
      final result = await centers[b.deviceId]!.merge.merge([peer(a)]);
      expect(result.failedDevices, isEmpty);
      expect(result.createdTasks, 0);
      final position = await b.db.readingProgressDao.getByComic(target.id);
      expect(position?.chapterId, localChapter.id);
      expect(position?.page, 7);
    }
    expect(transport.fullHashRequests, 0);
    expect(transport.downloadRequests, 0);
  });

  test(
    'two same-name byte-identical archives can supply a missing book without changing either original',
    () async {
      final bytes = [12, 23, 34];
      final first = await archive(b, 'Shared.zip', 'shared.zip', bytes);
      final second = await archive(
        b,
        'Shared.zip',
        'shared.zip',
        bytes,
        directory: 'other',
      );
      expect(
        (await filesA.fetchRemoteLibrary(peer(b))).single.ambiguous,
        isFalse,
      );
      expect(
        await filesA.planSync(
          peer: peer(b),
          strategy: FileSyncStrategy.allComics,
        ),
        1,
      );
      await filesA.runPending();
      final recovered = (await a.db.comicDao.getAll()).single;
      final chapter = (await a.db.chapterDao.getByComic(recovered.id)).single;
      expect(await File(chapter.path).readAsBytes(), bytes);
      expect(
        await filesB.planSync(
          peer: peer(a),
          strategy: FileSyncStrategy.allComics,
        ),
        0,
      );

      // The remote book changes. Neither independent local source is chosen for writing.
      await File(chapter.path).writeAsBytes([33, 44, 55]);
      await expectLater(
        filesB.planSync(peer: peer(a), strategy: FileSyncStrategy.allComics),
        throwsA(
          isA<SyncHttpException>().having((e) => e.statusCode, 'status', 409),
        ),
      );
      expect(
        (await b.db.comicDao.getAll()).map((row) => row.sourcePath),
        unorderedEquals([first.path, second.path]),
      );
      expect(await first.readAsBytes(), bytes);
      expect(await second.readAsBytes(), bytes);
      expect(await TransferTaskLocalDataSource(b.db).getAll(), isEmpty);

      // Same filename, size and old indexed hash, but different actual content.
      await second.writeAsBytes([12, 23, 35]);
      expect(
        (await filesA.fetchRemoteLibrary(peer(b))).single.ambiguous,
        isTrue,
      );
      await expectLater(
        filesA.fetchRemoteManifest(peer(b), 'shared.zip'),
        throwsA(
          isA<SyncHttpException>().having((e) => e.statusCode, 'status', 409),
        ),
      );
    },
  );

  test(
    'a stale archive fingerprint cannot suppress a different local edition',
    () async {
      final bytes = [1, 2, 3];
      final digest = sha256.convert(bytes).toString();
      await archive(a, 'local.zip', 'local.zip', [
        3,
        2,
        1,
      ], indexedDigest: digest);
      await archive(b, '$digest.cbz', '0', bytes);
      expect(
        await filesA.planSync(
          peer: peer(b),
          strategy: FileSyncStrategy.allComics,
        ),
        2,
      );
      await Future.wait([filesA.runPending(), filesB.runPending()]);
      for (final node in [a, b]) {
        expect(
          (await node.db.comicDao.getAll()).map((book) => book.title),
          hasLength(2),
        );
      }
    },
  );

  test(
    'private and ambiguous archive identities are never advertised as matches',
    () async {
      final bytes = [8, 12];
      await archive(a, 'first.zip', 'first', bytes);
      await archive(a, 'another.zip', 'second', bytes);
      await archive(a, 'private.zip', '0', [7], private: true);
      final visible = await filesB.fetchRemoteLibrary(peer(a));
      expect(
        visible.map((b) => b.title),
        unorderedEquals(['first.zip', 'another.zip']),
      );
      expect(visible.every((b) => b.archiveDigest == null), isTrue);
    },
  );

  test(
    'a legacy peer cannot accept local books but its downloads still run',
    () async {
      await seed(a, 'only-a', {
        '1': {'a': 10},
      });
      await seed(b, 'only-b', {
        '1': {'b': 11},
      });
      transport.legacy = true;
      await expectLater(
        filesA.planSync(peer: peer(b), strategy: FileSyncStrategy.allComics),
        throwsA(
          isA<PartialFilePlanException>()
              .having((e) => e.statusCode, 'status', 426)
              .having((e) => e.createdTasks, 'already planned', 1),
        ),
      );
      await filesA.runPending();
      expect(await contents(a, 'only-b'), {'1/b.png': 11});
      expect((await b.db.comicDao.getAll()).map((c) => c.title), ['only-b']);
    },
  );

  test(
    'CBT and a directory ComicInfo sidecar transfer and register correct page counts',
    () async {
      final tar = codec.TarEncoder().encode(
        codec.Archive()
          ..addFile(codec.ArchiveFile('1.png', 3, [1, 2, 3]))
          ..addFile(codec.ArchiveFile('2.png', 3, [4, 5, 6])),
      );
      await archive(b, 'New.cbt', '0', tar);
      await seed(b, 'with-info', {
        '1': {'page': 1},
      });
      final original = (await b.db.comicDao.getAll()).singleWhere(
        (book) => book.title == 'with-info',
      );
      final originalChapter = (await b.db.chapterDao.getByComic(
        original.id,
      )).single;
      const xml = '<ComicInfo><Title>Test</Title></ComicInfo>';
      await File('${originalChapter.path}/ComicInfo.xml').writeAsString(xml);

      expect(
        await filesA.planSync(
          peer: peer(b),
          strategy: FileSyncStrategy.allComics,
        ),
        3,
      );
      await Future.wait([filesA.runPending(), filesB.runPending()]);
      final received = await a.db.comicDao.getAll();
      final tarBook = received.singleWhere((book) => book.title == 'New');
      final tarChapter = (await a.db.chapterDao.getByComic(tarBook.id)).single;
      expect(tarChapter.pageCount, 2);
      expect(await File(tarChapter.path).readAsBytes(), tar);
      final folderBook = received.singleWhere(
        (book) => book.title == 'with-info',
      );
      final folderChapter = (await a.db.chapterDao.getByComic(
        folderBook.id,
      )).single;
      expect(folderChapter.pageCount, 1);
      expect(
        await File('${folderChapter.path}/ComicInfo.xml').readAsString(),
        xml,
      );
    },
  );

  test('同名等长但已有不同强摘要的漫画合并报告冲突且保留两个原件', () async {
    final left = await archive(a, 'Same.cbz', '0', [1, 2, 3]);
    final right = await archive(b, 'Same.cbz', '0', [3, 2, 1]);
    await expectLater(
      filesA.planSync(peer: peer(b), strategy: FileSyncStrategy.allComics),
      throwsA(
        isA<SyncHttpException>().having(
          (e) => e.message,
          'message',
          contains('摘要不同'),
        ),
      ),
    );
    expect(await left.readAsBytes(), [1, 2, 3]);
    expect(await right.readAsBytes(), [3, 2, 1]);
    expect(await TransferTaskLocalDataSource(a.db).getAll(), isEmpty);
    expect(await TransferTaskLocalDataSource(b.db).getAll(), isEmpty);
    expect(transport.fullHashRequests, 0);
  });

  test(
    'a directory and an archive for the same chapter keep their original sources',
    () async {
      await seed(a, 'shared', {
        '1': {'local': 1},
      });
      await seed(b, 'shared', {});
      final remote = (await b.db.comicDao.getAll()).single;
      final archive = File('${temp.path}/chapter.cbz');
      await archive.writeAsBytes([2]);
      await b.db
          .into(b.db.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: remote.id,
              title: '1',
              sortKey: '1',
              path: archive.path,
            ),
          );
      await expectLater(
        filesA.planSync(peer: peer(b), strategy: FileSyncStrategy.allComics),
        throwsA(
          isA<SyncHttpException>().having(
            (e) => e.message,
            'message',
            contains('无法自动合并'),
          ),
        ),
      );
      expect(await contents(a, 'shared'), {'1/local.png': 1});
      expect(await archive.readAsBytes(), [2]);
      expect(await TransferTaskLocalDataSource(a.db).getAll(), isEmpty);
      expect(await TransferTaskLocalDataSource(b.db).getAll(), isEmpty);
    },
  );

  test(
    'ambiguous source names are reported and independent books still merge both ways',
    () async {
      await seed(a, 'duplicate', {
        '1': {'a': 1},
      });
      await a.db
          .into(a.db.comics)
          .insert(
            ComicsCompanion.insert(
              title: 'other title',
              sortKey: 'other',
              sourcePath: '${temp.path}/other/duplicate',
            ),
          );
      await seed(a, 'only-a', {
        '1': {'a': 2},
      });
      await seed(b, 'only-b', {
        '1': {'b': 3},
      });
      final conflict = throwsA(
        isA<SyncHttpException>()
            .having((e) => e.statusCode, 'status', 409)
            .having((e) => e.message, 'message', contains('duplicate')),
      );
      await expectLater(
        filesB.planSync(peer: peer(a), strategy: FileSyncStrategy.allComics),
        conflict,
      );
      await Future.wait([filesA.runPending(), filesB.runPending()]);
      expect(await contents(a, 'only-b'), {'1/b.png': 3});
      expect(await contents(b, 'only-a'), {'1/a.png': 2});
      expect(
        (await b.db.comicDao.getAll()).map((row) => row.title),
        unorderedEquals(['only-b', 'only-a']),
      );
      await expectLater(
        filesA.planSync(peer: peer(b), strategy: FileSyncStrategy.allComics),
        conflict,
      );
      await expectLater(
        filesA.receiveMissingComic(b.deviceId, 'duplicate'),
        conflict,
      );
    },
  );
}
