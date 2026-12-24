import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event_page.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  FutureOr<ResponseBody> Function(RequestOptions request)? onRequest;
  String? protocolVersion = '1';
  int statusCode = 200;
  String response =
      '{"events":[],"eventPageVersion":1,"nextCursor":"done","hasMore":false,"allowedEntityTypes":[]}';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final handler = onRequest;
    if (handler != null) return handler(options);
    return ResponseBody.fromString(
      response,
      statusCode,
      headers: {
        if (protocolVersion != null) 'x-sync-protocol': [protocolVersion!],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody reply(
  int status,
  Map<String, Object?> body, {
  String version = '1',
}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    'x-sync-protocol': [version],
  },
);

ResponseBody planning(RequestOptions request) => reply(202, {
  'state': 'planning',
  'operation': request.queryParameters['operation'],
});

void main() {
  test('请求对端接收缺失文件时确认任务数，旧端提示升级', () async {
    final adapter = _RecordingAdapter();
    final dio = Dio(BaseOptions(validateStatus: (_) => true))
      ..httpClientAdapter = adapter;
    addTearDown(() => dio.close(force: true));
    final client = SyncClient(dio: dio);
    Future<int> request() => client.requestMissingComic(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
      comicSyncKey: '黑白 & 彩色',
    );

    adapter.response = '{"created":1}';
    expect(await request(), 1);
    final sent = adapter.requests.single;
    expect(sent.method, 'POST');
    expect(sent.uri.path, '/sync/library/receive');
    expect(sent.uri.queryParameters['comic'], '黑白 & 彩色');
    expect(sent.headers['x-device-id'], 'self');
    expect(sent.headers['authorization'], 'Bearer token');

    adapter.response = '{"created":-1}';
    await expectLater(request(), throwsA(isA<SyncHttpException>()));
    adapter.statusCode = 404;
    adapter.response = 'Route not found';
    await expectLater(
      request(),
      throwsA(
        isA<SyncHttpException>().having((e) => e.statusCode, 'status', 426),
      ),
    );
  });

  group('reverse file planning', () {
    late Dio dio;
    late _RecordingAdapter adapter;

    setUp(() {
      adapter = _RecordingAdapter();
      dio = Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = adapter;
    });
    tearDown(() => dio.close(force: true));

    Future<int> receive(SyncClient client) => client.requestMissingComic(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
      comicSyncKey: 'archive.cbz',
    );

    test(
      'waits beyond one HTTP deadline and starts the plan only once',
      () async {
        const deadline = Duration(milliseconds: 120);
        final client = SyncClient(
          dio: dio,
          metadataTimeout: deadline,
          receivePollInterval: const Duration(milliseconds: 80),
        );
        var polls = 0;
        adapter.onRequest = (request) {
          if (request.queryParameters['poll'] == '1' && ++polls == 2) {
            return reply(200, {'created': 17});
          }
          return planning(request);
        };

        final elapsed = Stopwatch()..start();
        expect(await receive(client), 17);
        expect(elapsed.elapsed, greaterThan(deadline));
        final requests = adapter.requests;
        expect(requests.map((r) => r.queryParameters['poll']), [
          null,
          '1',
          '1',
        ]);
        final id = requests.first.queryParameters['operation'];
        expect(
          id,
          matches(RegExp(r'^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$')),
        );
        for (final request in requests) {
          expect(request.queryParameters['operation'], id);
          expect(request.queryParameters['comic'], 'archive.cbz');
          expect(request.headers['authorization'], 'Bearer token');
          expect(request.headers['x-device-id'], 'self');
        }
      },
    );

    test(
      'a forgotten receipt fails without starting another operation',
      () async {
        final client = SyncClient(dio: dio, receivePollInterval: Duration.zero);
        adapter.onRequest = (request) => request.queryParameters['poll'] == '1'
            ? reply(410, {'error': '规划记录已过期'})
            : planning(request);
        await expectLater(
          receive(client),
          throwsA(
            isA<SyncHttpException>().having((e) => e.statusCode, 'status', 410),
          ),
        );
        expect(adapter.requests.map((r) => r.queryParameters['poll']), [
          null,
          '1',
        ]);
      },
    );

    test('rejects unrecognized pending receipts before polling', () async {
      final client = SyncClient(dio: dio, receivePollInterval: Duration.zero);
      for (final kind in ['version', 'state', 'operation']) {
        adapter.requests.clear();
        adapter.onRequest = (request) {
          if (request.queryParameters['poll'] == '1') {
            return reply(200, {'created': 0});
          }
          return reply(202, {
            'state': kind == 'state' ? 'done' : 'planning',
            'operation': kind == 'operation'
                ? 'different-id'
                : request.queryParameters['operation'],
          }, version: kind == 'version' ? '0' : '1');
        };
        await expectLater(
          receive(client),
          throwsA(isA<SyncHttpException>()),
          reason: kind,
        );
        expect(
          adapter.requests.where((r) => r.queryParameters['poll'] == '1'),
          isEmpty,
        );
      }
    });

    test(
      'cancel before the first receipt cannot start a second legacy plan',
      () async {
        final client = SyncClient(dio: dio);
        final scope = SyncCancellationScope();
        final started = Completer<void>();
        final response = Completer<ResponseBody>();
        adapter.onRequest = (request) {
          if (!started.isCompleted) started.complete();
          return response.future;
        };
        final pending = expectLater(
          client.withCancellation(scope, () => receive(client)),
          throwsA(isA<SyncCancelledException>()),
        );
        await started.future.timeout(const Duration(seconds: 2));
        scope.cancel();
        await pending;
        response.complete(reply(200, {'created': 1}));
        await Future<void>.delayed(Duration.zero);
        expect(adapter.requests, hasLength(1));
      },
    );

    test(
      'cancelling an accepted plan cancels the same peer operation',
      () async {
        final client = SyncClient(
          dio: dio,
          receivePollInterval: const Duration(milliseconds: 10),
        );
        final scope = SyncCancellationScope();
        final polled = Completer<void>();
        final cancelled = Completer<String>();
        adapter.onRequest = (request) {
          final query = request.queryParameters;
          if (query['cancel'] == '1') {
            cancelled.complete(query['operation'] as String);
            return reply(200, {'cancelled': true});
          }
          if (query['poll'] == '1' && !polled.isCompleted) polled.complete();
          return planning(request);
        };

        final pending = expectLater(
          client.withCancellation(scope, () => receive(client)),
          throwsA(isA<SyncCancelledException>()),
        );
        await polled.future.timeout(const Duration(seconds: 2));
        scope.cancel();
        await pending;
        expect(
          await cancelled.future.timeout(const Duration(seconds: 2)),
          adapter.requests.first.queryParameters['operation'],
        );
        expect(
          adapter.requests.where(
            (r) =>
                !r.queryParameters.containsKey('poll') &&
                !r.queryParameters.containsKey('cancel'),
          ),
          hasLength(1),
        );
      },
    );
  });

  group('archive verification receipts', () {
    late _RecordingAdapter adapter;
    late Dio dio;
    const key = '黑白 & 彩色';
    const password = 'local password';
    const hash = 'digest';

    setUp(() {
      adapter = _RecordingAdapter();
      dio = Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = adapter;
    });
    tearDown(() => dio.close(force: true));

    Future<String> library(SyncClient client) async {
      final rows = await client.fetchLibrary(
        address: 'peer:80',
        token: 'token',
        selfDeviceId: 'self',
        includePrivate: true,
        privacyPassword: password,
      );
      return rows.single.syncKey;
    }

    Future<String> manifest(SyncClient client) async {
      final data = await client.fetchManifest(
        address: 'peer:80',
        token: 'token',
        selfDeviceId: 'self',
        comicSyncKey: key,
        privacyPassword: password,
      );
      return data.syncKey;
    }

    Future<String> fileHash(SyncClient client) => client.fetchFileHash(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
      ref: key,
      privacyPassword: password,
    );

    final cases = [
      (
        library,
        '/sync/library',
        {'scope': 'privacy'},
        {
          'comics': [
            {'syncKey': key},
          ],
        },
        key,
      ),
      (manifest, '/sync/manifest', {'comic': key}, {'syncKey': key}, key),
      (fileHash, '/file/hash', {'ref': key}, {'hash': hash}, hash),
    ];
    for (final (read, path, query, result, value) in cases) {
      test(
        '$path preserves authorization and resource until proof completes',
        () async {
          const deadline = Duration(milliseconds: 80);
          final client = SyncClient(
            dio: dio,
            metadataTimeout: deadline,
            receivePollInterval: const Duration(milliseconds: 120),
          );
          adapter.onRequest = (request) =>
              request.queryParameters['poll'] == '1'
              ? reply(200, result)
              : planning(request);

          final elapsed = Stopwatch()..start();
          expect(await read(client), value);
          expect(elapsed.elapsed, greaterThan(deadline));
          final id = adapter.requests.first.queryParameters['operation'];
          expect(
            id,
            matches(RegExp(r'^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$')),
          );
          expect(adapter.requests.map((r) => r.uri.queryParameters), [
            {...query, 'operation': id},
            {...query, 'operation': id, 'poll': '1'},
          ]);
          for (final request in adapter.requests) {
            expect(request.method, 'GET');
            expect(request.uri.path, path);
            expect(request.headers['x-privacy-password'], password);
            expect(request.headers['authorization'], 'Bearer token');
            expect(request.headers['x-device-id'], 'self');
            expect(request.headers['x-sync-archive-proof'], '1');
          }
        },
      );
    }

    test(
      'legacy hash can exceed the metadata deadline before first headers',
      () async {
        final client = SyncClient(
          dio: dio,
          metadataTimeout: const Duration(milliseconds: 50),
        );
        adapter.onRequest = (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return ResponseBody.fromString('{"hash":"digest"}', 200);
        };
        expect(await fileHash(client), hash);
        expect(adapter.requests, hasLength(1));
      },
    );

    test('hash status lookup has its own HTTP deadline', () async {
      final client = SyncClient(
        dio: dio,
        receivePollInterval: Duration.zero,
        metadataTimeout: const Duration(milliseconds: 50),
      );
      final response = Completer<ResponseBody>();
      adapter.onRequest = (request) => request.queryParameters['poll'] == '1'
          ? response.future
          : planning(request);
      await expectLater(
        fileHash(client),
        throwsA(
          isA<SyncHttpException>().having(
            (e) => e.message,
            'message',
            contains('超时'),
          ),
        ),
      );
      response.complete(reply(200, {'hash': hash}));
      expect(adapter.requests.map((r) => r.queryParameters['poll']), [
        null,
        '1',
      ]);
    });

    test(
      'expired or revoked proof fails without repeating the initial GET',
      () async {
        final client = SyncClient(dio: dio, receivePollInterval: Duration.zero);
        for (final status in [403, 410]) {
          adapter.requests.clear();
          adapter.onRequest = (request) =>
              request.queryParameters['poll'] == '1'
              ? reply(status, {'error': 'unavailable'})
              : planning(request);
          await expectLater(
            library(client),
            throwsA(
              isA<SyncHttpException>().having(
                (e) => e.statusCode,
                'status',
                status,
              ),
            ),
          );
          expect(adapter.requests.map((r) => r.queryParameters['poll']), [
            null,
            '1',
          ]);
        }
      },
    );

    test('untrusted receipts cannot trigger further requests', () async {
      final client = SyncClient(dio: dio, receivePollInterval: Duration.zero);
      for (final kind in ['id', 'state', 'version']) {
        adapter.requests.clear();
        adapter.onRequest = (request) => reply(202, {
          'operation': kind == 'id'
              ? 'other'
              : request.queryParameters['operation'],
          'state': kind == 'state' ? 'done' : 'planning',
        }, version: kind == 'version' ? '0' : '1');
        await expectLater(manifest(client), throwsA(isA<SyncHttpException>()));
        expect(adapter.requests, hasLength(1));
      }
    });

    test('cancel after proof begins stops polling', () async {
      final client = SyncClient(dio: dio, receivePollInterval: Duration.zero);
      final scope = SyncCancellationScope();
      final pollStarted = Completer<void>();
      final pollResponse = Completer<ResponseBody>();
      adapter.onRequest = (request) {
        if (request.queryParameters['poll'] == '1') {
          pollStarted.complete();
          return pollResponse.future;
        }
        return planning(request);
      };
      final result = expectLater(
        client.withCancellation(scope, () => fileHash(client)),
        throwsA(isA<SyncCancelledException>()),
      );
      await pollStarted.future.timeout(const Duration(seconds: 2));
      scope.cancel();
      await result;
      pollResponse.complete(planning(adapter.requests.last));
      await Future<void>.delayed(Duration.zero);
      expect(adapter.requests.map((r) => r.method), ['GET', 'GET']);
    });
  });

  test(
    'content choices stay isolated across concurrent and queued operations',
    () async {
      final adapter = _RecordingAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final client = SyncClient(dio: dio);
      const favorites = SyncSelection(
        readerSettings: false,
        readingProgress: false,
        bookmarks: false,
        tags: false,
        collections: false,
        comicFiles: false,
      );
      const reading = SyncSelection(
        readerSettings: false,
        favorites: false,
        bookmarks: false,
        tags: false,
        collections: false,
        comicFiles: false,
      );
      final gate = Completer<void>();
      final entered = Completer<void>();
      Future<void> pull(String peer) => client.pullEvents(
        address: '$peer:80',
        token: 'token',
        selfDeviceId: 'self',
      );
      late Future<void> queued;
      final first = client.withMetadataSelection(favorites, () async {
        await pull('first');
        queued = gate.future.then(
          (_) => client.withMetadataSelection(reading, () => pull('queued')),
        );
        entered.complete();
        await gate.future;
        await pull('first-again');
      });
      await entered.future;
      await client.withMetadataSelection(reading, () => pull('second'));
      await pull('unscoped');
      gate.complete();
      await Future.wait([first, queued]);

      final choices = {
        for (final request in adapter.requests)
          request.uri.host: request.headers['x-sync-content'],
      };
      expect(choices, {
        'first': 'favorite',
        'second': 'reading_progress',
        'unscoped': null,
        'queued': 'reading_progress',
        'first-again': 'favorite',
      });
    },
  );

  test('paged responses require current protocol and negotiated content', () async {
    final adapter = _RecordingAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(() => dio.close(force: true));
    final client = SyncClient(dio: dio);
    Future<SyncEventPage> page() => client.pullEventPage(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
    );
    adapter.response =
        '{"events":[],"eventPageVersion":1,"nextCursor":"done","hasMore":false,"allowedEntityTypes":["favorite_page","bookmark"]}';
    expect((await page()).allowedEntityTypes, {'bookmark', 'favorite_page'});
    for (final version in [null, '0', '2']) {
      adapter.protocolVersion = version;
      await expectLater(
        page(),
        throwsA(
          isA<SyncHttpException>().having((e) => e.statusCode, 'status', 426),
        ),
      );
    }
    adapter.protocolVersion = '1';
    adapter.response = '{"events":[]}';
    await expectLater(
      page(),
      throwsA(
        isA<SyncHttpException>().having((e) => e.statusCode, 'status', 426),
      ),
    );
    for (final invalid in ['"favorite"', '["favorite",42]']) {
      adapter.response =
          '{"events":[],"eventPageVersion":1,"nextCursor":"done","hasMore":false,"allowedEntityTypes":$invalid}';
      await expectLater(page(), throwsA(isA<SyncHttpException>()));
    }
  });

  test(
    'concurrent sessions and nested work retain their own request headers',
    () async {
      final adapter = _RecordingAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final client = SyncClient(dio: dio);
      final firstEntered = Completer<void>();
      final continueFirst = Completer<void>();

      Future<void> pull(String peer) => client.pullEvents(
        address: '$peer:80',
        token: 'token',
        selfDeviceId: 'self',
      );
      final first = client.withMetadataSession('first', () async {
        await pull('first');
        firstEntered.complete();
        await continueFirst.future;
        await client.withMetadataSession('nested', () async {
          await client.fetchProgress(
            address: 'first:80',
            token: 'token',
            selfDeviceId: 'self',
          );
          await client.pushEvents(
            address: 'first:80',
            token: 'token',
            selfDeviceId: 'self',
            events: [],
          );
        });
      });
      await firstEntered.future;
      await client.withMetadataSession('second', () => pull('second'));
      await pull('unscoped');
      continueFirst.complete();
      await first;

      final headers = adapter.requests
          .map(
            (request) => (request.uri.host, request.headers['x-sync-session']),
          )
          .toList();
      expect(headers, [
        ('first', 'first'),
        ('second', 'second'),
        ('unscoped', null),
        ('first', 'first'),
        ('first', 'first'),
      ]);
      for (final request in adapter.requests) {
        expect(request.headers['x-device-id'], 'self');
        expect(request.headers['x-sync-protocol'], '1');
        expect(request.headers['authorization'], 'Bearer token');
      }
    },
  );
}
