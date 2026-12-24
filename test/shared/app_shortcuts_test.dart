import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/shared/shortcuts/app_shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const mac = TargetPlatform.macOS;
  const windows = TargetPlatform.windows;

  test('缩略图及阅读器的滚轮默认键跟随平台', () {
    const settings = AppShortcutSettings();
    for (final action in [
      AppShortcut.thumbnailZoomWheel,
      AppShortcut.readerZoomWheel,
    ]) {
      expect(settings.labelFor(action, mac), 'Option + 滚轮');
      expect(settings.labelFor(action, windows), 'Ctrl + 滚轮');
    }
  });

  test('键位和修饰键保存后重开可用，一键还原使用当前平台默认值', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    ProviderContainer open() => ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );

    final first = open();
    final edits = first.read(appShortcutsProvider.notifier);
    await Future.wait([
      edits.setBinding(
        AppShortcut.openSearch,
        const AppShortcutBinding(key: LogicalKeyboardKey.keyJ, control: true),
        platform: windows,
      ),
      edits.setBinding(
        AppShortcut.thumbnailZoomWheel,
        const AppShortcutBinding(shift: true),
        platform: windows,
      ),
    ]);
    first.dispose();

    final reopened = open();
    addTearDown(reopened.dispose);
    final settings = reopened.read(appShortcutsProvider);
    expect(settings.labelFor(AppShortcut.openSearch, mac), 'Ctrl + J');
    expect(
      settings.labelFor(AppShortcut.thumbnailZoomWheel, mac),
      'Shift + 滚轮',
    );
    expect(settings.labelFor(AppShortcut.readerZoomWheel, mac), 'Option + 滚轮');

    await reopened.read(appShortcutsProvider.notifier).reset();
    final restored = open();
    addTearDown(restored.dispose);
    final defaults = restored.read(appShortcutsProvider);
    expect(defaults.labelFor(AppShortcut.openSearch, mac), '⌘ + K');
    expect(
      defaults.labelFor(AppShortcut.thumbnailZoomWheel, windows),
      'Ctrl + 滚轮',
    );
  });

  test('同范围的冲突会被拒绝，不同页面可使用相同按键', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    final edits = container.read(appShortcutsProvider.notifier);
    final settings = container.read(appShortcutsProvider);
    const escape = AppShortcutBinding(key: LogicalKeyboardKey.escape);
    expect(
      settings.conflictFor(AppShortcut.openSearch, escape, windows),
      AppShortcut.closeSearch,
    );
    expect(
      settings.conflictFor(AppShortcut.cancelShelfDrag, escape, windows),
      isNull,
    );
    await expectLater(
      edits.setBinding(AppShortcut.searchMoveDown, escape, platform: windows),
      throwsA(isA<CacheException>()),
    );
    await edits.setBinding(
      AppShortcut.cancelShelfDrag,
      escape,
      platform: windows,
    );
    expect(
      container
          .read(appShortcutsProvider)
          .labelFor(AppShortcut.searchMoveDown, windows),
      '↓',
    );
  });
}
