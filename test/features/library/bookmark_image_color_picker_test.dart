import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_starter/features/library/presentation/widgets/bookmark_image_color_picker.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  for (final width in [360.0, 1024.0]) {
    testWidgets('图片选色即时生效，弹层可连续调整，支持独立清除 (宽 $width)', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      BookmarkImageColorFilter? result;
      await tester.pumpWidget(
        MaterialApp(
          builder: withForuiTheme,
          theme: ThemeData(
            platform: width < 650
                ? TargetPlatform.android
                : TargetPlatform.macOS,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 200,
                child: StatefulBuilder(
                  builder: (context, setState) => BookmarkImageColorPicker(
                    value: result,
                    onChanged: (filter) => setState(() => result = filter),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final trigger = find.byKey(const ValueKey('bookmark-image-color-filter'));
      final hueRing = find.descendant(
        of: trigger,
        matching: find.byType(ShaderMask),
      );
      Finder buttonLabel(String text) =>
          find.descendant(of: trigger, matching: find.text(text));
      Future<void> open() async {
        await tester.tap(trigger);
        await tester.pumpAndSettle();
      }

      const clearKey = ValueKey('bookmark-image-color-clear');
      final clear = find.byKey(clearKey);
      final clearGlyph = find.descendant(
        of: clear,
        matching: find.byIcon(AppIcons.circleClose),
      );
      expect(buttonLabel('颜色'), findsOneWidget);
      expect(hueRing, findsOneWidget);
      expect(tester.getSize(hueRing), const Size.square(16));
      expect(clear, findsNothing);
      final initialChipCenter = tester.getCenter(trigger);
      await open();
      expect(result, isNull);
      final hue = find.bySemanticsLabel('色相');
      final plane = find.bySemanticsLabel('饱和度与明度');
      await tester.tapAt(tester.getCenter(hue));
      await tester.pumpAndSettle();
      expect(result?.rgb, 0x63dbdb);
      await tester.dragFrom(
        tester.getCenter(plane),
        Offset(
          tester.getSize(plane).width * .45,
          -tester.getSize(plane).height * .4,
        ),
      );
      await tester.pumpAndSettle();
      final sampledHex = tester
          .widget<EditableText>(find.byType(EditableText))
          .controller
          .text;
      final sampledRgb = int.parse(sampledHex.substring(1), radix: 16);
      expect(result?.rgb, sampledRgb);
      // Midway along the hue strip is cyan. A drag to the upper right makes
      // green and blue brighter and more saturated.
      expect((sampledRgb >> 16) & 255, lessThan(50));
      expect((sampledRgb >> 8) & 255, greaterThan(190));
      expect(sampledRgb & 255, greaterThan(190));
      await tester.tap(find.byTooltip('红色'));
      await tester.pumpAndSettle();
      final input = find.byType(EditableText);
      expect(tester.widget<EditableText>(input).controller.text, '#E14848');
      expect(result?.rgb, 0xe14848);
      expect(buttonLabel('颜色'), findsOneWidget);
      expect(hueRing, findsNothing);
      expect(find.byTooltip('图片颜色 #E14848'), findsOneWidget);
      final triggerRect = tester.getRect(trigger);
      final clearRect = tester.getRect(clear);
      final clearGlyphCenter = tester.getCenter(clearGlyph);
      expect(triggerRect.center.dy, initialChipCenter.dy);
      expect(clearRect.width, width < 650 ? 44 : 24);
      expect(
        clearRect.left,
        greaterThan(tester.getRect(buttonLabel('颜色')).right),
      );
      expect(clearGlyphCenter.dx, closeTo(triggerRect.right, 8));
      expect(clearGlyphCenter.dy, closeTo(triggerRect.top, 8));
      expect(clearRect.contains(clearGlyphCenter), isTrue);
      await tester.enterText(input, 'oops');
      await tester.pumpAndSettle();
      expect(find.text('请输入 6 位十六进制色值'), findsOneWidget);
      expect(result?.rgb, 0xe14848);
      await tester.enterText(input, '01a2F3');
      await tester.pumpAndSettle();
      expect(result?.rgb, 0x01a2f3);
      expect(find.byTooltip('图片颜色 #01A2F3'), findsOneWidget);
      final slider = find.byType(AppSlider);
      await tester.tapAt(
        tester.getTopLeft(slider) +
            Offset(
              tester.getSize(slider).width * .9,
              tester.getSize(slider).height / 2,
            ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsOneWidget);
      expect(result?.rgb, 0x01a2f3);
      expect(result!.accuracy, greaterThan(.6));
      await tester.tap(find.byTooltip('白色'));
      await tester.pumpAndSettle();
      expect(result?.rgb, 0xffffff);
      await tester.tapAt(Offset(width - 2, 798));
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsNothing);
      expect(result?.rgb, 0xffffff);
      expect(find.byTooltip('图片颜色 #FFFFFF'), findsOneWidget);
      if (width >= 650) {
        final badge = find.descendant(
          of: clear,
          matching: find.byType(DecoratedBox),
        );
        final idleColor = tester.widget<Icon>(clearGlyph).color;
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(150, 8));
        await mouse.moveTo(tester.getCenter(clearGlyph));
        await tester.pump();
        expect(tester.widget<Icon>(clearGlyph).color, isNot(idleColor));
        expect(badge, findsOneWidget);
        expect(tester.getSize(badge), const Size.square(17));
        final decoration = tester.widget<DecoratedBox>(badge).decoration;
        expect(decoration, isA<ShapeDecoration>());
        expect((decoration as ShapeDecoration).shape, isA<CircleBorder>());
        expect(decoration.shadows, isNull);
        await mouse.removePointer();
        await tester.pump();
        expect(tester.widget<Icon>(clearGlyph).color, idleColor);
      }
      await tester.tap(clearGlyph);
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(buttonLabel('颜色'), findsOneWidget);
      expect(hueRing, findsOneWidget);
      expect(find.byType(EditableText), findsNothing);
      expect(clear, findsNothing);
      await open();
      await tester.tap(find.byTooltip('黑色'));
      await tester.pumpAndSettle();
      expect(result?.rgb, 0);
      await tester.tapAt(Offset(width - 2, 798));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.byType(EditableText), findsNothing);
      expect(find.text('颜色'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
