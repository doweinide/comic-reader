import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/features/sync/presentation/widgets/pairing_code_input.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';

void _expectSlotGeometry(WidgetTester tester) {
  final field = find.byType(PairingCodeInput);
  final input = tester.getRect(find.byType(TextField));
  final bounds = tester.getRect(field);
  final slots = find.byType(FOtpItem);
  expect(slots, findsNWidgets(6));
  expect(bounds.height, PairingCodeInput.slotHeight(tester.element(field)));
  var previous = input.left;
  for (var i = 0; i < 6; i++) {
    final slot = tester.getRect(slots.at(i));
    expect(slot.top, closeTo(bounds.top, .01));
    expect(slot.bottom, closeTo(bounds.bottom, .01));
    expect(slot.top, closeTo(input.top, .01));
    expect(slot.bottom, closeTo(input.bottom, .01));
    expect(slot.left - previous, closeTo(i == 0 ? 0 : 6, .01));
    previous = slot.right;
  }
  expect(previous, lessThanOrEqualTo(input.right + .01));
}

void main() {
  testWidgets('验证码支持整段粘贴、数字过滤和连续删除', (tester) async {
    var clipboard = '';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => switch (call.method) {
        'Clipboard.setData' =>
          clipboard = (call.arguments as Map)['text'] as String,
        'Clipboard.getData' => <String, dynamic>{'text': clipboard},
        'Clipboard.hasStrings' => <String, dynamic>{
          'value': clipboard.isNotEmpty,
        },
        _ => null,
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final controller = PairingCodeInput.createController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: SizedBox(
            width: 280,
            child: PairingCodeInput(controller: controller),
          ),
        ),
      ),
    );
    await tester.pump();
    _expectSlotGeometry(tester);

    final input = find.byType(TextField);
    await tester.enterText(input, '12 3-45x67');
    await tester.pump();
    expect(controller.text, '123456');
    expect(find.text('1'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);

    await tester.enterText(input, '12345');
    await tester.pump();
    expect(controller.text, '12345');
    expect(find.text('6'), findsNothing);

    await Clipboard.setData(const ClipboardData(text: '987654'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.text, '987654');
    for (var i = 0; i < 6; i++) {
      final slot = tester.getRect(find.byType(FOtpItem).at(i));
      await tester.tapAt(slot.center);
      await tester.pump();
      expect(
        controller.selection,
        TextSelection(baseOffset: i, extentOffset: i + 1),
      );
    }
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('窄屏深色大字的验证码在聚焦与错误状态均对齐实际点击边界', (tester) async {
    final controller = PairingCodeInput.createController(
      value: const TextEditingValue(text: '123456'),
    );
    addTearDown(controller.dispose);
    final failed = ValueNotifier(false);
    addTearDown(failed.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => withForuiTheme(
          context,
          MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
        ),
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: ValueListenableBuilder<bool>(
              valueListenable: failed,
              builder: (context, hasError, _) => PairingCodeInput(
                controller: controller,
                autofocus: false,
                hasError: hasError,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(PairingCodeInput)).width, 240);
    _expectSlotGeometry(tester);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    _expectSlotGeometry(tester);
    failed.value = true;
    await tester.pumpAndSettle();
    _expectSlotGeometry(tester);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
