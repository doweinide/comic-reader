import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_color_tuning.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_gesture.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_keyboard.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/sync_failure.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_sink_impl.dart';
import 'package:flutter_starter/features/sync/protocol/sync_protocol.dart';

import 'metadata_sync_e2e_test.dart'
    show SyncNode, createNode, seedChapter, seedComic;

const _original = SyncSelection(readerSettings: false);
final _originalEntityTypes = _original.entityTypes;

const _bookmarks = SyncSelection(
  readerSettings: false,
  readingProgress: false,
  favorites: false,
  tags: false,
  collections: false,
  comicFiles: false,
);
const _progress = SyncSelection(
  readerSettings: false,
  favorites: false,
  bookmarks: false,
  tags: false,
  collections: false,
  comicFiles: false,
);
const _none = SyncSelection(
  readerSettings: false,
  readingProgress: false,
  favorites: false,
  bookmarks: false,
  tags: false,
  collections: false,
  comicFiles: false,
);

final _readerOnly = _none.copyWith(
  readerSettings: true,
  pageColorIndex: false,
  pageOcrIndex: false,
);

/// Runs the real client, JSON protocol, authentication and Shelf routes without
/// opening a TCP listener. Gates model changes while a response is in flight.
class _ShelfAdapter implements HttpClientAdapter {
  late shelf.Handler handler;
  bool legacy = false;
  final requests = <RequestOptions>[];
  final sent = <SyncEvent>[];
  final received = <SyncEvent>[];
  Future<void> Function(RequestOptions)? beforeRequest;
  Future<void> Function(RequestOptions)? afterResponse;

  void clear() {
    requests.clear();
    sent.clear();
    received.clear();
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        body.addAll(chunk);
      }
    }
    if (options.method == 'POST') {
      sent.addAll(
        SyncProtocol.eventsFromJson(jsonDecode(utf8.decode(body))['events']),
      );
    }
    await beforeRequest?.call(options);
    final headers = options.headers.map(
      (key, value) => MapEntry(key, '$value'),
    );
    final response = await handler(
      shelf.Request(options.method, options.uri, headers: headers, body: body),
    );
    final responseText = await response.readAsString();
    final json = jsonDecode(responseText) as Map<String, dynamic>;
    if (options.method == 'GET' && options.uri.path == '/sync/events') {
      received.addAll(SyncProtocol.eventsFromJson(json['events']));
    }
    if (legacy) {
      json.remove('allowedEntityTypes');
      json.remove('eventPageVersion');
    }
    await afterResponse?.call(options);
    return ResponseBody.fromString(
      jsonEncode(json),
      response.statusCode,
      headers: {
        ...response.headersAll,
        if (legacy) SyncProtocol.versionHeader: [],
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Peer {
  _Peer(this.node, this.adapter, this.dio, this.activities);

  final SyncNode node;
  final _ShelfAdapter adapter;
  final Dio dio;
  final SyncActivityStore activities;
  SyncSelection selection = _original;
  late final MetadataSyncServiceImpl service;
  late final Router router;

  late final _settingsEvents = SyncEventSinkImpl(
    node.db,
    node.eventStore,
    node.identity,
  );
  late final readerSettings = ReaderConfigLocalDataSource(
    node.db,
    events: _settingsEvents,
  );

  Future<ComicRow> book(String suffix) async =>
      (await node.db.comicDao.getAll()).singleWhere(
        (comic) => comic.sourcePath.endsWith(suffix),
      );

  Future<int> setRevision(int comicId, String hex) async {
    final chapter = (await node.db.chapterDao.getByComic(comicId)).single;
    await node.db.fileReferenceDao.removeByChapter(chapter.id);
    await node.db.fileReferenceDao.upsert(
      FileReferencesCompanion.insert(
        chapterId: chapter.id,
        path: chapter.path,
        fileHash: Value('sha256-file:${hex * 64}'),
      ),
    );
    return chapter.id;
  }

  static Future<_Peer> create(String id, {int pageSize = 2}) async {
    final node = await createNode(id, withServer: false);
    final adapter = _ShelfAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final peer = _Peer(node, adapter, dio, SyncActivityStore());
    peer.service = MetadataSyncServiceImpl(
      node.db,
      node.eventStore,
      node.tokenStore,
      node.deviceRepository,
      node.identity,
      SyncClient(dio: dio),
      pageSize,
      null,
      null,
      peer.activities,
      () => peer.selection,
    );
    peer.router = Router();
    SyncRoutes(
      db: node.db,
      eventStore: node.eventStore,
      tokenStore: node.tokenStore,
      localStorage: LocalStorage(await SharedPreferences.getInstance()),
      syncService: peer.service,
      manifestBuilder: ManifestBuilder(node.db),
      incomingDir: Directory.systemTemp,
      activityStore: peer.activities,
      selection: () => peer.selection,
    ).mount(peer.router);
    final comic = await seedComic(node.db, '/$id/Series');
    await seedChapter(node.db, comic, '001');
    return peer;
  }

  Future<void> close() async {
    dio.close(force: true);
    await activities.dispose();
    await service.dispose();
    await node.syncService.dispose();
    await _settingsEvents.dispose();
    await node.close();
  }

  Future<Set<String>> eventIds() async =>
      (await node.db.select(node.db.syncEvents).get())
          .map((event) => event.eventId)
          .toSet();
}

Future<void> _pair(_Peer a, _Peer b) async {
  a.adapter.handler = b.router.call;
  b.adapter.handler = a.router.call;
  for (final (self, remote) in [(a, b), (b, a)]) {
    await self.node.tokenStore.write(remote.node.deviceId, 'token');
    await self.node.deviceRepository.upsertDevice(
      Device(
        deviceId: remote.node.deviceId,
        name: remote.node.deviceId,
        platform: DevicePlatform.linux,
        address: '${remote.node.deviceId}:80',
        pairStatus: PairStatus.paired,
      ),
    );
  }
}

SyncEvent _event(String device, String type) {
  final key = SyncKeys.comicSyncKey('/Series');
  final page = SyncEvent.bookmarkTypes.contains(type) ? 2 : 3;
  final entryId = type == 'bookmark_entry'
      ? '0123456789abcdef0123456789abcdef'
      : null;
  final id = switch (type) {
    'reading_progress' || 'favorite' => key,
    'bookmark' || 'bookmark_entry' || 'favorite_page' =>
      SyncKeys.pageAnnotationId(key, '001', page, entryId: entryId),
    'privacy_placement' => 'archive:${'a' * 64}',
    'comic_tag' => '$key\x1Ftag-$device',
    'collection_comic' => 'collection-$device\x1F$key',
    _ => '$type-$device',
  };
  final payload = switch (type) {
    'reading_progress' => {'chapterSortKey': '001', 'page': 4},
    'favorite' => {'favorite': true},
    'privacy_placement' => {
      'private': false,
      'changedAt': '2025-01-01T00:00:00Z',
    },
    'bookmark' || 'bookmark_entry' => {
      'entryId': ?entryId,
      'comicSyncKey': key,
      'chapterSortKey': '001',
      'page': page,
      'note': 'note-$device',
    },
    'favorite_page' => {
      'comicSyncKey': key,
      'chapterSortKey': '001',
      'page': page,
      'favorite': true,
    },
    'tag' || 'collection' => {'name': '$type-$device'},
    'comic_tag' => {
      'comicSyncKey': key,
      'tagName': 'tag-$device',
      'assigned': true,
    },
    'collection_comic' => {
      'comicSyncKey': key,
      'collectionName': 'collection-$device',
      'member': true,
    },
    _ => <String, Object>{},
  };
  return SyncEvent(
    eventId: '$device-$type',
    deviceId: device,
    entityType: type,
    entityId: id,
    operation: SyncOperation.update,
    timestamp: DateTime.utc(
      2025,
      1,
      1,
      0,
      0,
      _originalEntityTypes.toList().indexOf(type),
    ),
    payload: payload,
  );
}

Future<void> _seedEvents(_Peer peer) async {
  for (final type in _originalEntityTypes) {
    await peer.node.eventStore.insertEvent(_event(peer.node.deviceId, type));
  }
}

Set<String> _ids(String device, Iterable<String> types) =>
    types.map((type) => '$device-$type').toSet();

void main() {
  late _Peer a;
  late _Peer b;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    a = await _Peer.create('a');
    b = await _Peer.create('b');
    await _pair(a, b);
  });

  tearDown(() async {
    await a.close();
    await b.close();
  });

  test(
    'first reader-settings round transfers legacy defaults and new book settings, including pairing corrections and resets',
    () async {
      a.selection = b.selection = _readerOnly;
      final aBook = (await a.book('/Series')).id;
      final bBook = (await b.book('/Series')).id;
      final aChapter = await a.setRevision(aBook, 'a');
      final bChapter = await b.setRevision(bBook, 'a');
      const global = ReaderConfig(
        direction: ReadingDirection.ltr,
        fit: PageFit.width,
        shortcutZoomScale: 4,
        pageTurnAnimMs: 420,
      );
      const override = ReaderConfig(
        mode: ReaderMode.continuous,
        fit: PageFit.original,
        shortcutZoomScale: 3,
        rotateQuarterTurns: 2,
        autoCrop: true,
        coverAlone: false,
        splitWidePages: true,
        margins: CropMargins(left: .11),
        colorTuning: ReaderColorTuning(
          mode: ReaderColorMode.fourTone,
          brightness: .12,
          contrast: .30,
          gamma: 1.45,
        ),
        gestures: GestureMapping(
          doubleTap: ReaderAction.toggleZoom,
          longPressMenu: false,
        ),
        keyboard: ReaderKeyboardMapping(
          overrides: [
            ReaderKeyBinding(
              keyId: 90,
              action: ReaderAction.toggleZoom,
              control: true,
            ),
          ],
        ),
      );
      // An existing installation saved its global default before sync support.
      await ReaderConfigLocalDataSource(a.node.db).save(global);
      await b.readerSettings.save(override, comicId: bBook);
      await b.readerSettings.setPairingStart(
        bBook,
        bChapter,
        'chapter/007.png',
        true,
      );

      await a.service.syncWithDevice('b');

      expect((await b.readerSettings.load()).toJson(), global.toJson());
      expect(
        (await a.readerSettings.load(comicId: aBook)).toJson(),
        override.toJson(),
      );
      expect(await a.readerSettings.loadPairingStarts(aBook, aChapter), {
        'chapter/007.png',
      });
      expect(a.adapter.sent.map((e) => e.entityType).toSet(), {
        'reader_config',
      });
      expect(a.adapter.received.map((e) => e.entityType).toSet(), {
        'reader_config',
        'reader_pairing',
      });

      await a.readerSettings.resetComic(aBook);
      await a.readerSettings.resetPairingStarts(aBook, aChapter);
      await b.service.syncWithDevice('a');

      expect(await b.readerSettings.hasComicOverride(bBook), isFalse);
      expect(
        (await b.readerSettings.load(comicId: bBook)).toJson(),
        global.toJson(),
      );
      expect(
        await b.readerSettings.loadPairingStarts(bBook, bChapter),
        isEmpty,
      );
      final bookEvents = b.adapter.received.where(
        (e) => e.payload['comicSyncKey'] == 'series',
      );
      expect(bookEvents.map((e) => (e.entityType, e.operation)).toSet(), {
        ('reader_config', SyncOperation.delete),
        ('reader_pairing', SyncOperation.delete),
      });
    },
  );

  test(
    'reader settings defer unknown books, honor opt-out, and exclude ambiguous or private sources',
    () async {
      a.selection = _readerOnly;
      b.selection = _readerOnly.copyWith(readerSettings: false);
      final aPending = await seedComic(a.node.db, '/a/NewSeries');
      await seedChapter(a.node.db, aPending, '002');
      final aChapter = await a.setRevision(aPending, 'b');
      final aBook = (await a.book('/Series')).id;
      final bBook = (await b.book('/Series')).id;
      final private = await seedComic(a.node.db, '/a/Hidden');
      await (a.node.db.update(a.node.db.comics)
            ..where((row) => row.id.equals(private)))
          .write(const ComicsCompanion(isPrivate: Value(true)));
      const settings = ReaderConfig(fit: PageFit.height, shortcutZoomScale: 5);
      await a.readerSettings.save(settings, comicId: aPending);
      await a.readerSettings.setPairingStart(
        aPending,
        aChapter,
        '009.png',
        true,
      );
      await a.readerSettings.save(settings, comicId: private);
      // A previously unique local book became ambiguous after the edit.
      await a.readerSettings.save(settings, comicId: aBook);
      await seedComic(a.node.db, '/second/Series');
      await a.service.syncWithDevice('b');
      expect(a.adapter.sent, isEmpty);

      b.selection = _readerOnly;
      await a.service.syncWithDevice('b');
      expect(a.adapter.sent.map((e) => e.payload['comicSyncKey']).toSet(), {
        'newseries',
      });
      expect(await b.readerSettings.hasComicOverride(bBook), isFalse);

      final unrelated = await seedComic(b.node.db, '/b/Unrelated');
      await seedChapter(b.node.db, unrelated, '001');
      final bNew = await seedComic(b.node.db, '/b/NewSeries');
      await seedChapter(b.node.db, bNew, '002');
      final bChapter = await b.setRevision(bNew, 'c');
      b.selection = _readerOnly.copyWith(readerSettings: false);
      await b.service.restoreProgress('newseries', chapterSortKey: '002');
      expect(
        (await b.readerSettings.load(comicId: bNew)).toJson(),
        settings.toJson(),
      );
      expect(await b.readerSettings.loadPairingStarts(bNew, bChapter), isEmpty);
      await b.setRevision(bNew, 'b');
      await b.service.restoreProgress('newseries', chapterSortKey: '002');
      expect(await b.readerSettings.loadPairingStarts(bNew, bChapter), {
        '009.png',
      });
    },
  );

  test(
    'mixed-version HTTP push and pull defer range covers until both devices support them',
    () async {
      for (final peer in [a, b]) {
        final entry = _event(peer.node.deviceId, 'bookmark_entry');
        await peer.node.eventStore.insertEvent(
          SyncEvent(
            eventId: entry.eventId,
            entityType: entry.entityType,
            entityId: entry.entityId,
            deviceId: entry.deviceId,
            timestamp: entry.timestamp,
            operation: entry.operation,
            payload: {
              ...entry.payload,
              'coverCrop': {
                'left': 0,
                'top': .1,
                'width': 1,
                'height': .8,
                'firstPage': 0,
                'lastPage': 4,
                'layout': 'verticalRange',
              },
            },
          ),
        );
      }
      final favorite = _event('a', 'favorite');
      await a.node.eventStore.insertEvent(favorite);
      a.adapter.beforeRequest = (options) async {
        // An older remote only intersects the pre-range content tokens.
        final content = (options.headers['x-sync-content'] as String).split(
          ',',
        );
        options.headers['x-sync-content'] = content
            .where((type) => type != SyncSelection.bookmarkRangeCapability)
            .join(',');
      };
      await a.service.pushEvents(
        'b',
        await a.node.eventStore.eventsSince(null),
      );
      expect(a.adapter.sent.map((event) => event.eventId), [favorite.eventId]);
      a.adapter.clear();
      await a.service.syncWithDevice('b');
      expect(await a.eventIds(), isNot(contains('b-bookmark_entry')));
      expect(await b.eventIds(), isNot(contains('a-bookmark_entry')));
      expect(await b.eventIds(), contains(favorite.eventId));
      a.adapter.beforeRequest = null;
      await a.service.syncWithDevice('b');
      expect(await a.eventIds(), contains('b-bookmark_entry'));
      expect(await b.eventIds(), contains('a-bookmark_entry'));
    },
  );

  test(
    'bookmark-only pages send both annotation types and later choices replay unchecked history',
    () async {
      await _seedEvents(a);
      await _seedEvents(b);
      a.selection = _bookmarks;
      await a.service.syncWithDevice('b');
      expect(
        a.adapter.sent.map((event) => event.entityType).toSet(),
        _bookmarks.entityTypes,
      );
      expect(
        a.adapter.received.map((event) => event.entityType).toSet(),
        _bookmarks.entityTypes,
      );
      expect(await a.eventIds(), {
        ..._ids('a', _originalEntityTypes),
        ..._ids('b', _bookmarks.entityTypes),
      });
      expect(await b.eventIds(), {
        ..._ids('b', _originalEntityTypes),
        ..._ids('a', _bookmarks.entityTypes),
      });
      expect(await a.node.eventStore.pageCursor('b', outgoing: false), isNull);
      expect((await a.node.eventStore.cursorOf('b'))?.lastPullAt, isNull);

      a.adapter.clear();
      a.selection = _progress;
      await a.service.syncWithDevice('b');
      expect(a.adapter.sent.map((event) => event.entityType).toSet(), {
        'reading_progress',
      });
      expect(a.adapter.received.map((event) => event.entityType).toSet(), {
        'reading_progress',
      });
      expect(await a.eventIds(), contains('b-reading_progress'));
      expect(await b.eventIds(), contains('a-reading_progress'));

      a.selection = _original;
      await a.service.syncWithDevice('b');
      final all = {
        ..._ids('a', _originalEntityTypes),
        ..._ids('b', _originalEntityTypes),
      };
      expect(await a.eventIds(), all);
      expect(await b.eventIds(), all);
      a.adapter.clear();
      await a.service.syncWithDevice('b');
      expect(a.adapter.sent, isEmpty);
      expect(a.adapter.received, isEmpty);
    },
  );

  test(
    'peer choices intersect both directions and re-enabling categories recovers old events',
    () async {
      await _seedEvents(a);
      await _seedEvents(b);
      b.selection = _original.copyWith(favorites: false, tags: false);
      await a.service.syncWithDevice('b');
      expect(
        a.adapter.sent.map((event) => event.entityType).toSet(),
        b.selection.entityTypes,
      );
      expect(
        a.adapter.received.map((event) => event.entityType).toSet(),
        b.selection.entityTypes,
      );
      expect(await a.eventIds(), isNot(contains('b-favorite')));
      expect(await b.eventIds(), isNot(contains('a-comic_tag')));
      expect((await a.node.eventStore.cursorOf('b'))?.lastPullAt, isNull);

      b.selection = _original;
      await a.service.syncWithDevice('b');
      final all = {
        ..._ids('a', _originalEntityTypes),
        ..._ids('b', _originalEntityTypes),
      };
      expect(await a.eventIds(), all);
      expect(await b.eventIds(), all);
    },
  );

  test(
    'peer disables all metadata: no data crosses and re-enabling replays history',
    () async {
      await _seedEvents(a);
      await _seedEvents(b);
      b.selection = _none;
      await a.service.syncWithDevice('b');
      expect(a.adapter.sent, isEmpty);
      expect(a.adapter.received, isEmpty);
      expect(await a.eventIds(), _ids('a', _originalEntityTypes));
      expect(await b.eventIds(), _ids('b', _originalEntityTypes));
      expect(a.activities.activities, isEmpty);
      expect(b.activities.activities, isEmpty);
      expect((await a.node.eventStore.cursorOf('b'))?.lastPullAt, isNull);
      expect((await a.node.eventStore.cursorOf('b'))?.lastPushAt, isNull);

      b.selection = _original;
      await a.service.syncWithDevice('b');
      final all = {
        ..._ids('a', _originalEntityTypes),
        ..._ids('b', _originalEntityTypes),
      };
      expect(await a.eventIds(), all);
      expect(await b.eventIds(), all);
    },
  );

  test(
    'all metadata disabled performs no requests or activity including a merge',
    () async {
      a.selection = _none.copyWith(comicFiles: true);
      await a.service.syncWithDevice('b');
      await a.service.syncNow();
      expect(await a.service.pullEvents('b'), isEmpty);
      await a.service.pushEvents('b', [_event('a', 'favorite')]);
      expect(await a.service.mergeWithDevices(['b']), isEmpty);
      expect(a.adapter.requests, isEmpty);
      expect(a.activities.activities, isEmpty);
      expect(b.activities.activities, isEmpty);
      expect(await a.node.eventStore.pageCursor('b', outgoing: false), isNull);
    },
  );

  test('默认移动同步保留对端较新进度，重复点击不会发布本机未读状态', () async {
    a.selection = _progress;
    b.selection = _progress;
    final remote = _event('b', 'reading_progress');
    await b.service.applyRemoteEvent(remote);
    for (var round = 0; round < 2; round++) {
      expect(await a.service.mergeWithDevices(['b']), isEmpty);
    }
    for (final peer in [a, b]) {
      final comic = (await peer.node.db.comicDao.getAll()).single;
      expect(
        (await peer.node.db.readingProgressDao.getByComic(comic.id))?.page,
        4,
      );
      expect(await peer.eventIds(), {remote.eventId});
    }
    expect(
      a.adapter.requests.any((request) => request.uri.path == '/sync/progress'),
      isFalse,
    );
  });

  test(
    'changing local choice during pull rejects the unacknowledged page and retry recovers it',
    () async {
      await _seedEvents(b);
      a.selection = _bookmarks;
      a.adapter.afterResponse = (request) async {
        if (request.method == 'GET') a.selection = _progress;
      };
      await expectLater(
        a.service.syncWithDevice('b'),
        throwsA(isA<SyncFailure>()),
      );
      expect(await a.eventIds(), isEmpty);
      expect(
        await a.node.eventStore.pageCursor(
          'b',
          outgoing: false,
          scope: _bookmarks.metadataScope,
        ),
        isNull,
      );
      expect(a.adapter.sent, isEmpty);
      a.adapter.afterResponse = null;
      a.selection = _bookmarks;
      await a.service.syncWithDevice('b');
      expect(await a.eventIds(), _ids('b', _bookmarks.entityTypes));
    },
  );

  test(
    'changing local choice during push never acknowledges its old scoped cursor',
    () async {
      await _seedEvents(a);
      a.selection = _bookmarks;
      String? acknowledgedBeforePush;
      a.adapter.beforeRequest = (request) async {
        if (request.method == 'POST') {
          acknowledgedBeforePush = await a.node.eventStore.pageCursor(
            'b',
            outgoing: true,
            scope: _bookmarks.metadataScope,
          );
        }
      };
      a.adapter.afterResponse = (request) async {
        if (request.method == 'POST') a.selection = _progress;
      };
      await expectLater(
        a.service.syncWithDevice('b'),
        throwsA(isA<SyncFailure>()),
      );
      expect(
        await a.node.eventStore.pageCursor(
          'b',
          outgoing: true,
          scope: _bookmarks.metadataScope,
        ),
        acknowledgedBeforePush,
      );
      a.adapter.afterResponse = null;
      a.adapter.beforeRequest = null;
      a.selection = _bookmarks;
      await a.service.syncWithDevice('b');
      expect(await b.eventIds(), _ids('a', _bookmarks.entityTypes));
    },
  );

  test(
    'peer disables a category after pull: push is rejected whole and later replay succeeds',
    () async {
      await _seedEvents(a);
      a.adapter.beforeRequest = (request) async {
        if (request.method == 'POST') b.selection = _none;
      };
      await expectLater(
        a.service.syncWithDevice('b'),
        throwsA(isA<SyncFailure>()),
      );
      expect(await b.eventIds(), isEmpty);
      expect(await a.node.eventStore.pageCursor('b', outgoing: true), isNull);
      a.adapter.beforeRequest = null;
      b.selection = _original;
      await a.service.syncWithDevice('b');
      expect(await b.eventIds(), _ids('a', _originalEntityTypes));
    },
  );

  test(
    'queued merge rejects a changed selection before applying events',
    () async {
      await b.service.applyRemoteEvent(_event('b', 'reading_progress'));
      final firstPullEntered = Completer<void>();
      final releaseFirstPull = Completer<void>();
      a.adapter.afterResponse = (request) async {
        if (request.uri.path == '/sync/events' &&
            request.method == 'GET' &&
            !firstPullEntered.isCompleted) {
          firstPullEntered.complete();
          await releaseFirstPull.future;
        }
      };
      final first = expectLater(
        a.service.syncWithDevice('b'),
        throwsA(isA<SyncFailure>()),
      );
      await firstPullEntered.future;
      final mergeQueued = a.activities.watch().firstWhere(
        (values) =>
            values.any((value) => value.phase == SyncActivityPhase.queued),
      );
      final merge = a.service.mergeWithDevices(['b']);
      await mergeQueued;
      expect(a.adapter.requests.map((request) => request.uri.path), [
        '/sync/events',
      ]);

      a.selection = _bookmarks;
      releaseFirstPull.complete();
      await first;
      expect(await merge, ['b']);
      expect(
        a.adapter.requests,
        hasLength(1),
        reason:
            'queued work must fail before making requests under a different choice',
      );
      expect(a.adapter.sent, isEmpty);
      expect(
        await a.eventIds(),
        isEmpty,
        reason: 'queued work must not apply content under a different choice',
      );
      expect(
        a.activities.activities.any((activity) => activity.isActive),
        isFalse,
      );
      expect(await a.node.eventStore.pageCursor('b', outgoing: false), isNull);
      expect(await a.node.eventStore.pageCursor('b', outgoing: true), isNull);
    },
  );

  test(
    'partial full sync preserves all-data page cursors and status timestamps',
    () async {
      await _seedEvents(a);
      await _seedEvents(b);
      await a.service.syncWithDevice('b');
      final pull = await a.node.eventStore.pageCursor('b', outgoing: false);
      final push = await a.node.eventStore.pageCursor('b', outgoing: true);
      final timestamps = await a.node.eventStore.cursorOf('b');
      expect(pull, isNotNull);
      expect(push, isNotNull);
      expect(timestamps?.lastPullAt, isNotNull);
      expect(timestamps?.lastPushAt, isNotNull);

      a.adapter.clear();
      a.selection = _bookmarks;
      await a.service.syncWithDevice('b', fullSync: true);
      expect(
        a.adapter.sent.map((event) => event.entityType).toSet(),
        _bookmarks.entityTypes,
      );
      expect(
        a.adapter.received.map((event) => event.entityType).toSet(),
        _bookmarks.entityTypes,
      );
      expect(await a.node.eventStore.pageCursor('b', outgoing: false), pull);
      expect(await a.node.eventStore.pageCursor('b', outgoing: true), push);
      final after = await a.node.eventStore.cursorOf('b');
      expect(after?.lastPullAt, timestamps?.lastPullAt);
      expect(after?.lastPushAt, timestamps?.lastPushAt);

      a.selection = _original;
      a.adapter.clear();
      await a.service.syncWithDevice('b');
      expect(a.adapter.sent, isEmpty);
      expect(a.adapter.received, isEmpty);
    },
  );

  test(
    'legacy peer response is rejected without confirmation and upgrade permits retry',
    () async {
      await _seedEvents(a);
      await _seedEvents(b);
      a.adapter.legacy = true;
      a.selection = _bookmarks;
      await expectLater(
        a.service.syncWithDevice('b'),
        throwsA(
          isA<SyncFailure>().having(
            (e) => e.message,
            'message',
            contains('同步版本不一致'),
          ),
        ),
      );
      expect(a.adapter.sent, isEmpty);
      expect(await a.eventIds(), _ids('a', _originalEntityTypes));
      expect(await b.eventIds(), _ids('b', _originalEntityTypes));
      expect(
        await a.node.eventStore.pageCursor(
          'b',
          outgoing: false,
          scope: _bookmarks.metadataScope,
        ),
        isNull,
      );
      expect(
        await a.node.eventStore.pageCursor(
          'b',
          outgoing: true,
          scope: _bookmarks.metadataScope,
        ),
        isNull,
      );
      expect((await a.node.eventStore.cursorOf('b'))?.lastPullAt, isNull);
      expect((await a.node.eventStore.cursorOf('b'))?.lastPushAt, isNull);
      a.adapter.legacy = false;
      await a.service.syncWithDevice('b');
      expect(await a.eventIds(), {
        ..._ids('a', _originalEntityTypes),
        ..._ids('b', _bookmarks.entityTypes),
      });
    },
  );
}
