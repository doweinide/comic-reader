import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/shared/providers/thumbnail_layout_provider.dart';
import 'package:flutter_starter/shared/providers/thumbnail_scale_provider.dart';
import 'package:flutter_starter/shared/shortcuts/app_shortcuts.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_gallery_layout.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_hover_preview.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_layout_control.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_resize_region.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_size_control.dart';

import '../helpers/forui_test_app.dart';
import '../helpers/overlay_semantics.dart';

void main() {
  test('各入口保留允许的布局、顺序与旧版默认值', () {
    for (final (modes, expected) in [
      (ThumbnailGalleryLayout.gallery, ['masonry', 'grid']),
      (ThumbnailGalleryLayout.pages, ['masonry', 'grid', 'list', 'full']),
      (ThumbnailGalleryLayout.listAndGrid, ['list', 'grid']),
    ]) {
      final saved = <String>[];
      final options = thumbnailLayoutOptions(
        modes: modes,
        selectedId: 'grid',
        onSelected: saved.add,
      );
      expect(options.where((mode) => mode.selected).single.id, 'grid');
      for (final option in options) {
        option.onPressed();
      }
      expect(saved, expected);
    }
    for (final key in [null, 'adaptive', 'fullPage', 'unknown']) {
      expect(
        ThumbnailGalleryLayout.fromGalleryPreference(key),
        ThumbnailGalleryLayout.masonry,
      );
    }
  });

  testWidgets('图库开关控制共用悬停浮框并即时收起', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageProvider.overrideWithValue(storage)],
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: Column(
              children: [
                const ThumbnailLayoutControl(
                  keyPrefix: 'covers',
                  hoverPreviewStorageKey: 'cover_scale',
                  layouts: [],
                ),
                PersistentThumbnailResizeRegion(
                  storageKey: 'cover_scale',
                  child: ThumbnailHoverPreview(
                    aspectRatio: 1,
                    contentIdentity: 1,
                    previewBuilder: (_, _) =>
                        const ColoredBox(color: Colors.red),
                    child: const SizedBox.square(
                      key: ValueKey('cover'),
                      dimension: 56,
                      child: ColoredBox(color: Colors.red),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(-1, -1));
    final cover = tester.getCenter(find.byKey(const ValueKey('cover')));
    await mouse.moveTo(cover);
    final popup = find.byKey(const ValueKey('thumbnail-hover-preview'));
    await tester.pump(const Duration(milliseconds: 999));
    expect(popup, findsNothing);
    await mouse.moveTo(const Offset(-1, -1));
    await tester.pump(const Duration(seconds: 1));
    expect(popup, findsNothing);
    await mouse.moveTo(cover);
    await tester.pump(const Duration(seconds: 1));
    expect(popup, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('covers-display-options')));
    await tester.pumpAndSettle();
    expect(find.text('1 秒'), findsOneWidget);
    await tester.tap(find.byTooltip('缩短等待时间'));
    await tester.pumpAndSettle();
    expect(find.text('0.5 秒'), findsOneWidget);
    expect(storage.getInt('thumbnail_hover_delay_ms'), 500);
    await tester.tap(find.byKey(const ValueKey('covers-display-options')));
    await tester.pumpAndSettle();
    await mouse.moveTo(const Offset(-1, -1));
    await mouse.moveTo(cover);
    await tester.pump(const Duration(milliseconds: 499));
    expect(popup, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(popup, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('covers-display-options')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('covers-show-hover-preview')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('covers-display-options')));
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
    await mouse.moveTo(const Offset(-1, -1));
    await mouse.moveTo(cover);
    await tester.pump(const Duration(seconds: 1));
    expect(popup, findsNothing);
    await mouse.removePointer();
  });

  test('填满宽度均分列间剩余空间，少量条目沿用整行列宽', () {
    final fixed = scaleThumbnailGrid(
      width: 572,
      defaultTileWidth: 180,
      gap: 12,
      scale: .5,
    );
    final fitted = scaleThumbnailGrid(
      width: 572,
      defaultTileWidth: 180,
      gap: 12,
      scale: .5,
      fitWidth: true,
    );
    expect(fixed, (columns: 5, tileWidth: 90.0));
    expect(fitted.columns, fixed.columns);
    expect(fitted.tileWidth * 5 + 4 * 12, closeTo(572, .0001));
    final sparse = thumbnailGallerySizing(572, 1, .5, fitWidth: true);
    final full = thumbnailGallerySizing(572, 21, .5, fitWidth: true);
    expect(sparse.columns, 1);
    expect(sparse.tileWidth, full.tileWidth);
    expect(thumbnailGallerySizing(60, 21, 2, fitWidth: true), (
      columns: 1,
      tileWidth: 60.0,
    ));
  });

  testWidgets('双指调整缩略图，松手保存，单指仍可滚动和点按', (tester) async {
    const storageKey = 'pinch_scale';
    const galleryKey = ValueKey('pinch-gallery');
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var selected = 0;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: PersistentThumbnailResizeRegion(
              storageKey: storageKey,
              child: ListView.builder(
                key: galleryKey,
                controller: scroll,
                itemExtent: 80,
                itemCount: 100,
                itemBuilder: (context, index) => ListTile(
                  title: Text('漫画 $index'),
                  onTap: () => selected = index,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('漫画 1'));
    expect(selected, 1);
    final gallery = find.byKey(galleryKey);
    final center = tester.getCenter(gallery);
    final first = await tester.startGesture(center - const Offset(40, 0));
    final second = await tester.startGesture(center + const Offset(40, 0));
    await first.moveBy(const Offset(-40, 0));
    await second.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(container.read(thumbnailScaleProvider(storageKey)), 2.0);
    expect(storage.getDouble(storageKey), isNull);
    expect(scroll.offset, 0);
    await first.up();
    await second.up();
    await tester.pump();
    expect(storage.getDouble(storageKey), 2.0);
    expect(selected, 1);
    await tester.drag(gallery, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));

    final beforeDrag = scroll.offset;
    final dragged = await tester.startGesture(center - const Offset(40, 0));
    await dragged.moveBy(const Offset(0, -48));
    await dragged.moveBy(const Offset(0, -24));
    await tester.pump();
    final beforePinch = scroll.offset;
    expect(beforePinch, greaterThan(beforeDrag));

    final added = await tester.startGesture(center + const Offset(40, 0));
    await dragged.moveBy(const Offset(36, 20));
    await added.moveBy(const Offset(-12, -8));
    await tester.pump();
    final pinchedScale = container.read(thumbnailScaleProvider(storageKey));
    expect(pinchedScale, lessThan(1.8));
    expect(scroll.offset, beforePinch);
    expect(storage.getDouble(storageKey), 2.0);
    await dragged.up();
    await added.up();
    await tester.pumpAndSettle();
    expect(storage.getDouble(storageKey), pinchedScale);
    expect(scroll.offset, beforePinch);
    expect(selected, 1);
  });

  for (final (platform, modifier, remapped) in [
    (TargetPlatform.macOS, LogicalKeyboardKey.altLeft, false),
    (TargetPlatform.windows, LogicalKeyboardKey.controlLeft, false),
    (TargetPlatform.windows, LogicalKeyboardKey.altLeft, true),
  ]) {
    final input = remapped ? '自定义' : '默认';
    testWidgets('${platform.name} $input组合滚轮缩放缩略图并阻止列表滚动', (tester) async {
      const storageKey = 'wheel_scale';
      const galleryKey = ValueKey('wheel-gallery');
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorage(await SharedPreferences.getInstance());
      final scale = thumbnailScaleProvider(storageKey);
      final container = ProviderContainer(
        overrides: [localStorageProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);
      if (remapped) {
        await container
            .read(appShortcutsProvider.notifier)
            .setBinding(
              AppShortcut.thumbnailZoomWheel,
              const AppShortcutBinding(alt: true),
              platform: platform,
            );
      }
      final scroll = ScrollController(initialScrollOffset: 200);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            home: AppShortcutScope(
              settings: container.read(appShortcutsProvider),
              child: Scaffold(
                body: PersistentThumbnailResizeRegion(
                  storageKey: storageKey,
                  child: ListView.builder(
                    key: galleryKey,
                    controller: scroll,
                    itemExtent: 80,
                    itemCount: 100,
                    itemBuilder: (_, index) => Text('漫画 $index'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      Future<void> wheel(double dy) => tester.sendEventToBinding(
        PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: tester.getCenter(find.byKey(galleryKey)),
          scrollDelta: Offset(0, dy),
        ),
      );

      await tester.sendKeyDownEvent(modifier);
      await wheel(-40);
      final raised = math.exp(40 / kDefaultMouseScrollToScaleFactor);
      expect(container.read(scale), closeTo(raised, .001));
      expect(scroll.offset, 200);
      expect(storage.getDouble(storageKey), isNull);
      await tester.pump(const Duration(milliseconds: 200));
      expect(storage.getDouble(storageKey), closeTo(raised, .001));
      await wheel(40);
      expect(container.read(scale), closeTo(1.0, .001));
      expect(scroll.offset, 200);
      await tester.sendKeyUpEvent(modifier);
      await wheel(40);
      expect(container.read(scale), closeTo(1.0, .001));
      expect(scroll.offset, 240);

      if (remapped) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await wheel(40);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(container.read(scale), closeTo(1.0, .001));
        expect(scroll.offset, 280);
      }

      // Closing the gallery immediately still saves its last previews.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(storage.getDouble(storageKey), closeTo(1.0, .001));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Ctrl 加减调整当前图库，后台和弹窗期间跳过', (tester) async {
    const galleryKey = 'current_scale';
    const hiddenKey = 'hidden_scale';
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    final headerFocus = FocusNode();
    addTearDown(headerFocus.dispose);
    final modalFocus = FocusNode();
    addTearDown(modalFocus.dispose);
    final nestedNavigator = GlobalKey<NavigatorState>();
    final rootNavigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: rootNavigator,
          home: Scaffold(
            body: Navigator(
              key: nestedNavigator,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => Column(
                  children: [
                    Focus(focusNode: headerFocus, child: const Text('标题栏')),
                    const PersistentThumbnailResizeRegion(
                      storageKey: galleryKey,
                      child: Text('当前图库'),
                    ),
                    const TickerMode(
                      enabled: false,
                      child: PersistentThumbnailResizeRegion(
                        storageKey: hiddenKey,
                        child: Text('后台图库'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    headerFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(headerFocus.hasPrimaryFocus, isTrue);
    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await ctrl(LogicalKeyboardKey.equal);
    expect(storage.getDouble(galleryKey), 1.25);
    expect(storage.getDouble(hiddenKey), isNull);
    rootNavigator.currentState!.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: Focus(focusNode: modalFocus, child: const Text('上层页面')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    modalFocus.requestFocus();
    await tester.pump();
    await ctrl(LogicalKeyboardKey.equal);
    expect(storage.getDouble(galleryKey), 1.25);
    rootNavigator.currentState!.pop();
    await tester.pumpAndSettle();
    await ctrl(LogicalKeyboardKey.numpadSubtract);
    expect(storage.getDouble(galleryKey), 1.0);
    expect(storage.getDouble(hiddenKey), isNull);
  });

  testWidgets('鼠标移过缩放按钮时，辅助功能可以按提示名称调整缩略图', (tester) async {
    final saved = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: Center(
            child: ThumbnailSizeControl(
              scale: 1,
              onChanged: (_) {},
              onChangeEnd: saved.add,
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    for (final tooltip in ['缩小缩略图', '放大缩略图']) {
      await mouse.moveTo(tester.getCenter(find.byTooltip(tooltip)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel(tooltip), findsOne);
      expectOverlaySemanticsConnected(tester);
      tester.semantics.tap(
        find.semantics.byPredicate((n) => n.tooltip == tooltip),
      );
    }
    expect(saved, [.75, 1.25]);
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('缩略图弹层在窄屏大字下保存所选布局和大小，各区域偏好独立', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(300, 540);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    final mode = thumbnailLayoutProvider('cover_layout');
    final scale = thumbnailScaleProvider('cover_scale');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.7)),
            child: withForuiTheme(context, child),
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: Consumer(
                builder: (_, ref, _) {
                  final selected = ref.watch(mode) ?? 'grid';
                  return ThumbnailLayoutControl(
                    keyPrefix: 'covers',
                    hoverPreviewStorageKey: 'cover_scale',
                    fitWidthStorageKey: selected == 'list'
                        ? null
                        : 'cover_scale',
                    layouts: [
                      for (final (id, label, icon) in [
                        ('grid', '封面网格', AppIcons.grid),
                        ('compact', '紧凑网格', AppIcons.masonry),
                        ('list', '列表', AppIcons.list),
                      ])
                        (
                          id: id,
                          label: label,
                          icon: icon,
                          selected: selected == id,
                          onPressed: () => ref.read(mode.notifier).save(id),
                        ),
                    ],
                    thumbnailSize: const PersistentThumbnailSizeControl(
                      storageKey: 'cover_scale',
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('covers-display-options')));
    await tester.pumpAndSettle();

    expect(find.text('布局方式'), findsOneWidget);
    expect(find.text('按漫画分组'), findsNothing);
    final fitWidth = thumbnailFitWidthProvider('cover_scale');
    expect(container.read(fitWidth), isFalse);
    final fitToggle = find.byKey(const ValueKey('covers-fit-width-toggle'));
    await tester.ensureVisible(fitToggle);
    await tester.tap(fitToggle);
    await tester.pumpAndSettle();
    expect(container.read(fitWidth), isTrue);
    expect(container.read(thumbnailFitWidthProvider('other_scale')), isFalse);
    container.invalidate(fitWidth);
    expect(container.read(fitWidth), isTrue);
    final hover = thumbnailHoverPreviewProvider('cover_scale');
    final hoverToggle = find.byKey(const ValueKey('covers-show-hover-preview'));
    expect(container.read(hover), isTrue);
    await tester.ensureVisible(hoverToggle);
    await tester.tap(hoverToggle);
    await tester.pumpAndSettle();
    container.invalidate(hover);
    expect(container.read(hover), isFalse);
    expect(
      container.read(thumbnailHoverPreviewProvider('other_scale')),
      isTrue,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('covers-layout-list')),
    );
    await tester.tap(find.byKey(const ValueKey('covers-layout-list')));
    await tester.pumpAndSettle();
    expect(fitToggle, findsNothing);
    expect(hoverToggle, findsOneWidget);
    await tester.tap(find.byTooltip('放大缩略图'));
    await tester.pumpAndSettle();

    expect(container.read(mode), 'list');
    expect(container.read(scale), 1.25);
    expect(container.read(thumbnailLayoutProvider('other_layout')), isNull);
    expect(container.read(thumbnailScaleProvider('other_scale')), 1.0);
    expect(storage.getString('cover_layout'), 'list');
    expect(storage.getDouble('cover_scale'), 1.25);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
