import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/forui_test_app.dart';

void main() {
  Future<void> openMenu(
    WidgetTester tester, {
    required FPlatformVariant platform,
    Alignment alignment = Alignment.topLeft,
    bool usingKeyboard = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: FAdaptiveScope(
            platform: platform,
            child: Align(
              alignment: alignment,
              child: Builder(
                builder: (context) => UiMenu(
                  childAnchor: Alignment.bottomRight,
                  menuAnchor: Alignment.topRight,
                  items: [
                    UiMenuItem(child: const Text('置顶'), onPressed: () {}),
                    UiMenuItem(
                      dividerBefore: true,
                      leading: const Icon(AppIcons.folder),
                      child: const Text('分区'),
                      children: [
                        UiMenuItem(
                          leading: const Icon(AppIcons.folderPlus),
                          child: const Text('新建分区'),
                          onPressed: () => showUiDialog<void>(
                            context: context,
                            builder: (context) => UiDialog(
                              title: const Text('输入分区名称'),
                              actions: [
                                UiButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('完成'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    UiMenuItem(
                      child: const Text('显示'),
                      children: [
                        UiMenuItem(child: const Text('网格'), onPressed: () {}),
                      ],
                    ),
                    UiMenuItem(
                      child: const Text('移动'),
                      enabled: false,
                      children: [
                        UiMenuItem(child: const Text('目标目录'), onPressed: () {}),
                      ],
                    ),
                  ],
                  builder: (_, controller) => UiButton(
                    onPressed: controller.toggle,
                    child: const Text('更多'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (usingKeyboard) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    } else {
      await tester.tap(find.text('更多'));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('桌面二级菜单跟随悬停项，靠近窗口右边时向左展开', (tester) async {
    await openMenu(
      tester,
      platform: FPlatformVariant.macOS,
      alignment: Alignment.topRight,
    );
    expect(find.byIcon(AppIcons.folderFill), findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    Future<void> hover(String label) async {
      await mouse.moveTo(tester.getCenter(find.text(label)));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    }

    await hover('分区');
    expect(find.byIcon(AppIcons.folderPlusFill), findsOneWidget);
    final parent = tester.getRect(find.text('分区'));
    final item = tester.getRect(find.text('新建分区'));
    expect(item.left, greaterThanOrEqualTo(0));
    expect(item.right, lessThan(parent.left));
    await hover('新建分区');
    expect(find.text('新建分区'), findsOneWidget);
    await hover('显示');
    expect(find.text('新建分区'), findsNothing);
    expect(find.text('网格'), findsOneWidget);
    await hover('置顶');
    expect(find.text('网格'), findsNothing);
    await hover('移动');
    expect(find.text('目标目录'), findsNothing);
    expect(find.text('分区'), findsOneWidget);
    await mouse.removePointer();
  });

  testWidgets(
    '桌面按钮菜单只在窗口大小变化时收起，连续切页不再布局旧菜单',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1120, 780);
      addTearDown(tester.view.reset);
      await openMenu(
        tester,
        platform: FPlatformVariant.macOS,
        alignment: Alignment.topRight,
        usingKeyboard: true,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 120);
      await tester.pumpAndSettle();
      expect(find.text('分区'), findsOneWidget);

      tester.view.physicalSize = const Size(730, 780);
      await tester.pump();
      expect(find.text('分区'), findsNothing);
      expect(Focus.of(tester.element(find.text('更多'))).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('分区'), findsOneWidget);

      // Resize while the closing animation is in flight, then replace the page
      // before any more event-loop time has elapsed.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 8));
      tester.view.physicalSize = const Size(640, 780);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('触屏可点开子菜单，执行操作后收起两层并保留新对话框', (tester) async {
    await openMenu(tester, platform: FPlatformVariant.android);
    await tester.tap(find.text('分区'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建分区'));
    await tester.pumpAndSettle();
    expect(find.text('新建分区'), findsNothing);
    expect(find.text('分区'), findsNothing);
    expect(find.text('输入分区名称'), findsOneWidget);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('输入分区名称'), findsNothing);
    expect(find.text('分区'), findsNothing);
  });

  testWidgets('键盘可进入二级菜单，Escape 逐层收起', (tester) async {
    await openMenu(
      tester,
      platform: FPlatformVariant.macOS,
      usingKeyboard: true,
    );
    for (final label in ['置顶', '分区']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(Focus.of(tester.element(find.text(label))).hasFocus, isTrue);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('新建分区'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('新建分区'), findsNothing);
    expect(find.text('分区'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('分区'), findsNothing);
  });
}
