import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/sync/presentation/widgets/sync_device_swipe_action.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  Future<void> showRow(
    WidgetTester tester, {
    required Future<void> Function() onDelete,
  }) => tester.pumpWidget(
    MaterialApp(
      builder: withForuiTheme,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 340,
            child: SyncDeviceSwipeAction(
              deviceName: '我的 Mac',
              onDelete: onDelete,
              title: const Text('我的 Mac'),
              subtitle: const Text('上次同步 11-06 23:00'),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> reveal(WidgetTester tester) async {
    await tester.drag(find.text('我的 Mac'), const Offset(-160, 0));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('设备行悬停背景完整覆盖更多按钮并保留圆角', (tester) async {
    await showRow(tester, onDelete: () async {});
    await tester.pumpAndSettle();
    final swipe = find.byType(SyncDeviceSwipeAction);
    final hover = find.byType(AppContentRow);
    final more = find.byKey(const ValueKey('sync-device-more'));
    final background = find
        .descendant(of: hover, matching: find.byType(AnimatedContainer))
        .first;
    BoxDecoration decoration() =>
        tester.widget<AnimatedContainer>(background).decoration!
            as BoxDecoration;

    expect(tester.getRect(hover), tester.getRect(swipe));
    final idle = decoration();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(hover));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(more));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(decoration().color, isNot(idle.color));
    expect(
      decoration().borderRadius,
      tester.widget<AppContentRow>(hover).borderRadius,
    );
    expect(more.hitTestable(), findsOneWidget);

    await mouse.removePointer();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(decoration(), idle);
    await close(tester);
  });

  testWidgets('键盘可聚焦更多操作，隐藏的删除按钮不会抢先触发', (tester) async {
    var deletes = 0;
    await showRow(tester, onDelete: () async => deletes++);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('sync-device-delete')).hitTestable(),
      findsOneWidget,
    );
    expect(find.text('删除设备'), findsNothing);
    expect(deletes, 0);
    await close(tester);
  });

  testWidgets('左滑仅露出删除按钮，取消确认不解除设备', (tester) async {
    var deletes = 0;
    await showRow(tester, onDelete: () async => deletes++);
    await tester.pumpAndSettle();
    final original = tester.getTopLeft(find.text('我的 Mac'));

    await reveal(tester);
    expect(deletes, 0);
    expect(tester.getTopLeft(find.text('我的 Mac')).dx, lessThan(original.dx));
    expect(
      find.byKey(const ValueKey('sync-device-delete')).hitTestable(),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('sync-device-delete')));
    await tester.pumpAndSettle();
    expect(find.text('移除「我的 Mac」并解除配对？本机漫画和阅读数据会保留。'), findsOneWidget);
    expect(deletes, 0);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(deletes, 0);
    expect(find.text('我的 Mac'), findsOneWidget);
    await close(tester);
  });

  testWidgets('更多按钮可展开删除，确认后只调用一次并等待实际结果', (tester) async {
    var deletes = 0;
    final finishing = Completer<void>();
    await showRow(
      tester,
      onDelete: () {
        deletes++;
        return finishing.future;
      },
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sync-device-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sync-device-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(deletes, 1);
    expect(find.text('我的 Mac'), findsOneWidget);
    // A second press while token revocation/storage is still pending is ignored.
    await tester.tap(
      find.byKey(const ValueKey('sync-device-delete')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(deletes, 1);
    finishing.complete();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('sync-device-delete')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('删除失败保留设备并提示，可再次确认重试', (tester) async {
    var attempts = 0;
    await showRow(
      tester,
      onDelete: () async {
        attempts++;
        if (attempts == 1) throw StateError('cannot persist token revocation');
      },
    );
    await tester.pumpAndSettle();
    await reveal(tester);
    await tester.tap(find.byKey(const ValueKey('sync-device-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.text('我的 Mac'), findsOneWidget);
    expect(find.text('删除设备失败，请重试'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sync-device-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('右滑收回按钮，纵向拖动不露出删除', (tester) async {
    var deletes = 0;
    await showRow(tester, onDelete: () async => deletes++);
    await tester.pumpAndSettle();
    await tester.drag(find.text('我的 Mac'), const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('sync-device-delete')).hitTestable(),
      findsNothing,
    );
    await reveal(tester);
    await tester.dragFrom(
      tester.getCenter(find.byType(SyncDeviceSwipeAction)),
      const Offset(150, 0),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('sync-device-delete')).hitTestable(),
      findsNothing,
    );
    expect(deletes, 0);
    await close(tester);
  });
}
