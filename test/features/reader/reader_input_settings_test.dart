import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_gesture.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_keyboard.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reading_settings_page.dart';
import 'package:flutter_starter/features/reader/presentation/settings/gesture_row.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/features/reader/presentation/reader_key_bindings.dart';
import 'package:flutter_starter/features/reader/presentation/settings/reader_input_settings.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/keyboard_shortcuts.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/tap_zones.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/reader_bookmark_cover.dart';

class _InputController extends ReaderController {
  _InputController(this.config);
  final ReaderConfig config;
  final actions = <ReaderAction>[];
  final favorites = <int>[];

  @override
  ReaderSession build() => ReaderSession(
    chapters: const [
      Chapter(id: 1, comicId: 2, title: '一', path: '/c', sortKey: '1'),
    ],
    pages: const [
      PageEntry(index: 0, name: '0'),
      PageEntry(index: 1, name: '1'),
    ],
    config: config,
    chapterIndex: 0,
  );

  @override
  Future<bool?> executeAction(ReaderAction action) async {
    actions.add(action);
    return null;
  }

  @override
  Future<List<Bookmark>> bookmarksAt(
    int comicId,
    int chapterId,
    int page,
  ) async => const [];

  @override
  Future<void> setFavoritePageAt({
    required int comicId,
    required int chapterId,
    required int pageIndex,
    required bool favorite,
    Bookmark? restoreBookmark,
  }) async {
    favorites.add(pageIndex);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('RTL 只对调前后翻页，镜像两次恢复原动作', () {
    for (final action in ReaderAction.values) {
      expect(action.forDirection(isRtl: false), action);
      final mirrored = action.forDirection(isRtl: true);
      expect(mirrored.forDirection(isRtl: true), action);
      if (action != ReaderAction.nextPage &&
          action != ReaderAction.previousPage) {
        expect(mirrored, action);
      }
    }
    expect(
      ReaderAction.nextPage.forDirection(isRtl: true),
      ReaderAction.previousPage,
    );
  });

  test('旧三区与双击迁移保持，新映射完整往返保存', () {
    expect(
      GestureMapping.fromJson({'doubleTap': 'toggleZoom'}).doubleTap,
      ReaderAction.none,
    );
    const mapping = GestureMapping(
      layout: TapZoneLayout.six,
      leftBoundary: 0.2,
      rightBoundary: 0.7,
      rowBoundary: 0.4,
      tapTopCenter: ReaderAction.nextChapter,
      tapBottomCenter: ReaderAction.favoritePage,
      doubleTap: ReaderAction.toggleZoom,
      longPress: ReaderAction.toggleMenu,
      longPressMenu: false,
    );
    final restored = GestureMapping.fromJson(mapping.toJson());
    expect(restored.toJson(), mapping.toJson());
    expect(restored.zoneAt(0.3, 0.2), TapZone.topCenter);
    expect(restored.zoneAt(0.3, 0.5), TapZone.bottomCenter);
    expect(const GestureMapping().zoneAt(0.32, 0.9), TapZone.left);
    expect(const GestureMapping().zoneAt(0.5, 0.9), TapZone.center);
  });

  test('坏分界与键位配置降级，重复组合保留最后一次', () {
    final mapping = GestureMapping.fromJson({
      'leftBoundary': double.nan,
      'rightBoundary': -1,
      'rowBoundary': double.infinity,
    });
    expect(mapping.leftBoundary, 0.33);
    expect(mapping.rightBoundary, closeTo(0.43, 0.0001));
    expect(mapping.rowBoundary, 0.5);
    final keyboard = ReaderKeyboardMapping.fromJson({
      'overrides': [
        {'keyId': -1, 'action': 'nextPage'},
        {'keyId': 10, 'action': 'invalid'},
        {'keyId': 20, 'action': 'nextPage'},
        {'keyId': 20, 'action': 'previousChapter'},
        'invalid',
      ],
    });
    expect(keyboard.overrides.length, 1);
    expect(keyboard.overrides.single.action, ReaderAction.previousChapter);
  });

  test('全局与漫画偏好真实持久化并保持隔离', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = ReaderConfigLocalDataSource(db);
    final config = ReaderConfig(
      gestures: const GestureMapping(
        layout: TapZoneLayout.six,
        leftBoundary: 0.2,
        tapTopRight: ReaderAction.nextChapter,
      ),
      keyboard: ReaderKeyboardMapping(
        overrides: [
          ReaderKeyBinding(
            keyId: LogicalKeyboardKey.keyN.keyId,
            action: ReaderAction.nextChapter,
            control: true,
          ),
        ],
      ),
    );
    await store.save(config);
    await store.save(const ReaderConfig(), comicId: 7);
    final reloadedStore = ReaderConfigLocalDataSource(db);
    expect((await reloadedStore.load()).toJson(), config.toJson());
    expect(
      (await reloadedStore.load(comicId: 7)).gestures.layout,
      TapZoneLayout.three,
    );
  });

  Future<_InputController> pumpReader(
    WidgetTester tester,
    ReaderConfig config, {
    Widget? child,
  }) async {
    final controller = _InputController(config);
    final container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(() => controller),
        pageBytesProvider.overrideWith(
          (ref, key) async => readerBookmarkPagePng,
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: KeyboardShortcuts(
              child:
                  child ??
                  TapZones(
                    pageAtPosition: (_, _) => 1,
                    child: const SizedBox.expand(
                      child: ColoredBox(color: Colors.black),
                    ),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  for (final rtl in [false, true]) {
    testWidgets('六区位置与翻页镜像 rtl=$rtl', (tester) async {
      final controller = await pumpReader(
        tester,
        ReaderConfig(
          direction: rtl ? ReadingDirection.rtl : ReadingDirection.ltr,
          gestures: const GestureMapping(
            layout: TapZoneLayout.six,
            leftBoundary: 0.2,
            rightBoundary: 0.7,
            rowBoundary: 0.4,
            tapTopLeft: ReaderAction.previousPage,
            tapTopCenter: ReaderAction.previousChapter,
            tapTopRight: ReaderAction.nextChapter,
            tapBottomLeft: ReaderAction.nextPage,
            tapBottomCenter: ReaderAction.toggleMenu,
            tapBottomRight: ReaderAction.none,
          ),
        ),
      );
      for (final offset in [
        const Offset(80, 120),
        const Offset(320, 120),
        const Offset(720, 120),
        const Offset(80, 480),
        const Offset(320, 480),
        const Offset(720, 480),
      ]) {
        await tester.tapAt(offset);
        await tester.pump(kDoubleTapTimeout);
        await tester.pumpAndSettle();
      }
      expect(controller.actions, [
        rtl ? ReaderAction.nextPage : ReaderAction.previousPage,
        ReaderAction.previousChapter,
        ReaderAction.nextChapter,
        rtl ? ReaderAction.previousPage : ReaderAction.nextPage,
        ReaderAction.toggleMenu,
        ReaderAction.none,
      ]);
    });
  }

  testWidgets(
    '手机自定义双击动作优先于默认书签框选',
    (tester) async {
      final controller = await pumpReader(
        tester,
        const ReaderConfig(
          gestures: GestureMapping(doubleTap: ReaderAction.toggleZoom),
        ),
      );
      const point = Offset(600, 200);
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 80));
      expect(controller.actions, isEmpty);
      await tester.tapAt(point);
      await tester.pumpAndSettle();
      expect(controller.actions, [ReaderAction.toggleZoom]);
      expect(find.text('拖动划出书签选区'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('自定义长按执行映射，松手不再触发单击', (tester) async {
    final controller = await pumpReader(
      tester,
      const ReaderConfig(
        gestures: GestureMapping(
          longPressMenu: false,
          longPress: ReaderAction.nextChapter,
        ),
      ),
    );
    final gesture = await tester.startGesture(const Offset(400, 300));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.actions, [ReaderAction.nextChapter]);
    expect(find.text('添加第 2 页书签'), findsNothing);
  });

  testWidgets('长按喜欢命中具体物理页，右键保留页面菜单', (tester) async {
    final controller = await pumpReader(
      tester,
      const ReaderConfig(gestures: GestureMapping(longPressMenu: false)),
    );
    final gesture = await tester.startGesture(const Offset(600, 300));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.up();
    await confirmReaderBookmarkCover(tester);
    expect(controller.favorites, [1]);
    await tester.tapAt(
      const Offset(400, 100),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('添加第 2 页书签'), findsOneWidget);
  });

  testWidgets('多指缩放不触发长按动作', (tester) async {
    final controller = await pumpReader(
      tester,
      const ReaderConfig(
        gestures: GestureMapping(
          longPressMenu: false,
          longPress: ReaderAction.nextChapter,
        ),
      ),
    );
    final one = await tester.startGesture(const Offset(300, 200), pointer: 1);
    final two = await tester.startGesture(const Offset(500, 200), pointer: 2);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await one.up();
    await two.up();
    await tester.pumpAndSettle();
    expect(controller.actions, isEmpty);
  });

  testWidgets('默认按键随方向镜像，覆盖和精确组合直接执行', (tester) async {
    final controller = await pumpReader(
      tester,
      ReaderConfig(
        direction: ReadingDirection.rtl,
        keyboard: ReaderKeyboardMapping(
          overrides: [
            ReaderKeyBinding(
              keyId: LogicalKeyboardKey.arrowLeft.keyId,
              action: ReaderAction.previousChapter,
            ),
            ReaderKeyBinding(
              keyId: LogicalKeyboardKey.keyN.keyId,
              action: ReaderAction.nextChapter,
              control: true,
            ),
            ReaderKeyBinding(
              keyId: LogicalKeyboardKey.space.keyId,
              action: ReaderAction.none,
            ),
          ],
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(controller.actions, [
      ReaderAction.previousChapter,
      ReaderAction.previousPage,
      ReaderAction.nextChapter,
    ]);
  });

  testWidgets('输入框与对话框持有焦点时不触发翻页', (tester) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    final controller = await pumpReader(
      tester,
      const ReaderConfig(),
      child: Column(
        children: [
          TextField(controller: text),
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const AlertDialog(content: Text('模态')),
              ),
              child: const Text('打开'),
            ),
          ),
        ],
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(controller.actions, isEmpty);
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(controller.actions, isEmpty);
  });

  testWidgets('设置界面捕获组合并输出可执行键位', (tester) async {
    var mapping = const ReaderKeyboardMapping();
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => SingleChildScrollView(
              child: ReaderKeyboardSettings(
                mapping: mapping,
                isRtl: false,
                onChanged: (value) => setState(() => mapping = value),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('添加组合键'));
    await tester.tap(find.text('添加组合键'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(mapping.overrides.single.shift, isTrue);
    expect(mapping.overrides.single.keyId, LogicalKeyboardKey.keyB.keyId);
    expect(
      readerKeyBindings(mapping, isRtl: true).last.action,
      ReaderAction.nextPage,
    );
    expect(find.text('Shift + B'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('全局设置从六区选择与动作编辑保存，320px 无溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = ReaderConfigLocalDataSource(db);
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        readerConfigLocalProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: const ReadingSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('触区与手势'));
    await tester.tap(find.text('触区与手势'));
    await tester.pumpAndSettle();
    final selector = find.byType(UiSelect<TapZoneLayout>);
    await tester.ensureVisible(selector);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('六区域').last);
    await tester.pumpAndSettle();
    expect((await store.load()).gestures.layout, TapZoneLayout.six);
    final topRow = find.ancestor(
      of: find.text('点击左上'),
      matching: find.byType(GestureRow),
    );
    final actionSelector = find.descendant(
      of: topRow,
      matching: find.byType(UiSelect<ReaderAction>),
    );
    await tester.ensureVisible(actionSelector);
    await tester.tap(actionSelector);
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .byWidgetPredicate((widget) => widget is Text && widget.data == '下一章')
          .last,
    );
    await tester.pumpAndSettle();
    expect((await store.load()).gestures.tapTopLeft, ReaderAction.nextChapter);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('键盘与外接输入'));
    await tester.tap(find.text('键盘与外接输入'));
    await tester.pumpAndSettle();
    final keyReset = find.text('重置键位');
    await tester.ensureVisible(keyReset);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('禁用默认组合时消费事件，避免冒泡触发系统默认滚动', (tester) async {
    final controller = _InputController(
      ReaderConfig(
        keyboard: ReaderKeyboardMapping(
          overrides: [
            ReaderKeyBinding(
              keyId: LogicalKeyboardKey.pageDown.keyId,
              action: ReaderAction.none,
            ),
          ],
        ),
      ),
    );
    final container = ProviderContainer(
      overrides: [readerControllerProvider.overrideWith(() => controller)],
    );
    addTearDown(container.dispose);
    final bubbled = <LogicalKeyboardKey>[];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Focus(
              onKeyEvent: (_, event) {
                if (event is KeyDownEvent) bubbled.add(event.logicalKey);
                return KeyEventResult.ignored;
              },
              child: const KeyboardShortcuts(child: SizedBox.expand()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(controller.actions, isEmpty);
    expect(bubbled, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    expect(bubbled, [LogicalKeyboardKey.keyX]);
  });
}
