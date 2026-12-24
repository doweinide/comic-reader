import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'metadata_sync_e2e_test.dart' show createNode, seedComic, seedChapter;

class _ShelfAdapter implements HttpClientAdapter {
  _ShelfAdapter(this.handler);

  final shelf.Handler handler;
  final requests = <RequestOptions>[];
  final pulledEventIds = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final response = await handler(
      shelf.Request(
        options.method,
        options.uri,
        headers: options.headers.map((key, value) => MapEntry(key, '$value')),
        body: requestStream,
      ),
    );
    final bytes = await response.read().expand((chunk) => chunk).toList();
    if (options.method == 'GET' &&
        options.uri.path == '/sync/events' &&
        response.statusCode == 200) {
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      for (final event in json['events'] as List) {
        pulledEventIds.add((event as Map)['eventId'] as String);
      }
    }
    return ResponseBody(
      Stream.value(Uint8List.fromList(bytes)),
      response.statusCode,
      headers: response.headers.map((key, value) => MapEntry(key, [value])),
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    '2000 historical events on 15 books converge during simultaneous merge and sync',
    () async {
      SharedPreferences.setMockInitialValues({});
      final a = await createNode('a', withServer: false);
      final b = await createNode('b', withServer: false);
      addTearDown(a.close);
      addTearDown(b.close);
      addTearDown(a.syncService.dispose);
      addTearDown(b.syncService.dispose);
      final activitiesA = SyncActivityStore();
      final activitiesB = SyncActivityStore();
      addTearDown(activitiesA.dispose);
      addTearDown(activitiesB.dispose);
      final routerA = Router();
      final routerB = Router();
      final adapterA = _ShelfAdapter(routerB.call);
      final adapterB = _ShelfAdapter(routerA.call);
      final dioA = Dio()..httpClientAdapter = adapterA;
      final dioB = Dio()..httpClientAdapter = adapterB;
      addTearDown(() => dioA.close(force: true));
      addTearDown(() => dioB.close(force: true));
      final serviceA = MetadataSyncServiceImpl(
        a.db,
        a.eventStore,
        a.tokenStore,
        a.deviceRepository,
        a.identity,
        SyncClient(dio: dioA),
        200,
        null,
        null,
        activitiesA,
      );
      final serviceB = MetadataSyncServiceImpl(
        b.db,
        b.eventStore,
        b.tokenStore,
        b.deviceRepository,
        b.identity,
        SyncClient(dio: dioB),
        200,
        null,
        null,
        activitiesB,
      );
      addTearDown(serviceA.dispose);
      addTearDown(serviceB.dispose);
      final storage = LocalStorage(await SharedPreferences.getInstance());
      SyncRoutes(
        db: a.db,
        eventStore: a.eventStore,
        tokenStore: a.tokenStore,
        syncService: serviceA,
        manifestBuilder: ManifestBuilder(a.db),
        incomingDir: Directory.systemTemp,
        localStorage: storage,
        activityStore: activitiesA,
      ).mount(routerA);
      SyncRoutes(
        db: b.db,
        eventStore: b.eventStore,
        tokenStore: b.tokenStore,
        syncService: serviceB,
        manifestBuilder: ManifestBuilder(b.db),
        incomingDir: Directory.systemTemp,
        localStorage: storage,
        activityStore: activitiesB,
      ).mount(routerB);
      await a.tokenStore.write('b', 'token');
      await b.tokenStore.write('a', 'token');
      await a.deviceRepository.upsertDevice(
        const Device(
          deviceId: 'b',
          name: 'b',
          platform: DevicePlatform.macOS,
          address: 'b:80',
          pairStatus: PairStatus.paired,
        ),
      );
      await b.deviceRepository.upsertDevice(
        const Device(
          deviceId: 'a',
          name: 'a',
          platform: DevicePlatform.android,
          address: 'a:80',
          pairStatus: PairStatus.paired,
        ),
      );
      for (final node in [a, b]) {
        for (var book = 0; book < 15; book++) {
          final id = await seedComic(
            node.db,
            '/device-${node.deviceId}/book-$book',
          );
          final chapter = await seedChapter(node.db, id, '001');
          await node.local().saveProgress(
            ReadingProgress(
              comicId: id,
              chapterId: chapter,
              page: book + 1,
              scrollOffset: 0,
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
          );
        }
        await node.db.transaction(() async {
          for (var i = 0; i < 1000; i++) {
            await node.eventStore.insertEvent(
              SyncEvent(
                eventId: '${node.deviceId}-$i',
                deviceId: node.deviceId,
                entityType: 'reading_progress',
                entityId: SyncKeys.comicSyncKey('/book-${i % 15}'),
                operation: SyncOperation.update,
                timestamp: DateTime.utc(2025).add(Duration(seconds: i)),
                payload: {
                  'chapterSortKey': '001',
                  'page': i % 100,
                  'scrollOffset': 0,
                },
              ),
            );
          }
        });
      }
      await Future.wait([
        serviceA.mergeWithDevices(['b']),
        serviceB.syncWithDevice('a'),
      ]).timeout(const Duration(seconds: 30));
      for (var round = 0; round < 4; round++) {
        adapterA.requests.clear();
        adapterB.requests.clear();
        await Future.wait([
          serviceA.syncWithDevice('b'),
          serviceB.syncWithDevice('a'),
        ]).timeout(const Duration(seconds: 30));
        expect(await a.eventStore.countAll(), 2030);
        expect(await b.eventStore.countAll(), 2030);
        expect(adapterA.requests, hasLength(1));
        expect(adapterB.requests, hasLength(1));
      }
      expect(await a.eventStore.countAll(), await b.eventStore.countAll());
      expect(adapterA.requests.length, 1);
      expect(adapterB.requests.length, 1);
      expect(activitiesA.activities.any((v) => v.isActive), isFalse);
      expect(activitiesB.activities.any((v) => v.isActive), isFalse);

      // Exchanging the timeline preserves already confirmed history cursors.
      final comicA = (await a.db.comicDao.getAll()).first;
      final comicB = (await b.db.comicDao.getAll()).first;
      final chapterA = (await a.db.chapterDao.getByComic(comicA.id)).single;
      final chapterB = (await b.db.chapterDao.getByComic(comicB.id)).single;
      await a.local().saveProgress(
        ReadingProgress(
          comicId: comicA.id,
          chapterId: chapterA.id,
          page: 99,
          scrollOffset: 0,
          updatedAt: DateTime.now().add(const Duration(days: 1)),
        ),
      );
      await b.local().saveProgress(
        ReadingProgress(
          comicId: comicB.id,
          chapterId: chapterB.id,
          page: 3,
          scrollOffset: 0,
          updatedAt: DateTime.utc(2024),
        ),
      );
      adapterA.requests.clear();
      adapterA.pulledEventIds.clear();
      expect(await serviceA.mergeWithDevices(['b']), isEmpty);
      expect((await a.db.readingProgressDao.getByComic(comicA.id))?.page, 99);
      expect((await b.db.readingProgressDao.getByComic(comicB.id))?.page, 99);
      final replayedHistory = adapterA.pulledEventIds
          .where((id) => RegExp(r'^[ab]-[0-9]+$').hasMatch(id))
          .toList();
      expect(
        replayedHistory,
        isEmpty,
        reason:
            'ordinary merge must preserve already confirmed pagination cursors',
      );
    },
  );
}
