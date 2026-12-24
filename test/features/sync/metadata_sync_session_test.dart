import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';

import 'metadata_sync_e2e_test.dart' show createNode, seedComic, seedChapter;

class _ShelfAdapter implements HttpClientAdapter {
  _ShelfAdapter(this.handler);

  final shelf.Handler handler;
  final requests = <RequestOptions>[];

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
    return ResponseBody(
      response.read().map(Uint8List.fromList),
      response.statusCode,
      headers: response.headers.map((key, value) => MapEntry(key, [value])),
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'a merge shares one remote record and subsequent empty polls stay quiet',
    () async {
      SharedPreferences.setMockInitialValues({});
      final local = await createNode('local', withServer: false);
      final remote = await createNode('remote', withServer: false);
      addTearDown(local.close);
      addTearDown(remote.close);
      addTearDown(local.syncService.dispose);
      addTearDown(remote.syncService.dispose);
      final localActivities = SyncActivityStore();
      final remoteActivities = SyncActivityStore();
      addTearDown(localActivities.dispose);
      addTearDown(remoteActivities.dispose);
      final router = Router();
      SyncRoutes(
        db: remote.db,
        eventStore: remote.eventStore,
        tokenStore: remote.tokenStore,
        syncService: remote.syncService,
        manifestBuilder: ManifestBuilder(remote.db),
        incomingDir: Directory.systemTemp,
        localStorage: LocalStorage(await SharedPreferences.getInstance()),
        activityStore: remoteActivities,
      ).mount(router);
      final adapter = _ShelfAdapter(router.call);
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final service = MetadataSyncServiceImpl(
        local.db,
        local.eventStore,
        local.tokenStore,
        local.deviceRepository,
        local.identity,
        SyncClient(dio: dio),
        2,
        null,
        null,
        localActivities,
      );
      addTearDown(service.dispose);
      await local.tokenStore.write('remote', 'token');
      await remote.tokenStore.write('local', 'token');
      await local.deviceRepository.upsertDevice(
        const Device(
          deviceId: 'remote',
          name: 'Remote',
          platform: DevicePlatform.macOS,
          address: 'in-process:8080',
          pairStatus: PairStatus.paired,
        ),
      );
      for (var index = 0; index < 5; index++) {
        final localComic = await seedComic(local.db, '/local/book-$index');
        final localChapter = await seedChapter(local.db, localComic, '001');
        if (index == 0) {
          await local.local().saveProgress(
            ReadingProgress(
              comicId: localComic,
              chapterId: localChapter,
              page: 21,
              updatedAt: DateTime.utc(2026, 1, 2),
            ),
          );
        }
        final remoteComic = await seedComic(remote.db, '/remote/book-$index');
        final remoteChapter = await seedChapter(remote.db, remoteComic, '001');
        await remote.local().saveProgress(
          ReadingProgress(
            comicId: remoteComic,
            chapterId: remoteChapter,
            page: index + 1,
            scrollOffset: 0,
            updatedAt: DateTime.utc(2026),
          ),
        );
      }

      expect(await service.mergeWithDevices(['remote']), isEmpty);
      expect(adapter.requests.first.path, contains('/sync/events'));
      expect(
        adapter.requests.where((request) => request.method == 'POST'),
        isNotEmpty,
      );
      expect(
        adapter.requests.where((request) => request.method == 'GET').length,
        greaterThan(2),
      );
      final sessions = adapter.requests
          .map((request) => request.headers['x-sync-session'])
          .toSet();
      expect(sessions, hasLength(1));
      expect(sessions.single, isA<String>());
      final remoteRecord = remoteActivities.activities.single;
      expect(remoteRecord.phase, SyncActivityPhase.completed);
      expect(remoteRecord.pushedCount, 5);
      expect(remoteRecord.pulledCount, 1);
      final localRecordIds = localActivities.activities
          .map((value) => value.id)
          .toSet();
      final localEvents = await local.eventStore.countAll();
      final remoteEvents = await remote.eventStore.countAll();

      // The first check advances past our own outgoing event in the peer log.
      await service.syncWithDevice('remote');
      expect(remoteActivities.activities.single.id, remoteRecord.id);
      expect(
        localActivities.activities.map((value) => value.id).toSet(),
        localRecordIds,
      );
      adapter.requests.clear();
      for (var check = 0; check < 6; check++) {
        await service.syncWithDevice('remote');
      }
      expect(adapter.requests, hasLength(6));
      expect(
        adapter.requests
            .map((request) => request.headers['x-sync-session'])
            .toSet(),
        hasLength(6),
      );
      expect(remoteActivities.activities.single.id, remoteRecord.id);
      expect(
        localActivities.activities.map((value) => value.id).toSet(),
        localRecordIds,
      );
      expect(await local.eventStore.countAll(), localEvents);
      expect(await remote.eventStore.countAll(), remoteEvents);
      expect(
        localActivities.activities.any((value) => value.isActive),
        isFalse,
      );
    },
  );
}
