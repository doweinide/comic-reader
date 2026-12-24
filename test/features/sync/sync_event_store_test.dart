import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';

SyncEvent _event(
  String eventId, {
  String deviceId = 'device-a',
  String entityType = 'reading_progress',
  String entityId = 'comic-x',
  DateTime? timestamp,
  Map<String, dynamic> payload = const {'page': 1},
}) =>
    SyncEvent(
      eventId: eventId,
      deviceId: deviceId,
      entityType: entityType,
      entityId: entityId,
      operation: SyncOperation.update,
      timestamp: timestamp ?? DateTime(2026, 1, 1, 12),
      payload: payload,
    );

void main() {
  late AppDatabase db;
  late SyncEventLocalDataSource store;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = SyncEventLocalDataSource(db);
  });

  tearDown(() async => db.close());

  test('事件幂等写入：相同 eventId 第二次被去重', () async {
    final event = _event('e1');
    expect(await store.insertEvent(event), isTrue);
    expect(await store.insertEvent(event), isFalse);
    expect(await store.countAll(), 1);
  });

  test('eventsSince：按时间过滤并排除来源设备', () async {
    final t1 = DateTime(2026, 1, 1, 10);
    final t2 = DateTime(2026, 1, 1, 11);
    final t3 = DateTime(2026, 1, 1, 12);
    await store.insertEvent(_event('e1', deviceId: 'device-a', timestamp: t1));
    await store.insertEvent(_event('e2', deviceId: 'device-b', timestamp: t2));
    await store.insertEvent(_event('e3', deviceId: 'device-a', timestamp: t3));

    // 全部
    final all = await store.eventsSince(null);
    expect(all.map((e) => e.eventId).toList(), ['e1', 'e2', 'e3']);

    // since = t1 之后
    final afterT1 = await store.eventsSince(t1);
    expect(afterT1.map((e) => e.eventId).toList(), ['e2', 'e3']);

    // 排除 device-a（Pull 响应语义：不返回请求方自己产生的事件）
    final excludeA = await store.eventsSince(null, excludeDeviceId: 'device-a');
    expect(excludeA.map((e) => e.eventId).toList(), ['e2']);
  });

  test('latestFor：返回实体最新事件（LWW 依据）', () async {
    await store.insertEvent(
        _event('e1', timestamp: DateTime(2026, 1, 1), payload: {'page': 1}));
    await store.insertEvent(
        _event('e2', timestamp: DateTime(2026, 1, 2), payload: {'page': 2}));

    final latest = await store.latestFor('reading_progress', 'comic-x');
    expect(latest?.eventId, 'e2');
    expect(latest?.payload['page'], 2);

    expect(await store.latestFor('reading_progress', 'other'), isNull);
  });

  test('游标：markSynced / markError / resetCursor', () async {
    await store.ensureCursor('peer-1');
    await store.markSynced(
      'peer-1',
      pullAt: DateTime(2026, 1, 1),
      pushAt: DateTime(2026, 1, 2),
    );

    var cursor = await store.cursorOf('peer-1');
    expect(cursor?.lastPullAt, DateTime(2026, 1, 1));
    expect(cursor?.lastPushAt, DateTime(2026, 1, 2));
    expect(cursor?.lastSyncAt, isNotNull);
    expect(cursor?.lastError, isNull);

    await store.markError('peer-1', '连接失败');
    cursor = await store.cursorOf('peer-1');
    expect(cursor?.lastError, '连接失败');

    await store.resetCursor('peer-1');
    cursor = await store.cursorOf('peer-1');
    expect(cursor?.lastPullAt, isNull);
    expect(cursor?.lastPushAt, isNull);
  });

  test('冲突日志：写入与读取', () async {
    await store.logConflict(
      entityType: 'reading_progress',
      entityId: 'comic-x',
      resolution: 'local_wins',
      detail: '远端较旧',
    );
    final conflicts = await store.conflicts();
    expect(conflicts, hasLength(1));
    expect(conflicts.first.entityType, 'reading_progress');
    expect(conflicts.first.resolution, 'local_wins');
  });

  test('watchCursors：游标变化推送', () async {
    await store.ensureCursor('peer-1');
    await store.ensureCursor('peer-2');
    final rows = await store.watchCursors().first;
    expect(rows.map((r) => r.deviceId), containsAll(['peer-1', 'peer-2']));
  });
}
