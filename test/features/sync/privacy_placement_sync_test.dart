import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/application/services/library_directory_service.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/privacy_placement_store.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_sink_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'metadata_sync_e2e_test.dart' show createNode, seedComic, SyncNode;

class _InProcessHttp implements HttpClientAdapter {
  _InProcessHttp(this.router);
  final Router router;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    final response = await router.call(
      shelf.Request(
        options.method,
        options.uri,
        body: body,
        headers: options.headers.map((name, value) => MapEntry(name, '$value')),
      ),
    );
    return ResponseBody.fromBytes(
      await response.read().expand((chunk) => chunk).toList(),
      response.statusCode,
      headers: response.headers.map((name, value) => MapEntry(name, [value])),
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('旧隐私卷暂不可读时保留本机归档，恢复文件后从真实字节补算摘要', () async {
    SharedPreferences.setMockInitialValues({});
    final node = await createNode('desk', withServer: false);
    addTearDown(node.close);
    final temp = await Directory.systemTemp.createTemp('pending-private');
    addTearDown(() => temp.delete(recursive: true));
    final archive = File('${temp.path}/old.cbz');
    final id = await seedComic(node.db, archive.path);
    await (node.db.update(node.db.comics)..where((book) => book.id.equals(id)))
        .write(const ComicsCompanion(isPrivate: Value(true)));
    await node.local().insertChapters(id, [
      Chapter(
        id: 0,
        comicId: id,
        title: '旧书',
        sortKey: '0',
        path: archive.path,
      ),
    ]);
    final store = PrivacyPlacementStore(node.db, node.eventStore);
    await store.backfill(node.deviceId);
    expect(await node.eventStore.eventsSince(null), isEmpty);
    final bytes = ZipEncoder().encode(
      Archive()..addFile(ArchiveFile('page.png', 3, [1, 2, 3])),
    );
    await archive.writeAsBytes(bytes);
    await store.backfill(node.deviceId);
    final saved = (await node.eventStore.eventsSince(null)).single;
    expect(saved.entityId, 'archive:${sha256.convert(bytes)}');
    expect(saved.changedAt, DateTime.utc(1970));
    expect(saved.payload['private'], isTrue);
    await store.backfill(node.deviceId);
    expect(await node.eventStore.countAll(), 1);
  });

  test('主动推送移入隐私、被动补录旧归档，反向移出后两端收敛', () async {
    SharedPreferences.setMockInitialValues({});
    final temp = await Directory.systemTemp.createTemp('privacy-placement');
    addTearDown(() => temp.delete(recursive: true));
    final desktop = await createNode('desktop', withServer: false);
    final mobile = await createNode('mobile', withServer: false);
    addTearDown(desktop.close);
    addTearDown(mobile.close);
    final routers = {desktop: Router(), mobile: Router()};
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final services = <SyncNode, MetadataSyncServiceImpl>{};
    for (final (node, peer) in [(desktop, mobile), (mobile, desktop)]) {
      final dio = Dio()..httpClientAdapter = _InProcessHttp(routers[peer]!);
      addTearDown(() => dio.close(force: true));
      final service = MetadataSyncServiceImpl(
        node.db,
        node.eventStore,
        node.tokenStore,
        node.deviceRepository,
        node.identity,
        SyncClient(dio: dio),
        1,
      );
      services[node] = service;
      addTearDown(service.dispose);
      await node.tokenStore.write(peer.deviceId, 'token');
      await node.deviceRepository.upsertDevice(
        Device(
          deviceId: peer.deviceId,
          name: peer.deviceId,
          platform: peer == desktop
              ? DevicePlatform.macOS
              : DevicePlatform.android,
          address: '${peer.deviceId}:80',
          pairStatus: PairStatus.paired,
        ),
      );
      SyncRoutes(
        db: node.db,
        localStorage: storage,
        tokenStore: node.tokenStore,
        eventStore: node.eventStore,
        syncService: service,
        manifestBuilder: ManifestBuilder(node.db),
        incomingDir: temp,
      ).mount(routers[node]!);
    }

    List<int> archive(String pageName) {
      final page = base64Decode('R0lGODlhAQABAAAAACwAAAAAAQABAAA=');
      return ZipEncoder().encode(
        Archive()..addFile(ArchiveFile(pageName, page.length, page)),
      );
    }

    Future<({int id, int chapter, String path})> book(
      SyncNode node,
      String name,
      List<int> bytes, {
      bool hidden = false,
    }) async {
      final dir = await Directory(
        '${temp.path}/${node.deviceId}/library',
      ).create(recursive: true);
      final file = await File('${dir.path}/$name').writeAsBytes(bytes);
      final id = await seedComic(node.db, file.path, title: name);
      final chapter = (await node.local().insertChapters(id, [
        Chapter(id: 0, comicId: id, title: name, sortKey: '0', path: file.path),
      ])).single.id;
      await ComicHashService(node.db).saveFingerprint(
        chapter,
        file.path,
        'sha256-file:${sha256.convert(bytes)}',
      );
      if (hidden) {
        // Older private books have no placement event until a negotiated pull.
        await (node.db.update(node.db.comics)..where((c) => c.id.equals(id)))
            .write(const ComicsCompanion(isPrivate: Value(true)));
      }
      return (id: id, chapter: chapter, path: file.path);
    }

    Future<void> move(SyncNode node, int comicId, bool hidden) async {
      final sink = SyncEventSinkImpl(node.db, node.eventStore, node.identity);
      try {
        final result =
            await LibraryDirectoryService(
              node.db,
              onPrivacyChanged: sink.recordPrivacyPlacement,
            ).moveComicToFolder(
              comicId: comicId,
              baseDir: '${temp.path}/${node.deviceId}/managed',
              folderName: hidden ? '隐私' : '总集',
              rootName: hidden ? '隐私文件夹' : '总集文件夹',
              setPrivate: hidden,
            );
        expect(result.moved, isTrue, reason: result.message);
      } finally {
        await sink.dispose();
      }
    }

    final common = archive('first.gif');
    final from = await book(desktop, 'original.cbz', common);
    final localCopy = await book(desktop, 'another-copy.zip', common);
    final to = await book(mobile, 'renamed.zip', common);
    final different = await book(
      mobile,
      'original.cbz',
      archive('another.gif'),
    );
    final oldBytes = archive('old.gif');
    final oldCopy = await book(desktop, 'old-on-desktop.zip', oldBytes);
    await book(mobile, 'old-private.zip', oldBytes, hidden: true);
    await desktop.local().setFavorite(from.id, true);
    await desktop.local().saveProgress(
      ReadingProgress(comicId: from.id, chapterId: from.chapter, page: 4),
    );

    await move(desktop, from.id, true);
    expect(
      (await desktop.db.comicDao.getById(localCopy.id))!.isPrivate,
      isTrue,
    );
    await services[desktop]!.syncWithDevice(mobile.deviceId);
    final mac = (await desktop.db.comicDao.getById(from.id))!;
    final phone = (await mobile.db.comicDao.getById(to.id))!;
    expect(mac.isPrivate, isTrue);
    expect(phone.isPrivate, isTrue);
    expect(phone.sourcePath, to.path);
    expect(await File(phone.sourcePath).readAsBytes(), common);
    expect(
      (await mobile.db.comicDao.getById(different.id))!.isPrivate,
      isFalse,
    );
    expect((await desktop.db.comicDao.getById(oldCopy.id))!.isPrivate, isTrue);
    final changes = await mobile.eventStore.eventsSince(null);
    expect(changes, hasLength(2));
    for (final event in changes) {
      expect(event.entityType, 'privacy_placement');
      expect(event.payload.keys, unorderedEquals(['private', 'changedAt']));
      expect(event.entityId, matches(RegExp(r'^archive:[a-f0-9]{64}$')));
    }
    expect(phone.favorite, isFalse);
    expect(await mobile.db.readingProgressDao.getByComic(to.id), isNull);

    final hidden = changes.singleWhere(
      (event) => event.deviceId == desktop.deviceId,
    );
    await move(mobile, to.id, false);
    await services[mobile]!.syncWithDevice(desktop.deviceId);
    final releasedMac = (await desktop.db.comicDao.getById(from.id))!;
    expect(releasedMac.isPrivate, isFalse);
    expect(
      (await desktop.db.comicDao.getById(localCopy.id))!.isPrivate,
      isFalse,
    );
    expect(releasedMac.sourcePath, mac.sourcePath);
    expect(await File(releasedMac.sourcePath).readAsBytes(), common);
    final publicRoot = await desktop.db.libraryRootDao.getById(
      releasedMac.libraryRootId!,
    );
    expect(publicRoot!.name, LibraryDirectoryService.totalRootName);
    expect(publicRoot.path, '${temp.path}/desktop/managed/总集');
    expect(await Directory(publicRoot.path).exists(), isTrue);
    expect((await mobile.db.comicDao.getById(to.id))!.isPrivate, isFalse);
    for (final (node, id) in [(desktop, from.id), (mobile, to.id)]) {
      // A distinct late event from the prior hidden epoch is not ID-deduplicated.
      await services[node]!.applyRemoteEvent(
        SyncEvent(
          eventId: 'late-hidden',
          deviceId: 'offline',
          entityType: hidden.entityType,
          entityId: hidden.entityId,
          operation: hidden.operation,
          timestamp: hidden.timestamp,
          payload: hidden.payload,
        ),
      );
      expect((await node.db.comicDao.getById(id))!.isPrivate, isFalse);
    }
    await services[desktop]!.syncWithDevice(mobile.deviceId, fullSync: true);
    expect((await desktop.db.comicDao.getById(from.id))!.isPrivate, isFalse);
    expect((await mobile.db.comicDao.getById(to.id))!.isPrivate, isFalse);
  });

  test('缺摘要的隐私决定保留原时间，整书按有序章节匹配，不同版本和顺序均不公开', () async {
    SharedPreferences.setMockInitialValues({});
    final node = await createNode('desk', withServer: false);
    addTearDown(node.close);
    final db = node.db;
    final store = PrivacyPlacementStore(db, node.eventStore);
    final hashes = ComicHashService(db);
    final pageA = 'sha256-pages:${'a' * 64}';
    final pageB = 'sha256-pages:${'b' * 64}';
    Future<(int, List<Chapter>)> seed(
      String path,
      List<String?> revisions,
    ) async {
      final id = await seedComic(db, path);
      await (db.update(db.comics)..where((book) => book.id.equals(id))).write(
        const ComicsCompanion(isPrivate: Value(true)),
      );
      final chapters = await node.local().insertChapters(id, [
        for (var i = 0; i < revisions.length; i++)
          Chapter(
            id: 0,
            comicId: id,
            title: '$i',
            sortKey: '$i',
            path: '$path/$i',
          ),
      ]);
      for (var i = 0; i < chapters.length; i++) {
        if (revisions[i] case final String value) {
          await hashes.saveFingerprint(chapters[i].id, chapters[i].path, value);
        }
      }
      return (id, chapters);
    }

    final partial = await seed('/one/book', [pageA, null]);
    final twin = await seed('/two/renamed', [pageA, pageB]);
    final reversed = await seed('/three/book', [pageB, pageA]);
    final other = await seed('/four/book', [pageA, pageA]);
    await store.recordLocal(partial.$1, false, 'desk');
    final decidedBefore = DateTime.now().toUtc();
    expect(await node.eventStore.eventsSince(null), isEmpty);
    expect((await db.comicDao.getById(other.$1))!.isPrivate, isTrue);
    final identity =
        'book:${sha256.convert(utf8.encode(jsonEncode([pageA, pageB])))}';
    final later = DateTime.now().toUtc().add(const Duration(days: 1));
    final remote = SyncEvent(
      eventId: 'newer',
      deviceId: 'phone',
      entityType: PrivacyPlacementStore.type,
      entityId: identity,
      operation: SyncOperation.update,
      timestamp: later,
      payload: {'private': true, 'changedAt': later.toIso8601String()},
    );
    await node.syncService.applyRemoteEvent(remote);
    final last = partial.$2.last;
    await hashes.saveFingerprint(last.id, last.path, pageB);
    await store.restoreIndexedBook(partial.$1);
    final sent = (await node.eventStore.eventsSince(
      null,
    )).singleWhere((e) => e.deviceId == 'desk');
    expect(sent.entityId, identity);
    expect(sent.changedAt.isAfter(decidedBefore), isFalse);
    expect(sent.payload['private'], isFalse);
    expect((await db.comicDao.getById(partial.$1))!.isPrivate, isTrue);
    final releaseAt = later.add(const Duration(seconds: 1));
    await node.syncService.applyRemoteEvent(
      SyncEvent(
        eventId: 'explicit-release',
        deviceId: 'phone',
        entityType: PrivacyPlacementStore.type,
        entityId: identity,
        operation: SyncOperation.update,
        timestamp: releaseAt,
        payload: {'private': false, 'changedAt': releaseAt.toIso8601String()},
      ),
    );
    for (final id in [partial.$1, twin.$1]) {
      expect((await db.comicDao.getById(id))!.isPrivate, isFalse);
    }
    for (final id in [reversed.$1, other.$1]) {
      expect((await db.comicDao.getById(id))!.isPrivate, isTrue);
    }
  });
}
