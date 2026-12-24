import 'dart:ui' show ImageByteFormat, PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/app/theme/app_colors.dart';
import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/features/library/presentation/widgets/gallery_display_controls.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../helpers/overlay_semantics.dart';

Color backgroundOf(WidgetTester tester, Finder content) {
  final box = tester.widget<DecoratedBox>(
    find.ancestor(of: content, matching: find.byType(DecoratedBox)).first,
  );
  return switch (box.decoration) {
    BoxDecoration(:final color) => color ?? Colors.transparent,
    ShapeDecoration(:final color) => color ?? Colors.transparent,
    _ => Colors.transparent,
  };
}

double contrast(Color a, Color b) {
  final first = a.computeLuminance() + 0.05;
  final second = b.computeLuminance() + 0.05;
  return first > second ? first / second : second / first;
}

Future<Color Function(int, int)> pixelsOf(
  WidgetTester tester,
  RenderRepaintBoundary boundary,
) async => (await tester.runAsync(() async {
  final image = await boundary.toImage();
  try {
    final width = image.width;
    final bytes = (await image.toByteData(format: ImageByteFormat.rawRgba))!;
    return (int x, int y) {
      final i = (width * y + x) * 4;
      return Color.fromARGB(
        bytes.getUint8(i + 3),
        bytes.getUint8(i),
        bytes.getUint8(i + 1),
        bytes.getUint8(i + 2),
      );
    };
  } finally {
    image.dispose();
  }
}))!;

void main() {
  Widget app(Widget child, Brightness brightness) => MaterialApp(
    theme: brightness == Brightness.light ? AppTheme.light() : AppTheme.dark(),
    builder: (context, child) => AppUiTheme(child: child!),
    home: Scaffold(
      body: Center(child: SizedBox(width: 240, child: child)),
    ),
  );

  for (final brightness in Brightness.values) {
    testWidgets('图库搜索栏收在页面留白内，文字可读且聚焦只改变底色 $brightness', (tester) async {
      const fieldKey = ValueKey('gallery-field');
      const captureKey = ValueKey('gallery-toolbar');
      final canvas = brightness == Brightness.dark
          ? AppColors.canvasTopDark
          : AppColors.canvasTop;
      await tester.pumpWidget(
        app(
          RepaintBoundary(
            key: captureKey,
            child: ColoredBox(
              color: canvas,
              child: GallerySearchToolbar(
                gutter: 16,
                hint: '搜索书签',
                searchKey: fieldKey,
                control: const FTextFieldControl.managed(),
                actions: [
                  UiIconButton.ghost(
                    icon: const Icon(Icons.tune),
                    onPressed: () {},
                    size: UiControlSize.prominent,
                  ),
                ],
              ),
            ),
          ),
          brightness,
        ),
      );
      final field = find.byKey(fieldKey);
      final capture = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(captureKey),
      );
      final at = await pixelsOf(tester, capture);
      final point = capture.globalToLocal(tester.getRect(field).centerRight);
      final surface = at(point.dx.floor() - 8, point.dy.floor());
      expect(at(0, point.dy.floor()), canvas);
      expect(surface, isNot(canvas));
      final hint = tester.renderObject<RenderParagraph>(find.text('搜索书签'));
      expect(
        contrast(hint.text.style!.color!, surface),
        greaterThanOrEqualTo(4.5),
      );
      final input = find.byType(TextField);
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      final border = WidgetStateProperty.resolveAs(
        tester.widget<TextField>(input).decoration!.border!,
        const {WidgetState.focused},
      );
      expect(border.borderSide.style, BorderStyle.none);
      final focused = await pixelsOf(tester, capture);
      final y = point.dy.floor();
      final fill = focused(point.dx.floor() - 8, y);
      expect(fill, isNot(surface));
      expect(focused(point.dx.floor() - 1, y), fill);
      expect(
        contrast(hint.text.style!.color!, fill),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('渐变搜索框在常态和聚焦时均绘制半圆端部 $brightness', (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      const paintKey = ValueKey('search-pixels');
      final canvas = brightness == Brightness.light
          ? AppTheme.light().scaffoldBackgroundColor
          : AppTheme.dark().scaffoldBackgroundColor;
      await tester.pumpWidget(
        app(
          RepaintBoundary(
            key: paintKey,
            child: ColoredBox(
              color: canvas,
              child: UiSearchField(
                hint: '搜索书签',
                size: UiControlSize.prominent,
                focusNode: focus,
                backgroundGradient: LinearGradient(
                  colors: brightness == Brightness.light
                      ? [const Color(0xFFE8EDF4), const Color(0xFFF1EAF4)]
                      : [const Color(0xFF354B5D), const Color(0xFF263A4D)],
                ),
              ),
            ),
          ),
          brightness,
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(paintKey),
      );
      final centerY = boundary.size.height ~/ 2;
      for (final focused in [false, true]) {
        if (focused) focus.requestFocus();
        await tester.pumpAndSettle();
        final at = await pixelsOf(tester, boundary);
        final right = boundary.size.width.round() - 5;
        final bottom = boundary.size.height.round() - 5;
        expect(
          [at(4, 4), at(right, 4), at(4, bottom)],
          everyElement(canvas),
          reason: '聚焦 $focused',
        );
        expect(
          [at(4, centerY), at(right, centerY)],
          everyElement(isNot(canvas)),
          reason: '聚焦 $focused',
        );
        expect(at(4, centerY), isNot(at(right, centerY)));
      }
    });

    for (final size in [UiControlSize.regular, UiControlSize.prominent]) {
      testWidgets('清除搜索悬停呈内缩圆形，点击留白也能清空 $brightness $size', (tester) async {
        final controller = TextEditingController(text: '漫画');
        final focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        const paintKey = ValueKey('clear-hover-pixels');
        await tester.pumpWidget(
          app(
            RepaintBoundary(
              key: paintKey,
              child: UiSearchField(
                hint: '搜索书签',
                size: size,
                focusNode: focus,
                control: FTextFieldControl.managed(controller: controller),
              ),
            ),
            brightness,
          ),
        );
        final field = find.byKey(paintKey);
        final boundary = tester.renderObject<RenderRepaintBoundary>(field);
        final action = find.byTooltip('清除搜索');
        final target = tester.getRect(action);
        expect(target.size, Size.square(size.extent));
        final center = boundary.globalToLocal(target.center);
        final x = center.dx.floor();
        final y = center.dy.floor();
        final radius = size.extent ~/ 2 - 6;
        final inside = radius - 2;

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: tester.getCenter(field));
        addTearDown(mouse.removePointer);
        await tester.pumpAndSettle();
        final before = await pixelsOf(tester, boundary);
        await mouse.moveTo(target.center);
        await tester.pumpAndSettle();
        final hovered = await pixelsOf(tester, boundary);
        expect(hovered(x - inside, y), isNot(before(x - inside, y)));
        expect(hovered(x, y - inside), isNot(before(x, y - inside)));
        expect(hovered(x - inside, y - inside), before(x - inside, y - inside));
        expect(hovered(x + inside, y + inside), before(x + inside, y + inside));
        expect(hovered(x + radius + 2, y), before(x + radius + 2, y));

        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('清除搜索'), findsOneWidget);
        expectOverlaySemanticsConnected(tester);

        await tester.tapAt(target.centerLeft - const Offset(2, 0));
        await tester.pumpAndSettle();
        expect(controller.text, '漫画');
        await tester.tapAt(target.centerLeft + const Offset(2, 0));
        await tester.pumpAndSettle();
        expect(controller.text, isEmpty);
        expect(action, findsNothing);
        expect(focus.hasFocus, isTrue);

        await mouse.moveTo(tester.getCenter(field));
        await tester.enterText(field, '漫画');
        await tester.pumpAndSettle();
        tester.semantics.tap(find.semantics.byLabel('清除搜索'));
        await tester.pumpAndSettle();
        expect(controller.text, isEmpty);
        expect(focus.hasFocus, isTrue);
      });
    }

    testWidgets('展开式阅读按钮的文字、图标与底色有足够对比度 $brightness', (tester) async {
      await tester.pumpWidget(
        app(
          UiButton(
            expands: true,
            height: 0,
            onPressed: () {},
            leading: const Icon(Icons.book, key: ValueKey('reading-icon')),
            child: const Text('继续阅读'),
          ),
          brightness,
        ),
      );
      final text = find.text('继续阅读');
      final color = DefaultTextStyle.of(tester.element(text)).style.color!;
      final background = backgroundOf(tester, text);
      expect(contrast(color, background), greaterThanOrEqualTo(4.5));
      final icon = find.byKey(const ValueKey('reading-icon'));
      expect(icon, findsOneWidget);
      expect(
        contrast(IconTheme.of(tester.element(icon)).color!, background),
        greaterThanOrEqualTo(4.5),
      );
    });
  }

  testWidgets('同一个尺寸档位的文字、图标与输入框对齐', (tester) async {
    await tester.pumpWidget(
      app(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final size in UiControlSize.values)
              Row(
                children: [
                  UiButton.outline(
                    key: ValueKey(('button', size)),
                    size: size,
                    onPressed: () {},
                    child: const Text('搜索'),
                  ),
                  UiIconButton.ghost(
                    key: ValueKey(('icon', size)),
                    size: size,
                    onPressed: () {},
                    icon: const Icon(Icons.search),
                  ),
                  Expanded(
                    child: UiInput(
                      key: ValueKey(('field', size)),
                      controlSize: size,
                      placeholder: const Text('搜索漫画'),
                    ),
                  ),
                ],
              ),
          ],
        ),
        Brightness.light,
      ),
    );

    for (final (size, height) in [
      (UiControlSize.compact, 32.0),
      (UiControlSize.regular, 36.0),
      (UiControlSize.prominent, 44.0),
    ]) {
      final button = tester.getRect(find.byKey(ValueKey(('button', size))));
      final icon = tester.getRect(find.byKey(ValueKey(('icon', size))));
      final editable = find.descendant(
        of: find.byKey(ValueKey(('field', size))),
        matching: find.byType(EditableText),
      );
      final container = InputDecorator.containerOf(tester.element(editable))!;
      final field = container.localToGlobal(Offset.zero) & container.size;
      expect(button.height, height);
      expect(icon.size, Size.square(height));
      expect(field.height, height);
      expect(button.center.dy, icon.center.dy);
      expect(button.center.dy, field.center.dy);
    }
  });

  testWidgets('悬停和点击覆盖按钮内距，键盘焦点不改变布局', (tester) async {
    final focusManager = FocusManager.instance;
    final strategy = focusManager.highlightStrategy;
    focusManager.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => focusManager.highlightStrategy = strategy);
    var presses = 0;
    const key = ValueKey('row-action');
    await tester.pumpWidget(
      app(
        UiButton.ghost(
          key: key,
          width: double.infinity,
          expands: true,
          mainAxisAlignment: MainAxisAlignment.start,
          onPressed: () => presses++,
          child: const Text('打开漫画'),
        ),
        Brightness.dark,
      ),
    );
    final button = find.byKey(key);
    final label = find.text('打开漫画');
    final bounds = tester.getRect(button);
    expect(tester.getTopLeft(label).dx - bounds.left, 12);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final outline = tester.widget<FFocusedOutline>(
      find.descendant(of: button, matching: find.byType(FFocusedOutline)),
    );
    expect(outline.focused, isTrue);
    expect(tester.getRect(button), bounds);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(presses, 1);

    final padding = Offset(bounds.left + 3, bounds.center.dy);
    final idle = backgroundOf(tester, label);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(padding);
    await tester.pumpAndSettle();
    expect(backgroundOf(tester, label), isNot(idle));
    expect(tester.getRect(button), bounds);
    await mouse.down(padding);
    await mouse.up();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();

    expect(presses, 2);
  });

  testWidgets('自定义底色的按钮在鼠标悬停和按下时均有反馈', (tester) async {
    const tinted = Color(0xFFD5D9E1);
    const explicitHover = Color(0xFFCDD5E5);
    var presses = 0;
    await tester.pumpWidget(
      app(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, background, hover) in [
              ('透明按钮', Colors.transparent, null),
              ('有底色的按钮', tinted, null),
              ('指定悬停色', tinted, explicitHover),
            ])
              UiButton.ghost(
                backgroundColor: background,
                hoverBackgroundColor: hover,
                onPressed: () => presses++,
                child: Text(label),
              ),
          ],
        ),
        Brightness.light,
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    for (final label in ['透明按钮', '有底色的按钮', '指定悬停色']) {
      final text = find.text(label);
      final idle = backgroundOf(tester, text);
      final center = tester.getCenter(text);
      await mouse.moveTo(center);
      await tester.pumpAndSettle();
      final hover = backgroundOf(tester, text);
      expect(hover, isNot(idle));
      if (label == '指定悬停色') expect(hover, explicitHover);

      await mouse.down(center);
      await tester.pumpAndSettle();
      expect(backgroundOf(tester, text), hover);
      await mouse.up();
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(backgroundOf(tester, text), idle);
    }
    expect(presses, 3);
  });

  testWidgets('封面上的白色收藏图标使用传入的深色背景', (tester) async {
    await tester.pumpWidget(
      app(
        UiIconButton.ghost(
          onPressed: () {},
          backgroundColor: Colors.black.withValues(alpha: 0.6),
          hoverBackgroundColor: Colors.black.withValues(alpha: 0.8),
          icon: const AppHeartIcon(filled: true, color: Colors.white),
        ),
        Brightness.light,
      ),
    );
    final icon = find.byType(AppHeartIcon);
    final background = Color.alphaBlend(
      backgroundOf(tester, icon),
      Colors.white,
    );
    expect(contrast(Colors.white, background), greaterThanOrEqualTo(4.5));
  });
}
