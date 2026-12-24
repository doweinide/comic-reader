import 'dart:io';
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/manifest.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';
import 'package:flutter_starter/features/sync/presentation/pages/sync_page.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import '../../helpers/forui_test_app.dart';
import 'sync_page_repro_test.dart'
    show
        FakeMetadataSync,
        FakeFileSyncService,
        MemorySecureStorage,
        SeededDevicesController;

class _PendingPlanFiles extends FakeFileSyncService {
  _PendingPlanFiles()
    : super(
        remoteLibrary: const [
          RemoteComicEntry(
            syncKey: 'first',
            title: '漫画一',
            chapterCount: 1,
            totalBytes: 10,
          ),
          RemoteComicEntry(
            syncKey: 'second',
            title: '漫画二',
            chapterCount: 1,
            totalBytes: 20,
          ),
        ],
      );

  final gate = Completer<int>();

  @override
  Future<int> planSync({
    required Device peer,
    required FileSyncStrategy strategy,
    String? comicSyncKey,
    String? chapterSortKey,
    int recentLimit = 20,
    String? privacyPassword,
  }) {
    planCalls++;
    return gate.future;
  }

  @override
  Future<void> cancelSync({String? deviceId, bool interrupted = false}) async {
    gate.completeError(const SyncCancelledException());
  }
}

void main() {
  const peer = Device(
    deviceId: 'peer',
    name: '我的 Mac',
    platform: DevicePlatform.macOS,
    pairStatus: PairStatus.paired,
  );

  testWidgets('接收多本漫画时取消，不继续下一本或自动启动传输', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final files = _PendingPlanFiles();
    final container = ProviderContainer(
      overrides: [
        platformCapabilitiesProvider.overrideWithValue(
          const DesktopCapabilities(),
        ),
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        secureStorageProvider.overrideWithValue(MemorySecureStorage()),
        syncStorageBaseDirProvider.overrideWithValue(Directory.systemTemp),
        metadataSyncServiceProvider.overrideWithValue(FakeMetadataSync()),
        fileSyncServiceProvider.overrideWithValue(files),
        devicesControllerProvider.overrideWith(
          () => SeededDevicesController([peer]),
        ),
        cancelSynchronizationProvider.overrideWithValue(files.cancelSync),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(db.close);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('接收漫画'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(EditableText));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('我的 Mac ·'));
    await tester.pumpAndSettle();
    await tester.tap(findForuiTooltip(tester, '全选'));
    await tester.pump();
    await tester.tap(find.text('接收所选（2 本）'));
    await tester.pump();
    expect(files.planCalls, 1);
    await tester.tap(find.byKey(const ValueKey('sync-cancel-peer')));
    await tester.pumpAndSettle();
    expect(files.planCalls, 1);
    expect(files.runPendingCalls, 0);
    expect(find.text('接收所选（2 本）'), findsOneWidget);
    expect(find.text('已选 2 / 2 本'), findsOneWidget);
    expect(find.textContaining('本地已是最新'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  for (final width in [390.0, 1200.0]) {
    for (final all in [false, true]) {
      testWidgets('$width ${all ? '全局' : '设备'}取消结束状态并恢复同步入口', (tester) async {
        tester.view.physicalSize = Size(width, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final calls = <String?>[];
        late ProviderContainer container;
        container = ProviderContainer(
          overrides: [
            platformCapabilitiesProvider.overrideWithValue(
              width <= 650
                  ? const MobileCapabilities()
                  : const DesktopCapabilities(),
            ),
            appDatabaseProvider.overrideWithValue(db),
            localStorageProvider.overrideWithValue(
              LocalStorage(await SharedPreferences.getInstance()),
            ),
            secureStorageProvider.overrideWithValue(MemorySecureStorage()),
            syncStorageBaseDirProvider.overrideWithValue(Directory.systemTemp),
            metadataSyncServiceProvider.overrideWithValue(FakeMetadataSync()),
            fileSyncServiceProvider.overrideWithValue(FakeFileSyncService()),
            devicesControllerProvider.overrideWith(
              () => SeededDevicesController([peer]),
            ),
            cancelSynchronizationProvider.overrideWithValue(({
              String? deviceId,
              bool interrupted = false,
            }) async {
              calls.add(deviceId);
              final store = container.read(syncActivityStoreProvider);
              for (final activity in store.activities) {
                if (deviceId == null || activity.deviceId == deviceId) {
                  store.cancel(activity.id);
                }
              }
            }),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(db.close);
        final store = container.read(syncActivityStoreProvider);
        store.start(
          kind: all ? SyncActivityKind.merge : SyncActivityKind.metadata,
          userInitiated: true,
          deviceId: all ? null : peer.deviceId,
          phase: SyncActivityPhase.pulling,
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final global = width <= 650 || all;
        final button = find.byKey(
          ValueKey('sync-cancel-${global ? 'all' : 'peer'}'),
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(calls, [global ? null : 'peer']);
        expect(store.activities.single.phase, SyncActivityPhase.canceled);
        expect(find.byKey(const ValueKey('sync-merge-button')), findsOneWidget);
        expect(find.byKey(const ValueKey('sync-device-peer')), findsNothing);
        expect(find.text('已取消'), findsWidgets);
        expect(find.byKey(const ValueKey('sync-cancel-all')), findsNothing);
        final more = find.byKey(const ValueKey('sync-task-options'));
        await tester.ensureVisible(more);
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(find.text('清除同步记录'), findsOneWidget);
        expect(find.textContaining('同步失败：'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
    }
  }
}
