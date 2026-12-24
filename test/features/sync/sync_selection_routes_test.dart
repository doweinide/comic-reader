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
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_service.dart';
import 'package:flutter_starter/features/sync/protocol/sync_protocol.dart';

import 'metadata_sync_e2e_test.dart' show SyncNode, createNode, seedComic;

class _ProgressService implements SyncService {
  int snapshots = 0;

  @override
  Future<List<SyncEvent>> progressSnapshot() async {
    snapshots++;
    return [_event('reading_progress')];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GatedApplyService implements SyncService {
  final entered = Completer<void>();
  final gate = Completer<void>();
  final calls = <String>[];

  @override
  Future<bool> applyRemoteEvent(SyncEvent event) async {
    calls.add(event.eventId);
    if (calls.length == 1) {
      entered.complete();
      await gate.future;
    }
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SyncEvent _event(String type, {String origin = 'self'}) => SyncEvent(
  eventId: '$origin-$type',
  deviceId: origin,
  entityType: type,
  entityId: SyncEvent.pageAnnotationTypes.contains(type)
      ? SyncKeys.pageAnnotationId(
          'comic',
          '001',
          0,
          entryId: type == 'bookmark_entry'
              ? '0123456789abcdef0123456789abcdef'
              : null,
        )
      : 'comic',
  operation: SyncOperation.update,
  timestamp: DateTime.utc(2026),
  payload: {
    'comicSyncKey': 'comic',
    'chapterSortKey': '001',
    if (type == 'bookmark_entry') 'entryId': '0123456789abcdef0123456789abcdef',
    'page': 0,
    'favorite': true,
  },
);

void main() {
  late SyncNode node;
  late SyncSelection selected;
  late Router router;
  late LocalStorage storage;
  late int comicId;

  Router routes({
    SyncService? service,
    bool defaultSelection = false,
    Future<bool> Function()? networkGate,
    Future<int> Function(String, String, SyncCancellationScope)?
    receiveMissingComic,
  }) {
    final result = Router();
    SyncRoutes(
      db: node.db,
      eventStore: node.eventStore,
      tokenStore: node.tokenStore,
      syncService: service ?? node.syncService,
      manifestBuilder: ManifestBuilder(node.db),
      incomingDir: Directory.systemTemp,
      localStorage: storage,
      selection: defaultSelection ? null : () => selected,
      networkGate: networkGate,
      receiveMissingComic: receiveMissingComic,
    ).mount(result);
    return result;
  }

  shelf.Request request(
    String method,
    String path, {
    String? content,
    Object? body,
  }) => shelf.Request(
    method,
    Uri.parse('http://in-process$path'),
    headers: {
      'x-device-id': 'peer',
      'x-sync-protocol': '1',
      'authorization': 'Bearer token',
      'x-sync-content': ?content,
    },
    body: body,
  );

  String batch(List<SyncEvent> events) =>
      jsonEncode({'events': SyncProtocol.eventsToJson(events)});

  Future<Map<String, dynamic>> read(shelf.Response response) async =>
      jsonDecode(await response.readAsString()) as Map<String, dynamic>;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
    node = await createNode('self', withServer: false);
    selected = SyncSelection.all;
    await node.tokenStore.write('peer', 'token');
    comicId = await seedComic(node.db, '/books/comic');
    router = routes();
  });

  tearDown(() async {
    await node.syncService.dispose();
    await node.close();
  });

  test('paged pulls intersect both devices choices before pagination', () async {
    final existingTypes = SyncSelection.all
        .copyWith(readerSettings: false)
        .entityTypes;
    for (final type in existingTypes) {
      await node.eventStore.insertEvent(_event(type));
    }
    selected = const SyncSelection(
      readerSettings: false,
      readingProgress: false,
      favorites: false,
      tags: false,
      collections: false,
      pageColorIndex: false,
      pageOcrIndex: false,
      comicFiles: false,
    );
    String? cursor;
    final received = <String>[];
    var finished = false;
    for (var page = 0; page < 12; page++) {
      final response = await router.call(
        request(
          'GET',
          '/sync/events?paged=1&limit=1${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}',
          content: 'reading_progress,favorite,bookmark,favorite_page',
        ),
      );
      expect(response.statusCode, 200);
      final body = await read(response);
      expect(body['allowedEntityTypes'], ['bookmark', 'favorite_page']);
      received.addAll(
        (body['events'] as List).map((event) => event['entityType'] as String),
      );
      cursor = body['nextCursor'] as String;
      if (body['hasMore'] == false) {
        finished = true;
        break;
      }
    }
    expect(finished, isTrue);
    expect(received.toSet(), {'bookmark', 'favorite_page'});
    expect(received, hasLength(2));
    // The same peer upgrades. Its existing cursor must allow older,
    // previously unrequested bookmark entries to be picked up immediately.
    final upgraded = await read(
      await router.call(
        request(
          'GET',
          '/sync/events?paged=1&limit=100&cursor=${Uri.encodeQueryComponent(cursor!)}',
          content: 'bookmark,bookmark_entry,favorite_page',
        ),
      ),
    );
    expect(upgraded['allowedEntityTypes'], [
      'bookmark',
      'bookmark_entry',
      'favorite_page',
    ]);
    expect(
      (upgraded['events'] as List).map((e) => e['entityType']),
      contains('bookmark_entry'),
    );
  });

  test(
    'current requests obey local choice and empty header selects no metadata',
    () async {
      await node.eventStore.insertEvent(_event('reading_progress'));
      await node.eventStore.insertEvent(_event('favorite'));
      selected = const SyncSelection(
        readerSettings: false,
        readingProgress: false,
        bookmarks: false,
        tags: false,
        collections: false,
        pageColorIndex: false,
        pageOcrIndex: false,
        comicFiles: false,
      );
      final body = await read(
        await router.call(request('GET', '/sync/events?paged=1&limit=2')),
      );
      expect(body['allowedEntityTypes'], ['favorite']);
      expect((body['events'] as List).single['entityType'], 'favorite');
      final empty = await read(
        await router.call(request('GET', '/sync/events?paged=1', content: '')),
      );
      expect(empty['events'], isEmpty);
      expect(empty['allowedEntityTypes'], isEmpty);
      final legacy = await read(
        await routes(
          defaultSelection: true,
        ).call(request('GET', '/sync/events?paged=1')),
      );
      expect(legacy['events'], hasLength(2));
      expect(legacy['allowedEntityTypes'], isNot(contains('reader_config')));
      expect(legacy['allowedEntityTypes'], isNot(contains('reader_pairing')));
      final settings = await read(
        await routes(defaultSelection: true).call(
          request(
            'GET',
            '/sync/events?paged=1',
            content: 'reader_config,reader_pairing',
          ),
        ),
      );
      expect(settings['allowedEntityTypes'], [
        'reader_config',
        'reader_pairing',
      ]);
      final optedOut = await read(
        await router.call(
          request(
            'GET',
            '/sync/events?paged=1',
            content: 'reader_config,reader_pairing',
          ),
        ),
      );
      expect(optedOut['allowedEntityTypes'], isEmpty);
    },
  );

  test(
    'progress snapshots are not read when either device disables progress',
    () async {
      final service = _ProgressService();
      router = routes(service: service);
      selected = SyncSelection.all.copyWith(readingProgress: false);
      expect(
        (await read(
          await router.call(request('GET', '/sync/progress')),
        ))['events'],
        isEmpty,
      );
      selected = SyncSelection.all;
      expect(
        (await read(
          await router.call(
            request('GET', '/sync/progress', content: 'favorite'),
          ),
        ))['events'],
        isEmpty,
      );
      expect(service.snapshots, 0);
      expect(
        (await read(
          await router.call(
            request('GET', '/sync/progress', content: 'reading_progress'),
          ),
        ))['events'],
        hasLength(1),
      );
      expect(service.snapshots, 1);
    },
  );

  test(
    'a mixed push is rejected before any event is applied or logged',
    () async {
      selected = SyncSelection.all.copyWith(readingProgress: false);
      final favorite = _event('favorite', origin: 'peer');
      final progress = _event('reading_progress', origin: 'peer');
      final rejected = await router.call(
        request('POST', '/sync/events', body: batch([favorite, progress])),
      );
      expect(rejected.statusCode, 409);
      expect((await read(rejected))['error'], '同步内容选择已变化，请重新同步');
      expect(await node.eventStore.countAll(), 0);
      expect((await node.db.comicDao.getById(comicId))!.favorite, isFalse);

      final accepted = await router.call(
        request(
          'POST',
          '/sync/events',
          content: 'favorite',
          body: batch([favorite]),
        ),
      );
      expect(accepted.statusCode, 200);
      await accepted.read().drain<void>();
      expect(await node.eventStore.exists(favorite.eventId), isTrue);
      expect((await node.db.comicDao.getById(comicId))!.favorite, isTrue);
    },
  );

  test(
    'changing local choice during body reception rejects the entire batch',
    () async {
      final body = StreamController<List<int>>();
      final response = router.call(
        request('POST', '/sync/events', body: body.stream),
      );
      await Future<void>.delayed(Duration.zero);
      selected = SyncSelection.all.copyWith(favorites: false);
      body.add(utf8.encode(batch([_event('favorite', origin: 'peer')])));
      await body.close();
      final rejected = await response;
      expect(rejected.statusCode, 409);
      await rejected.read().drain<void>();
      expect(await node.eventStore.countAll(), 0);
      expect((await node.db.comicDao.getById(comicId))!.favorite, isFalse);
    },
  );

  test(
    'request choice also constrains push when local selection allows all',
    () async {
      final response = await router.call(
        request(
          'POST',
          '/sync/events',
          content: 'reading_progress',
          body: batch([_event('favorite', origin: 'peer')]),
        ),
      );
      expect(response.statusCode, 409);
      await response.read().drain<void>();
      expect(await node.eventStore.countAll(), 0);
    },
  );

  test(
    'changing a choice during apply stops the remaining batch without acknowledging it',
    () async {
      final service = _GatedApplyService();
      router = routes(service: service);
      final first = _event('favorite', origin: 'peer');
      final second = _event('reading_progress', origin: 'peer');
      final pending = router.call(
        request('POST', '/sync/events', body: batch([first, second])),
      );
      await service.entered.future;
      selected = SyncSelection.all.copyWith(readingProgress: false);
      service.gate.complete();
      final response = await pending;
      expect(response.statusCode, 409);
      expect(await read(response), {
        'error': '同步内容选择已变化，请重新同步',
        'applied': 1,
        'skipped': 0,
      });
      expect(service.calls, [first.eventId]);
    },
  );

  test(
    'a choice changed during the final apply cannot return a success acknowledgement',
    () async {
      final service = _GatedApplyService();
      router = routes(service: service);
      final event = _event('favorite', origin: 'peer');
      final pending = router.call(
        request('POST', '/sync/events', body: batch([event])),
      );
      await service.entered.future;
      selected = SyncSelection.all.copyWith(favorites: false);
      service.gate.complete();
      final response = await pending;
      expect(response.statusCode, 409);
      expect((await read(response))['applied'], 1);
      expect(service.calls, [event.eventId]);
    },
  );

  test('同名公开书报告歧义，清单拒绝返回任意一本，其他书仍可同步', () async {
    await seedComic(node.db, '/other/Comic', title: '不同的书');
    await seedComic(node.db, '/unique/named', title: '唯一的书');
    final catalog = await read(
      await router.call(request('GET', '/sync/library')),
    );
    final entries = (catalog['comics'] as List)
        .map(
          (item) =>
              SyncProtocol.remoteComicFromJson(item as Map<String, dynamic>),
        )
        .toList();
    expect(entries, hasLength(2));
    expect(entries.singleWhere((e) => e.syncKey == 'comic').ambiguous, isTrue);
    expect(entries.singleWhere((e) => e.syncKey == 'named').ambiguous, isFalse);
    final manifest = await router.call(
      request('GET', '/sync/manifest?comic=comic'),
    );
    expect(manifest.statusCode, 409);
    expect((await read(manifest))['error'], contains('同名'));
    final unique = await router.call(
      request('GET', '/sync/manifest?comic=named'),
    );
    expect(unique.statusCode, 200);
    expect((await read(unique))['title'], '唯一的书');
  });

  test('与隐私书同键的来源也退出公开目录和无密码的清单', () async {
    final hidden = await seedComic(node.db, '/private/Comic');
    await (node.db.update(node.db.comics)..where((c) => c.id.equals(hidden)))
        .write(const ComicsCompanion(isPrivate: Value(true)));
    final catalog = await read(
      await router.call(request('GET', '/sync/library')),
    );
    expect(catalog['comics'], isEmpty);
    expect(
      (await router.call(
        request('GET', '/sync/manifest?comic=comic'),
      )).statusCode,
      403,
    );
  });

  test('反向接收只向已鉴权且网络允许的设备请求有效的漫画标识', () async {
    var allowed = false;
    final planned = <(String, String)>[];
    router = routes(
      networkGate: () async => allowed,
      receiveMissingComic: (peer, key, _) async {
        planned.add((peer, key));
        return 2;
      },
    );
    const path = '/sync/library/receive?comic=%E9%BB%91%E7%99%BD';
    final badCredentials = request(
      'POST',
      path,
    ).change(headers: {'authorization': 'Bearer invalid'});
    expect((await router.call(badCredentials)).statusCode, 403);
    expect((await router.call(request('POST', path))).statusCode, 503);
    allowed = true;
    for (final invalidKey in ['', '..', 'a%2Fb', 'c%3A', 'a%00b']) {
      final invalid = request(
        'POST',
        '/sync/library/receive?comic=$invalidKey',
      );
      expect((await router.call(invalid)).statusCode, 400);
    }
    expect(planned, isEmpty);
    final result = await router.call(request('POST', path));
    expect(result.statusCode, 200);
    expect(await read(result), {'created': 2});
    expect(planned, [('peer', '黑白')]);
  });

  test(
    'a ready reverse plan returns the task count on the first request',
    () async {
      const path =
          '/sync/library/receive?comic=comic&operation=18773004-5d62-4747-876a-6a94607338cd';
      var calls = 0;
      router = routes(receiveMissingComic: (_, _, _) async => ++calls);
      for (final query in [path, '$path&poll=1']) {
        final response = await router.call(request('POST', query));
        expect(response.statusCode, 200);
        expect(await read(response), {'created': 1});
      }
      expect(calls, 1);
    },
  );

  test(
    'slow reverse planning returns a receipt, counts one plan and rechecks access on poll',
    () async {
      const path =
          '/sync/library/receive?comic=comic&operation=18773004-5d62-4747-876a-6a94607338cd';
      const poll = '$path&poll=1';
      const retry =
          '/sync/library/receive?comic=comic&operation=0643e184-fc8b-4a3b-9adb-dbf73f70fa0a';
      final plan = Completer<int>();
      var calls = 0;
      router = routes(
        receiveMissingComic: (peer, key, _) {
          expect((peer, key), ('peer', 'comic'));
          calls++;
          return plan.future;
        },
      );
      try {
        final starts = await Future.wait([
          router.call(request('POST', path)),
          router.call(request('POST', path)),
          router.call(request('POST', retry)),
        ]).timeout(const Duration(seconds: 2));
        for (final response in starts) {
          expect(response.statusCode, 202);
          expect((await read(response))['state'], 'planning');
        }
        final pending = await router.call(request('POST', poll));
        expect(pending.statusCode, 202);
        expect((await read(pending))['created'], isNull);
        expect(calls, 1);
        final otherBook = path.replaceFirst('comic=comic', 'comic=other');
        expect((await router.call(request('POST', otherBook))).statusCode, 409);

        final invalidToken = request(
          'POST',
          poll,
        ).change(headers: {'authorization': 'Bearer invalid'});
        expect((await router.call(invalidToken)).statusCode, 403);
        await node.tokenStore.write('other', 'other-token');
        final otherPeer = request('POST', poll).change(
          headers: {
            'x-device-id': 'other',
            'authorization': 'Bearer other-token',
          },
        );
        expect((await router.call(otherPeer)).statusCode, 410);
        selected = SyncSelection.all.copyWith(comicFiles: false);
        expect((await router.call(request('POST', poll))).statusCode, 403);
        selected = SyncSelection.all;
      } finally {
        plan.complete(3);
      }
      await Future<void>.delayed(Duration.zero);
      for (final query in [poll, path, '$retry&poll=1']) {
        final completed = await router.call(request('POST', query));
        expect(completed.statusCode, 200);
        expect((await read(completed))['created'], 3);
      }
      expect(calls, 1);
    },
  );

  test(
    'an unknown reverse poll cannot start work and a failed plan keeps its result',
    () async {
      const path =
          '/sync/library/receive?comic=comic&operation=4ce3536d-31c6-4cd0-a2aa-bc1ee422311a';
      const poll = '$path&poll=1';
      final plan = Completer<int>();
      var calls = 0;
      router = routes(
        receiveMissingComic: (_, _, _) {
          calls++;
          return plan.future;
        },
      );
      expect((await router.call(request('POST', poll))).statusCode, 410);
      expect(calls, 0);
      expect((await router.call(request('POST', path))).statusCode, 202);
      plan.completeError(SyncHttpException('章节来源有冲突', 409));
      await Future<void>.delayed(Duration.zero);
      for (final query in [poll, path]) {
        final result = await router.call(request('POST', query));
        expect(result.statusCode, 409);
        expect((await read(result))['error'], contains('章节来源有冲突'));
      }
      expect(calls, 1);
    },
  );

  test(
    'canceling a reverse plan reaches the receiver and wins over late completion',
    () async {
      const path =
          '/sync/library/receive?comic=comic&operation=1e6edfb1-26fc-4652-8b41-f234ef3fe826';
      final plan = Completer<int>();
      final entered = Completer<SyncCancellationScope>();
      router = routes(
        receiveMissingComic: (_, _, cancellation) {
          entered.complete(cancellation);
          return plan.future;
        },
      );
      expect((await router.call(request('POST', path))).statusCode, 202);
      final receiver = await entered.future;
      await router.call(request('POST', '$path&cancel=1'));
      expect(receiver.isCancelled, isTrue);
      plan.complete(1);
      await Future<void>.delayed(Duration.zero);
      final poll = await router.call(request('POST', '$path&poll=1'));
      expect(poll.statusCode, 409);
      expect((await read(poll))['code'], 'sync_cancelled');
    },
  );

  test(
    'disabling comic files rejects new file routes but still syncs metadata',
    () async {
      selected = SyncSelection.all.copyWith(comicFiles: false);
      for (final (method, path) in [
        ('GET', '/sync/library'),
        ('POST', '/sync/library/receive?comic=comic'),
        ('GET', '/sync/manifest?comic=comic'),
        ('GET', '/file/hash?ref=file'),
        ('GET', '/file/download?ref=file'),
        ('GET', '/file/upload/offset?path=comic/page.jpg'),
        ('POST', '/file/upload?path=comic/page.jpg'),
      ]) {
        final response = await router.call(request(method, path));
        expect(response.statusCode, 403, reason: path);
        expect((await read(response))['error'], '对端未启用漫画文件同步');
      }
      final favorite = _event('favorite', origin: 'peer');
      final metadata = await router.call(
        request('POST', '/sync/events', body: batch([favorite])),
      );
      expect(metadata.statusCode, 200);
      await metadata.read().drain<void>();
      expect(await node.eventStore.exists(favorite.eventId), isTrue);
      expect((await node.db.comicDao.getById(comicId))!.favorite, isTrue);

      selected = SyncSelection.all;
      final library = await router.call(request('GET', '/sync/library'));
      expect(library.statusCode, 200);
      expect((await read(library))['comics'], hasLength(1));
    },
  );
}
