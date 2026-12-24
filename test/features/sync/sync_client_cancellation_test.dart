import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_test/flutter_test.dart';

class _PendingRequest {
  final response = Completer<ResponseBody>();
  bool cancelled = false;
}

class _ControlledAdapter implements HttpClientAdapter {
  final requests = <_PendingRequest>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final request = _PendingRequest();
    requests.add(request);
    unawaited(
      cancelFuture?.then((_) {
        request.cancelled = true;
        if (!request.response.isCompleted) {
          request.response.complete(ResponseBody.fromString('{}', 200));
        }
      }),
    );
    return request.response.future;
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _until(bool Function() condition) async {
  final end = DateTime.now().add(const Duration(seconds: 2));
  while (!condition()) {
    if (DateTime.now().isAfter(end)) throw StateError('request did not start');
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

void main() {
  final operations = <String, Future<Object?> Function(SyncClient)>{
    'progress': (client) => client.fetchProgress(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
    ),
    'pull': (client) => client.pullEventPage(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
    ),
    'push': (client) => client.pushEvents(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
      events: [],
    ),
    'library': (client) => client.fetchLibrary(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
    ),
    'manifest': (client) => client.fetchManifest(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
      comicSyncKey: 'book',
    ),
    'hash': (client) => client.fetchFileHash(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
      ref: 'file',
    ),
  };
  late _ControlledAdapter adapter;
  late SyncClient client;

  setUp(() {
    adapter = _ControlledAdapter();
    final dio = Dio(BaseOptions(validateStatus: (_) => true))
      ..httpClientAdapter = adapter;
    addTearDown(() => dio.close(force: true));
    client = SyncClient(dio: dio);
  });

  for (final entry in operations.entries) {
    test(
      '${entry.key} cancellation aborts its real Dio request before headers',
      () async {
        final scope = SyncCancellationScope();
        final result = client.withCancellation(
          scope,
          () => entry.value(client),
        );
        final expectation = expectLater(
          result,
          throwsA(isA<SyncCancelledException>()),
        );
        await _until(() => adapter.requests.isNotEmpty);
        scope.cancel();
        await expectation;
        await _until(() => adapter.requests.single.cancelled);
      },
    );
  }

  test(
    'cancelling a streamed event response closes its source subscription',
    () async {
      final scope = SyncCancellationScope();
      var bodyCancelled = false;
      final body = StreamController<Uint8List>(
        onCancel: () {
          bodyCancelled = true;
        },
      );
      final result = client.withCancellation(
        scope,
        () => operations['pull']!(client),
      );
      final expectation = expectLater(
        result,
        throwsA(isA<SyncCancelledException>()),
      );
      await _until(() => adapter.requests.isNotEmpty);
      adapter.requests.single.response.complete(ResponseBody(body.stream, 200));
      body.add(Uint8List.fromList('{"events":['.codeUnits));
      await _until(() => body.hasListener);
      scope.cancel();
      await expectation;
      await _until(() => bodyCancelled);
      await body.close();
    },
  );

  test('parallel operation scopes do not cancel each other', () async {
    final firstScope = SyncCancellationScope();
    final secondScope = SyncCancellationScope();
    final first = client.withCancellation(
      firstScope,
      () => operations['library']!(client),
    );
    final firstCancelled = expectLater(
      first,
      throwsA(isA<SyncCancelledException>()),
    );
    await _until(() => adapter.requests.length == 1);
    final second = client.withCancellation(
      secondScope,
      () => operations['library']!(client),
    );
    await _until(() => adapter.requests.length == 2);
    firstScope.cancel();
    await firstCancelled;
    expect(adapter.requests.last.cancelled, isFalse);
    adapter.requests.last.response.complete(
      ResponseBody.fromString('{"comics":[]}', 200),
    );
    expect(await second, isEmpty);
    expect(secondScope.isCancelled, isFalse);
  });

  test(
    'already cancelled work sends nothing but does not cancel shared whoami',
    () async {
      final scope = SyncCancellationScope()..cancel();
      await expectLater(
        client.withCancellation(scope, () => operations['library']!(client)),
        throwsA(isA<SyncCancelledException>()),
      );
      expect(adapter.requests, isEmpty);
      final probe = client.withCancellation(
        scope,
        () => client.whoami(
          address: 'peer:80',
          token: 'token',
          selfDeviceId: 'self',
        ),
      );
      await _until(() => adapter.requests.isNotEmpty);
      expect(adapter.requests.single.cancelled, isFalse);
      adapter.requests.single.response.complete(
        ResponseBody.fromString('{}', 200),
      );
      expect(await probe, isTrue);
    },
  );

  for (final operation in ['push', 'pull']) {
    test(
      '$operation reports remote session cancellation as cancelled',
      () async {
        final result = operations[operation]!(client);
        final expectation = expectLater(
          result,
          throwsA(isA<SyncCancelledException>()),
        );
        await _until(() => adapter.requests.isNotEmpty);
        adapter.requests.single.response.complete(
          ResponseBody.fromString(
            '{"error":"同步已取消","code":"sync_cancelled"}',
            409,
          ),
        );
        await expectation;
      },
    );
  }

  test(
    'cancelled waits consume late errors and unregister completed IO callbacks',
    () async {
      final scope = SyncCancellationScope();
      var released = 0;
      final unregister = scope.onCancel(() {
        released++;
      });
      unregister();
      final pending = Completer<void>();
      final result = scope.wait(pending.future);
      final expectation = expectLater(
        result,
        throwsA(isA<SyncCancelledException>()),
      );
      scope.cancel();
      scope.cancel();
      await expectation;
      expect(released, 0);
      pending.completeError(StateError('late IO failure'));
      await Future<void>.delayed(Duration.zero);
      scope.onCancel(() {
        released++;
      });
      expect(released, 1);

      final alreadyRunning = Completer<void>();
      await expectLater(
        scope.wait(alreadyRunning.future),
        throwsA(isA<SyncCancelledException>()),
      );
      alreadyRunning.completeError(StateError('late cancelled work failure'));
      await Future<void>.delayed(Duration.zero);
    },
  );
}
