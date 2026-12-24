import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/presentation/models/sync_views.dart';
import 'package:flutter_starter/features/sync/presentation/widgets/sync_transfer_panel.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  testWidgets(
    'task filters retain active-first order and update from live lists',
    (tester) async {
      final now = DateTime(2026, 11, 7);
      SyncActivity activity(String id, SyncActivityPhase phase) => SyncActivity(
        id: id,
        kind: SyncActivityKind.metadata,
        phase: phase,
        startedAt: now,
        updatedAt: now,
      );
      TransferTaskView file(String id, String state) => TransferTaskView(
        id: id,
        deviceId: 'peer',
        comicTitle: id,
        chapterTitle: '',
        fileName: '$id.cbz',
        state: state,
        progress: 0,
        transferredBytes: 0,
        totalBytes: 10,
      );
      var activities = [
        activity('metadata-completed', SyncActivityPhase.completed),
        activity('metadata-active', SyncActivityPhase.pulling),
      ];
      var tasks = [
        file('file-completed', 'completed'),
        file('file-active', 'running'),
      ];

      Future<void> showPanel() => tester.pumpWidget(
        MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: SyncTransferPanel(
              activities: activities,
              tasks: tasks,
              actions: const SizedBox.shrink(),
              itemBuilder: (entry) => SizedBox(
                height: 48,
                child: Text(
                  entry is SyncActivity
                      ? entry.id
                      : (entry as TransferTaskView).id,
                ),
              ),
            ),
          ),
        ),
      );

      await showPanel();
      expect(find.text('全部 4'), findsOneWidget);
      expect(find.text('同步步骤 2'), findsOneWidget);
      expect(find.text('漫画文件 2'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('metadata-active')).dy,
        lessThan(tester.getTopLeft(find.text('file-active')).dy),
      );
      expect(
        tester.getTopLeft(find.text('file-active')).dy,
        lessThan(tester.getTopLeft(find.text('metadata-completed')).dy),
      );

      await tester.tap(find.byKey(const ValueKey('sync-task-filter-metadata')));
      await tester.pumpAndSettle();
      expect(find.text('metadata-active'), findsOneWidget);
      expect(find.text('metadata-completed'), findsOneWidget);
      expect(find.text('file-active'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('sync-task-filter-files')));
      await tester.pumpAndSettle();
      expect(find.text('metadata-active'), findsNothing);
      expect(find.text('file-active'), findsOneWidget);
      expect(find.text('file-completed'), findsOneWidget);

      tasks = [];
      await showPanel();
      await tester.pumpAndSettle();
      expect(find.text('全部 2'), findsOneWidget);
      expect(find.text('漫画文件 0'), findsOneWidget);
      expect(find.text('暂无漫画文件传输'), findsOneWidget);
      activities = [];
      await showPanel();
      await tester.tap(find.byKey(const ValueKey('sync-task-filter-all')));
      await tester.pumpAndSettle();
      expect(find.text('暂无传输任务'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('compact task tabs remain usable with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => withForuiTheme(
          context,
          MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
        ),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: SyncTransferPanel(
              activities: const [],
              tasks: const [],
              actions: const SizedBox.shrink(),
              compact: true,
              itemBuilder: (_) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final files = find.byKey(const ValueKey('sync-task-filter-files'));
    await tester.ensureVisible(files);
    await tester.pumpAndSettle();
    await tester.tap(files);
    await tester.pumpAndSettle();
    expect(find.text('暂无漫画文件传输'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
