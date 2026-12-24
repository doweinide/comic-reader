import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event_page.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_service.dart';

import 'metadata_sync_e2e_test.dart' show SyncNode, createNode;

class _Client extends SyncClient {
  final entered = <String, Completer<void>>{};
  final gates = <String, Completer<void>>{};
  final pulls = <String>[];
  List<SyncEvent> incoming = [];

  @override
  Future<SyncEventPage> pullEventPage({
    required String address,
    required String token,
    required String selfDeviceId,
    String? cursor,
    int limit = 200,
  }) async {
    pulls.add(address);
    final entry = entered.putIfAbsent(address, Completer<void>.new);
    if (!entry.isCompleted) entry.complete();
    await gates[address]?.future;
    return SyncEventPage(events: incoming, nextCursor: 'done', hasMore: false);
  }

  @override
  Future<void> pushEvents({
    required String address,
    required String token,
    required String selfDeviceId,
    required List<SyncEvent> events,
  }) async {}
}

class _Service extends MetadataSyncServiceImpl {
  _Service(
    SyncNode node,
    SyncClient client,
    SyncActivityStore activities, {
    SyncEventLocalDataSource? eventStore,
  }) : super(
         node.db,
         eventStore ?? node.eventStore,
         node.tokenStore,
         node.deviceRepository,
         node.identity,
         client,
         200,
         null,
         null,
         activities,
       );

  final applyEntered = Completer<void>();
  Completer<void>? applyGate;
  bool _gated = false;

  @override
  Future<bool> applyRemoteEvent(SyncEvent event) async {
    if (!_gated && applyGate != null) {
      _gated = true;
      applyEntered.complete();
      await applyGate!.future;
    }
    return super.applyRemoteEvent(event);
  }
}

class _MarkSyncedStore extends SyncEventLocalDataSource {
  _MarkSyncedStore(super.db);
  final entered = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> markSynced(
    String deviceId, {
    DateTime? pullAt,
    DateTime? pushAt,
  }) async {
    await super.markSynced(deviceId, pullAt: pullAt, pushAt: pushAt);
    entered.complete();
    await release.future;
  }
}

SyncEvent _event(String id) => SyncEvent(
  eventId: id,
  deviceId: 'peer',
  entityType: 'tag',
  entityId: id,
  operation: SyncOperation.create,
  timestamp: DateTime.utc(2026),
  payload: {'name': id},
);

void main() {
  late SyncNode node;
  late _Client client;
  late SyncActivityStore activities;
  late _Service service;

  Future<void> peer(String id) async {
    await node.tokenStore.write(id, 'token');
    await node.deviceRepository.upsertDevice(
      Device(
        deviceId: id,
        name: id,
        platform: DevicePlatform.macOS,
        address: '$id:80',
        pairStatus: PairStatus.paired,
      ),
    );
    client.entered['$id:80'] = Completer<void>();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    node = await createNode('self', withServer: false);
    client = _Client();
    activities = SyncActivityStore();
    service = _Service(node, client, activities);
    await peer('peer');
  });

  tearDown(() async {
    for (final gate in [...client.gates.values, ?service.applyGate]) {
      if (!gate.isCompleted) gate.complete();
    }
    await Future<void>.delayed(Duration.zero);
    await service.dispose();
    await activities.dispose();
    await node.syncService.dispose();
    await node.close();
  });

  test('cancels active and queued sync without applying a late page', () async {
    client.gates['peer:80'] = Completer<void>();
    client.incoming = [_event('late')];
    await node.eventStore.savePageCursor(
      'peer',
      'confirmed',
      outgoing: false,
      scope: SyncSelection.all.metadataScope,
    );
    final first = expectLater(
      service.syncWithDevice('peer'),
      throwsA(isA<SyncCancelledException>()),
    );
    await client.entered['peer:80']!.future;
    final queued = expectLater(
      service.syncWithDevice('peer'),
      throwsA(isA<SyncCancelledException>()),
    );
    await service.cancelSync(deviceId: 'peer');
    await Future.wait([first, queued]).timeout(const Duration(seconds: 1));
    expect(activities.activities, hasLength(2));
    expect(
      activities.activities.every((a) => a.phase == SyncActivityPhase.canceled),
      isTrue,
    );
    client.gates['peer:80']!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(client.pulls, ['peer:80']);
    expect(await node.eventStore.exists('late'), isFalse);
    expect(
      await node.eventStore.pageCursor(
        'peer',
        outgoing: false,
        scope: SyncSelection.all.metadataScope,
      ),
      'confirmed',
    );
    expect((await node.eventStore.cursorOf('peer'))?.lastError, isNull);
  });

  test(
    'cancelled queue retains earlier application barrier for a fresh sync',
    () async {
      client.incoming = [_event('one'), _event('two')];
      service.applyGate = Completer<void>();
      final first = expectLater(
        service.syncWithDevice('peer'),
        throwsA(isA<SyncCancelledException>()),
      );
      await service.applyEntered.future;
      final queued = expectLater(
        service.syncWithDevice('peer'),
        throwsA(isA<SyncCancelledException>()),
      );
      await service.cancelSync(deviceId: 'peer');
      await Future.wait([first, queued]);
      final fresh = service.syncWithDevice('peer');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(client.pulls, [
        'peer:80',
      ], reason: 'fresh sync must await the old transaction');
      expect(
        await node.eventStore.pageCursor(
          'peer',
          outgoing: false,
          scope: SyncSelection.all.metadataScope,
        ),
        isNull,
      );
      service.applyGate!.complete();
      await fresh;
      expect(client.pulls, ['peer:80', 'peer:80']);
      expect(await node.eventStore.exists('one'), isTrue);
      expect(await node.eventStore.exists('two'), isTrue);
      expect(await node.eventStore.countAll(), 2);
      expect(
        activities.activities.where(
          (a) => a.phase == SyncActivityPhase.canceled,
        ),
        hasLength(2),
      );
      expect(activities.activities.first.phase, SyncActivityPhase.completed);
    },
  );

  test(
    'a cancelled in-flight event may commit but the remaining page cannot',
    () async {
      client.incoming = [_event('one'), _event('two')];
      service.applyGate = Completer<void>();
      final pending = expectLater(
        service.syncWithDevice('peer'),
        throwsA(isA<SyncCancelledException>()),
      );
      await service.applyEntered.future;
      await service.cancelSync(deviceId: 'peer');
      await pending;
      service.applyGate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(await node.eventStore.exists('one'), isTrue);
      expect(await node.eventStore.exists('two'), isFalse);
      expect(
        await node.eventStore.pageCursor(
          'peer',
          outgoing: false,
          scope: SyncSelection.all.metadataScope,
        ),
        isNull,
      );
      expect((await node.eventStore.cursorOf('peer'))?.lastError, isNull);
    },
  );

  test('cancelling one peer leaves another peer operation running', () async {
    await peer('another');
    client.gates['peer:80'] = Completer<void>();
    client.gates['another:80'] = Completer<void>();
    final cancelled = expectLater(
      service.syncWithDevice('peer'),
      throwsA(isA<SyncCancelledException>()),
    );
    final other = service.syncWithDevice('another');
    await Future.wait(client.entered.values.map((v) => v.future));
    await service.cancelSync(deviceId: 'peer');
    await cancelled;
    expect(activities.activities.first.isActive, isTrue);
    client.gates['another:80']!.complete();
    await other;
    client.gates['peer:80']!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(
      await node.eventStore.pageCursor(
        'another',
        outgoing: false,
        scope: SyncSelection.all.metadataScope,
      ),
      'done',
    );
    expect(
      await node.eventStore.pageCursor(
        'peer',
        outgoing: false,
        scope: SyncSelection.all.metadataScope,
      ),
      isNull,
    );
  });

  test('cancelling merge stops its peer pull before acknowledgement', () async {
    client.gates['peer:80'] = Completer<void>();
    final pending = expectLater(
      service.mergeWithDevices(['peer']),
      throwsA(isA<SyncCancelledException>()),
    );
    await client.entered['peer:80']!.future;
    await service.cancelSync();
    await pending.timeout(const Duration(seconds: 1));
    expect(activities.activities.single.phase, SyncActivityPhase.canceled);
    client.gates['peer:80']!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(client.pulls, ['peer:80']);
    expect(
      await node.eventStore.pageCursor(
        'peer',
        outgoing: false,
        scope: SyncSelection.all.metadataScope,
      ),
      isNull,
    );
  });

  test(
    'cancelling syncNow settles as idle instead of a retryable failure',
    () async {
      client.gates['peer:80'] = Completer<void>();
      final statuses = <SyncStatus>[];
      final subscription = service.status.listen(statuses.add);
      final pending = expectLater(
        service.syncNow(),
        throwsA(isA<SyncCancelledException>()),
      );
      await client.entered['peer:80']!.future;
      await service.cancelSync();
      await pending;
      await Future<void>.delayed(Duration.zero);
      expect(statuses.last, SyncStatus.idle);
      expect(statuses, isNot(contains(SyncStatus.error)));
      client.gates['peer:80']!.complete();
      await subscription.cancel();
    },
  );
  test(
    'cancellation during the final status write cannot revive synced status',
    () async {
      final store = _MarkSyncedStore(node.db);
      await service.dispose();
      service = _Service(node, client, activities, eventStore: store);
      final statuses = <SyncStatus>[];
      final subscription = service.status.listen(statuses.add);
      final pending = expectLater(
        service.syncWithDevice('peer'),
        throwsA(isA<SyncCancelledException>()),
      );
      await store.entered.future;
      await service.cancelSync(deviceId: 'peer');
      await pending;
      store.release.complete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(statuses.last, SyncStatus.idle);
      expect(statuses, isNot(contains(SyncStatus.synced)));
      expect(activities.activities.single.phase, SyncActivityPhase.canceled);
      await subscription.cancel();
    },
  );
}
