import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event_page.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/protocol/sync_protocol.dart';

SyncEvent _tag(
  String id, {
  String owner = 'source',
  int descriptionBytes = 0,
}) => SyncEvent(
  eventId: id,
  deviceId: owner,
  entityType: 'tag',
  entityId: id,
  operation: SyncOperation.create,
  timestamp: DateTime.utc(2026),
  payload: {'name': id, 'description': 'x' * descriptionBytes},
);

int _wireBytes(SyncEventPage page) => utf8
    .encode(
      jsonEncode({
        'eventPageVersion': 1,
        'events': SyncProtocol.eventsToJson(page.events),
        'nextCursor': page.nextCursor,
        'hasMore': page.hasMore,
      }),
    )
    .length;

void main() {
  late AppDatabase db;
  late SyncEventLocalDataSource store;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = SyncEventLocalDataSource(db);
  });
  tearDown(() => db.close());

  test(
    'one legal event above the target is sent alone without losing neighbors',
    () async {
      await store.insertEvent(_tag('excluded', owner: 'peer'));
      await store.insertEvent(_tag('before'));
      await store.insertEvent(_tag('large', descriptionBytes: 600 * 1024));
      await store.insertEvent(_tag('after'));
      await store.insertEvent(_tag('excluded-tail', owner: 'peer'));

      final first = await store.shareableEventPage(excludeDeviceId: 'peer');
      expect(first.events.map((event) => event.eventId), ['before']);
      expect(first.hasMore, isTrue);
      expect(_wireBytes(first), lessThan(SyncEventPage.targetEncodedBytes));

      final large = await store.shareableEventPage(
        cursor: first.nextCursor,
        excludeDeviceId: 'peer',
      );
      expect(large.events.map((event) => event.eventId), ['large']);
      expect(large.hasMore, isTrue);
      expect(large.nextCursor, isNot(first.nextCursor));
      expect(_wireBytes(large), greaterThan(SyncEventPage.targetEncodedBytes));
      expect(_wireBytes(large), lessThan(SyncEventPage.maxEncodedBytes));

      final last = await store.shareableEventPage(
        cursor: large.nextCursor,
        excludeDeviceId: 'peer',
      );
      expect(last.events.map((event) => event.eventId), ['after']);
      expect(last.hasMore, isFalse);
      expect(last.nextCursor, isNot(large.nextCursor));
      final settled = await store.shareableEventPage(
        cursor: last.nextCursor,
        excludeDeviceId: 'peer',
      );
      expect(settled.events, isEmpty);
      expect(settled.hasMore, isFalse);
      expect(settled.nextCursor, last.nextCursor);
    },
  );

  test(
    'soft byte budget advances through every event using sequence pages',
    () async {
      await store.insertEvent(_tag('first', descriptionBytes: 300 * 1024));
      await store.insertEvent(_tag('second', descriptionBytes: 300 * 1024));
      await store.insertEvent(_tag('third'));

      final paged = await store.shareableEventPage(limit: 3);
      expect(paged.events.map((event) => event.eventId), ['first']);
      expect(paged.hasMore, isTrue);
      final remaining = await store.shareableEventPage(
        cursor: paged.nextCursor,
        limit: 3,
      );
      expect(remaining.events.map((event) => event.eventId), [
        'second',
        'third',
      ]);
      expect(remaining.hasMore, isFalse);
    },
  );
}
