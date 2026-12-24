import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../helpers/forui_test_app.dart';

void main() {
  const captureKey = ValueKey('content-row-pixels');
  Future<void> mount(
    WidgetTester tester,
    AppContentRow row, {
    FPlatformVariant platform = FPlatformVariant.macOS,
    Brightness brightness = Brightness.light,
  }) => tester.pumpWidget(
    MaterialApp(
      builder: withForuiTheme,
      theme: brightness == Brightness.light
          ? AppTheme.light()
          : AppTheme.dark(),
      home: FAdaptiveScope(
        platform: platform,
        child: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: captureKey,
              child: Builder(
                builder: (context) => ColoredBox(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: SizedBox(width: 410, child: row),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  final row = find.byType(AppContentRow);
  final title = find.text('夜航日记');
  BoxDecoration surface(WidgetTester tester) =>
      tester
              .widget<DecoratedBox>(
                find
                    .descendant(of: row, matching: find.byType(DecoratedBox))
                    .first,
              )
              .decoration
          as BoxDecoration;

  // Both samples come from the same rasterized frame, including the real page
  // background. The second sample is two pixels below the row's straight edge.
  Future<({Color fill, Color outside})> sample(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(captureKey),
    );
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        Color pixel(int y) {
          final offset = (y * image.width + image.width ~/ 2) * 4;
          return Color.fromARGB(
            255,
            data.getUint8(offset),
            data.getUint8(offset + 1),
            data.getUint8(offset + 2),
          );
        }

        return (
          fill: pixel(image.height ~/ 2),
          outside: pixel(image.height - 6),
        );
      } finally {
        image.dispose();
      }
    }))!;
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      '整行悬停与快速反向逐帧保持淡色，移出后还原选中状态（${brightness.name}）',
      (tester) async {
        final frames = <List<Color>>[];
        for (final selected in [false, true]) {
          await mount(
            tester,
            AppContentRow(
              title: const Text('夜航日记'),
              selected: selected,
              onTap: () {},
            ),
            brightness: brightness,
          );
          await tester.pumpAndSettle();
          final canvas = Theme.of(tester.element(row)).scaffoldBackgroundColor;
          final idle = (await sample(tester)).fill;
          expect(idle, selected ? isNot(canvas) : equals(canvas));
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          const outside = Offset(1, 1);
          await mouse.addPointer(location: outside);
          final inside = tester.getCenter(title);
          final samples = <Color>[idle];
          Future<void> move(Offset position, int frameCount) async {
            await mouse.moveTo(position);
            await tester.pump();
            for (var i = 0; i < frameCount; i++) {
              await tester.pump(const Duration(milliseconds: 16));
              final frame = await sample(tester);
              expect(frame.outside, canvas, reason: '行边缘出现阴影');
              samples.add(frame.fill);
            }
          }

          // Reverse twice before a normal pointer transition can settle.
          await move(inside, 2);
          double contrastFromIdle() =>
              (samples.last.computeLuminance() - idle.computeLuminance()).abs();
          final beforeReverse = contrastFromIdle();
          await move(outside, 2);
          expect(
            contrastFromIdle(),
            lessThan(beforeReverse),
            reason: '中途移出应立即向常态恢复',
          );
          await move(inside, 10);
          await tester.pumpAndSettle();
          final hover = (await sample(tester)).fill;
          final idleLight = idle.computeLuminance();
          final hoverLight = hover.computeLuminance();
          expect(
            hoverLight,
            brightness == Brightness.light
                ? lessThan(idleLight)
                : greaterThan(idleLight),
          );
          final contrast =
              (math.max(idleLight, hoverLight) + .05) /
              (math.min(idleLight, hoverLight) + .05);
          expect(contrast, lessThan(1.5), reason: '常态与悬停应只有轻微明度差');
          await move(outside, 10);
          await mouse.removePointer();
          await tester.pumpAndSettle();
          expect((await sample(tester)).fill, idle);
          for (final (i, color) in samples.indexed) {
            // Allow one quantization step when comparing rasterized RGB.
            for (final (channel, start, end) in [
              (color.r, idle.r, hover.r),
              (color.g, idle.g, hover.g),
              (color.b, idle.b, hover.b),
            ]) {
              expect(
                channel,
                inInclusiveRange(
                  math.min(start, end) - 1 / 255,
                  math.max(start, end) + 1 / 255,
                ),
                reason: '第 $i 帧颜色超出起点与终点',
              );
            }
          }
          frames.add(samples);
        }
        // A selected row keeps its own tint even mid-transition.
        for (var i = 0; i < frames.first.length; i++) {
          expect(
            frames.last[i],
            isNot(frames.first[i]),
            reason: '第 $i 帧丢失选中底色',
          );
        }
      },
      variant: TargetPlatformVariant({TargetPlatform.macOS}),
    );

    testWidgets(
      '桌面内容行随悬停显出序号动作与快捷按钮，命中独立，尺寸稳定（${brightness.name}）',
      (tester) async {
        var opened = 0, read = 0, more = 0, next = 0;
        await mount(
          tester,
          AppContentRow(
            title: const Text('夜航日记'),
            ordinal: 2,
            primaryActionIcon: Icons.play_arrow,
            primaryActionLabel: '继续阅读',
            onPrimaryAction: () => read++,
            hoverActions: IconButton(
              icon: const Icon(Icons.more_horiz),
              onPressed: () => more++,
            ),
            trailing: IconButton(
              icon: const Icon(Icons.skip_next),
              onPressed: () => next++,
            ),
            onTap: () => opened++,
          ),
          brightness: brightness,
        );
        // A touch on a hybrid desktop must not reveal every row's actions
        // when the user moves back to the mouse.
        await tester.tapAt(const Offset(5, 5), kind: PointerDeviceKind.touch);
        await tester.pumpAndSettle();
        final moreButton = find.byIcon(Icons.more_horiz);
        final mainButton = find.byIcon(Icons.play_arrow);
        expect(moreButton.hitTestable(), findsNothing);
        expect(mainButton.hitTestable(), findsNothing);
        expect(find.text('02'), findsOneWidget);
        final titleRect = tester.getRect(title);
        final rowRect = tester.getRect(row);
        expect(surface(tester).color?.a ?? 0, 0);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: tester.getCenter(title));
        await tester.pumpAndSettle();
        expect(surface(tester).color!.a, greaterThan(0));
        expect(surface(tester).boxShadow ?? [], isEmpty);
        expect(surface(tester).borderRadius, AppContentRow.defaultRadius);
        expect(moreButton.hitTestable(), findsOneWidget);
        expect(mainButton.hitTestable(), findsOneWidget);
        expect(tester.getRect(title), titleRect);
        expect(tester.getRect(row), rowRect);
        await tester.tap(mainButton, kind: PointerDeviceKind.mouse);
        await tester.tap(moreButton, kind: PointerDeviceKind.mouse);
        await tester.tap(
          find.byIcon(Icons.skip_next),
          kind: PointerDeviceKind.mouse,
        );
        expect((opened, read, more, next), (0, 1, 1, 1));
        await tester.tap(title, kind: PointerDeviceKind.mouse);
        expect(opened, 1);
        await mouse.removePointer();
        await tester.pumpAndSettle();
        expect(surface(tester).color?.a ?? 0, 0);
        expect(moreButton.hitTestable(), findsNothing);
      },
      variant: TargetPlatformVariant({TargetPlatform.macOS}),
    );
  }

  testWidgets(
    '只有独立操作的行接受键盘聚焦，触屏操作始终可见',
    (tester) async {
      var invoked = 0;
      final content = AppContentRow(
        title: const Text('夜航日记'),
        hoverActions: IconButton(
          icon: const Icon(Icons.more_horiz),
          onPressed: () => invoked++,
        ),
      );
      final more = find.byIcon(Icons.more_horiz);
      await mount(tester, content);
      expect(more.hitTestable(), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(more.hitTestable(), findsOneWidget);
      expect(surface(tester).color!.a, greaterThan(0));
      expect(surface(tester).boxShadow ?? [], isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(invoked, 1);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(more.hitTestable(), findsNothing);
      await mount(tester, content, platform: FPlatformVariant.android);
      await tester.pumpAndSettle();
      expect(more.hitTestable(), findsOneWidget);
      expect(surface(tester).color?.a ?? 0, 0);
      await tester.tap(more);
      expect(invoked, 2);
    },
    variant: TargetPlatformVariant({TargetPlatform.macOS}),
  );
  testWidgets(
    '鼠标从快捷操作移入菜单后，菜单保持打开并执行所选操作',
    (tester) async {
      var opened = 0, moved = 0;
      await mount(
        tester,
        AppContentRow(
          title: const Text('夜航日记'),
          selected: true,
          onTap: () => opened++,
          hoverActions: UiMenu(
            items: [
              UiMenuItem(child: const Text('移动漫画'), onPressed: () => moved++),
            ],
            builder: (_, menu) => UiIconButton.ghost(
              icon: const Icon(Icons.more_horiz),
              onPressed: menu.toggle,
            ),
          ),
        ),
      );
      final menuButton = find.byIcon(Icons.more_horiz);
      final idle = surface(tester).color;
      expect(idle!.a, greaterThan(0));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(title));
      await tester.pumpAndSettle();
      final anchor = tester.getCenter(menuButton);
      await mouse.moveTo(anchor);
      await mouse.down(anchor);
      await mouse.up();
      await tester.pumpAndSettle();
      final item = find.text('移动漫画');
      final target = tester.getCenter(item);
      expect(tester.getRect(row).contains(target), isFalse);
      await mouse.moveTo(target);
      await tester.pumpAndSettle();
      expect(item, findsOneWidget);
      await mouse.down(target);
      await mouse.up();
      await tester.pumpAndSettle();
      expect((moved, opened), (1, 0));
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(surface(tester).color, idle);
    },
    variant: TargetPlatformVariant({TargetPlatform.macOS}),
  );
}
