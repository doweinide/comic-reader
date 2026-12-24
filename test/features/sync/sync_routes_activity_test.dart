import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event_page.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_service.dart';
import 'package:flutter_starter/features/sync/protocol/sync_protocol.dart';

import 'metadata_sync_e2e_test.dart' show SyncNode, createNode;

class _BlockedApplyService implements SyncService {
  final entered = Completer<void>();
  final release = Completer<void>();
  int applications = 0;

  @override
  Future<bool> applyRemoteEvent(SyncEvent event) async {
    applications++;
    entered.complete();
    await release.future;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingService implements SyncService {
  final progressEntered = Completer<void>();
  final progressGate = Completer<void>();
  int applications = 0;

  @override
  Future<List<SyncEvent>> progressSnapshot() async {
    progressEntered.complete();
    await progressGate.future;
    throw StateError('snapshot failed');
  }

  @override
  Future<bool> applyRemoteEvent(SyncEvent event) async {
    if (applications++ == 0) return true;
    throw SyncHttpException('write failed', 503);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SyncEvent _event(
  String id,
  String comicKey, {
  String deviceId = 'self',
  String type = 'favorite',
}) => SyncEvent(
  eventId: id,
  deviceId: deviceId,
  entityType: type,
  entityId: comicKey,
  operation: SyncOperation.update,
  timestamp: DateTime.utc(2026),
  payload: type == 'favorite' ? {'favorite': true} : {},
);

void main() {
  late SyncNode node;
  late SyncActivityStore activities;
  late LocalStorage storage;
  late Router router;
  late SyncRoutes routeService;

  Router routes({
    SyncService? service,
    Duration metadataTimeout = const Duration(seconds: 30),
  }) {
    final value = Router();
    routeService = SyncRoutes(
      db: node.db,
      eventStore: node.eventStore,
      tokenStore: node.tokenStore,
      syncService: service ?? node.syncService,
      manifestBuilder: ManifestBuilder(node.db),
      incomingDir: Directory.systemTemp,
      localStorage: storage,
      activityStore: activities,
      metadataTimeout: metadataTimeout,
    );
    routeService.mount(value);
    return value;
  }

  shelf.Request request(
    String method,
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) => shelf.Request(
    method,
    Uri.parse('http://in-process$path'),
    headers: {
      'x-device-id': 'peer',
      'x-sync-protocol': '1',
      'authorization': 'Bearer token',
      ...?headers,
    },
    body: body,
  );

  Future<shelf.Response> consume(shelf.Request request) async {
    final response = await router.call(request);
    await response.read().drain<void>();
    return response;
  }

  Future<void> seedComic(String path, {bool private = false}) => node.db
      .into(node.db.comics)
      .insert(
        ComicsCompanion.insert(
          title: path,
          sourcePath: path,
          sortKey: path,
          isPrivate: Value(private),
        ),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
    node = await createNode('self', withServer: false);
    activities = SyncActivityStore();
    await node.tokenStore.write('peer', 'token');
    router = routes();
  });

  tearDown(() async {
    await activities.dispose();
    await node.syncService.dispose();
    await node.close();
  });

  test(
    'old metadata clients are rejected before reading or applying data',
    () async {
      for (final version in [null, '0', '99']) {
        for (final (method, path) in [
          ('GET', '/sync/events?paged=1'),
          ('GET', '/sync/progress'),
          ('POST', '/sync/events'),
        ]) {
          final response = await router.call(
            shelf.Request(
              method,
              Uri.parse('http://in-process$path'),
              headers: {
                'authorization': 'Bearer token',
                'x-device-id': 'peer',
                'x-sync-protocol': ?version,
              },
              body: method == 'POST' ? '{"events":[]}' : null,
            ),
          );
          expect(response.statusCode, 426);
          expect(await response.readAsString(), contains('同步版本不一致'));
        }
      }
      expect(activities.activities, isEmpty);
      expect(await node.eventStore.countAll(), 0);
      for (final path in ['/sync/events', '/sync/events?paged=1&since=0']) {
        final response = await router.call(request('GET', path));
        expect(response.statusCode, 426);
        await response.read().drain<void>();
      }
    },
  );

  test(
    'unauthorized metadata and authenticated health checks create no tasks',
    () async {
      for (final path in ['/sync/events', '/sync/progress']) {
        expect(
          (await router.call(
            request('GET', path, headers: {'authorization': 'Bearer wrong'}),
          )).statusCode,
          403,
        );
      }
      expect(
        (await router.call(
          request(
            'POST',
            '/sync/events',
            headers: {'authorization': 'Bearer wrong'},
          ),
        )).statusCode,
        403,
      );
      expect(
        (await router.call(request('GET', '/sync/whoami'))).statusCode,
        200,
      );
      expect(activities.activities, isEmpty);
    },
  );

  test(
    'successful response stays active until its body has been consumed',
    () async {
      await seedComic('/public');
      await node.eventStore.insertEvent(
        _event('local', SyncKeys.comicSyncKey('/public')),
      );
      final response = await router.call(
        request('GET', '/sync/events?paged=1'),
      );
      expect(response.statusCode, 200);
      expect(response.contentLength, greaterThan(0));
      expect(activities.activities.single.isActive, isTrue);

      final body = StreamIterator(response.read());
      expect(await body.moveNext(), isTrue);
      expect(utf8.decode(body.current), contains('local'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(activities.activities.single.isActive, isTrue);
      expect(await body.moveNext(), isFalse);
      expect(activities.activities.single.phase, SyncActivityPhase.completed);
    },
  );

  test(
    'cancelling an unread response fails and releases the activity',
    () async {
      await seedComic('/public');
      final response = await router.call(request('GET', '/sync/progress'));
      expect(activities.activities.single.isActive, isTrue);
      final body = response.read().listen((_) {});
      await body.cancel();
      expect(activities.activities.single.phase, SyncActivityPhase.failed);
      expect(activities.activities.single.error, contains('中断'));
    },
  );

  test('an abandoned response expires even when never consumed', () async {
    final response = await routes(
      metadataTimeout: const Duration(milliseconds: 80),
    ).call(request('GET', '/sync/progress'));
    expect(activities.activities.single.isActive, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(activities.activities.single.phase, SyncActivityPhase.failed);
    expect(activities.activities.single.error, contains('超时'));
    await expectLater(
      response.read().drain<void>(),
      throwsA(isA<TimeoutException>()),
    );
  });

  test(
    'an incomplete upload is cancelled without awaiting stuck cleanup',
    () async {
      var cancelled = false;
      final cancellation = Completer<void>();
      final body = StreamController<List<int>>(
        onCancel: () {
          cancelled = true;
          return cancellation.future;
        },
      );
      final pending = routes(
        metadataTimeout: const Duration(milliseconds: 80),
      ).call(request('POST', '/sync/events', body: body.stream));
      body.add(utf8.encode('{"events":['));
      final response = await pending.timeout(const Duration(seconds: 1));
      expect(response.statusCode, 408);
      expect(
        SyncHttpException('timeout', response.statusCode).isOffline,
        isTrue,
        reason:
            'server deadlines must follow the bounded connection retry path',
      );
      expect(cancelled, isTrue);
      expect(await node.eventStore.countAll(), 0);
      expect(activities.activities.single.phase, SyncActivityPhase.failed);
      cancellation.complete();
      await body.close();
      await response.read().drain<void>();
    },
  );

  test(
    'expired apply stops after the in-flight event and does not acknowledge',
    () async {
      final service = _BlockedApplyService();
      final pending =
          routes(
            service: service,
            metadataTimeout: const Duration(milliseconds: 80),
          ).call(
            request(
              'POST',
              '/sync/events',
              body: jsonEncode({
                'events': SyncProtocol.eventsToJson([
                  _event('first', 'first'),
                  _event('second', 'second'),
                ]),
              }),
            ),
          );
      await service.entered.future;
      final response = await pending;
      expect(response.statusCode, 408);
      expect(activities.activities.single.phase, SyncActivityPhase.failed);
      service.release.complete();
      await Future<void>.delayed(Duration.zero);
      expect(service.applications, 1);
      expect(activities.activities.single.phase, SyncActivityPhase.failed);
      await response.read().drain<void>();
    },
  );

  test(
    'closing the library refuses new requests and waits for an active write',
    () async {
      final service = _BlockedApplyService();
      router = routes(service: service);
      final pending = router.call(
        request(
          'POST',
          '/sync/events',
          body: jsonEncode({
            'events': SyncProtocol.eventsToJson([
              _event('first', 'first'),
              _event('second', 'second'),
            ]),
          }),
        ),
      );
      await service.entered.future;
      var closed = false;
      final closing = routeService.close().then((_) => closed = true);
      expect((await pending).statusCode, 409);
      expect((await consume(request('GET', '/sync/whoami'))).statusCode, 409);
      expect(closed, isFalse);
      service.release.complete();
      await closing;
      expect(service.applications, 1);
      expect(closed, isTrue);
    },
  );

  test(
    'cancel receiving rejects later pages from the same session but permits a new sync',
    () async {
      var cancelled = false;
      final body = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      final pending = router.call(
        request(
          'POST',
          '/sync/events',
          body: body.stream,
          headers: {'x-sync-session': 'cancelled-session'},
        ),
      );
      await Future<void>.delayed(Duration.zero);
      routeService.cancelMetadata(deviceId: 'peer');
      final response = await pending;
      expect(response.statusCode, 409);
      expect(
        jsonDecode(await response.readAsString())['code'],
        'sync_cancelled',
      );
      expect(cancelled, isTrue);
      expect(activities.activities.single.phase, SyncActivityPhase.canceled);
      await body.close();
      final eventBody = jsonEncode({
        'events': SyncProtocol.eventsToJson([
          _event('after-cancel', 'book', deviceId: 'peer'),
        ]),
      });
      final blocked = await router.call(
        request(
          'POST',
          '/sync/events',
          body: eventBody,
          headers: {'x-sync-session': 'cancelled-session'},
        ),
      );
      expect(blocked.statusCode, 409);
      await blocked.read().drain<void>();
      expect(await node.eventStore.exists('after-cancel'), isFalse);
      expect(activities.activities, hasLength(1));
      final retry = await consume(
        request(
          'POST',
          '/sync/events',
          body: eventBody,
          headers: {'x-sync-session': 'fresh-session'},
        ),
      );
      expect(retry.statusCode, 200);
      expect(await node.eventStore.exists('after-cancel'), isTrue);
      expect(activities.activities.first.phase, SyncActivityPhase.completed);
      expect(activities.activities.last.phase, SyncActivityPhase.canceled);
    },
  );

  test('cancel receiving stops after the already running event', () async {
    final service = _BlockedApplyService();
    router = routes(service: service);
    final pending = router.call(
      request(
        'POST',
        '/sync/events',
        body: jsonEncode({
          'events': SyncProtocol.eventsToJson([
            _event('first', 'first'),
            _event('second', 'second'),
          ]),
        }),
      ),
    );
    await service.entered.future;
    routeService.cancelMetadata();
    final response = await pending;
    expect(response.statusCode, 409);
    expect(activities.activities.single.phase, SyncActivityPhase.canceled);
    service.release.complete();
    await Future<void>.delayed(Duration.zero);
    expect(service.applications, 1);
    expect(activities.activities.single.phase, SyncActivityPhase.canceled);
    await response.read().drain<void>();
  });

  test('cancel receiving is isolated by authenticated peer', () async {
    await node.tokenStore.write('other', 'token');
    final firstBody = StreamController<List<int>>();
    final otherBody = StreamController<List<int>>();
    final first = router.call(
      request('POST', '/sync/events', body: firstBody.stream),
    );
    final other = router.call(
      request(
        'POST',
        '/sync/events',
        body: otherBody.stream,
        headers: {'x-device-id': 'other'},
      ),
    );
    await Future<void>.delayed(Duration.zero);
    routeService.cancelMetadata(deviceId: 'peer');
    final cancelled = await first;
    expect(cancelled.statusCode, 409);
    await cancelled.read().drain<void>();
    expect(
      activities.activities.where((a) => a.isActive).single.deviceId,
      'other',
    );
    otherBody.add(utf8.encode('{"events":[]}'));
    await otherBody.close();
    final completed = await other;
    expect(completed.statusCode, 200);
    await completed.read().drain<void>();
    await firstBody.close();
    expect(activities.activities.single.phase, SyncActivityPhase.canceled);
  });

  test(
    'cancel unread response releases its activity without turning it into failure',
    () async {
      final response = await router.call(request('GET', '/sync/progress'));
      routeService.cancelMetadata();
      await expectLater(
        response.read().drain<void>(),
        throwsA(isA<SyncCancelledException>()),
      );
      expect(activities.activities.single.phase, SyncActivityPhase.canceled);
      expect(activities.activities.single.error, isNull);
    },
  );

  test('cancelling a paused response retains its failed outcome', () async {
    await seedComic('/public');
    final response = await router.call(request('GET', '/sync/progress'));
    final body = StreamIterator(response.read());
    expect(await body.moveNext(), isTrue);
    await body.cancel();
    expect(activities.activities.single.phase, SyncActivityPhase.failed);
    expect(activities.activities.single.error, contains('中断'));
    expect(activities.activities.single.isActive, isFalse);
  });

  test(
    'concurrent pages finish only after every response body is consumed',
    () async {
      await seedComic('/public');
      await node.eventStore.insertEvent(
        _event('local', SyncKeys.comicSyncKey('/public')),
      );
      const headers = {'x-sync-session': 'concurrent'};
      final responses = await Future.wait([
        router.call(request('GET', '/sync/events?paged=1', headers: headers)),
        router.call(request('GET', '/sync/progress', headers: headers)),
      ]);
      expect(activities.activities, hasLength(1));
      expect(activities.activities.single.isActive, isTrue);
      await responses.first.read().drain<void>();
      expect(activities.activities.single.isActive, isTrue);
      await responses.last.read().drain<void>();
      expect(activities.activities.single.phase, SyncActivityPhase.completed);
      expect(activities.activities.single.pushedCount, 2);
    },
  );

  test('sequence pages count only public events actually returned', () async {
    await seedComic('/public');
    await seedComic('/private-title', private: true);
    final publicKey = SyncKeys.comicSyncKey('/public');
    final privateKey = SyncKeys.comicSyncKey('/private-title');
    await node.eventStore.insertEvent(_event('public', publicKey));
    await node.eventStore.insertEvent(_event('private', privateKey));
    await node.eventStore.insertEvent(
      _event('echo', publicKey, deviceId: 'peer'),
    );

    for (final path in [
      '/sync/events?paged=1',
      '/sync/events?paged=1&limit=10',
    ]) {
      final response = await router.call(request('GET', path));
      final body = jsonDecode(await response.readAsString()) as Map;
      expect((body['events'] as List), hasLength(1));
      final activity = activities.activities.first;
      expect(activity.phase, SyncActivityPhase.completed);
      expect(activity.deviceId, 'peer');
      expect(activity.deviceName, isNull);
      expect(activity.pushedCount, 1);
      expect(activity.pulledCount, 0);
      expect(activity.entityCounts, {'favorite': 1});
      expect(activity.detail, isNot(contains('private-title')));
    }
    expect(activities.activities, hasLength(2));
  });

  test(
    'one session aggregates paged pulls and pushes into one history row',
    () async {
      await seedComic('/public');
      final key = SyncKeys.comicSyncKey('/public');
      for (var index = 0; index < 5; index++) {
        await node.eventStore.insertEvent(_event('local-$index', key));
      }
      const headers = {'x-sync-session': 'one-merge'};
      String? cursor;
      var requests = 0;
      while (true) {
        final response = await router.call(
          request(
            'GET',
            '/sync/events?paged=1&limit=2${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}',
            headers: headers,
          ),
        );
        final body = jsonDecode(await response.readAsString()) as Map;
        requests++;
        expect(response.statusCode, 200);
        expect(activities.activities, hasLength(1));
        expect(activities.activities.single.isActive, isFalse);
        cursor = body['nextCursor'] as String;
        if (body['hasMore'] != true) break;
      }
      expect(requests, greaterThan(1));
      await consume(
        request(
          'POST',
          '/sync/events',
          headers: headers,
          body: jsonEncode({
            'events': SyncProtocol.eventsToJson([
              _event('remote', key, deviceId: 'peer'),
            ]),
          }),
        ),
      );
      final activity = activities.activities.single;
      expect(activity.pushedCount, 5);
      expect(activity.pulledCount, 1);
      expect(activity.entityCounts, {'favorite': 6});
      expect(activity.phase, SyncActivityPhase.completed);

      // A trailing empty page must neither create a second task nor erase data.
      await consume(
        request(
          'GET',
          '/sync/events?paged=1&cursor=${Uri.encodeQueryComponent(cursor)}',
          headers: headers,
        ),
      );
      expect(activities.activities.single.id, activity.id);
      expect(activities.activities.single.pushedCount, 5);
    },
  );

  test(
    'successful empty polling leaves no history with or without a session',
    () async {
      for (var index = 0; index < 8; index++) {
        final headers = index.isEven ? {'x-sync-session': 'poll-$index'} : null;
        await consume(request('GET', '/sync/events?paged=1', headers: headers));
        await consume(request('GET', '/sync/progress', headers: headers));
        await consume(
          request(
            'POST',
            '/sync/events',
            headers: headers,
            body: '{"events":[]}',
          ),
        );
      }
      expect(activities.activities, isEmpty);
    },
  );

  test(
    'session keys are isolated by authenticated device and operation',
    () async {
      await seedComic('/public');
      await node.eventStore.insertEvent(
        _event('local', SyncKeys.comicSyncKey('/public')),
      );
      await node.tokenStore.write('another-peer', 'another-token');
      for (final headers in [
        {'x-sync-session': 'same'},
        {'x-sync-session': 'different'},
        {
          'x-sync-session': 'same',
          'x-device-id': 'another-peer',
          'authorization': 'Bearer another-token',
        },
      ]) {
        expect(
          (await consume(
            request('GET', '/sync/events?paged=1', headers: headers),
          )).statusCode,
          200,
        );
      }
      expect(activities.activities, hasLength(3));
      expect(
        activities.activities.where((item) => item.deviceId == 'peer'),
        hasLength(2),
      );
      expect(
        activities.activities.where((item) => item.deviceId == 'another-peer'),
        hasLength(1),
      );
    },
  );

  test(
    'failed sessions retain their error when a later request succeeds',
    () async {
      const headers = {'x-sync-session': 'retry'};
      await consume(
        request('POST', '/sync/events', headers: headers, body: '{bad'),
      );
      final failed = activities.activities.single;
      await seedComic('/public');
      await node.eventStore.insertEvent(
        _event('local', SyncKeys.comicSyncKey('/public')),
      );
      await consume(request('GET', '/sync/events?paged=1', headers: headers));
      expect(activities.activities, hasLength(2));
      expect(activities.activities.last.id, failed.id);
      expect(activities.activities.last.phase, SyncActivityPhase.failed);
      expect(activities.activities.last.error, contains('HTTP 400'));
      expect(activities.activities.first.phase, SyncActivityPhase.completed);
    },
  );

  test(
    'progress snapshot reports public progress without private titles',
    () async {
      await seedComic('/public');
      await seedComic('/private-title', private: true);
      final response = await router.call(request('GET', '/sync/progress'));
      final body = await response.readAsString();
      expect(response.statusCode, 200);
      expect((jsonDecode(body) as Map)['events'], hasLength(1));
      expect(body, isNot(contains('private-title')));
      final activity = activities.activities.single;
      expect(activity.phase, SyncActivityPhase.completed);
      expect(activity.pushedCount, 1);
      expect(activity.entityCounts, {'reading_progress': 1});
    },
  );

  test(
    'receiving a metadata body is visible before applying its real events',
    () async {
      final body = StreamController<List<int>>();
      final responseFuture = router.call(
        request('POST', '/sync/events', body: body.stream),
      );
      await Future<void>.delayed(Duration.zero);
      expect(activities.activities.single.phase, SyncActivityPhase.pulling);
      expect(activities.activities.single.pulledCount, 0);
      final events = [
        _event('favorite', 'missing-comic', deviceId: 'peer'),
        _event(
          'progress',
          'missing-comic',
          deviceId: 'peer',
          type: 'reading_progress',
        ),
      ];
      body.add(
        utf8.encode(jsonEncode({'events': SyncProtocol.eventsToJson(events)})),
      );
      await body.close();
      final response = await responseFuture;
      expect(response.statusCode, 200);
      expect(activities.activities.single.isActive, isTrue);
      await response.read().drain<void>();
      final activity = activities.activities.single;
      expect(activity.phase, SyncActivityPhase.completed);
      expect(activity.pulledCount, 2);
      expect(activity.pushedCount, 0);
      expect(activity.entityCounts, {'favorite': 1, 'reading_progress': 1});
      expect(await node.eventStore.exists('favorite'), isTrue);
      expect(await node.eventStore.exists('progress'), isTrue);
    },
  );

  test(
    'malformed and oversized requests finish as failed with no event count',
    () async {
      for (final value in [
        request('GET', '/sync/events?paged=1&cursor=invalid'),
        request('POST', '/sync/events', body: '{invalid'),
        request(
          'POST',
          '/sync/events',
          headers: {'content-length': '${SyncEventPage.maxEncodedBytes + 1}'},
        ),
        request(
          'POST',
          '/sync/events',
          body: Stream<List<int>>.error(StateError('interrupted')),
        ),
      ]) {
        expect(
          (await router.call(value)).statusCode,
          greaterThanOrEqualTo(400),
        );
        final activity = activities.activities.first;
        expect(activity.phase, SyncActivityPhase.failed);
        expect(activity.isActive, isFalse);
        expect(activity.pulledCount + activity.pushedCount, 0);
      }
      expect(activities.activities, hasLength(4));
    },
  );

  test(
    'partial application failure preserves response and received batch count',
    () async {
      final service = _FailingService();
      final events = [_event('first', 'first'), _event('second', 'second')];
      final response = await routes(service: service).call(
        request(
          'POST',
          '/sync/events',
          body: jsonEncode({'events': SyncProtocol.eventsToJson(events)}),
        ),
      );
      expect(response.statusCode, 503);
      expect(jsonDecode(await response.readAsString()), {
        'error': 'write failed',
        'applied': 1,
        'skipped': 0,
      });
      final activity = activities.activities.single;
      expect(activity.phase, SyncActivityPhase.failed);
      expect(activity.pulledCount, 2);
      expect(activity.entityCounts, {'favorite': 2});
    },
  );

  test(
    'snapshot exceptions finish a task that was visible while reading',
    () async {
      final service = _FailingService();
      final pending = expectLater(
        routes(service: service).call(request('GET', '/sync/progress')),
        throwsStateError,
      );
      await service.progressEntered.future;
      expect(
        activities.activities.single.phase,
        SyncActivityPhase.readingProgress,
      );
      service.progressGate.complete();
      await pending;
      expect(activities.activities.single.phase, SyncActivityPhase.failed);
      expect(activities.activities.single.error, contains('snapshot failed'));
      expect(activities.activities.single.isActive, isFalse);
    },
  );
}
