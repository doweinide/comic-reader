import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/presentation/widgets/sync_activity_tile.dart';
import 'package:flutter_starter/features/sync/presentation/widgets/sync_status_badge.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  final now = DateTime(2026, 11, 6);

  SyncActivity activity({
    SyncActivityKind kind = SyncActivityKind.metadata,
    SyncActivityPhase phase = SyncActivityPhase.connecting,
    String? deviceName = '我的 Mac',
    String? detail,
    String? error,
    int pulledCount = 0,
    int pushedCount = 0,
    Map<String, int> entityCounts = const {},
    int fileCount = 0,
  }) => SyncActivity(
    id: 'operation-1',
    kind: kind,
    phase: phase,
    startedAt: now,
    updatedAt: now,
    deviceId: 'peer-1',
    deviceName: deviceName,
    detail: detail,
    error: error,
    pulledCount: pulledCount,
    pushedCount: pushedCount,
    entityCounts: entityCounts,
    fileCount: fileCount,
  );

  Future<void> show(
    WidgetTester tester,
    SyncActivity value, {
    double width = 340,
    double textScale = 1,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      builder: withForuiTheme,
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            disableAnimations: tester
                .platformDispatcher
                .accessibilityFeatures
                .disableAnimations,
            textScaler: TextScaler.linear(textScale),
          ),
          child: SingleChildScrollView(
            child: SizedBox(
              width: width,
              child: SyncActivityTile(activity: value),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('Android 关闭窗口过渡时同步步骤左侧仍播放，减少动态效果时静止', (tester) async {
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    for (final reduced in [false, true]) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(
            disableAnimations: true,
            reduceMotion: reduced,
          );
      await show(tester, activity());
      final paint = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(UiLoading),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!;
      var repaints = 0;
      void record() => repaints++;
      paint.addListener(record);
      await tester.pump(const Duration(milliseconds: 250));
      paint.removeListener(record);
      expect(repaints, reduced ? isZero : isPositive);
      await close(tester);
    }
  });

  testWidgets('真实阶段更新期间保持加载动画，完成后停止', (tester) async {
    await show(tester, activity());
    expect(find.text('阅读数据同步'), findsOneWidget);
    expect(find.text('我的 Mac'), findsOneWidget);
    expect(find.text('连接中'), findsOneWidget);
    expect(find.byType(UiLoading), findsOneWidget);
    final paint = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(UiLoading),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    var repaints = 0;
    void countRepaint() => repaints++;
    paint.addListener(countRepaint);
    await tester.pump(const Duration(milliseconds: 250));
    paint.removeListener(countRepaint);
    expect(repaints, isPositive);

    await show(
      tester,
      activity(phase: SyncActivityPhase.readingProgress, detail: '正在比较设备的阅读进度'),
    );
    expect(find.text('同步阅读进度'), findsOneWidget);
    expect(find.text('正在比较设备的阅读进度'), findsOneWidget);
    expect(find.byType(UiLoading), findsOneWidget);

    await show(tester, activity(phase: SyncActivityPhase.completed));
    expect(find.byType(UiLoading), findsNothing);
    expect(find.text('已完成'), findsOneWidget);
    expect(
      tester.widget<SyncStatusBadge>(find.byType(SyncStatusBadge)).tone,
      SyncStatusTone.positive,
    );
    expect(find.text('阅读进度、收藏、书签等检查完成，无需收发数据'), findsOneWidget);
    expect(find.textContaining('100%'), findsNothing);
    expect(find.textContaining('变更'), findsNothing);
    await close(tester);
  });

  testWidgets('收发总数与各实体合计分别展示，不把事件称为已修改记录', (tester) async {
    await show(
      tester,
      activity(
        phase: SyncActivityPhase.completed,
        pulledCount: 8,
        pushedCount: 5,
        entityCounts: const {
          'reading_progress': 2,
          'favorite': 3,
          'favorite_page': 1,
          'bookmark': 2,
          'tag': 1,
          'comic_tag': 1,
          'collection': 1,
          'collection_comic': 2,
        },
      ),
    );
    expect(find.text('接收 8 条 · 发送 5 条'), findsOneWidget);
    expect(
      find.text(
        '收发合计：阅读进度 2 条 · 收藏 3 条 · 书签 3 条 · 标签 1 条 · 漫画标签 1 条 · 合集 1 条 · 合集成员 2 条',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('检查完成'), findsNothing);
    expect(find.textContaining('变更'), findsNothing);
    expect(find.textContaining('%'), findsNothing);
    await close(tester);
  });

  testWidgets('合并与文件规划显示真实文件任务数量，零任务解释无需新增', (tester) async {
    await show(
      tester,
      activity(
        kind: SyncActivityKind.merge,
        phase: SyncActivityPhase.planningFiles,
        fileCount: 4,
      ),
    );
    expect(find.text('同步所选内容'), findsOneWidget);
    expect(find.textContaining('接收'), findsNothing);
    expect(find.textContaining('无需收发数据'), findsNothing);
    expect(find.text('规划漫画文件'), findsOneWidget);
    expect(find.text('已创建 4 个文件任务'), findsOneWidget);
    expect(find.byType(UiLoading), findsOneWidget);

    await show(
      tester,
      activity(
        kind: SyncActivityKind.filePlanning,
        phase: SyncActivityPhase.completed,
      ),
    );
    expect(find.text('文件规划'), findsOneWidget);
    expect(find.text('已创建 0 个文件任务'), findsNothing);
    expect(find.text('文件规划完成，无需新增传输任务'), findsOneWidget);
    expect(find.textContaining('阅读进度'), findsNothing);
    expect(find.textContaining('接收'), findsNothing);
    await close(tester);
  });

  testWidgets('失败保留设备、阶段详情和已收发数量，窄屏大字可完整换行', (tester) async {
    await show(
      tester,
      activity(
        phase: SyncActivityPhase.failed,
        deviceName: ' ',
        detail: '发送收藏和喜欢页时连接中断，已经接收的数据会保留',
        error: '无法连接对端：设备离线或不在同一网络，请重新连接后重试',
        pulledCount: 7,
      ),
      width: 240,
      textScale: 2,
    );
    expect(find.text('peer-1'), findsOneWidget);
    expect(find.text('失败'), findsOneWidget);
    expect(find.text('接收 7 条 · 发送 0 条'), findsOneWidget);
    expect(find.text('发送收藏和喜欢页时连接中断，已经接收的数据会保留'), findsOneWidget);
    expect(find.text('无法连接对端：设备离线或不在同一网络，请重新连接后重试'), findsOneWidget);
    expect(find.byType(UiLoading), findsNothing);
    expect(
      tester.widget<SyncStatusBadge>(find.byType(SyncStatusBadge)).tone,
      SyncStatusTone.failed,
    );
    expect(find.textContaining('检查完成'), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester);
  });
}
