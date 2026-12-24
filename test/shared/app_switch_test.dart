import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../helpers/forui_test_app.dart';

void main() {
  testWidgets('紧凑开关中心和触控边缘均只切换一次，键盘仍可操作', (tester) async {
    var value = false;
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, update) => UiSwitch(
                value: value,
                onChange: (next) => update(() {
                  value = next;
                  calls++;
                }),
              ),
            ),
          ),
        ),
      ),
    );
    final target = find.byType(UiSwitch);
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(value, isTrue);
    expect(calls, 1);
    await tester.tapAt(tester.getTopLeft(target) + const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(value, isFalse);
    expect(calls, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(value, isTrue);
    expect(calls, 3);
    expect(tester.takeException(), isNull);
  });
}
