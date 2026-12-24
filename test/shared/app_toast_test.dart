import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/forui_test_app.dart';

void main() {
  for (final (width, platform) in [
    (320.0, TargetPlatform.android),
    (960.0, TargetPlatform.macOS),
  ]) {
    testWidgets('$platform 的提示从第一帧位于安全区内，撤销可用', (tester) async {
      const height = 640.0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, height);
      tester.view.padding = const FakeViewPadding(
        top: 24,
        right: 8,
        bottom: 20,
      );
      addTearDown(tester.view.reset);

      var undoCount = 0;
      late BuildContext toastContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          builder: withForuiTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                toastContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      Finder toast(String message) =>
          find.ancestor(of: find.text(message), matching: find.byType(FToast));

      void expectToastPosition(String message) {
        final finder = toast(message);
        final rect = tester.getRect(finder);
        Opacity? paintOpacity;
        tester.element(finder).visitAncestorElements((ancestor) {
          if (ancestor.widget case final Opacity opacity) {
            paintOpacity = opacity;
            return false;
          }
          return true;
        });
        expect(paintOpacity?.opacity, 1);
        expect(rect.left, greaterThanOrEqualTo(0));
        if (platform == TargetPlatform.android) {
          expect(rect.top, closeTo(24 + 15, 0.01));
          expect(rect.center.dx, closeTo((width - 8) / 2, 0.01));
        } else {
          expect(rect.right, closeTo(width - 8 - 20, 0.01));
          expect(rect.bottom, closeTo(height - 20 - 15, 0.01));
        }
      }

      AppToast.success(toastContext, '已收藏');
      await tester.pump();
      expectToastPosition('已收藏');
      await tester.pump(const Duration(milliseconds: 16));
      expectToastPosition('已收藏');

      const message = '已移除第 123 页书签';
      AppToast.show(
        toastContext,
        message,
        duration: const Duration(seconds: 3),
        actionLabel: '撤销',
        onAction: () => undoCount++,
      );
      await tester.pump();
      expectToastPosition(message);
      await tester.pump(const Duration(milliseconds: 16));
      expectToastPosition(message);

      await tester.pump(const Duration(milliseconds: 2100));
      expect(find.text(message), findsOneWidget);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(undoCount, 1);
      expect(find.text(message), findsNothing);
      expect(find.text('已收藏'), findsNothing);
    });
  }

  testWidgets('辅助导航下操作提示不会自动消失', (tester) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    late BuildContext toastContext;
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              toastContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    var undoCount = 0;
    AppToast.show(
      toastContext,
      '已取消收藏',
      duration: const Duration(milliseconds: 500),
      actionLabel: '撤销',
      onAction: () => undoCount++,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('已取消收藏'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(undoCount, 1);
    expect(find.text('已取消收藏'), findsNothing);
  });
}
