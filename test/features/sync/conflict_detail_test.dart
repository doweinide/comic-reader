import '../../helpers/forui_test_app.dart';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/features/sync/presentation/pages/sync_page.dart';
import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/secure_storage.dart';
import 'package:flutter_starter/features/sync/discovery/domain/device_discovery.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';

class _FakeDiscovery implements DeviceDiscovery {
  @override
  Future<void> startAdvertising({
    required Device self,
    required int port,
  }) async {}

  @override
  Future<void> stopAdvertising() async {}

  @override
  Stream<DiscoveryEvent> discover() => const Stream.empty();

  @override
  Future<void> stopDiscovery() async {}
}

class _MemorySecureStorage extends SecureStorage {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;

  @override
  Future<void> delete(String key) async => _map.remove(key);
}

/// 历史冲突只用于内部诊断，不再作为用户操作入口。
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<ProviderContainer> createContainer(AppDatabase db) async {
    return ProviderContainer(
      overrides: [
        platformCapabilitiesProvider.overrideWithValue(
          const DesktopCapabilities(),
        ),
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        secureStorageProvider.overrideWithValue(_MemorySecureStorage()),
        deviceDiscoveryProvider.overrideWithValue(_FakeDiscovery()),
        syncStorageBaseDirProvider.overrideWithValue(
          Directory.systemTemp.createTempSync('conflict'),
        ),
      ],
    );
  }

  testWidgets('存在历史冲突时不再展示冲突入口', (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await createContainer(db);
    addTearDown(container.dispose);
    addTearDown(db.close);

    // 预置一条未解决冲突
    await container
        .read(syncEventStoreProvider)
        .logConflict(
          entityType: 'reading_progress',
          entityId: 'comic-1',
          resolution: 'local_wins',
          detail: '远端进度较旧，保留本地进度',
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('冲突'), findsNothing);
    expect(find.text('同步状态'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('待同步记录不显示为待处理入口', (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await createContainer(db);
    addTearDown(container.dispose);
    addTearDown(db.close);

    final store = container.read(syncEventStoreProvider);
    // 20 条「本地无此漫画」的 skipped + 1 条真正的 local_wins
    for (var i = 0; i < 20; i++) {
      await store.logConflict(
        entityType: 'reading_progress',
        entityId: 'comic-$i',
        resolution: 'skipped',
        detail: '本地无此漫画，进度暂存事件不应用',
      );
    }
    await store.logConflict(
      entityType: 'favorite',
      entityId: 'comic-x',
      resolution: 'local_wins',
      detail: '取消收藏较旧，保留本地状态',
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('冲突'), findsNothing);
    expect(find.textContaining('待同步'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
