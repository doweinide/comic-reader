import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/features/sync/presentation/widgets/pairing_code_input.dart';
import 'package:flutter_starter/features/sync/presentation/widgets/sync_devices_dialog.dart';
import 'package:flutter_starter/platform/sync_background_bridge.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/forui_test_app.dart';

class _NotificationPermission extends SyncBackgroundBridge {
  _NotificationPermission() : super(enabled: true);

  int requests = 0;

  @override
  Future<bool> requestNotificationPermission() async {
    requests++;
    return true;
  }
}

class _Devices extends DevicesController {
  _Devices(this.initialNearby, {this.initialPaired = const []});

  static const phone = Device(
    deviceId: 'new-phone',
    name: '测试手机',
    platform: DevicePlatform.android,
    address: '192.168.0.10:1234',
  );
  static const secondPhone = Device(
    deviceId: 'another-phone',
    name: '测试手机',
    platform: DevicePlatform.android,
    address: '192.168.0.11:1234',
  );

  final List<Device> initialNearby;
  final List<Device> initialPaired;
  final calls = <(String, String)>[];
  Completer<void>? pending;
  int invites = 0;

  @override
  DevicesState build() => DevicesState(
    serviceRunning: true,
    discovering: true,
    localAddress: '192.168.0.12:1234',
    nearby: {for (final device in initialNearby) device.deviceId: device},
    paired: initialPaired,
  );

  @override
  void enablePairingMode() {
    state = state.copyWith(
      invite: PairingInvite(
        code: '${654321 + invites++}',
        expiresAt: DateTime(2030),
      ),
    );
  }

  @override
  void disablePairingMode() => state = state.copyWith(clearInvite: true);

  @override
  Future<bool> pairWith(Device target, String code) async {
    calls.add((target.deviceId, code));
    await pending?.future;
    if (code != '123456') {
      state = state.copyWith(error: '验证码不匹配，请重试');
      return false;
    }
    state = state.copyWith(
      paired: [
        ...state.paired,
        target.copyWith(pairStatus: PairStatus.paired),
      ],
    );
    return true;
  }

  @override
  Future<void> unpair(String deviceId) async {
    state = state.copyWith(
      paired: state.paired
          .where((device) => device.deviceId != deviceId)
          .toList(),
    );
  }

  @override
  Future<bool> testConnection(Device device) async {
    state = state.copyWith(reachable: {device.deviceId});
    return true;
  }
}

Future<void> _mount(
  WidgetTester tester, {
  required TargetPlatform platform,
  required _Devices devices,
  required _NotificationPermission notifications,
  Size? size,
}) async {
  tester.view.physicalSize =
      size ??
      (platform == TargetPlatform.android
          ? const Size(320, 568)
          : const Size(1100, 760));
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      devicesControllerProvider.overrideWith(() => devices),
      syncBackgroundBridgeProvider.overrideWithValue(notifications),
      syncTransferActiveProvider.overrideWithValue(false),
      syncTransferWithDeviceProvider.overrideWith((ref, id) => false),
      syncServerTransferringWithDeviceProvider.overrideWith((ref, id) => false),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light().copyWith(platform: platform),
        builder: withForuiTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSyncDevicesDialog(context),
              child: const Text('设备'),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _tap(WidgetTester tester, Finder item) async {
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('604dp 宽度下，配对按钮在输入和报错时始终对齐六个验证码格', (tester) async {
    await _mount(
      tester,
      platform: TargetPlatform.macOS,
      devices: _Devices([_Devices.phone]),
      notifications: _NotificationPermission(),
      size: const Size(604, 720),
    );
    await _tap(tester, find.text('设备'));
    final submit = find.byKey(const ValueKey('sync-pair-submit'));
    final background = find.descendant(
      of: submit,
      matching: find.byWidgetPredicate(
        (widget) => widget is DecoratedBox && widget.child is FButtonData,
      ),
    );
    final slots = find.byType(FOtpItem);
    Rect expectAligned({required bool enabled}) {
      expect(tester.widget<UiButton>(submit).enabled, enabled);
      final button = tester.getRect(background);
      expect(slots, findsNWidgets(6));
      for (var i = 0; i < 6; i++) {
        final outline = tester.getRect(slots.at(i));
        expect(button.top, closeTo(outline.top, .5), reason: '第${i + 1}格上边缘');
        expect(
          button.bottom,
          closeTo(outline.bottom, .5),
          reason: '第${i + 1}格下边缘',
        );
      }
      expect(button.left - tester.getRect(slots.last).right, closeTo(12, .5));
      return button;
    }

    expectAligned(enabled: false);
    await tester.enterText(
      find.descendant(
        of: find.byType(PairingCodeInput),
        matching: find.byType(TextField),
      ),
      '654321',
    );
    await tester.pumpAndSettle();
    expectAligned(enabled: true);
    await _tap(tester, submit);
    final button = expectAligned(enabled: true);
    final error = tester.getRect(find.text('验证码不匹配，请重试'));
    expect(error.top - button.bottom, greaterThanOrEqualTo(8));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (platform, size, scale) in [
    (TargetPlatform.macOS, const Size(595, 606), 1.0),
    (TargetPlatform.android, const Size(320, 568), 1.8),
  ]) {
    testWidgets('${size.width}dp、$scale倍文字下查找设备时配对表单留有间距', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _mount(
        tester,
        platform: platform,
        size: size,
        devices: _Devices(
          [],
          initialPaired: [
            _Devices.phone.copyWith(pairStatus: PairStatus.paired),
          ],
        ),
        notifications: _NotificationPermission(),
      );
      await _tap(tester, find.text('设备'));
      final label = tester.getRect(find.text('输入对方配对码'));
      final discovery = tester.getRect(find.textContaining('正在查找'));
      final slots = find.byType(FOtpItem);
      expect(slots, findsNWidgets(6));
      final first = tester.getRect(slots.first);
      final last = tester.getRect(slots.last);
      final submit = find.byKey(const ValueKey('sync-pair-submit'));
      final button = tester.getRect(submit);
      expect(label.top - discovery.bottom, greaterThanOrEqualTo(12));
      expect(first.top - label.bottom, greaterThanOrEqualTo(8));
      expect(last.top, closeTo(first.top, .01));
      expect(first.left, greaterThanOrEqualTo(0));
      expect(last.right, lessThanOrEqualTo(size.width));
      expect(button.left, greaterThanOrEqualTo(0));
      expect(button.right, lessThanOrEqualTo(size.width));
      if (size.width == 595) {
        expect(button.left - last.right, greaterThanOrEqualTo(8));
        expect(button.center.dy, inInclusiveRange(first.top, first.bottom));
      } else {
        expect(button.top - first.bottom, greaterThanOrEqualTo(8));
      }
      expect(tester.widget<UiButton>(submit).enabled, isFalse);

      final paired = find.text(_Devices.phone.name);
      await tester.ensureVisible(paired);
      await tester.pumpAndSettle();
      expect(paired.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('$platform 打开设备管理就能查看和输入配对码', (tester) async {
      final devices = _Devices([_Devices.phone]);
      final notifications = _NotificationPermission();
      await _mount(
        tester,
        platform: platform,
        devices: devices,
        notifications: notifications,
      );

      await _tap(tester, find.text('设备'));
      final dialog = find.byKey(const ValueKey('sync-devices-dialog'));
      final input = find.descendant(
        of: find.byType(PairingCodeInput),
        matching: find.byType(TextField),
      );
      final submit = find.byKey(const ValueKey('sync-pair-submit'));
      expect(find.byType(UiDialog), findsOneWidget);
      expect(find.text('654321').hitTestable(), findsOneWidget);
      expect(find.byType(PairingCodeInput).hitTestable(), findsOneWidget);
      final devicePicker = tester.getRect(find.byType(UiSelect<String>));
      final codeInput = tester.getRect(find.byType(PairingCodeInput));
      expect(codeInput.left, devicePicker.left);
      expect(codeInput.top - devicePicker.bottom, greaterThanOrEqualTo(24));
      final left = tester.getTopLeft(find.text('本机配对码'));
      final right = tester.getTopLeft(find.text('配对新设备'));
      if (platform == TargetPlatform.android) {
        expect(right.dy, greaterThan(left.dy));
      } else {
        expect(right.dx, greaterThan(left.dx));
      }
      expect(notifications.requests, 0);
      expect(tester.widget<UiButton>(submit).enabled, isFalse);

      await tester.enterText(input, '654321');
      await _tap(tester, submit);
      expect(find.byType(UiDialog), findsOneWidget);
      expect(find.text('验证码不匹配，请重试'), findsOneWidget);
      expect(tester.widget<TextField>(input).controller!.text, '654321');

      devices.pending = Completer<void>();
      await tester.enterText(input, '123456');
      await tester.pump();
      expect(find.text('验证码不匹配，请重试'), findsNothing);
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pump();
      expect(find.text('正在配对'), findsOneWidget);
      tester.widget<TextField>(input).onSubmitted?.call('123456');
      await tester.pump();
      expect(devices.calls, [('new-phone', '654321'), ('new-phone', '123456')]);
      devices.pending!.complete();
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(tester.element(dialog));
      expect(
        container.read(devicesControllerProvider).paired.single.deviceId,
        'new-phone',
      );
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(notifications.requests, 2);
      expect(find.byType(UiDialog), findsOneWidget);
      await _tap(tester, findForuiTooltip(tester, '测试连接'));
      expect(
        container.read(devicesControllerProvider).isOnline('new-phone'),
        isTrue,
      );

      await _tap(tester, findForuiTooltip(tester, '解除配对'));
      await _tap(tester, find.text('解除配对'));
      expect(container.read(devicesControllerProvider).paired, isEmpty);
      await _tap(tester, find.text('刷新'));
      expect(find.text('654322'), findsOneWidget);
      await _tap(tester, find.byTooltip('Close'));
      expect(container.read(devicesControllerProvider).invite, isNull);
      expect(dialog, findsNothing);
      expect(find.text('设备'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('多个同名设备时需先选择对端再配对', (tester) async {
    final devices = _Devices([_Devices.phone, _Devices.secondPhone]);
    await _mount(
      tester,
      platform: TargetPlatform.macOS,
      devices: devices,
      notifications: _NotificationPermission(),
    );
    await _tap(tester, find.text('设备'));
    final input = find.descendant(
      of: find.byType(PairingCodeInput),
      matching: find.byType(TextField),
    );
    final submit = find.byKey(const ValueKey('sync-pair-submit'));
    await tester.enterText(input, '123456');
    await tester.pump();
    expect(tester.widget<UiButton>(submit).enabled, isFalse);

    expect(find.text('选择附近设备'), findsOneWidget);
    await _tap(tester, find.byType(UiSelect<String>));
    await _tap(tester, find.text('测试手机 · 192.168.0.11:1234'));
    expect(tester.widget<UiButton>(submit).enabled, isTrue);
    await _tap(tester, submit);
    expect(devices.calls, [('another-phone', '123456')]);
    expect(find.byType(UiDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, find.byTooltip('Close'));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
