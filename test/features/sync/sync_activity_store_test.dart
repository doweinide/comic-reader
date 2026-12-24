import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';

void main() {
  test('keeps active jobs when bounded terminal history is trimmed', () async {
    final store = SyncActivityStore(historyLimit: 2);
    addTearDown(store.dispose);
    final active = store.start(kind: SyncActivityKind.merge);
    for (var i = 0; i < 5; i++) {
      final id = store.start(kind: SyncActivityKind.metadata);
      store.complete(id);
    }
    expect(store.activities, hasLength(3));
    expect(
      store.activities.singleWhere((job) => job.id == active).isActive,
      isTrue,
    );
    store.clearCompleted();
    expect(store.activities.single.id, active);
  });

  test(
    'counts actual sent and received categories and ignores late updates',
    () async {
      final store = SyncActivityStore();
      addTearDown(store.dispose);
      final id = store.start(kind: SyncActivityKind.metadata);
      SyncEvent event(String type) => SyncEvent(
        eventId: type,
        deviceId: 'peer',
        entityType: type,
        entityId: 'entity',
        operation: SyncOperation.update,
        timestamp: DateTime(2026),
      );
      store.recordEvents(id, [
        event('favorite'),
        event('favorite_page'),
      ], sent: false);
      store.recordEvents(id, [event('reading_progress')], sent: true);
      store.complete(id);
      store.update(id, phase: SyncActivityPhase.pulling);
      store.recordEvents(id, [event('bookmark')], sent: false);
      final activity = store.activities.single;
      expect(activity.phase, SyncActivityPhase.completed);
      expect(activity.pulledCount, 2);
      expect(activity.pushedCount, 1);
      expect(activity.entityCounts, {
        'favorite': 1,
        'favorite_page': 1,
        'reading_progress': 1,
      });
    },
  );

  test('concurrent pages remain active until every request ends', () async {
    final store = SyncActivityStore();
    addTearDown(store.dispose);
    String start() => store.startMetadataRequest(
      deviceId: 'peer',
      sessionId: 'session',
      phase: SyncActivityPhase.pulling,
      detail: 'receiving',
    );
    final first = start();
    final second = start();
    expect(first, second);
    store.recordEvents(first, [
      SyncEvent(
        eventId: 'event',
        deviceId: 'peer',
        entityType: 'favorite',
        entityId: 'comic',
        operation: SyncOperation.update,
        timestamp: DateTime(2026),
      ),
    ], sent: false);
    store.finishMetadataRequest(first);
    expect(store.activities.single.isActive, isTrue);
    store.finishMetadataRequest(second);
    expect(store.activities.single.phase, SyncActivityPhase.completed);
    expect(store.activities.single.pulledCount, 1);

    store.clearCompleted();
    final next = start();
    expect(next, isNot(first));
    store.finishMetadataRequest(next);
    expect(store.activities, isEmpty);
  });

  test(
    'empty completion does not erase failures or non-metadata operations',
    () async {
      final store = SyncActivityStore();
      addTearDown(store.dispose);
      final empty = store.start(kind: SyncActivityKind.metadata);
      store.complete(empty, discardIfEmpty: true);
      expect(store.activities, isEmpty);
      final failed = store.start(kind: SyncActivityKind.metadata);
      store.fail(failed, StateError('offline'));
      store.complete(failed, discardIfEmpty: true);
      final merge = store.start(kind: SyncActivityKind.merge);
      store.complete(merge, discardIfEmpty: true);
      expect(store.activities, hasLength(2));
      expect(store.activities.last.phase, SyncActivityPhase.failed);
      expect(store.activities.first.phase, SyncActivityPhase.completed);
    },
  );

  test(
    'subscription receives the initial snapshot and immediate operation',
    () async {
      final store = SyncActivityStore();
      addTearDown(store.dispose);
      final snapshots = <List<SyncActivity>>[];
      final subscription = store.watch().listen(snapshots.add);
      addTearDown(subscription.cancel);
      final id = store.start(kind: SyncActivityKind.metadata);
      store.fail(id, StateError('offline'));
      await Future<void>.delayed(Duration.zero);
      expect(snapshots.first, isEmpty);
      expect(snapshots.last.single.phase, SyncActivityPhase.failed);
      expect(snapshots.last.single.error, contains('offline'));
      expect(snapshots.last.single.isActive, isFalse);
    },
  );
}
