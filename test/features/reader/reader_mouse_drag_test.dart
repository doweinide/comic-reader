import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/reader/presentation/reader_scroll_physics.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/zoomable_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_bookmark_drag.dart';
import 'package:flutter_starter/shared/shortcuts/app_shortcuts.dart';
import 'package:flutter_starter/shared/widgets/secondary_touch_gesture.dart';

import '../../helpers/forui_test_app.dart';

class _DragController extends ReaderController {
  _DragController(this.config);

  final ReaderConfig config;
  bool _fromViewport = false;

  @override
  ReaderSession build() => ReaderSession(
    chapters: const [
      Chapter(id: 1, comicId: 1, title: '拖动测试', path: '/comic', sortKey: '1'),
    ],
    chapterIndex: 0,
    pages: [for (var i = 0; i < 12; i++) PageEntry(index: i, name: '$i.png')],
    pageIndex: 4,
    renderWindowStart: 0,
    renderWindowEnd: 11,
    config: config,
  );

  @override
  bool get pageChangeFromViewport => _fromViewport;

  @override
  void syncViewportPage(int pageIndex) {
    _fromViewport = true;
    state = state.copyWith(pageIndex: pageIndex);
  }

  @override
  void commitCurrentPage() {}

  @override
  void warmScrollAhead(
    int center, {
    required bool backward,
    bool light = true,
  }) {}

  @override
  void warmViewportAhead(int center, {required bool backward}) {}
}

void main() {
  final desktopPlatforms = TargetPlatformVariant({
    TargetPlatform.macOS,
    TargetPlatform.windows,
  });
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
  );

  test(
    'mouse fixture is a decodable image, so error UI cannot replace the gesture target',
    () async {
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 1);
      expect(frame.image.height, 1);
      frame.image.dispose();
      codec.dispose();
    },
  );

  Future<ProviderContainer> pumpReader(
    WidgetTester tester, {
    ReaderMode mode = ReaderMode.continuous,
    void Function(ScrollNotification)? onScroll,
    AppShortcutSettings shortcuts = const AppShortcutSettings(),
  }) async {
    final container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(
          () => _DragController(
            ReaderConfig(mode: mode, direction: ReadingDirection.ltr),
          ),
        ),
        pageBytesProvider.overrideWith((ref, key) async => png),
        pageDimensionsProvider.overrideWith(
          (ref, key) async => const Size(800, 600),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: AppShortcutScope(
          settings: shortcuts,
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  onScroll?.call(notification);
                  return false;
                },
                child: const ReaderContent(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  ScrollPosition position(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;

  Future<void> mouseDrag(WidgetTester tester, Offset from, Offset delta) async {
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(delta / 20);
      await tester.pump(const Duration(milliseconds: 25));
    }
    await gesture.up();
  }

  Future<void> finishReader(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    // 连续列表会延迟 120ms 预热；卸载后推进计时器，验证其安全退出。
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
  }

  testWidgets(
    '手机斜拖只走原生滚动，不补发位移或延后一帧跳动',
    (tester) async {
      var nativeDistance = 0.0;
      await pumpReader(
        tester,
        onScroll: (notification) {
          if (notification is ScrollUpdateNotification) {
            expect(notification.dragDetails, isNotNull);
            nativeDistance += notification.scrollDelta!;
          }
        },
      );
      final start = position(tester).pixels;
      final gesture = await tester.startGesture(const Offset(400, 300));
      for (var i = 0; i < 10; i++) {
        final before = position(tester).pixels;
        await gesture.moveBy(const Offset(10, -1));
        final afterMove = position(tester).pixels;
        expect(afterMove - before, inInclusiveRange(0, 1));
        await tester.pump(const Duration(milliseconds: 16));
        expect(position(tester).pixels, closeTo(afterMove, 0.1));
      }
      expect(position(tester).pixels - start, closeTo(nativeDistance, 0.1));
      await gesture.up();
      await finishReader(tester);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    '手机连续慢拖逐帧跟手，反向移动不滞后一帧',
    (tester) async {
      var nativeUpdates = 0;
      await pumpReader(
        tester,
        onScroll: (notification) {
          if (notification is ScrollUpdateNotification &&
              notification.dragDetails != null) {
            nativeUpdates++;
          }
        },
      );
      for (var session = 0; session < 3; session++) {
        final gesture = await tester.startGesture(const Offset(400, 300));
        // 先越过原生拖动阈值，随后用小位移检查同帧跟手。
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 16));
        for (final dy in [-2.0, -3.0, -2.0, 2.0, 3.0, -4.0]) {
          final before = position(tester).pixels;
          await gesture.moveBy(Offset(0, dy));
          expect(position(tester).pixels, closeTo(before - dy, 0.1));
          await tester.pump(const Duration(milliseconds: 16));
          expect(position(tester).pixels, closeTo(before - dy, 0.1));
        }
        await gesture.up();
        await tester.pumpAndSettle();
      }
      expect(nativeUpdates, greaterThanOrEqualTo(18));
      await finishReader(tester);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    '手机不均匀触摸采样在重采样后逐帧匀速滚动',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpReader(tester);
      final binding = tester.binding;
      final oldEnabled = binding.resamplingEnabled;
      final oldOffset = binding.samplingOffset;
      addTearDown(() {
        binding.resamplingEnabled = oldEnabled;
        binding.samplingOffset = oldOffset;
      });
      binding.resamplingEnabled = true;
      binding.samplingOffset = const Duration(milliseconds: -8);
      final epoch = Duration(
        milliseconds: binding.clock.now().millisecondsSinceEpoch,
      );
      ui.PointerData sample(ui.PointerChange change, int milliseconds) =>
          ui.PointerData(
            viewId: tester.view.viewId,
            change: change,
            timeStamp: epoch + Duration(milliseconds: milliseconds),
            physicalX: 400,
            physicalY: 450 - milliseconds.toDouble(),
          );
      binding.platformDispatcher.onPointerDataPacket!(
        ui.PointerDataPacket(
          data: [
            sample(ui.PointerChange.add, 0),
            sample(ui.PointerChange.down, 0),
            for (final time in [
              6,
              21,
              28,
              47,
              61,
              80,
              97,
              110,
              128,
              145,
              160,
              176,
              194,
              211,
              230,
              250,
              270,
              290,
              310,
            ])
              sample(ui.PointerChange.move, time),
            sample(ui.PointerChange.up, 330),
            sample(ui.PointerChange.remove, 330),
          ],
        ),
      );
      for (var frame = 0; frame < 18; frame++) {
        final before = position(tester).pixels;
        binding.scheduleFrame();
        await tester.pump(const Duration(milliseconds: 16));
        if (frame >= 5) {
          expect(position(tester).pixels - before, closeTo(16, 0.1));
        }
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(readerDragActive.value, isFalse);
      binding.resamplingEnabled = false;
      // Disabling alone does not flush the resampler's timer.
      binding.handlePointerEvent(const PointerRemovedEvent(pointer: 99));
      await tester.pumpAndSettle();
      await finishReader(tester);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    '手机连续模式捏合后可滚动且横拖仍可平移，卸载释放冻结',
    (tester) async {
      await pumpReader(tester);
      final first = await tester.startGesture(
        const Offset(340, 300),
        pointer: 1,
      );
      final second = await tester.startGesture(
        const Offset(460, 300),
        pointer: 2,
      );
      expect(readerListScrollFrozen.value, isTrue);
      await first.moveTo(const Offset(290, 300));
      await second.moveTo(const Offset(510, 300));
      await tester.pump();
      await second.up();
      expect(readerDragActive.value, isTrue);
      await first.up();
      expect(readerDragActive.value, isFalse);
      await tester.pumpAndSettle();
      final zoomed = tester
          .widgetList<InteractiveViewer>(find.byType(InteractiveViewer))
          .firstWhere(
            (v) => v.transformationController!.value.getMaxScaleOnAxis() > 1.1,
          );
      final matrix = zoomed.transformationController!;
      final scale = matrix.value.getMaxScaleOnAxis();
      expect(readerListScrollFrozen.value, isFalse);
      final zoomBeforeSelection = matrix.value.clone();
      final listBeforeSelection = position(tester).pixels;
      final hold = await tester.startGesture(const Offset(400, 300));
      await tester.pump(secondaryTouchHoldDuration);
      await hold.moveBy(const Offset(-80, -70));
      await tester.pump();
      expect(matrix.value, zoomBeforeSelection);
      expect(position(tester).pixels, closeTo(listBeforeSelection, .1));
      final selection = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.foregroundPainter)
          .whereType<ReaderBookmarkDragPainter>()
          .singleWhere((paint) => paint.drag.origin != null);
      expect(selection.drag.highlights, hasLength(1));
      await hold.cancel();
      await tester.pumpAndSettle();
      expect(selection.drag.origin, isNull);
      final x = matrix.value.getTranslation().x;
      await tester.dragFrom(const Offset(400, 300), const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(matrix.value.getTranslation().x, lessThan(x - 50));
      for (final dy in [-160.0, 160.0, -160.0]) {
        final before = position(tester).pixels;
        await tester.dragFrom(const Offset(400, 300), Offset(0, dy));
        await tester.pumpAndSettle();
        expect((position(tester).pixels - before) * -dy.sign, greaterThan(100));
      }
      expect(matrix.value.getMaxScaleOnAxis(), closeTo(scale, 0.001));
      await finishReader(tester);
      expect(readerListScrollFrozen.value, isFalse);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('画面停稳后鼠标拖动主动请求帧，并走原生滚动', (tester) async {
    var nativeUpdates = 0;
    await pumpReader(
      tester,
      onScroll: (notification) {
        if (notification is ScrollUpdateNotification &&
            notification.dragDetails != null) {
          nativeUpdates++;
        }
      },
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
    final before = position(tester).pixels;
    final gesture = await tester.startGesture(
      const Offset(400, 400),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, -60));
    await gesture.moveBy(const Offset(0, -60));
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(position(tester).pixels, greaterThan(before + 40));
    expect(nativeUpdates, greaterThan(0));
    await gesture.up();
    await tester.pumpAndSettle();
    await finishReader(tester);
  }, variant: desktopPlatforms);

  testWidgets('修改阅读页滚轮组合后，新组合独占缩放，旧组合滚动列表', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final shortcuts = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
      ],
    );
    addTearDown(shortcuts.dispose);
    final platform = defaultTargetPlatform;
    await shortcuts
        .read(appShortcutsProvider.notifier)
        .setBinding(
          AppShortcut.readerZoomWheel,
          const AppShortcutBinding(shift: true),
          platform: platform,
        );
    await pumpReader(tester, shortcuts: shortcuts.read(appShortcutsProvider));
    final oldModifier = platform == TargetPlatform.macOS
        ? LogicalKeyboardKey.altLeft
        : LogicalKeyboardKey.controlLeft;

    Future<void> scrollWith(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(key);
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: Offset(400, 300),
          scrollDelta: Offset(0, -150),
        ),
      );
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
    }

    final zoomed = find.byWidgetPredicate(
      (widget) => widget is InteractiveViewer && widget.panEnabled,
    );
    final before = position(tester).pixels;
    await scrollWith(oldModifier);
    expect(position(tester).pixels, lessThan(before - 100));
    expect(zoomed, findsNothing);

    final beforeZoom = position(tester).pixels;
    await scrollWith(LogicalKeyboardKey.shiftLeft);
    expect(position(tester).pixels, closeTo(beforeZoom, .1));
    expect(zoomed, findsOneWidget);
    await finishReader(tester);
  }, variant: desktopPlatforms);

  testWidgets('鼠标连续多段拖动和反向拖动均响应', (tester) async {
    final container = await pumpReader(tester);
    for (final dy in [-150.0, -150.0, 150.0, -150.0]) {
      final before = position(tester).pixels;
      await mouseDrag(tester, const Offset(400, 300), Offset(0, dy));
      await tester.pumpAndSettle();
      expect((position(tester).pixels - before) * -dy.sign, greaterThan(100));
      expect(container.read(readerControllerProvider).menuVisible, isFalse);
    }
    await finishReader(tester);
  }, variant: desktopPlatforms);

  testWidgets('单页模式支持鼠标拖动翻页', (tester) async {
    final container = await pumpReader(tester, mode: ReaderMode.single);
    await mouseDrag(tester, const Offset(650, 300), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(container.read(readerControllerProvider).pageIndex, 5);
    await finishReader(tester);
  }, variant: desktopPlatforms);

  testWidgets('放大后细步鼠标平移只移动图片，普通滚轮仍滚动列表', (tester) async {
    await pumpReader(tester);
    final platform = Theme.of(
      tester.element(find.byType(ReaderContent)),
    ).platform;
    final zoomModifier = platform == TargetPlatform.macOS
        ? LogicalKeyboardKey.altLeft
        : LogicalKeyboardKey.controlLeft;
    final beforeZoom = position(tester).pixels;
    await tester.sendKeyDownEvent(zoomModifier);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(400, 300),
        scrollDelta: Offset(0, -150),
      ),
    );
    await tester.sendKeyUpEvent(zoomModifier);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, closeTo(beforeZoom, .1));
    final viewer = tester.widget<InteractiveViewer>(
      find.byWidgetPredicate(
        (widget) => widget is InteractiveViewer && widget.panEnabled,
      ),
    );
    final matrix = viewer.transformationController!;
    final before = matrix.value.getTranslation().y;
    final listBefore = position(tester).pixels;
    final gesture = await tester.startGesture(
      const Offset(400, 300),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, -1.5));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 16));
    expect(matrix.value.getTranslation().y, lessThan(before - 20));
    expect(position(tester).pixels, closeTo(listBefore, 0.1));
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(400, 300),
        scrollDelta: Offset(0, 100),
      ),
    );
    await tester.pumpAndSettle();
    expect(position(tester).pixels, greaterThan(listBefore + 50));

    // 回到 1x 后释放平移优先权，后续鼠标拖动重新进入列表。
    final beforeReset = position(tester).pixels;
    await tester.sendKeyDownEvent(zoomModifier);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(400, 300),
        scrollDelta: Offset(0, 1000),
      ),
    );
    await tester.sendKeyUpEvent(zoomModifier);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, closeTo(beforeReset, .1));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is InteractiveViewer && widget.panEnabled,
      ),
      findsNothing,
    );
    final restored = position(tester).pixels;
    await mouseDrag(tester, const Offset(400, 300), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(position(tester).pixels, greaterThan(restored + 100));
    await finishReader(tester);
    expect(find.byType(ZoomableImage), findsNothing);
  }, variant: desktopPlatforms);

  testWidgets('滚轮离开放大页后，缓存中的旧页不阻挡下一页鼠标拖动', (tester) async {
    await pumpReader(tester);
    await tester.sendEventToBinding(
      const PointerHoverEvent(
        position: Offset(400, 300),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(400, 300),
        scrollDelta: Offset(0, -150),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is InteractiveViewer && widget.panEnabled,
      ),
      findsOneWidget,
    );
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(400, 300),
        scrollDelta: Offset(0, 450),
      ),
    );
    await tester.pumpAndSettle();
    // 放大页仍挂载在缓存中，但光标已位于下一张未缩放页。
    expect(
      find.byWidgetPredicate(
        (widget) => widget is InteractiveViewer && widget.panEnabled,
      ),
      findsOneWidget,
    );
    final before = position(tester).pixels;
    await mouseDrag(tester, const Offset(400, 300), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(position(tester).pixels, greaterThan(before + 100));
    await finishReader(tester);
  }, variant: desktopPlatforms);

  for (final mode in [ReaderMode.single, ReaderMode.continuous]) {
    testWidgets('右键长按在 ${mode.name} 实际阅读面板绘制选区，取消后留在原页', (tester) async {
      final container = await pumpReader(tester, mode: mode);
      final before = position(tester).pixels;
      final page = container.read(readerControllerProvider).displayPageIndex;
      final gesture = await tester.startGesture(
        const Offset(380, 280),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 40));
      await gesture.moveBy(const Offset(88, 52));
      await tester.pump();
      List<ReaderBookmarkDrag> active() => [
        for (final widget in tester.widgetList<CustomPaint>(
          find.byType(CustomPaint),
        ))
          if (widget.foregroundPainter case ReaderBookmarkDragPainter(
            :final drag,
          ))
            if (drag.origin != null) drag,
      ];
      expect(active(), hasLength(1));
      expect(active().single.highlights.single.width, closeTo(88, .01));
      expect(active().single.highlights.single.height, closeTo(52, .01));
      expect(readerDragActive.value, isFalse);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(active(), isEmpty);
      expect(position(tester).pixels, closeTo(before, .1));
      expect(container.read(readerControllerProvider).displayPageIndex, page);
      await finishReader(tester);
    }, variant: desktopPlatforms);
  }
  testWidgets('放大图像上按下右键立即框选，图像与列表保持原位', (tester) async {
    await pumpReader(tester);
    const origin = Offset(400, 300);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      const PointerScrollEvent(position: origin, scrollDelta: Offset(0, -150)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final viewer = tester.widget<InteractiveViewer>(
      find.byWidgetPredicate((w) => w is InteractiveViewer && w.panEnabled),
    );
    final transform = viewer.transformationController!;
    final before = transform.value.clone();
    final scrollBefore = position(tester).pixels;
    final drag = await tester.startGesture(
      origin,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await drag.moveBy(const Offset(-34, -28));
    await tester.pump(const Duration(milliseconds: 8));
    await drag.moveBy(const Offset(-40, -30));
    await tester.pump();
    expect(transform.value, before, reason: '框选时画面跟随了右键平移');
    final highlights = [
      for (final paint in tester.widgetList<CustomPaint>(
        find.byType(CustomPaint),
      ))
        if (paint.foregroundPainter case ReaderBookmarkDragPainter(:final drag))
          ...drag.highlights,
    ];
    expect(highlights, hasLength(1));
    expect(highlights.single.width, closeTo(74, .01));
    expect(highlights.single.height, closeTo(58, .01));
    await drag.cancel();
    await tester.pumpAndSettle();
    expect(position(tester).pixels, closeTo(scrollBefore, .1));
    await finishReader(tester);
  }, variant: desktopPlatforms);

  testWidgets('右键拖动不移动漫画列表', (tester) async {
    await pumpReader(tester);
    final before = position(tester).pixels;
    final gesture = await tester.startGesture(
      const Offset(400, 300),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.moveBy(const Offset(0, -100));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveBy(const Offset(0, -100));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(position(tester).pixels, closeTo(before, 0.1));
    await finishReader(tester);
  }, variant: desktopPlatforms);
}
