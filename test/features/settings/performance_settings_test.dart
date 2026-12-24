import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/settings/data/local/keys/settings_storage_keys.dart';
import 'package:flutter_starter/features/settings/presentation/pages/settings_page.dart';
import 'package:flutter_starter/features/settings/presentation/providers/performance_settings_provider.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/forui_test_app.dart';

class _Storage extends LocalStorage {
  _Storage(super.preferences);

  bool rejectWrites = false;
  final writes = <bool>[];

  @override
  Future<bool> setBool(String key, bool value) {
    writes.add(value);
    return rejectWrites ? Future.value(false) : super.setBool(key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Storage storage;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = _Storage(await SharedPreferences.getInstance());
    container = ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );
  });

  tearDown(() => container.dispose());

  test('帧率显示默认关闭，开关持久化并在重新加载后恢复', () async {
    expect(container.read(frameRateOverlayEnabledProvider), isFalse);
    await container
        .read(frameRateOverlayEnabledProvider.notifier)
        .setEnabled(true);
    expect(
      storage.getBool(SettingsStorageKeys.frameRateOverlayEnabled),
      isTrue,
    );
    container.invalidate(frameRateOverlayEnabledProvider);
    expect(container.read(frameRateOverlayEnabledProvider), isTrue);
    await container
        .read(frameRateOverlayEnabledProvider.notifier)
        .setEnabled(false);
    container.invalidate(frameRateOverlayEnabledProvider);
    expect(container.read(frameRateOverlayEnabledProvider), isFalse);
  });

  test('保存失败不启用浮层，失败后可以重试', () async {
    storage.rejectWrites = true;
    await expectLater(
      container.read(frameRateOverlayEnabledProvider.notifier).setEnabled(true),
      throwsA(isA<CacheException>()),
    );
    expect(container.read(frameRateOverlayEnabledProvider), isFalse);
    storage.rejectWrites = false;
    await container
        .read(frameRateOverlayEnabledProvider.notifier)
        .setEnabled(true);
    expect(container.read(frameRateOverlayEnabledProvider), isTrue);
  });

  testWidgets('移动端设置可通过整行与开关开启和关闭帧率显示', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(builder: withForuiTheme, home: const SettingsPage()),
      ),
    );
    await tester.scrollUntilVisible(find.text('显示帧率'), 250);
    await tester.pumpAndSettle();
    expect(find.text('显示帧率').hitTestable(), findsOneWidget);
    await tester.tap(find.text('显示帧率'));
    await tester.pumpAndSettle();
    expect(container.read(frameRateOverlayEnabledProvider), isTrue);

    final toggle = find.byKey(const ValueKey('frame-rate-overlay-switch'));
    expect(tester.widget<UiSwitch>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(container.read(frameRateOverlayEnabledProvider), isFalse);
    expect(storage.writes, [true, false]);
    expect(tester.takeException(), isNull);
  });
}
