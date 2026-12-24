import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/widgets/app_performance_overlay.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/settings/presentation/providers/performance_settings_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ProviderContainer container;
  final panel = find.byKey(const ValueKey('frame-rate-overlay'));
  final dragTarget = find.byKey(
    const ValueKey('frame-rate-overlay-drag-target'),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
      ],
    );
  });
  tearDown(() => container.dispose());

  Future<void> mount(WidgetTester tester, {Widget? home}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => AppPerformanceOverlay(child: child!),
          home: home ?? const Scaffold(body: Text('阅读内容')),
        ),
      ),
    );
  }

  Future<void> toggle(WidgetTester tester, bool enabled) async {
    await tester.runAsync(
      () => container
          .read(frameRateOverlayEnabledProvider.notifier)
          .setEnabled(enabled),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('默认不采样，开关不重挂内容，浮层外可点击且浮层内不误触', (tester) async {
    final stateKey = GlobalKey<_ContentState>();
    await mount(tester, home: _Content(key: stateKey));
    final state = stateKey.currentState;
    expect(panel, findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await toggle(tester, true);
    expect(panel, findsOneWidget);
    expect(stateKey.currentState, same(state));
    await tester.tapAt(tester.getCenter(panel));
    await tester.pump();
    expect(state!.taps, 0);
    await tester.tapAt(const Offset(20, 300));
    await tester.pump();
    expect(state.taps, 1);
    for (var i = 0; i < 31; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
    expect(find.text('调度 FPS 60 / 60 Hz'), findsOneWidget);
    expect(state.builds, 2); // Only the tap rebuilds content, not FPS samples.
    await toggle(tester, false);
    expect(panel, findsNothing);
    expect(stateKey.currentState, same(state));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('${kind.name} 可拖动帧率浮层，限制安全区且不触发底层手势或重建', (tester) async {
      tester.view.physicalSize = const Size(640, 480);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(
        left: 20,
        top: 30,
        right: 40,
        bottom: 24,
      );
      addTearDown(tester.view.reset);
      final stateKey = GlobalKey<_ContentState>();
      await mount(tester, home: _Content(key: stateKey));
      await toggle(tester, true);
      final state = stateKey.currentState!;
      final builds = state.builds;
      final initial = tester.getRect(dragTarget);

      await tester.drag(dragTarget, const Offset(-180, 120), kind: kind);
      await tester.pump();
      final moved = tester.getRect(dragTarget);
      expect(moved.left, lessThan(initial.left - 140));
      expect(moved.top, greaterThan(initial.top + 80));

      for (final offset in [
        const Offset(-2000, -2000),
        const Offset(2000, 2000),
      ]) {
        await tester.drag(dragTarget, offset, kind: kind);
        await tester.pump();
        final bounds = tester.getRect(dragTarget);
        expect(bounds.left, greaterThanOrEqualTo(20));
        expect(bounds.top, greaterThanOrEqualTo(30));
        expect(bounds.right, lessThanOrEqualTo(600));
        expect(bounds.bottom, lessThanOrEqualTo(456));
      }
      expect(stateKey.currentState, same(state));
      expect(state.builds, builds);
      expect(state.taps, 0);
      expect(state.pans, 0);
      await tester.tapAt(const Offset(40, 60));
      await tester.pump();
      expect(state.taps, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
    });
  }

  testWidgets('浮层拖到底部后缩窗和旋转仍完整可见，大字缩小后仍可拖动', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(
      left: 12,
      top: 24,
      right: 20,
      bottom: 16,
    );
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(tester);
    await toggle(tester, true);
    expect(tester.getRect(dragTarget).top, greaterThan(100));
    await tester.drag(dragTarget, const Offset(0, 1500));
    await tester.pump();
    expect(tester.getRect(dragTarget).bottom, greaterThan(800));

    for (final size in [const Size(320, 200), const Size(640, 320)]) {
      tester.view.physicalSize = size;
      await tester.pump();
      final bounds = tester.getRect(dragTarget);
      expect(bounds.left, greaterThanOrEqualTo(12));
      expect(bounds.top, greaterThanOrEqualTo(24));
      expect(bounds.right, lessThanOrEqualTo(size.width - 20));
      expect(bounds.bottom, lessThanOrEqualTo(size.height - 16));
      final before = bounds.topLeft;
      await tester.drag(dragTarget, const Offset(-80, -60));
      await tester.pump();
      expect(tester.getRect(dragTarget).left, lessThan(before.dx));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('同一刷新率内连续缩放只调整浮层位置，不重新构建诊断面板', (tester) async {
    tester.view.physicalSize = const Size(1100, 780);
    tester.view.devicePixelRatio = 1;
    tester.view.display.refreshRate = 60;
    addTearDown(tester.view.reset);
    await mount(tester);
    await toggle(tester, true);
    final originalPanel = tester.widget(panel);
    final originalBounds = tester.getRect(panel);

    for (final size in [
      const Size(1100, 770),
      const Size(1090, 770),
      const Size(1080, 760),
      const Size(640, 700),
    ]) {
      tester.view.physicalSize = size;
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.widget(panel), same(originalPanel));
      expect(tester.getRect(panel).right, closeTo(size.width - 8, 0.01));
    }
    expect(tester.getRect(panel).top, lessThan(originalBounds.top));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('路由和弹窗中可见，横屏和大字避开安全区', (tester) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, right: 36);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(tester);
    await toggle(tester, true);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Text('第二页')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    showDialog<void>(
      context: navigator.context,
      builder: (_) => const AlertDialog(content: Text('弹窗')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(panel, findsOneWidget);
    expect(find.text('弹窗'), findsOneWidget);
    final bounds = tester.getRect(panel);
    expect(bounds.top, greaterThanOrEqualTo(24));
    expect(bounds.right, lessThanOrEqualTo(604));
    expect(bounds.bottom, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('动态刷新率重新采样，高刷慢帧与引擎峰值真实显示', (tester) async {
    tester.view.display.refreshRate = 60;
    addTearDown(tester.view.display.resetRefreshRate);
    await mount(tester);
    await toggle(tester, true);
    tester.view.display.refreshRate = 120;
    await tester.pump();
    final now = tester.binding.currentSystemFrameTimeStamp.inMicroseconds;
    tester.platformDispatcher.onReportTimings!([
      FrameTiming(
        vsyncStart: now,
        buildStart: now,
        buildFinish: now + 5000,
        rasterStart: now + 5000,
        rasterFinish: now + 17000,
        rasterFinishWallTime: now + 17000,
      ),
    ]);
    for (var i = 0; i < 61; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(find.text('调度 FPS 120 / 120 Hz'), findsOneWidget);
    expect(find.text('最低 120 · 慢帧 1'), findsOneWidget);
    expect(find.text('UI 5.0 / 光栅 12.0 ms'), findsOneWidget);
    expect(find.text('最长间隔 8.3 ms'), findsOneWidget);
    expect(find.text('帧延迟 17.0 ms · 超时 1'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('调度 FPS 120 / 120 Hz')).style!.color,
      const Color(0xffff7a82),
    );
    await toggle(tester, false);
    await toggle(tester, true);
    expect(find.text('最低 — · 慢帧 0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('后台停止采样，恢复后排除后台时间与迟到引擎批次', (tester) async {
    await mount(tester);
    await toggle(tester, true);
    await tester.pump(const Duration(milliseconds: 500));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 5));
    expect(tester.binding.transientCallbackCount, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    final now = tester.binding.currentSystemFrameTimeStamp.inMicroseconds;
    tester.platformDispatcher.onReportTimings!([
      FrameTiming(
        vsyncStart: now - 1000000,
        buildStart: now - 1000000,
        buildFinish: now - 900000,
        rasterStart: now - 900000,
        rasterFinish: now - 800000,
        rasterFinishWallTime: now - 800000,
      ),
    ]);
    for (var i = 0; i < 31; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
    expect(find.text('调度 FPS 60 / 60 Hz'), findsOneWidget);
    expect(find.text('最低 60 · 慢帧 0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('调度满帧但流水线延迟超预算时不显示绿色正常状态', (tester) async {
    await mount(tester);
    await toggle(tester, true);
    final now = tester.binding.currentSystemFrameTimeStamp.inMicroseconds;
    tester.platformDispatcher.onReportTimings!([
      FrameTiming(
        vsyncStart: now,
        buildStart: now + 25000,
        buildFinish: now + 27000,
        rasterStart: now + 27000,
        rasterFinish: now + 30000,
        rasterFinishWallTime: now + 30000,
      ),
    ]);
    for (var i = 0; i < 31; i++) {
      await tester.pump(const Duration(microseconds: 16667));
    }
    expect(find.text('最低 60 · 慢帧 0'), findsOneWidget);
    expect(find.text('帧延迟 30.0 ms · 超时 1'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('调度 FPS 60 / 60 Hz')).style!.color,
      const Color(0xffffd17a),
    );
    await tester.pumpWidget(const SizedBox());
  });
}

class _Content extends StatefulWidget {
  const _Content({super.key});

  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> {
  int taps = 0;
  int pans = 0;
  int builds = 0;

  @override
  Widget build(BuildContext context) {
    builds++;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => taps++),
      onPanUpdate: (_) => pans++,
      child: Center(child: Text('点击 $taps')),
    );
  }
}
