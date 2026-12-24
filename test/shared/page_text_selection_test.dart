import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_starter/app/shells/shell_canvas.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('普通文字右键仍显示文字选择菜单', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ShellPageSurface(
          child: Scaffold(body: Center(child: Text('Comic Title'))),
        ),
      ),
    );
    await tester.tapAt(
      tester.getCenter(find.text('Comic Title')) - const Offset(40, 0),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets(
    '可选文字保留箭头，按钮和输入框保留各自的光标',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.macOS),
          home: ShellPageSurface(
            child: Scaffold(
              body: Column(
                children: [
                  const Text('Comic Title'),
                  TextButton(
                    style: TextButton.styleFrom(
                      enabledMouseCursor: SystemMouseCursors.click,
                    ),
                    onPressed: () {},
                    child: const Text('打开详情'),
                  ),
                  const SizedBox(
                    width: 200,
                    child: TextField(
                      decoration: InputDecoration(hintText: '搜索漫画'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      const mouseDevice = 1;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 200));
      addTearDown(mouse.removePointer);

      for (final (label, cursor) in [
        ('Comic Title', SystemMouseCursors.basic),
        ('打开详情', SystemMouseCursors.click),
        ('搜索漫画', SystemMouseCursors.text),
      ]) {
        await mouse.moveTo(tester.getCenter(find.text(label)));
        await tester.pump();
        expect(
          tester.binding.mouseTracker.debugDeviceActiveCursor(mouseDevice),
          cursor,
        );
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('页面文字可圈选复制 ($platform)', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        },
      );
      const name = 'Comic Title';
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: const ShellPageSurface(
            child: Scaffold(body: Center(child: Text(name))),
          ),
        ),
      );
      final title = find.text(name);
      final rect = tester.getRect(title);
      if (platform == TargetPlatform.android) {
        await tester.longPressAt(Offset(rect.left + 3, rect.center.dy));
      } else {
        final mouse = await tester.startGesture(
          rect.centerLeft + const Offset(1, 0),
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveTo(rect.center);
        await mouse.moveTo(rect.centerRight);
        await mouse.up();
      }
      await tester.pump();
      final region = tester.state<SelectableRegionState>(
        find.byType(SelectableRegion),
      );
      region.contextMenuButtonItems
          .singleWhere((item) => item.type == ContextMenuButtonType.copy)
          .onPressed!();
      await tester.pump();
      expect(copied, platform == TargetPlatform.android ? 'Comic' : name);
    }, variant: TargetPlatformVariant.only(platform));
  }
}
