import 'dart:convert';
import 'dart:io';

import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event_page.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/domain/sync_failure.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/protocol/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'metadata_sync_e2e_test.dart'
    show SyncNode, createNode, seedComic, seedChapter;

SyncEvent _event(
  String id,
  String type,
  String entityId,
  Map<String, dynamic> payload,
) => SyncEvent(
  eventId: id,
  deviceId: 'peer',
  entityType: type,
  entityId: entityId,
  operation: SyncOperation.update,
  timestamp: DateTime.utc(2026, 11, 8),
  payload: payload,
);

class _PageClient extends SyncClient {
  _PageClient(this.event);

  final SyncEvent event;
  final cursors = <String?>[];

  @override
  Future<SyncEventPage> pullEventPage({
    required String address,
    required String token,
    required String selfDeviceId,
    String? cursor,
    int limit = 200,
  }) async {
    cursors.add(cursor);
    return SyncEventPage(
      events: [event],
      nextCursor: 'confirmed',
      hasMore: false,
    );
  }

  @override
  Future<void> pushEvents({
    required String address,
    required String token,
    required String selfDeviceId,
    required List<SyncEvent> events,
  }) async {}
}

void main() {
  late SyncNode node;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    node = await createNode('self', withServer: false);
  });
  tearDown(() async {
    await node.syncService.dispose();
    await node.close();
  });

  test(
    'POST write failure rolls back the event and partial progress, then retries the committed prefix safely',
    () async {
      final comic = await seedComic(node.db, '/library/book');
      await seedChapter(node.db, comic, '001');
      await node.tokenStore.write('peer', 'token');
      final router = Router();
      SyncRoutes(
        db: node.db,
        eventStore: node.eventStore,
        tokenStore: node.tokenStore,
        syncService: node.syncService,
        manifestBuilder: ManifestBuilder(node.db),
        incomingDir: Directory.systemTemp,
        localStorage: LocalStorage(await SharedPreferences.getInstance()),
      ).mount(router);
      final events = [
        _event('prefix', 'tag', 'read-later', {'name': 'read-later'}),
        _event('progress', 'reading_progress', SyncKeys.comicSyncKey('/book'), {
          'chapterSortKey': '001',
          'page': 17,
          'scrollOffset': 0,
        }),
      ];
      Future<(int, Map<String, dynamic>)> post() async {
        final response = await router.call(
          shelf.Request(
            'POST',
            Uri.parse('http://self/sync/events'),
            headers: {
              'x-device-id': 'peer',
              'authorization': 'Bearer token',
              SyncProtocol.versionHeader: SyncProtocol.version,
            },
            body: jsonEncode({'events': SyncProtocol.eventsToJson(events)}),
          ),
        );
        return (
          response.statusCode,
          jsonDecode(await response.readAsString()) as Map<String, dynamic>,
        );
      }

      // Fail after the progress INSERT, while updating the book's reading time.
      await node.db.customStatement('''
      CREATE TRIGGER reject_progress_time BEFORE UPDATE OF last_read_at ON comics
      BEGIN SELECT RAISE(ABORT, 'simulated disk write failure'); END
    ''');
      final failed = await post();
      expect(failed.$1, 503);
      expect(failed.$2['applied'], 1);
      expect(await node.eventStore.exists('prefix'), isTrue);
      expect(await node.eventStore.exists('progress'), isFalse);
      expect(await node.db.readingProgressDao.getByComic(comic), isNull);

      await node.db.customStatement('DROP TRIGGER reject_progress_time');
      final retried = await post();
      expect(retried.$1, 200);
      expect(retried.$2, {'applied': 1, 'skipped': 1});
      expect((await node.db.readingProgressDao.getByComic(comic))?.page, 17);
      expect(await node.eventStore.countAll(), 2);
      expect((await post()).$2, {'applied': 0, 'skipped': 2});
    },
  );

  test(
    'failed pulled favorite does not confirm its cursor or poison eventId retry',
    () async {
      final comic = await seedComic(node.db, '/library/book');
      final event = _event(
        'favorite',
        'favorite',
        SyncKeys.comicSyncKey('/book'),
        {'favorite': true},
      );
      final client = _PageClient(event);
      final service = MetadataSyncServiceImpl(
        node.db,
        node.eventStore,
        node.tokenStore,
        node.deviceRepository,
        node.identity,
        client,
      );
      addTearDown(service.dispose);
      await node.tokenStore.write('peer', 'token');
      await node.deviceRepository.upsertDevice(
        const Device(
          deviceId: 'peer',
          name: 'Peer',
          platform: DevicePlatform.android,
          address: 'peer:80',
          pairStatus: PairStatus.paired,
        ),
      );
      await node.db.customStatement('''
      CREATE TRIGGER reject_favorite BEFORE UPDATE OF favorite ON comics
      BEGIN SELECT RAISE(ABORT, 'simulated disk write failure'); END
    ''');
      await expectLater(
        service.syncWithDevice('peer'),
        throwsA(
          isA<SyncFailure>().having(
            (error) => error.statusCode,
            'statusCode',
            503,
          ),
        ),
      );
      expect(
        await node.eventStore.pageCursor(
          'peer',
          outgoing: false,
          scope: SyncSelection.all.metadataScope,
        ),
        isNull,
      );
      expect(await node.eventStore.exists(event.eventId), isFalse);
      expect((await node.db.comicDao.getById(comic))?.favorite, isFalse);

      await node.db.customStatement('DROP TRIGGER reject_favorite');
      await service.syncWithDevice('peer');
      expect(client.cursors, [null, null]);
      expect(
        await node.eventStore.pageCursor(
          'peer',
          outgoing: false,
          scope: SyncSelection.all.metadataScope,
        ),
        'confirmed',
      );
      expect((await node.db.comicDao.getById(comic))?.favorite, isTrue);
      expect((await node.eventStore.cursorOf('peer'))?.lastError, isNull);
      expect(await node.eventStore.countAll(), 1);
    },
  );

  test(
    'failed tag assignment rolls back newly created tag as well as deduplication log',
    () async {
      final comic = await seedComic(node.db, '/library/book');
      final event = _event('assignment', 'comic_tag', 'book-new-tag', {
        'comicSyncKey': SyncKeys.comicSyncKey('/book'),
        'tagName': 'new-tag',
        'assigned': true,
      });
      await node.db.customStatement('''
      CREATE TRIGGER reject_assignment BEFORE INSERT ON comic_tags
      BEGIN SELECT RAISE(ABORT, 'simulated disk write failure'); END
    ''');
      await expectLater(
        node.syncService.applyRemoteEvent(event),
        throwsA(
          isA<SyncHttpException>().having(
            (error) => error.statusCode,
            'statusCode',
            503,
          ),
        ),
      );
      expect(await node.eventStore.exists(event.eventId), isFalse);
      expect(await node.db.tagDao.getByName('new-tag'), isNull);
      await node.db.customStatement('DROP TRIGGER reject_assignment');
      expect(await node.syncService.applyRemoteEvent(event), isTrue);
      expect((await node.db.tagDao.getByComic(comic)).single.name, 'new-tag');
    },
  );

  test(
    'missing comic still retains valid progress for restoration after import',
    () async {
      final key = SyncKeys.comicSyncKey('/book');
      final event = _event('unknown-progress', 'reading_progress', key, {
        'chapterSortKey': '001',
        'page': 23,
        'scrollOffset': 0,
      });
      expect(await node.syncService.applyRemoteEvent(event), isFalse);
      expect(await node.eventStore.exists(event.eventId), isTrue);
      final comic = await seedComic(node.db, '/library/book');
      await seedChapter(node.db, comic, '001');
      await node.syncService.restoreProgress(key);
      expect((await node.db.readingProgressDao.getByComic(comic))?.page, 23);
      expect(await node.eventStore.countAll(), 1);
    },
  );
}
