import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/core/utils/wakelock_guard.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/data/sync_file_progress_store.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event_page.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/protocol/sync_protocol.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/features/sync/transfer/data/network_guarded_stream.dart';

import 'privacy_sync_test.dart' show FixedIdentityStore, MemoryTokenStore;

Future<void> _until(bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  fail('The stream did not reach the expected state');
}

/// Exercise the production client's streaming protocol without a local port.
class _ShelfAdapter implements HttpClientAdapter {
  _ShelfAdapter(this.handler);
  final shelf.Handler handler;
  void Function()? onFirstDownloadChunk;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final response = await handler(
      shelf.Request(
        options.method,
        options.uri,
        headers: options.headers.map((key, value) => MapEntry(key, '$value')),
        body: requestStream,
      ),
    );
    var first = true;
    return ResponseBody(
      response.read().map((chunk) {
        if (options.path.endsWith('/file/download') && first) {
          first = false;
          onFirstDownloadChunk?.call();
        }
        return Uint8List.fromList(chunk);
      }),
      response.statusCode,
      headers: response.headers.map((key, value) => MapEntry(key, [value])),
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('active source cancellation', () {
    test(
      'revocation cancels a stalled source without waiting for another chunk',
      () async {
        var canceled = false;
        var listened = false;
        final source = StreamController<List<int>>(
          onListen: () => listened = true,
          onCancel: () => canceled = true,
        );
        final policy = StreamController<bool>.broadcast(sync: true);
        final iterator = StreamIterator(
          networkGuardedStream(
            source.stream,
            networkGate: () async => true,
            policyChanges: policy.stream,
          ),
        );
        final next = expectLater(
          iterator.moveNext(),
          throwsA(isA<SyncNetworkPolicyException>()),
        );
        await _until(() => listened);
        policy.add(false);
        await next;
        expect(canceled, isTrue);
        policy.add(true);
        expect(await iterator.moveNext(), isFalse);
        await iterator.cancel();
        await policy.close();
        await source.close();
      },
    );

    test(
      'a change during the initial gate cannot be overwritten by its stale result',
      () async {
        var listened = false;
        final source = StreamController<List<int>>(
          onListen: () => listened = true,
        );
        final policy = StreamController<bool>.broadcast(sync: true);
        final gate = Completer<bool>();
        final iterator = StreamIterator(
          networkGuardedStream(
            source.stream,
            networkGate: () => gate.future,
            policyChanges: policy.stream,
          ),
        );
        final next = expectLater(
          iterator.moveNext(),
          throwsA(isA<SyncNetworkPolicyException>()),
        );
        await Future<void>.delayed(Duration.zero);
        policy.add(false);
        gate.complete(true);
        await next;
        expect(listened, isFalse);
        await iterator.cancel();
        await policy.close();
      },
    );

    test(
      'unknown policy and initial check errors fail closed before reading',
      () async {
        for (final fails in [false, true]) {
          var listened = false;
          final source = StreamController<List<int>>(
            onListen: () => listened = true,
          );
          await expectLater(
            networkGuardedStream(
              source.stream,
              networkGate: () async {
                if (fails) throw StateError('plugin unavailable');
                return false;
              },
            ).drain<void>(),
            throwsA(isA<SyncNetworkPolicyException>()),
          );
          expect(listened, isFalse);
        }
      },
    );

    test('consumer cancellation propagates to the file source', () async {
      var canceled = false;
      final source = StreamController<List<int>>(
        onCancel: () => canceled = true,
      );
      final iterator = StreamIterator(networkGuardedStream(source.stream));
      final next = iterator.moveNext();
      source.add([1, 2]);
      expect(await next, isTrue);
      await iterator.cancel();
      expect(canceled, isTrue);
      await source.close();
    });
  });

  group('real Shelf file routes', () {
    late AppDatabase db;
    late Directory temp;
    late Router router;
    late SyncFileProgressStore progress;
    late SyncRoutes routes;
    late StreamController<bool> policy;
    late String fileRef;
    late List<int> content;
    var allowed = true;
    var active = 0;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      WakelockGuard.reset();
      allowed = true;
      active = 0;
      db = AppDatabase.forTesting(NativeDatabase.memory());
      temp = await Directory.systemTemp.createTemp('server_network_stream');
      final source = await Directory('${temp.path}/source').create();
      content = List.generate(256 * 1024, (i) => i % 251);
      await File('${source.path}/1.jpg').writeAsBytes(content);
      final comic = await db
          .into(db.comics)
          .insertReturning(
            ComicsCompanion.insert(
              title: 'source',
              sortKey: 'source',
              sourcePath: source.path,
            ),
          );
      final chapter = await db
          .into(db.chapters)
          .insertReturning(
            ChaptersCompanion.insert(
              comicId: comic.id,
              title: 'chapter',
              sortKey: '0',
              path: source.path,
            ),
          );
      fileRef = ManifestBuilder.encodeFileRef(chapter.id, '1.jpg');
      final storage = LocalStorage(await SharedPreferences.getInstance());
      final tokens = MemoryTokenStore();
      await tokens.write('peer', 'token');
      final events = SyncEventLocalDataSource(db);
      policy = StreamController<bool>.broadcast(sync: true);
      router = Router();
      progress = SyncFileProgressStore(settleDelay: Duration.zero);
      routes = SyncRoutes(
        db: db,
        eventStore: events,
        tokenStore: tokens,
        syncService: MetadataSyncServiceImpl(
          db,
          events,
          tokens,
          DeviceRepositoryImpl(DeviceLocalDataSource(db)),
          FixedIdentityStore(storage),
          SyncClient(),
        ),
        manifestBuilder: ManifestBuilder(db),
        incomingDir: Directory('${temp.path}/incoming'),
        localStorage: storage,
        networkGate: () async => allowed,
        networkPolicyChanges: policy.stream,
        onTransferActivity: (delta) => active += delta,
        fileProgress: progress,
      );
      routes.mount(router);
    });

    tearDown(() async {
      progress.dispose();
      await policy.close();
      await db.close();
      await temp.delete(recursive: true);
      WakelockGuard.reset();
    });

    Future<shelf.Response> request(
      String path, {
      String method = 'GET',
      Object? body,
      Map<String, String> headers = const {},
    }) => router.call(
      shelf.Request(
        method,
        Uri.parse('http://in-process$path'),
        headers: {
          'authorization': 'Bearer token',
          'x-device-id': 'peer',
          SyncProtocol.versionHeader: SyncProtocol.version,
          ...headers,
        },
        body: body,
      ),
    );

    void revoke() {
      allowed = false;
      policy.add(false);
    }

    test(
      'served download releases its wakelock on local cancellation while peer is paused',
      () async {
        final headers = {'x-sync-session': 'queue-a'};
        final response = await request(
          '/file/download?ref=$fileRef',
          headers: headers,
        );
        final reader = StreamIterator(response.read());
        expect(await reader.moveNext(), isTrue);
        await routes.cancelFileStreams(deviceId: 'different-peer');
        expect(active, 1);
        await routes.cancelFileStreams(deviceId: 'peer');
        await _until(() => progress.latest?.phase == 'canceled');
        expect(active, 0);
        final blocked = await request(
          '/file/download?ref=$fileRef',
          headers: headers,
        );
        expect(blocked.statusCode, 409);
        expect(
          jsonDecode(await blocked.readAsString())['code'],
          'sync_cancelled',
        );
        await expectLater(
          reader.moveNext(),
          throwsA(isA<SyncCancelledException>()),
        );
        await reader.cancel();
        final fresh = await request(
          '/file/download?ref=$fileRef',
          headers: {'x-sync-session': 'queue-b'},
        );
        await fresh.read().drain<void>();
        await _until(() => progress.latest?.phase == 'completed');
        expect(progress.latest!.transferredBytes, content.length);
      },
    );

    test(
      'global cancellation interrupts a stalled upload and a new session resumes its actual offset',
      () async {
        final body = StreamController<List<int>>();
        final uri = '/file/upload?comic=book&chapter=0&file=page.jpg&total=6';
        final response = request(
          uri,
          method: 'POST',
          headers: {'x-offset': '0', 'x-sync-session': 'queue-a'},
          body: body.stream,
        );
        body.add([1, 2, 3]);
        await _until(() => progress.latest?.transferredBytes == 3);
        await routes.cancelFileStreams();
        final interrupted = await response;
        expect(interrupted.statusCode, 409);
        expect(
          jsonDecode(await interrupted.readAsString())['code'],
          'sync_cancelled',
        );
        await body.close();
        final file = File('${temp.path}/incoming/book/0/page.jpg');
        expect(await File('${file.path}.part').readAsBytes(), [1, 2, 3]);
        final stale = await request(
          uri,
          method: 'POST',
          headers: {'x-offset': '3', 'x-sync-session': 'queue-a'},
          body: [4, 5, 6],
        );
        expect(stale.statusCode, 409);
        final resumed = await request(
          uri,
          method: 'POST',
          headers: {'x-offset': '3', 'x-sync-session': 'queue-b'},
          body: [4, 5, 6],
        );
        expect(resumed.statusCode, 200);
        expect(await file.readAsBytes(), [1, 2, 3, 4, 5, 6]);
      },
    );

    test(
      'an active download stops on a disallowed network and can be Range-resumed',
      () async {
        final response = await request('/file/download?ref=$fileRef');
        expect(response.statusCode, 200);
        final reader = StreamIterator(response.read());
        expect(await reader.moveNext(), isTrue);
        final received = reader.current;
        expect(received.length, lessThan(content.length));
        expect(progress.latest!.title, '正在发送漫画文件');
        expect(progress.latest!.transferredBytes, received.length);
        expect(progress.latest!.totalBytes, content.length);
        expect(active, 1);
        revoke();
        await expectLater(
          reader.moveNext(),
          throwsA(isA<SyncNetworkPolicyException>()),
        );
        await reader.cancel();
        await _until(() => progress.latest?.phase == 'paused');
        expect(progress.latest!.transferredBytes, received.length);
        expect(active, 0);
        expect((await request('/file/download?ref=$fileRef')).statusCode, 503);
        // Metadata remains usable; only a new authorized request resumes bytes.
        expect((await request('/sync/library')).statusCode, 200);
        allowed = true;
        policy.add(true);
        final resumed = await request(
          '/file/download?ref=$fileRef',
          headers: {'range': 'bytes=${received.length}-'},
        );
        expect(resumed.statusCode, 206);
        final rest = await resumed.read().expand((chunk) => chunk).toList();
        expect([...received, ...rest], content);
        await _until(() => progress.latest?.phase == 'completed');
        expect(progress.latest!.transferredBytes, content.length);
        expect(progress.latest!.totalBytes, content.length);
        expect(active, 0);
      },
    );

    test(
      'canceling the download consumer releases activity exactly once',
      () async {
        final response = await request('/file/download?ref=$fileRef');
        final reader = StreamIterator(response.read());
        expect(await reader.moveNext(), isTrue);
        expect(active, 1);
        await reader.cancel();
        expect(active, 0);
        revoke();
        expect(active, 0);
      },
    );

    test(
      'production Dio client receives stream interruption and resumes with Range',
      () async {
        final adapter = _ShelfAdapter(router.call)
          ..onFirstDownloadChunk = revoke;
        final dio = Dio(BaseOptions(validateStatus: (_) => true))
          ..httpClientAdapter = adapter;
        final client = SyncClient(dio: dio);
        final stream = await client.downloadStream(
          address: 'in-process',
          token: 'token',
          selfDeviceId: 'peer',
          ref: fileRef,
        );
        final received = <int>[];
        await expectLater(
          stream.bytes.forEach(received.addAll),
          throwsA(anything),
        );
        expect(received.length, greaterThan(0));
        expect(received.length, lessThan(content.length));
        expect(active, 0);
        allowed = true;
        policy.add(true);
        adapter.onFirstDownloadChunk = null;
        final resumed = await client.downloadStream(
          address: 'in-process',
          token: 'token',
          selfDeviceId: 'peer',
          ref: fileRef,
          start: received.length,
        );
        expect(resumed.statusCode, 206);
        received.addAll(await resumed.bytes.expand((chunk) => chunk).toList());
        expect(received, content);
        expect(active, 0);
        dio.close();
      },
    );

    test(
      'revocation cancels a stalled upload, preserves its offset, then resumes exactly',
      () async {
        var canceled = false;
        final body = StreamController<List<int>>(
          onCancel: () => canceled = true,
        );
        final upload = request(
          '/file/upload?comic=book&chapter=0&file=page.jpg&total=6',
          method: 'POST',
          headers: {'x-offset': '0'},
          body: body.stream,
        );
        body.add([1, 2, 3]);
        final part = File('${temp.path}/incoming/book/0/page.jpg.part');
        for (var i = 0; i < 100; i++) {
          if (await part.exists() && await part.length() == 3) break;
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
        expect(await part.readAsBytes(), [1, 2, 3]);
        await _until(() => progress.latest?.transferredBytes == 3);
        expect(progress.latest!.title, '正在接收漫画文件');
        expect(progress.latest!.totalBytes, 6);
        revoke();
        final interrupted = await upload;
        expect(interrupted.statusCode, 503);
        expect(jsonDecode(await interrupted.readAsString())['offset'], 3);
        expect(canceled, isTrue);
        expect(active, 0);
        expect(
          await File('${temp.path}/incoming/book/0/page.jpg').exists(),
          isFalse,
        );
        allowed = true;
        policy.add(true);
        final offset = await request(
          '/file/upload/offset?comic=book&chapter=0&file=page.jpg',
        );
        expect(jsonDecode(await offset.readAsString())['offset'], 3);
        final resumed = await request(
          '/file/upload?comic=book&chapter=0&file=page.jpg&total=6',
          method: 'POST',
          headers: {'x-offset': '3'},
          body: [4, 5, 6],
        );
        expect(resumed.statusCode, 200);
        expect(jsonDecode(await resumed.readAsString())['completed'], isTrue);
        expect(
          await File('${temp.path}/incoming/book/0/page.jpg').readAsBytes(),
          [1, 2, 3, 4, 5, 6],
        );
        expect(await part.exists(), isFalse);
        expect(active, 0);
        await body.close();
      },
    );

    test(
      'an oversized upload chunk is rejected before corrupting the resume offset',
      () async {
        final response = await request(
          '/file/upload?comic=book&chapter=0&file=page.jpg&total=2',
          method: 'POST',
          headers: {'x-offset': '0'},
          body: [1, 2, 3],
        );
        expect(response.statusCode, 400);
        expect(
          await File('${temp.path}/incoming/book/0/page.jpg.part').length(),
          0,
        );
        expect(
          await File('${temp.path}/incoming/book/0/page.jpg').exists(),
          isFalse,
        );
        expect(active, 0);
      },
    );

    test(
      'metadata declared over limit is rejected before the body is read',
      () async {
        var listened = false;
        final body = Stream<List<int>>.multi((events) {
          listened = true;
          events.add(utf8.encode('{"events":[]}'));
          events.close();
        });
        final response = await request(
          '/sync/events',
          method: 'POST',
          body: body,
          headers: {'content-length': '${SyncEventPage.maxEncodedBytes + 1}'},
        );
        expect(response.statusCode, 413);
        expect(listened, isFalse);
        expect(await db.select(db.syncEvents).get(), isEmpty);
      },
    );

    test(
      'metadata byte cap cancels chunked input without applying an earlier valid event',
      () async {
        var reachedTail = false;
        final firstEvent = jsonEncode({
          'eventId': 'bounded-favorite',
          'deviceId': 'peer',
          'entityType': 'favorite',
          'entityId': 'source',
          'operation': 'update',
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'version': 1,
          'payload': {'favorite': true},
        });
        Stream<List<int>> body() async* {
          yield utf8.encode('{"events":[$firstEvent],"padding":"');
          yield Uint8List(SyncEventPage.maxEncodedBytes)
            ..fillRange(0, SyncEventPage.maxEncodedBytes, 65);
          reachedTail = true;
          yield utf8.encode('"}');
        }

        final response = await request(
          '/sync/events',
          method: 'POST',
          body: body(),
        );
        expect(response.statusCode, 413);
        expect(reachedTail, isFalse);
        expect((await db.comicDao.getAll()).single.favorite, isFalse);
        expect(await db.select(db.syncEvents).get(), isEmpty);
      },
    );

    test(
      'metadata accepts an exact-limit valid body and rejects malformed input without mutations',
      () async {
        final json = utf8.encode('{"events":[]}');
        final response = await request(
          '/sync/events',
          method: 'POST',
          body: Stream<List<int>>.fromIterable([
            json,
            Uint8List(SyncEventPage.maxEncodedBytes - json.length)
              ..fillRange(0, SyncEventPage.maxEncodedBytes - json.length, 32),
          ]),
        );
        expect(response.statusCode, 200);
        await response.read().drain<void>();
        for (final malformed in <List<int>>[
          [255],
          utf8.encode('{"events":[{"eventId":3}]}'),
        ]) {
          expect(
            (await request(
              '/sync/events',
              method: 'POST',
              body: malformed,
            )).statusCode,
            400,
          );
        }
        expect(await db.select(db.syncEvents).get(), isEmpty);
      },
    );

    test(
      'policy stream errors or disposal interrupt current downloads',
      () async {
        for (final close in [false, true]) {
          final response = await request('/file/download?ref=$fileRef');
          final reader = StreamIterator(response.read());
          expect(await reader.moveNext(), isTrue);
          if (close) {
            unawaited(policy.close());
          } else {
            policy.addError(StateError('network listener failed'));
          }
          await expectLater(
            reader.moveNext(),
            throwsA(isA<SyncNetworkPolicyException>()),
          );
          await reader.cancel();
          expect(active, 0);
        }
      },
    );

    test(
      'production routes allow transfers with legacy settings and cancel streams on disposal',
      () async {
        final storage = LocalStorage(await SharedPreferences.getInstance());
        final tokens = MemoryTokenStore();
        await tokens.write('peer', 'token');
        final events = SyncEventLocalDataSource(db);
        final service = MetadataSyncServiceImpl(
          db,
          events,
          tokens,
          DeviceRepositoryImpl(DeviceLocalDataSource(db)),
          FixedIdentityStore(storage),
          SyncClient(),
        );
        await storage.setBool('sync_wifi_only', true);
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            localStorageProvider.overrideWithValue(storage),
            syncTokenStoreProvider.overrideWithValue(tokens),
            metadataSyncServiceProvider.overrideWithValue(service),
            syncIncomingDirProvider.overrideWithValue(
              Directory('${temp.path}/provider-incoming'),
            ),
          ],
        );
        final production = Router();
        container.read(syncRoutesProvider).mount(production);
        final response = await production.call(
          shelf.Request(
            'GET',
            Uri.parse('http://in-process/file/download?ref=$fileRef'),
            headers: {'authorization': 'Bearer token', 'x-device-id': 'peer'},
          ),
        );
        final reader = StreamIterator(response.read());
        expect(await reader.moveNext(), isTrue);
        expect(container.read(syncServerTransferCountProvider), 1);
        container.invalidate(syncRoutesProvider);
        final replacement = Router();
        container.read(syncRoutesProvider).mount(replacement);
        await reader.cancel();
        expect(container.read(syncServerTransferCountProvider), 0);
        final nextResponse = await replacement.call(
          shelf.Request(
            'GET',
            Uri.parse('http://in-process/file/download?ref=$fileRef'),
            headers: {'authorization': 'Bearer token', 'x-device-id': 'peer'},
          ),
        );
        final nextReader = StreamIterator(nextResponse.read());
        expect(await nextReader.moveNext(), isTrue);
        expect(container.read(syncServerTransferCountProvider), 1);
        final interrupted = expectLater(
          nextReader.moveNext(),
          throwsA(isA<SyncNetworkPolicyException>()),
        );
        container.dispose();
        await interrupted;
        await nextReader.cancel();
        await service.dispose();
      },
    );
  });
}
