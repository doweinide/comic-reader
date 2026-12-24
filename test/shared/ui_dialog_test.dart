import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/forui_test_app.dart';

void main() {
  for (final (platform, width) in [
    (TargetPlatform.android, 820.0),
    (TargetPlatform.iOS, 820.0),
    (TargetPlatform.macOS, 650.0),
  ]) {
    testWidgets('$platform 抽屉只调暗遮罩，键盘打开时仍可提交表单', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 600);
      addTearDown(tester.view.reset);
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          builder: withForuiTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showUiDialog<String>(
                    context: context,
                    builder: (sheetContext) => UiDialog(
                      title: const Text('设置名称'),
                      actions: [
                        UiButton(
                          onPressed: () => Navigator.pop(sheetContext, '名称'),
                          child: const Text('保存'),
                        ),
                      ],
                      child: const UiInput(autofocus: true),
                    ),
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      final route = ModalRoute.of(tester.element(find.byType(UiDialog)));
      expect(route?.barrierColor, Colors.black45);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('保存')).dy, lessThan(340));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(result, '名称');
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('宽屏局部弹窗使用透明遮罩，点击外部仅关闭弹窗', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(651, 600);
    addTearDown(tester.view.reset);
    var backgroundTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.macOS),
        builder: withForuiTheme,
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (context) => Scaffold(
              body: Row(
                children: [
                  TextButton(
                    onPressed: () => backgroundTaps++,
                    child: const Text('背景操作'),
                  ),
                  TextButton(
                    onPressed: () => showUiDialog<void>(
                      context: context,
                      builder: (_) => const UiDialog(title: Text('桌面对话框')),
                    ),
                    child: const Text('打开'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.byType(FDialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    final route = ModalRoute.of(tester.element(find.byType(UiDialog)));
    expect(route?.barrierColor, Colors.transparent);
    final localNavigator = Navigator.of(tester.element(find.text('背景操作')));
    expect(route?.navigator, same(localNavigator));

    await tester.tapAt(tester.getCenter(find.text('背景操作')));
    await tester.pumpAndSettle();
    expect(find.byType(UiDialog), findsNothing);
    expect(backgroundTaps, 0);
    expect(tester.takeException(), isNull);
  });
}
