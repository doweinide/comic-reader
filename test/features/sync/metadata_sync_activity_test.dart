import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event_page.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/sync_failure.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';

import 'metadata_sync_e2e_test.dart' show SyncNode, createNode;

class _Client extends SyncClient {
  final pullEntered = Completer<void>();
  final cursors = <String?>[];
  Completer<void>? pullGate;
  Object? pullError;
  Object? pushError;
  List<SyncEvent> incoming = [];
  List<SyncEventPage>? pages;
  final pushed = <SyncEvent>[];

  @override
  Future<SyncEventPage> pullEventPage({
    required String address,
    required String token,
    required String selfDeviceId,
    String? cursor,
    int limit = 200,
  }) async {
    cursors.add(cursor);
    if (!pullEntered.isCompleted) pullEntered.complete();
    await pullGate?.future;
    final error = pullError;
    pullError = null;
    if (error != null) throw error;
    return pages == null
        ? SyncEventPage(events: incoming, nextCursor: 'done', hasMore: false)
        : pages![cursors.length - 1];
  }

  @override
  Future<void> pushEvents({
    required String address,
    required String token,
    required String selfDeviceId,
    required List<SyncEvent> events,
  }) async {
    if (pushError != null) throw pushError!;
    pushed.addAll(events);
  }
}

SyncEvent _event(String id, String type, {String deviceId = 'peer'}) =>
    SyncEvent(
      eventId: id,
      deviceId: deviceId,
      entityType: type,
      entityId: type == 'favorite_page'
          ? SyncKeys.pageAnnotationId('missing-comic', '001', 0)
          : id,
      operation: SyncOperation.update,
      timestamp: DateTime.utc(2026),
      payload: type == 'favorite_page'
          ? {
              'comicSyncKey': 'missing-comic',
              'chapterSortKey': '001',
              'page': 0,
              'favorite': true,
            }
          : {},
    );

String _cursor(String generation, int sequence) => base64Url.encode(
  utf8.encode(jsonEncode({'generation': generation, 'sequence': sequence})),
);

void main() {
  late SyncNode node;
  late _Client client;
  late SyncActivityStore activities;
  late MetadataSyncServiceImpl service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    node = await createNode('self', withServer: false);
    client = _Client();
    activities = SyncActivityStore();
    service = MetadataSyncServiceImpl(
      node.db,
      node.eventStore,
      node.tokenStore,
      node.deviceRepository,
      node.identity,
      client,
      200,
      null,
      null,
      activities,
    );
    await node.tokenStore.write('peer', 'token');
    await node.deviceRepository.upsertDevice(
      const Device(
        deviceId: 'peer',
        name: 'Peer',
        platform: DevicePlatform.macOS,
        address: 'peer:8080',
        pairStatus: PairStatus.paired,
      ),
    );
  });

  tearDown(() async {
    await service.dispose();
    await activities.dispose();
    await node.syncService.dispose();
    await node.close();
  });

  test(
    'protocol mismatch preserves confirmed cursor and leaves outgoing data pending',
    () async {
      await node.eventStore.savePageCursor(
        'peer',
        'confirmed',
        outgoing: false,
        scope: SyncSelection.all.metadataScope,
      );
      await node.eventStore.insertEvent(
        _event('pending', 'tag', deviceId: 'self'),
      );
      client.pullError = SyncHttpException('同步版本不一致', 426);
      await expectLater(
        service.syncWithDevice('peer'),
        throwsA(isA<SyncFailure>()),
      );
      expect(client.cursors, ['confirmed']);
      expect(
        await node.eventStore.pageCursor(
          'peer',
          outgoing: false,
          scope: SyncSelection.all.metadataScope,
        ),
        'confirmed',
      );
      expect(await node.eventStore.pageCursor('peer', outgoing: true), isNull);
      expect(client.pushed, isEmpty);
      expect(await node.eventStore.countAll(), 1);
      expect(activities.activities.single.phase, SyncActivityPhase.failed);
      expect(activities.activities.single.error, contains('同步版本不一致'));
    },
  );

  test(
    'metadata activity exposes real phases and event category counts',
    () async {
      client.incoming = [
        _event('progress', 'reading_progress'),
        _event('page', 'favorite_page'),
      ];
      client.pullGate = Completer<void>();
      await node.eventStore.insertEvent(_event('tag', 'tag', deviceId: 'self'));
      final phases = <SyncActivityPhase>[];
      final subscription = activities.watch().listen((values) {
        if (values.isNotEmpty) phases.add(values.first.phase);
      });
      addTearDown(subscription.cancel);

      final sync = service.syncWithDevice('peer');
      expect(activities.activities.single.phase, SyncActivityPhase.queued);
      await client.pullEntered.future;
      expect(activities.activities.single.phase, SyncActivityPhase.pulling);
      expect(activities.activities.single.deviceName, 'Peer');
      expect(activities.activities.single.detail, '正在接收第 1 批阅读数据');
      client.pullGate!.complete();
      await sync;
      await Future<void>.delayed(Duration.zero);

      final activity = activities.activities.single;
      expect(activity.phase, SyncActivityPhase.completed);
      expect(activity.isActive, isFalse);
      expect(activity.pulledCount, 2);
      expect(activity.pushedCount, 1);
      expect(activity.entityCounts, {
        'reading_progress': 1,
        'favorite_page': 1,
        'tag': 1,
      });
      expect(
        phases,
        containsAll([
          SyncActivityPhase.connecting,
          SyncActivityPhase.pulling,
          SyncActivityPhase.applying,
          SyncActivityPhase.pushing,
          SyncActivityPhase.completed,
        ]),
      );
    },
  );

  test(
    'failed pushes retain received counts without claiming sent events',
    () async {
      client.incoming = [_event('progress', 'reading_progress')];
      client.pushError = StateError('push failed');
      await node.eventStore.insertEvent(_event('tag', 'tag', deviceId: 'self'));

      await expectLater(
        service.syncWithDevice('peer'),
        throwsA(isA<SyncFailure>()),
      );

      final activity = activities.activities.single;
      expect(activity.phase, SyncActivityPhase.failed);
      expect(activity.pulledCount, 1);
      expect(activity.pushedCount, 0);
      expect(activity.entityCounts, {'reading_progress': 1});
      expect(activity.error, contains('push failed'));
      expect(activity.isActive, isFalse);
    },
  );

  test(
    'an empty queued retry finishes without adding another record',
    () async {
      client.pullGate = Completer<void>();
      client.pullError = StateError('first pull failed');
      final first = expectLater(
        service.syncWithDevice('peer'),
        throwsA(isA<SyncFailure>()),
      );
      await client.pullEntered.future;
      final second = service.syncWithDevice('peer');
      expect(activities.activities.first.phase, SyncActivityPhase.queued);
      expect(client.cursors, hasLength(1));
      client.pullGate!.complete();
      await first;
      await second;

      expect(client.cursors, hasLength(2));
      expect(activities.activities.map((value) => value.phase), [
        SyncActivityPhase.failed,
      ]);
      expect(activities.activities.any((value) => value.isActive), isFalse);
    },
  );

  test('empty background checks do not fill the task history', () async {
    for (var check = 0; check < 12; check++) {
      await service.syncWithDevice('peer');
    }
    expect(client.cursors, hasLength(12));
    expect(activities.activities, isEmpty);

    await node.eventStore.insertEvent(_event('tag', 'tag', deviceId: 'self'));
    await service.syncWithDevice('peer');
    final record = activities.activities.single;
    expect(record.phase, SyncActivityPhase.completed);
    expect(record.pushedCount, 1);
    for (var check = 0; check < 12; check++) {
      await service.syncWithDevice('peer');
    }
    expect(activities.activities.single.id, record.id);
    expect(activities.activities.single.pushedCount, 1);
  });

  test('an explicit full check retains its no-change result', () async {
    await service.syncWithDevice('peer', fullSync: true);
    expect(activities.activities.single.phase, SyncActivityPhase.completed);
    expect(activities.activities.single.entityCounts, isEmpty);
  });

  test('peer resolution failures also finish their activity', () async {
    await expectLater(
      service.syncWithDevice('missing'),
      throwsA(isA<SyncFailure>()),
    );
    expect(activities.activities.single.phase, SyncActivityPhase.failed);
    expect(activities.activities.single.error, contains('设备记录不存在'));
    expect(client.cursors, isEmpty);
  });

  test(
    'merge counts incoming timeline events without new progress decisions',
    () async {
      client.incoming = [_event('progress', 'reading_progress')];
      expect(await service.mergeWithDevices(['peer']), isEmpty);
      final activity = activities.activities.single;
      expect(activity.phase, SyncActivityPhase.completed);
      expect(activity.pulledCount, 1);
      expect(activity.pushedCount, 0);
      expect(activity.entityCounts, {'reading_progress': 1});
    },
  );

  test(
    'repeating a previous pagination cursor fails without saving it',
    () async {
      client.pages = [
        const SyncEventPage(events: [], nextCursor: 'A', hasMore: true),
        const SyncEventPage(events: [], nextCursor: 'B', hasMore: true),
        const SyncEventPage(events: [], nextCursor: 'A', hasMore: true),
      ];
      await expectLater(
        service.syncWithDevice('peer'),
        throwsA(
          isA<SyncFailure>().having(
            (error) => error.message,
            'message',
            contains('分页重复'),
          ),
        ),
      );
      expect(client.cursors, [null, 'A', 'B']);
      expect(
        await node.eventStore.pageCursor(
          'peer',
          outgoing: false,
          scope: SyncSelection.all.metadataScope,
        ),
        'B',
      );
      expect(activities.activities.single.phase, SyncActivityPhase.failed);
    },
  );

  test(
    'same nonterminal cursor keeps the existing no-progress failure',
    () async {
      await node.eventStore.savePageCursor(
        'peer',
        'A',
        outgoing: false,
        scope: SyncSelection.all.metadataScope,
      );
      client.pages = [
        const SyncEventPage(events: [], nextCursor: 'A', hasMore: true),
      ];
      await expectLater(
        service.syncWithDevice('peer'),
        throwsA(
          isA<SyncFailure>().having(
            (error) => error.message,
            'message',
            contains('分页未前进'),
          ),
        ),
      );
      expect(
        await node.eventStore.pageCursor(
          'peer',
          outgoing: false,
          scope: SyncSelection.all.metadataScope,
        ),
        'A',
      );
    },
  );

  test(
    'generation replay can reuse sequence values and finish at an unchanged cursor',
    () async {
      final old = _cursor('old', 2);
      final first = _cursor('new', 1);
      final last = _cursor('new', 2);
      await node.eventStore.savePageCursor(
        'peer',
        old,
        outgoing: false,
        scope: SyncSelection.all.metadataScope,
      );
      client.pages = [
        SyncEventPage(events: [], nextCursor: first, hasMore: true),
        SyncEventPage(events: [], nextCursor: last, hasMore: true),
        SyncEventPage(events: [], nextCursor: last, hasMore: false),
      ];
      await service.syncWithDevice('peer');

      expect(client.cursors, [old, first, last]);
      expect(
        await node.eventStore.pageCursor(
          'peer',
          outgoing: false,
          scope: SyncSelection.all.metadataScope,
        ),
        last,
      );
      expect(activities.activities, isEmpty);
    },
  );
}
