import 'package:flutter_starter/features/reader/presentation/settings/reader_settings_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_bottom_bar.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import '../helpers/forui_test_app.dart';

class _ReaderController extends ReaderController {
  @override
  ReaderSession build() => const ReaderSession();

  @override
  Future<void> updateConfig(ReaderConfig config, {ConfigScope? scope}) async {
    state = state.copyWith(config: config);
  }
}

void main() {
  Future<void> pumpSelect(
    WidgetTester tester, {
    Offset offset = const Offset(24, 120),
    int count = 2,
    bool nested = false,
    bool atPointer = false,
  }) async {
    final pointerMenu = UiPopoverController();
    addTearDown(pointerMenu.dispose);
    var position = Offset.zero;
    Widget host() => Scaffold(
      body: Stack(
        children: [
          Positioned(
            left: offset.dx,
            top: offset.dy,
            child: atPointer
                ? StatefulBuilder(
                    builder: (_, setState) => UiContextMenu(
                      controller: pointerMenu,
                      anchor: UiGlobalAnchor(position),
                      items: [
                        UiMenuItem(child: const Text('指针菜单'), onPressed: () {}),
                      ],
                      child: GestureDetector(
                        key: const ValueKey('trigger'),
                        behavior: HitTestBehavior.opaque,
                        onSecondaryTapDown: (details) {
                          setState(() => position = details.globalPosition);
                          pointerMenu.show();
                        },
                        child: const SizedBox(width: 40, height: 40),
                      ),
                    ),
                  )
                : UiSelect<int>(
                    key: const ValueKey('trigger'),
                    initialValue: 0,
                    selectedOptionBuilder: (_, value) => Text('当前 $value'),
                    options: [
                      for (var i = 0; i < count; i++)
                        UiOption(value: i, child: Text('选项 $i')),
                    ],
                  ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: nested
            ? Padding(
                padding: const EdgeInsets.fromLTRB(130, 70, 30, 30),
                child: Navigator(
                  onGenerateRoute: (_) =>
                      MaterialPageRoute<void>(builder: (_) => host()),
                ),
              )
            : host(),
      ),
    );
  }

  testWidgets('阅读器模式浮层显示四种模式，点选后保存并关闭', (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [readerControllerProvider.overrideWith(_ReaderController.new)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(body: ReaderBottomBar()),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('reader-mode-selector')));
    await tester.pumpAndSettle();
    final dialog = find.byType(UiDialog);
    expect(dialog, findsOneWidget);
    for (final mode in ReaderMode.values) {
      expect(
        find.descendant(of: dialog, matching: find.text(mode.label)),
        findsOneWidget,
      );
    }
    await tester.tap(find.descendant(of: dialog, matching: find.text('连续滚动')));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(
      container.read(readerControllerProvider).config.mode,
      ReaderMode.continuous,
    );
  });

  testWidgets('窄屏阅读设置的动画选择可展开并保存', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [readerControllerProvider.overrideWith(_ReaderController.new)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(body: ReaderBottomBar()),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(AppIcons.sliders));
    await tester.pumpAndSettle();
    final panelScroll = find
        .descendant(
          of: find.byType(ReaderSettingsPanel),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('翻页动画'),
      200,
      scrollable: panelScroll,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('翻页动画')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('翻页动画'));
    await tester.pumpAndSettle();
    expect(find.text('翻页动画时长'), findsOneWidget);
    final durationSelect = find.byType(UiSelect<int>);
    await Scrollable.ensureVisible(
      tester.element(durationSelect),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(durationSelect);
    await tester.pumpAndSettle();
    await tester.tap(find.text('0.6s'));
    await tester.pumpAndSettle();
    expect(container.read(readerControllerProvider).config.pageTurnAnimMs, 600);
    expect(tester.takeException(), isNull);
  });

  testWidgets('选择框在按钮下方展开，点选后关闭', (tester) async {
    await pumpSelect(tester);
    final trigger = find.byKey(const ValueKey('trigger'));
    final button = tester.getRect(trigger);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    final option = tester.getRect(
      find.ancestor(of: find.text('选项 0'), matching: find.byType(FItem)).first,
    );
    expect(option.top, greaterThan(button.bottom));
    expect(option.top - button.bottom, lessThan(20));
    await tester.tap(find.text('选项 1'));
    await tester.pumpAndSettle();
    expect(find.text('当前 1'), findsOneWidget);
    expect(find.text('选项 1'), findsNothing);
  });

  testWidgets('右下角选择框向上展开且不出屏', (tester) async {
    tester.view.physicalSize = const Size(320, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpSelect(tester, offset: const Offset(190, 345));
    final trigger = find.byKey(const ValueKey('trigger'));
    final button = tester.getRect(trigger);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    final option = tester.getRect(find.text('选项 1'));
    expect(option.right, lessThanOrEqualTo(320));
    expect(option.left, greaterThanOrEqualTo(0));
    expect(option.bottom, lessThan(button.top));
  });

  testWidgets('嵌套导航菜单跟随全局点击位置', (tester) async {
    await pumpSelect(tester, nested: true, atPointer: true);
    final trigger = find.byKey(const ValueKey('trigger'));
    final point = tester.getCenter(trigger);
    await tester.tapAt(point, buttons: 2);
    await tester.pumpAndSettle();
    final item = tester.getRect(
      find.ancestor(of: find.text('指针菜单'), matching: find.byType(FItem)).first,
    );
    expect(item.left, lessThanOrEqualTo(point.dx));
    expect(item.right, greaterThanOrEqualTo(point.dx));
    expect(item.top, closeTo(point.dy, 12));
  });

  testWidgets('指针菜单在右下角翻转且选项仍可点击', (tester) async {
    tester.view.physicalSize = const Size(320, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final menu = UiPopoverController();
    addTearDown(menu.dispose);
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 280,
                top: 360,
                child: UiContextMenu(
                  controller: menu,
                  anchor: const UiGlobalAnchor(Offset(300, 380)),
                  items: [
                    const UiMenuItem(child: Text('保留收藏')),
                    UiMenuItem(
                      child: const Text('取消收藏'),
                      onPressed: () => selected = true,
                    ),
                  ],
                  child: Focus(
                    autofocus: true,
                    child: GestureDetector(
                      key: const ValueKey('corner-trigger'),
                      behavior: HitTestBehavior.opaque,
                      onSecondaryTapDown: (_) => menu.show(),
                      child: const SizedBox(width: 40, height: 40),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final trigger = find.byKey(const ValueKey('corner-trigger'));
    await tester.tap(trigger, buttons: 2);
    await tester.pumpAndSettle();
    final option = tester.getRect(find.text('取消收藏'));
    expect(option.left, greaterThanOrEqualTo(0));
    expect(option.right, lessThanOrEqualTo(320));
    expect(option.top, greaterThanOrEqualTo(0));
    expect(option.bottom, lessThanOrEqualTo(400));
    await tester.tap(find.text('取消收藏'));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
    expect(find.text('取消收藏'), findsNothing);

    await tester.tap(trigger, buttons: 2);
    await tester.pumpAndSettle();
    expect(find.text('取消收藏'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('取消收藏'), findsNothing);
    expect(Focus.of(tester.element(trigger)).hasFocus, isTrue);

    await tester.tap(trigger, buttons: 2);
    await tester.pumpAndSettle();
    expect(find.text('取消收藏'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('取消收藏'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('指针菜单首帧使用重新布局后的锚点，选中后原位退场', (tester) async {
    final menu = UiPopoverController();
    addTearDown(menu.dispose);
    const pointer = Offset(160, 180);
    var triggerPosition = const Offset(120, 140);
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Stack(
              children: [
                Positioned(
                  left: triggerPosition.dx,
                  top: triggerPosition.dy,
                  child: UiContextMenu(
                    controller: menu,
                    anchor: const UiGlobalAnchor(pointer),
                    items: [
                      UiMenuItem(
                        child: const Text('收藏菜单'),
                        onPressed: () => selected = true,
                      ),
                    ],
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (_) {
                        setState(
                          () => triggerPosition = const Offset(260, 260),
                        );
                        menu.show();
                      },
                      child: const SizedBox.square(dimension: 80),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final item = find.byType(FItem);
    await tester.tapAt(pointer, buttons: 2);
    for (var frame = 0; frame < 4 && item.evaluate().isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(item, findsOneWidget);
    final first = tester.getTopLeft(item);
    expect(first.dx, closeTo(pointer.dx, 8));
    expect(first.dy, closeTo(pointer.dy, 8));
    await tester.pumpAndSettle();
    final settled = tester.getTopLeft(item);
    expect((first - settled).distance, lessThan(4));

    await tester.tap(item);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(selected, isTrue);
    expect(item, findsOneWidget);
    expect((tester.getTopLeft(item) - settled).distance, lessThan(4));
    await tester.pumpAndSettle();
    expect(item, findsNothing);
    expect(menu.value, isFalse);
  });

  testWidgets('右键缩窄网格后立即切页，旧菜单随卡片释放，返回可再次打开', (tester) async {
    tester.view.devicePixelRatio = 1;
    const wide = Size(850, 630);
    tester.view.physicalSize = wide;
    addTearDown(tester.view.reset);
    final menu = UiPopoverController();
    final showGrid = ValueNotifier(true);
    addTearDown(menu.dispose);
    addTearDown(showGrid.dispose);
    const trigger = ValueKey('first-cover');
    final home = ValueListenableBuilder(
      valueListenable: showGrid,
      builder: (_, visible, _) {
        if (!visible) return const Text('另一页');
        return LayoutBuilder(
          builder: (_, constraints) => GridView.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: constraints.maxWidth < 650 ? 3 : 5,
            ),
            itemCount: 80,
            itemBuilder: (_, i) => i == 0
                ? UiContextMenu(
                    controller: menu,
                    anchor: const UiGlobalAnchor(Offset(80, 80)),
                    items: [
                      UiMenuItem(child: const Text('打开漫画'), onPressed: () {}),
                    ],
                    child: GestureDetector(
                      key: trigger,
                      behavior: HitTestBehavior.opaque,
                      onSecondaryTapDown: (_) => menu.show(),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        );
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(body: home),
      ),
    );
    for (final framesBeforeResize in [0, 1, 5]) {
      await tester.tap(find.byKey(trigger), buttons: 2);
      for (var frame = 0; frame < framesBeforeResize; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      if (framesBeforeResize == 5) expect(find.text('打开漫画'), findsOneWidget);
      tester.view.physicalSize = const Size(620, 630);
      await tester.pump();
      showGrid.value = false;
      await tester.pump();
      expect(find.text('另一页'), findsOneWidget);
      expect(find.text('打开漫画'), findsNothing);
      menu.hide();
      showGrid.value = true;
      tester.view.physicalSize = wide;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('保留的分支切到后台后关闭右键菜单，返回仍可打开', (tester) async {
    final menu = UiPopoverController();
    final active = ValueNotifier(true);
    addTearDown(menu.dispose);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: active,
            builder: (_, visible, child) => Offstage(
              offstage: !visible,
              child: TickerMode(enabled: visible, child: child!),
            ),
            child: UiContextMenu(
              controller: menu,
              anchor: const UiGlobalAnchor(Offset(160, 160)),
              items: [UiMenuItem(child: const Text('原分支操作'), onPressed: () {})],
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    menu.show();
    await tester.pumpAndSettle();
    expect(find.text('原分支操作'), findsOneWidget);
    active.value = false;
    await tester.pumpAndSettle();
    expect(find.text('原分支操作', skipOffstage: false), findsNothing);
    expect(menu.value, isFalse);
    active.value = true;
    await tester.pumpAndSettle();
    expect(find.text('原分支操作'), findsNothing);
    menu.show();
    await tester.pumpAndSettle();
    expect(find.text('原分支操作'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('长选项列表使用组件库滚动', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpSelect(tester, count: 30, offset: const Offset(24, 24));
    await tester.tap(find.byKey(const ValueKey('trigger')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('选项 29'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('选项 29'));
    await tester.pumpAndSettle();
    expect(find.text('当前 29'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
