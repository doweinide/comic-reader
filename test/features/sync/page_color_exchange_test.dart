import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_progress_provider.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/data/local/page_color_index_store.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'metadata_sync_e2e_test.dart' show createNode, seedComic, SyncNode;

const _colorsOnly = SyncSelection(
  readerSettings: false,
  readingProgress: false,
  favorites: false,
  bookmarks: false,
  tags: false,
  collections: false,
  comicFiles: false,
  pageColorIndex: true,
);

/// Exercises authentication, JSON serialization and paging on the real routes.
class _Transport implements HttpClientAdapter {
  _Transport(this.router);
  final Router router;
  final operations = <String>[];
  final colorBodies = <String>[];
  bool legacy = false;
  int? failDownload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async {
    final bytes = await body?.expand((chunk) => chunk).toList() ?? <int>[];
    final isColor = options.uri.path == '/sync/page-colors';
    if (isColor) {
      final payload = utf8.decode(bytes);
      colorBodies.add(payload);
      final op = jsonDecode(payload)['op'] as String;
      operations.add(op);
      if (legacy) return ResponseBody.fromString('Not Found', 404);
      if (op == 'download' &&
          operations.where((value) => value == op).length == failDownload) {
        throw const SocketException('connection interrupted');
      }
    }
    final response = await router.call(
      shelf.Request(
        options.method,
        options.uri,
        body: bytes,
        headers: options.headers.map((key, value) => MapEntry(key, '$value')),
      ),
    );
    final reply = await response.readAsString();
    if (isColor) colorBodies.add(reply);
    return ResponseBody.fromString(
      reply,
      response.statusCode,
      headers: response.headersAll,
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<PageColorChapter> _chapter(SyncNode node, String hash, int count) async {
  final directory = '/local-only/${node.deviceId}/$hash';
  final comic = await seedComic(node.db, directory, title: '本机书名-$hash');
  final path = '$directory/chapter.cbz';
  await node.db.customStatement(
    'INSERT INTO chapters(comic_id,title,path,sort_key,page_count) VALUES(?,?,?,?,?)',
    [comic, '本机章节名-$hash', path, '1', count],
  );
  final store = PageColorIndexStore(node.db);
  final id = (await node.db.chapterDao.getByComic(comic)).single.id;
  final revision = 'sha256-file:${hash * 64}';
  await node.db.customStatement(
    'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
    [id, path, revision],
  );
  return (await store.chaptersAfter(id - 1, limit: 1)).single;
}

BookmarkImagePalette _palette(int rgb) =>
    BookmarkImagePalette([BookmarkImageSwatch(rgb: rgb, fraction: 1)]);

void main() {
  late SyncNode a, b;
  late PageColorIndexStore local, remote;
  late SyncSelection localChoice, remoteChoice;
  late MetadataSyncServiceImpl service;
  late _Transport transport;
  late Router router;
  late SyncActivityStore activeSide, passiveSide;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    a = await createNode('source-a', withServer: false);
    b = await createNode('source-b', withServer: false);
    local = PageColorIndexStore(a.db);
    remote = PageColorIndexStore(b.db);
    localChoice = remoteChoice = _colorsOnly;
    await a.tokenStore.write(b.deviceId, 'paired');
    await b.tokenStore.write(a.deviceId, 'paired');
    await a.deviceRepository.upsertDevice(
      Device(
        deviceId: b.deviceId,
        name: b.deviceId,
        platform: DevicePlatform.macOS,
        pairStatus: PairStatus.paired,
        address: 'paired-peer:8080',
      ),
    );
    router = Router();
    activeSide = SyncActivityStore();
    passiveSide = SyncActivityStore();
    transport = _Transport(router);
    final dio = Dio(BaseOptions(validateStatus: (_) => true))
      ..httpClientAdapter = transport;
    service = MetadataSyncServiceImpl(
      a.db,
      a.eventStore,
      a.tokenStore,
      a.deviceRepository,
      a.identity,
      SyncClient(dio: dio),
      200,
      null,
      null,
      activeSide,
      () => localChoice,
      local,
    );
    SyncRoutes(
      db: b.db,
      eventStore: b.eventStore,
      tokenStore: b.tokenStore,
      syncService: b.syncService,
      manifestBuilder: ManifestBuilder(b.db),
      localStorage: LocalStorage(await SharedPreferences.getInstance()),
      incomingDir: Directory.systemTemp,
      selection: () => remoteChoice,
      pageColors: remote,
      activityStore: passiveSide,
    ).mount(router);
    addTearDown(() async {
      dio.close(force: true);
      await service.dispose();
      await activeSide.dispose();
      await passiveSide.dispose();
      await a.syncService.dispose();
      await b.syncService.dispose();
      await a.close();
      await b.close();
    });
  });

  test('仅同步颜色索引可双向补齐同内容不同路径的章节，重复同步不传色板', () async {
    // Different insertion orders deliberately produce different local IDs.
    const redPages = 8755;
    final redA = await _chapter(a, 'a', redPages);
    final blueA = await _chapter(a, 'b', 1);
    final blueB = await _chapter(b, 'b', 1);
    final redB = await _chapter(b, 'a', redPages);
    expect(redA.id, isNot(redB.id));
    final red = _palette(0xff0000);
    for (var start = 0; start < redPages; start += 512) {
      final end = (start + 512).clamp(0, redPages);
      await remote.savePages(redB, {for (var i = start; i < end; i++) i: red});
    }
    await local.savePages(redA, {0: red});
    await local.savePages(blueA, {0: _palette(0x0000ff)});

    final activeUpdates = <SyncProgressSnapshot>[];
    final passiveUpdates = <SyncProgressSnapshot>[];
    for (final (store, updates) in [
      (activeSide, activeUpdates),
      (passiveSide, passiveUpdates),
    ]) {
      final listen = store.watch().listen((rows) {
        final visible = currentSyncProgress(rows, null, null);
        if (visible != null) updates.add(visible);
      });
      addTearDown(listen.cancel);
    }
    await service.syncWithDevice(b.deviceId);
    await Future<void>.delayed(Duration.zero);
    expect(
      activeUpdates.any(
        (entry) => entry.phase == 'running' && entry.receivedCount > 0,
      ),
      isTrue,
    );
    expect(
      passiveUpdates.any(
        (entry) => entry.phase == 'running' && entry.sentCount > 0,
      ),
      isTrue,
    );
    expect(activeUpdates.last.phase, 'completed');
    expect(activeUpdates.last.receivedCount, redPages - 1);
    expect(activeUpdates.last.sentCount, 1);
    expect(passiveUpdates.last.phase, 'completed');
    expect(passiveUpdates.last.receivedCount, 1);
    expect(passiveUpdates.last.sentCount, redPages - 1);
    expect((await local.coverage()).indexedPages, redPages + 1);
    expect((await remote.coverage()).indexedPages, redPages + 1);
    expect(
      (await local.search(0xff0000, accuracy: 1)).first.chapterId,
      redA.id,
    );
    expect(
      (await remote.search(0x0000ff, accuracy: 1)).single.chapterId,
      blueB.id,
    );
    expect(
      transport.operations.where((v) => v == 'download').length,
      greaterThan(1),
    );
    expect(transport.operations, contains('upload'));
    final wire = transport.colorBodies.join();
    expect(wire, isNot(contains('/local-only/')));
    expect(wire, isNot(contains('本机书名')));
    expect(wire, isNot(contains('本机章节名')));
    expect(await a.eventStore.countAll(), 0);
    expect(await b.eventStore.countAll(), 0);

    transport.operations.clear();
    await service.syncWithDevice(b.deviceId);
    expect(transport.operations, ['catalog']);

    // The scheduled round also polls reading data by default. An unchanged
    // event cursor must not reset the open search gallery or wake its worker.
    localChoice = remoteChoice = SyncSelection.all;
    await service.syncWithDevice(b.deviceId);
    var catalogChanges = 0;
    final subscription = local.watchCatalog().listen((_) => catalogChanges++);
    addTearDown(subscription.cancel);
    await service.syncWithDevice(b.deviceId);
    await Future<void>.delayed(Duration.zero);
    expect(catalogChanges, 0);
  });

  test('索引批次中断后从已提交页继续', () async {
    await _chapter(a, 'c', 260);
    final source = await _chapter(b, 'c', 260);
    await remote.savePages(source, {
      for (var i = 0; i < 260; i++) i: _palette(0x123456),
    });
    transport.failDownload = 2;
    await expectLater(service.syncWithDevice(b.deviceId), throwsA(anything));
    final saved = (await local.coverage()).indexedPages;
    expect(saved, inInclusiveRange(1, 259));
    transport.failDownload = null;
    transport.operations.clear();
    await service.syncWithDevice(b.deviceId);
    expect((await local.coverage()).indexedPages, 260);
    expect(
      transport.operations.where((v) => v == 'download').length,
      (260 - saved + 127) ~/ 128,
    );
  });

  test('关闭索引、旧版本或未经鉴权均不交换色板，现有同步仍可完成', () async {
    await _chapter(a, 'e', 1);
    final chapter = await _chapter(b, 'e', 1);
    await remote.savePages(chapter, {0: _palette(0x123456)});
    remoteChoice = SyncSelection.all.copyWith(pageColorIndex: false);
    await service.syncWithDevice(b.deviceId);
    expect((await local.coverage()).indexedPages, 0);

    localChoice = SyncSelection.all.copyWith(pageColorIndex: false);
    remoteChoice = _colorsOnly;
    transport.operations.clear();
    await service.syncWithDevice(b.deviceId);
    expect(transport.operations, isEmpty);

    localChoice = SyncSelection.all.copyWith(pageColorIndex: true);
    transport.legacy = true;
    await service.syncWithDevice(b.deviceId);
    expect(transport.operations, ['catalog']);
    expect((await local.coverage()).indexedPages, 0);

    final rejected = await router.call(
      shelf.Request(
        'POST',
        Uri.parse('http://paired-peer/sync/page-colors'),
        body: '{}',
      ),
    );
    expect(rejected.statusCode, 401);
  });
}
