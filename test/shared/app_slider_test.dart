import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';
import 'package:forui/forui.dart';
import '../helpers/forui_test_app.dart';

void main() {
  for (final height in [36.0, 40.0, 44.0]) {
    testWidgets('滑块在 $height 行高中完整居中', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: withForuiTheme,
          home: Center(
            child: SizedBox(
              width: 280,
              height: height,
              child: AppSlider(value: 0.5, onChanged: (_) {}),
            ),
          ),
        ),
      );
      final slider = find.byType(AppSlider);
      final track = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.slider == true,
      );
      expect(tester.getSize(track).height, greaterThanOrEqualTo(16));
      expect(
        tester.getCenter(track).dy,
        closeTo(tester.getCenter(slider).dy, 0.01),
      );
    });
  }

  testWidgets('44 高度内的滑块完整显示，首尾都能操作', (tester) async {
    double value = 0;
    var commits = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Center(
          child: SizedBox(
            width: 280,
            height: 44,
            child: StatefulBuilder(
              builder: (context, setState) => AppSlider(
                value: value,
                max: 100,
                divisions: 100,
                onChanged: (v) => setState(() => value = v),
                onChangeEnd: (_) => commits++,
              ),
            ),
          ),
        ),
      ),
    );
    final track = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.slider == true,
    );
    expect(tester.getSize(track).height, greaterThanOrEqualTo(16));
    final rect = tester.getRect(track);
    await tester.tapAt(Offset(rect.right - 2, rect.center.dy));
    await tester.pump();
    expect(value, 100);
    await tester.tapAt(Offset(rect.left + 2, rect.center.dy));
    await tester.pump();
    expect(value, 0);
    expect(commits, 2);
    expect(tester.takeException(), isNull);
  });

  for (final showTooltip in [true, false]) {
    testWidgets('鼠标拖动${showTooltip ? '默认显示' : '关闭'}百分比提示且只在松手提交', (
      tester,
    ) async {
      double value = 15;
      final starts = <double>[];
      final changes = <double>[];
      final commits = <double>[];
      await tester.pumpWidget(
        MaterialApp(
          builder: withForuiTheme,
          home: Center(
            child: SizedBox(
              width: 280,
              height: 44,
              child: StatefulBuilder(
                builder: (context, setState) => AppSlider(
                  value: value,
                  min: 1,
                  max: 29,
                  divisions: 28,
                  label: '第 ${value.round()} 页',
                  showTooltip: showTooltip,
                  onChangeStart: starts.add,
                  onChanged: (next) => setState(() {
                    value = next;
                    changes.add(next);
                  }),
                  onChangeEnd: commits.add,
                ),
              ),
            ),
          ),
        ),
      );
      expect(const AppSlider(value: 0.5, onChanged: null).showTooltip, isTrue);
      final track = find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.slider == true,
      );
      final percentage = find.textContaining(RegExp(r'^\d+%$'));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(track));
      await tester.pumpAndSettle();
      expect(percentage, showTooltip ? findsOneWidget : findsNothing);
      expect(
        find.descendant(
          of: find.byType(AppSlider),
          matching: find.byType(FTooltip),
        ),
        showTooltip ? findsOneWidget : findsNothing,
      );

      await mouse.down(tester.getCenter(track));
      await mouse.moveBy(const Offset(32, 0));
      await tester.pump();
      await mouse.moveBy(const Offset(32, 0));
      await tester.pumpAndSettle();
      expect(value, greaterThan(15));
      expect(starts, hasLength(1));
      expect(changes, isNotEmpty);
      expect(commits, isEmpty);
      expect(percentage, showTooltip ? findsOneWidget : findsNothing);
      expect(
        tester.widget<Semantics>(track).properties.value,
        '第 ${value.round()} 页',
      );

      await mouse.up();
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(commits, [value]);
      expect(percentage, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
