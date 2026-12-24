import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_background_provider.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_progress_provider.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/platform/sync_background_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

class _Bridge extends SyncBackgroundBridge {
  _Bridge() : super(enabled: true);

  final updates = <Map<String, Object?>>[];
  final stops = <String>[];
  bool allowed = true;
  Completer<bool>? pending;
  Future<void> Function()? expiration;

  @override
  Future<bool> update(Map<String, Object?> value) async {
    updates.add(value);
    return pending?.future ?? Future.value(allowed);
  }

  @override
  Future<void> stop(String phase) async => stops.add(phase);

  @override
  void setExpirationHandler(Future<void> Function()? handler) {
    expiration = handler;
  }
}

SyncProgressSnapshot _state({
  String id = 'peer-session',
  String phase = 'running',
  bool manual = false,
  int bytes = 0,
  int total = 0,
  int received = 0,
}) => (
  id: id,
  title: '同步',
  detail: '当前进度',
  phase: phase,
  userInitiated: manual,
  deviceId: 'peer',
  transferredBytes: bytes,
  totalBytes: total,
  receivedCount: received,
  sentCount: 0,
);

void main() {
  testWidgets('未打开同步页也会报告对端拉取文件的进度，系统到期使用相同取消入口', (tester) async {
    final bridge = _Bridge();
    var cancellations = 0;
    final container = ProviderContainer(
      overrides: [
        syncBackgroundBridgeProvider.overrideWithValue(bridge),
        cancelSynchronizationProvider.overrideWithValue(({
          deviceId,
          interrupted = false,
        }) async {
          expect(interrupted, isTrue);
          cancellations++;
        }),
      ],
    );
    container.read(syncBackgroundAutoStartProvider);
    final report = container
        .read(syncFileProgressStoreProvider)
        .openRequest(
          fileKey: 'chapter',
          device: 'peer',
          sending: true,
          offset: 25,
          total: 100,
        );
    await tester.pump();
    await tester.pump();
    expect(bridge.updates.single['progress'], 25);
    expect(bridge.updates.single['userInitiated'], isFalse);
    await bridge.expiration!();
    expect(cancellations, 1);
    report(40, SyncTaskState.paused);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(bridge.stops, ['paused']);
    container.dispose();
    expect(bridge.expiration, isNull);
  });

  testWidgets('连续事件定期更新系统进度，阅读数据和漫画文件共用一次后台会话', (tester) async {
    final bridge = _Bridge();
    final session = SyncBackgroundCoordinator(bridge);
    session.show(_state(manual: true));
    await tester.pump();
    expect(bridge.updates.single['progress'], isNull);
    for (var count = 1; count <= 4; count++) {
      session.show(_state(received: count));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(bridge.updates.length, 2);
    expect(bridge.updates.last['receivedCount'], 4);
    session.show(_state(phase: 'completed'));
    await tester.pump(const Duration(milliseconds: 300));
    session.show(_state(id: 'file', bytes: 25, total: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(bridge.updates.last['progress'], 25);
    expect(bridge.updates.last['userInitiated'], isTrue);
    expect(bridge.stops, isEmpty);
    session.show(_state(id: 'file', phase: 'completed'));
    await tester.pump(const Duration(seconds: 1));
    expect(bridge.stops, ['completed']);
    session.dispose();
  });

  testWidgets('接收端后台启动被拒时在恢复前台后重试，过期只暂停一次且可开始下次同步', (tester) async {
    final bridge = _Bridge()..allowed = false;
    final session = SyncBackgroundCoordinator(bridge);
    session.show(_state(phase: 'completed'));
    await tester.pump(const Duration(seconds: 1));
    expect(bridge.updates, isEmpty);
    expect(bridge.stops, isEmpty);
    session.show(_state(received: 20));
    await tester.pump();
    session.show(_state(received: 24));
    await tester.pump(const Duration(seconds: 1));
    expect(bridge.updates.length, 1);
    bridge.allowed = true;
    session.resume();
    await tester.pump();
    expect(bridge.updates.last['receivedCount'], 24);
    expect(bridge.updates.last['userInitiated'], isFalse);
    expect(session.expire(), isTrue);
    expect(session.expire(), isFalse);
    session.show(_state(phase: 'paused'));
    await tester.pump();
    expect(bridge.stops, ['paused']);
    session.show(_state(id: 'next', manual: true));
    await tester.pump();
    expect(bridge.updates.length, 3);
    expect(bridge.updates.last['userInitiated'], isTrue);
    session.dispose();
  });

  testWidgets('原生启动未返回时用户取消也能释放系统进度', (tester) async {
    final bridge = _Bridge()..pending = Completer<bool>();
    final session = SyncBackgroundCoordinator(bridge);
    session.show(_state(manual: true));
    session.show(_state(phase: 'canceled'));
    expect(bridge.stops, isEmpty);
    bridge.pending!.complete(true);
    await tester.pump();
    expect(bridge.stops, ['canceled']);
    session.dispose();
  });
}
