import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_gesture.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_keyboard.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/settings/presentation/pages/shortcut_settings_page.dart';
import 'package:flutter_starter/shared/shortcuts/app_shortcuts.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  testWidgets('统一设置录入键盘和滚轮组合，拦截冲突并一键还原全局键位', (tester) async {
    tester.view.physicalSize = const Size(390, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = ReaderConfigLocalDataSource(db);
    final customReader = ReaderKeyboardMapping(
      overrides: [
        ReaderKeyBinding(
          keyId: LogicalKeyboardKey.keyB.keyId,
          action: ReaderAction.nextPage,
          shift: true,
        ),
      ],
    );
    await store.save(
      ReaderConfig(mode: ReaderMode.single, keyboard: customReader),
    );
    await store.save(ReaderConfig(keyboard: customReader), comicId: 7);
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        readerConfigLocalProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    const platform = TargetPlatform.macOS;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(platform: platform),
          builder: withForuiTheme,
          home: const ShortcutSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> reveal(Finder target, {double delta = 160}) async {
      if (target.evaluate().isEmpty) {
        final viewport = find.descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          target,
          delta,
          scrollable: viewport.first,
        );
      }
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
    }

    Future<void> edit(AppShortcut action) async {
      final row = find.byKey(ValueKey('shortcut-${action.name}'));
      await reveal(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(UiDialog), findsOneWidget);
    }

    Future<void> controlP() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    String label(AppShortcut action) =>
        container.read(appShortcutsProvider).labelFor(action, platform);
    await edit(AppShortcut.openSearch);
    await controlP();
    expect(label(AppShortcut.openSearch), 'Ctrl + P');
    expect(find.byType(UiDialog), findsNothing);

    await edit(AppShortcut.closeSearch);
    await controlP();
    expect(find.text('该组合已用于「打开搜索」'), findsOneWidget);
    expect(label(AppShortcut.closeSearch), 'Esc');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await edit(AppShortcut.thumbnailZoomWheel);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: tester.getCenter(find.byType(UiDialog)),
        scrollDelta: const Offset(0, -24),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(label(AppShortcut.thumbnailZoomWheel), 'Shift + 滚轮');
    expect(find.byType(UiDialog), findsNothing);
    container.invalidate(appShortcutsProvider);
    await tester.pumpAndSettle();
    expect(label(AppShortcut.openSearch), 'Ctrl + P');
    expect(label(AppShortcut.thumbnailZoomWheel), 'Shift + 滚轮');

    final addReaderKey = find.text('添加组合键');
    await reveal(addReaderKey);
    await tester.tap(addReaderKey);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(
      (await store.load()).keyboard.overrides.any(
        (binding) => binding.keyId == LogicalKeyboardKey.keyQ.keyId,
      ),
      isTrue,
    );

    final restore = find.byKey(const ValueKey('restore-shortcuts'));
    await reveal(restore, delta: -180);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(label(AppShortcut.openSearch), '⌘ + K');
    expect(label(AppShortcut.thumbnailZoomWheel), 'Option + 滚轮');
    final globalReader = await store.load();
    expect(globalReader.keyboard.overrides, isEmpty);
    expect(globalReader.mode, ReaderMode.single);
    expect((await store.load(comicId: 7)).keyboard.overrides, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
