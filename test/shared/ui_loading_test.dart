import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/loading_view.dart'
    show LoadingView;
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host({
    required Widget child,
    bool disabled = false,
    bool visible = true,
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disabled),
      child: TickerMode(
        enabled: visible,
        child: Center(child: child),
      ),
    ),
  );

  Finder paintOfLoader() => find.descendant(
    of: find.byType(UiLoading),
    matching: find.byType(CustomPaint),
  );

  testWidgets('四种尺寸的书脊只重绘图层，保留布局与画笔', (tester) async {
    for (final size in UiLoadingSize.values) {
      await tester.pumpWidget(host(child: UiLoading(size: size)));
      final paint = paintOfLoader();
      expect(tester.getSize(paint), Size.square(size.dimension));
      final widget = tester.widget<CustomPaint>(paint);
      var repaints = 0;
      void record() => repaints++;
      widget.painter!.addListener(record);
      await tester.pump(const Duration(milliseconds: 240));
      widget.painter!.removeListener(record);
      expect(repaints, greaterThan(0));
      expect(tester.widget<CustomPaint>(paint), same(widget));
      expect(tester.getSize(paint), Size.square(size.dimension));
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('首帧显示四本书，强调色向右移动并在下一轮回到起点', (tester) async {
    const accent = Color(0xFFD7233C);
    await tester.pumpWidget(host(child: const UiLoading(color: accent)));
    final loader = tester.renderObject(paintOfLoader());
    final firstFrame = paints
      ..path(color: accent)
      ..path()
      ..path()
      ..path();
    expect(loader, firstFrame);
    await tester.pump(const Duration(milliseconds: 252));
    expect(
      loader,
      paints
        ..path()
        ..path(color: accent),
    );
    await tester.pump(const Duration(milliseconds: 948));
    expect(loader, firstFrame);
  });

  testWidgets('按钮加载图案跟随控件前景色，指定颜色时优先使用指定值', (tester) async {
    for (final override in [null, Colors.amber]) {
      await tester.pumpWidget(
        host(
          child: FInheritedCircularProgressStyle(
            style: FCircularProgressStyle(
              iconStyle: const IconThemeData(color: Colors.white),
            ),
            child: UiLoading(size: UiLoadingSize.small, color: override),
          ),
        ),
      );
      expect(
        tester.renderObject(paintOfLoader()),
        paints..path(color: override ?? Colors.white),
      );
    }
  });

  testWidgets('减少动态时和移出前台时停止，恢复后继续', (tester) async {
    const indicator = UiLoading();
    await tester.pumpWidget(host(disabled: true, child: indicator));
    Future<int> countRepaints() async {
      final painter = tester.widget<CustomPaint>(paintOfLoader()).painter!;
      var repaints = 0;
      void record() => repaints++;
      painter.addListener(record);
      await tester.pump(const Duration(milliseconds: 260));
      painter.removeListener(record);
      return repaints;
    }

    expect(await countRepaints(), 0);
    await tester.pumpWidget(host(child: indicator));
    expect(await countRepaints(), greaterThan(0));
    await tester.pumpWidget(host(visible: false, child: indicator));
    expect(await countRepaints(), 0);
    await tester.pumpWidget(host(child: indicator));
    expect(await countRepaints(), greaterThan(0));
    await tester.pumpWidget(
      host(disabled: true, child: const UiLoading(animateWhenReduced: true)),
    );
    expect(await countRepaints(), greaterThan(0));
    await tester.pumpWidget(
      host(
        disabled: true,
        visible: false,
        child: const UiLoading(animateWhenReduced: true),
      ),
    );
    expect(await countRepaints(), 0);
  });

  testWidgets('图形使用当前主题和颜色覆盖，启动时可独立使用', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      await tester.pumpWidget(
        Theme(
          data: theme,
          child: const Center(child: UiLoading()),
        ),
      );
      expect(
        tester.renderObject(paintOfLoader()),
        paints..path(color: theme.colorScheme.primary),
      );
      expect(tester.binding.transientCallbackCount, 0);
    }
    await tester.pumpWidget(
      const Center(child: UiLoading(color: Colors.white, semanticsLabel: null)),
    );
    expect(
      tester.renderObject(paintOfLoader()),
      paints..path(color: Colors.white),
    );
  });

  testWidgets('独立图形和带文案状态分别播报一次，窄高约束可滚动阅读', (tester) async {
    await tester.pumpWidget(host(child: const UiLoading()));
    expect(find.bySemanticsLabel('正在加载'), findsOneWidget);
    const message = '正在读取书签…';
    await tester.pumpWidget(
      host(
        child: SizedBox(
          width: 120,
          height: 36,
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: const LoadingView(message: message),
          ),
        ),
      ),
    );
    expect(find.text(message), findsOneWidget);
    expect(find.bySemanticsLabel(message), findsOneWidget);
    expect(find.bySemanticsLabel('正在加载'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(host(child: const UiLoading(semanticsLabel: null)));
    expect(find.bySemanticsLabel('正在加载'), findsNothing);
    await tester.pumpWidget(
      host(
        child: const UiLoadingOverlay(
          isLoading: false,
          child: SizedBox.square(dimension: 60),
        ),
      ),
    );
    expect(find.byType(UiLoading), findsNothing);
    await tester.pumpWidget(
      host(
        child: const UiLoadingOverlay(
          isLoading: true,
          message: message,
          child: SizedBox.square(dimension: 60),
        ),
      ),
    );
    expect(find.bySemanticsLabel(message), findsOneWidget);
    expect(
      tester.widget<UiLoading>(find.byType(UiLoading)).color,
      Colors.white,
    );
  });
}
