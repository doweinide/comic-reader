import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_service.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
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
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/manifest.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';

class FakeMetadataSync implements SyncService {
  final calls = <String>[];
  final fullSyncRequests = <bool>[];
  Object? error;
  @override
  Future<void> syncWithDevice(
    String deviceId, {
    bool fullSync = false,
    bool userInitiated = false,
  }) async {
    calls.add(deviceId);
    fullSyncRequests.add(fullSync);
    if (error != null) throw error!;
  }

  @override
  Future<List<String>> mergeWithDevices(List<String> deviceIds) async {
    for (final id in deviceIds) {
      await syncWithDevice(id);
    }
    return [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeDeviceDiscovery implements DeviceDiscovery {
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

class MemorySecureStorage extends SecureStorage {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;

  @override
  Future<void> delete(String key) async => _map.remove(key);
}

/// 记录调用次数的文件同步服务 Fake（同步按钮测试用）
class FakeFileSyncService implements FileSyncService {
  FakeFileSyncService({this.createdTasks = 0, this.remoteLibrary = const []});

  final int createdTasks;
  final List<RemoteComicEntry> remoteLibrary;
  int planCalls = 0;
  int runPendingCalls = 0;
  int clearAllCalls = 0;
  final planKeys = <String>[];
  final continued = <String>[];
  FileSyncStrategy? lastStrategy;
  Object? planError;

  @override
  Future<int> receiveMissingComic(
    String deviceId,
    String comicSyncKey, [
    SyncCancellationScope? cancellation,
  ]) async => 0;

  @override
  Future<int> planSync({
    required Device peer,
    required FileSyncStrategy strategy,
    String? comicSyncKey,
    String? chapterSortKey,
    int recentLimit = 20,
    String? privacyPassword,
  }) async {
    lastStrategy = strategy;
    if (planError != null) throw planError!;
    planCalls++;
    if (comicSyncKey != null) planKeys.add(comicSyncKey);
    return createdTasks;
  }

  @override
  Future<void> resumeTask(String taskId) async {}

  @override
  Future<int> resumePeerTransfers(
    String deviceId, {
    bool includePaused = false,
    bool notifyPeer = false,
  }) async {
    if (includePaused && notifyPeer) continued.add(deviceId);
    return 0;
  }

  @override
  Future<(int, int)> runPending() async {
    runPendingCalls++;
    return (createdTasks, 0);
  }

  @override
  Future<List<RemoteComicEntry>> fetchRemoteLibrary(
    Device peer, {
    bool includePrivate = false,
    String? privacyPassword,
  }) async => remoteLibrary;

  @override
  Future<void> verifyPrivacyPassword(Device peer, String password) async {}

  @override
  Future<ComicManifest> fetchRemoteManifest(
    Device peer,
    String comicSyncKey, {
    String? privacyPassword,
  }) async => throw UnimplementedError();

  @override
  Future<ManifestDiff> diffWithRemote(
    Device peer,
    String comicSyncKey, {
    String? privacyPassword,
  }) async => throw UnimplementedError();

  @override
  Future<(int, int)> resumeAll() async => (0, 0);

  @override
  Future<void> pauseAll({bool networkInterrupted = false}) async {}

  @override
  Future<void> cancelSync({String? deviceId, bool interrupted = false}) async {}

  @override
  Future<void> clearFinishedTasks() async {}

  @override
  Future<void> clearAllTasks() async => clearAllCalls++;
}

/// 预置已配对设备的控制器（无需启动真实服务 / mDNS）
class SeededDevicesController extends DevicesController {
  SeededDevicesController(this.seed, {this.reachable});

  final List<Device> seed;
  final Set<String>? reachable;
  final connectionTests = <String>[];
  bool connectionResult = true;

  @override
  DevicesState build() => super.build().copyWith(
    paired: seed,
    reachable: reachable ?? seed.map((device) => device.deviceId).toSet(),
  );

  @override
  Future<bool> testConnection(Device device) async {
    connectionTests.add(device.deviceId);
    if (connectionResult) {
      state = state.copyWith(reachable: {...state.reachable, device.deviceId});
    }
    return connectionResult;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<ProviderContainer> createContainer(
    AppDatabase db, {
    FileSyncService? fileSync,
    FakeMetadataSync? metadataSync,
    List<Device>? pairedDevices,
    Set<String>? reachable,
    PlatformCapabilities platform = const DesktopCapabilities(),
  }) async {
    return ProviderContainer(
      overrides: [
        platformCapabilitiesProvider.overrideWithValue(platform),
        appDatabaseProvider.overrideWithValue(db),
        metadataSyncServiceProvider.overrideWithValue(
          metadataSync ?? FakeMetadataSync(),
        ),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        secureStorageProvider.overrideWithValue(MemorySecureStorage()),
        deviceDiscoveryProvider.overrideWithValue(FakeDeviceDiscovery()),
        syncStorageBaseDirProvider.overrideWithValue(
          Directory.systemTemp.createTempSync('repro'),
        ),
        if (fileSync != null)
          fileSyncServiceProvider.overrideWithValue(fileSync),
        if (pairedDevices != null)
          devicesControllerProvider.overrideWith(
            () => SeededDevicesController(pairedDevices, reachable: reachable),
          ),
      ],
    );
  }

  testWidgets('进入同步页不抛异常（含已配对设备 + 历史任务）', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await createContainer(db);
    addTearDown(container.dispose);
    addTearDown(db.close);

    // 预置：一台已配对设备 + 一条传输任务 + 游标
    await container
        .read(deviceRepositoryProvider)
        .upsertDevice(
          const Device(
            deviceId: 'peer-1',
            name: '对端设备',
            platform: DevicePlatform.macOS,
            address: '192.168.1.9:1234',
            pairStatus: PairStatus.paired,
          ),
        );
    await container
        .read(transferTaskStoreProvider)
        .insert(
          SyncTask(
            id: 'task-1',
            deviceId: 'peer-1',
            type: SyncTaskType.fileTransfer,
            direction: TransferDirection.download,
            comicSyncKey: 'comic-key',
            comicTitle: '测试漫画',
            chapterSortKey: 'ch-1',
            chapterTitle: '第 1 话',
            remoteRef: 'ref-1',
            fileName: '001.jpg',
            targetPath: '/tmp/001.jpg',
            totalBytes: 100,
            state: SyncTaskState.pending,
          ),
        );
    await container.read(syncEventStoreProvider).ensureCursor('peer-1');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.text('同步步骤 0'), findsOneWidget);
    expect(find.text('漫画文件'), findsOneWidget);
  });

  testWidgets('进入同步页（空状态）不抛异常', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await createContainer(db);
    addTearDown(container.dispose);
    addTearDown(db.close);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
  });

  testWidgets('同步：无在线设备时禁用并保留设备入口', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await createContainer(db);
    addTearDown(container.dispose);
    addTearDown(db.close);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pump();

    await tester.ensureVisible(find.byKey(const ValueKey('sync-merge-button')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sync-merge-button')));
    await tester.pump();

    expect(
      tester
          .widget<UiButton>(find.byKey(const ValueKey('sync-merge-button')))
          .enabled,
      isFalse,
    );
    expect(find.text('以谁的阅读进度为主？'), findsNothing);
    expect(find.text('先连接一台设备，阅读进度就能在设备间同步。'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('暂停队列的主按钮直接续传，同时保留同步新内容入口', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    const peer = Device(
      deviceId: 'peer',
      name: '手机',
      platform: DevicePlatform.android,
      pairStatus: PairStatus.paired,
    );
    final files = FakeFileSyncService();
    final container = await createContainer(
      db,
      fileSync: files,
      pairedDevices: [peer],
    );
    addTearDown(container.dispose);
    addTearDown(db.close);
    await container
        .read(transferTaskStoreProvider)
        .insert(
          const SyncTask(
            id: 'paused-file',
            deviceId: 'peer',
            type: SyncTaskType.fileTransfer,
            comicSyncKey: 'book',
            remoteRef: 'ref',
            fileName: 'book.cbz',
            targetPath: '/tmp/book.cbz',
            state: SyncTaskState.paused,
            transferredBytes: 3,
            totalBytes: 10,
          ),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pumpAndSettle();
    final resume = find.byKey(const ValueKey('sync-merge-button'));
    expect(
      find.descendant(of: resume, matching: find.text('继续文件传输')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('sync-start-new-merge')), findsOneWidget);
    await tester.ensureVisible(resume);
    await tester.tap(resume);
    await tester.pumpAndSettle();
    expect(files.continued, ['peer']);
    expect(files.planCalls, 0);
    expect(find.text('以谁的阅读进度为主？'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同步：按 allComics 策略规划并后台执行传输', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final fakeSync = FakeFileSyncService(createdTasks: 5);
    final container = await createContainer(
      db,
      fileSync: fakeSync,
      pairedDevices: const [
        Device(
          deviceId: 'peer-1',
          name: '对端设备',
          platform: DevicePlatform.macOS,
          address: '192.168.1.9:1234',
          pairStatus: PairStatus.paired,
        ),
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.ensureVisible(find.byKey(const ValueKey('sync-merge-button')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sync-merge-button')));
    await tester.pumpAndSettle();
    expect(find.text('以谁的阅读进度为主？'), findsNothing);

    expect(fakeSync.planCalls, 1);
    expect(fakeSync.lastStrategy, FileSyncStrategy.allComics);
    expect(fakeSync.runPendingCalls, 1);
    expect(find.text('漫画文件开始同步，设备共新建 5 个下载任务'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('sync-merge-button')),
      findsOneWidget,
    ); // 按钮恢复可用
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机点一次同步即交换选中内容，自动按最新阅读进度合并', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final metadata = FakeMetadataSync();
    final files = FakeFileSyncService();
    final container = await createContainer(
      db,
      platform: const MobileCapabilities(),
      metadataSync: metadata,
      fileSync: files,
      pairedDevices: const [
        Device(
          deviceId: 'mobile-peer',
          name: '我的 Mac',
          platform: DevicePlatform.macOS,
          pairStatus: PairStatus.paired,
        ),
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
    expect(find.text('同步'), findsOneWidget);
    expect(find.byKey(const ValueKey('sync-device-mobile-peer')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('sync-merge-button')));
    await tester.pumpAndSettle();
    expect(find.text('以谁的阅读进度为主？'), findsNothing);
    expect(metadata.calls, ['mobile-peer']);
    expect(files.planCalls, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('桌面离线设备可独立重连，在线后才启用所选同步操作', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final metadata = FakeMetadataSync();
    final files = FakeFileSyncService();
    final container = await createContainer(
      db,
      metadataSync: metadata,
      fileSync: files,
      reachable: {},
      pairedDevices: const [
        Device(
          deviceId: 'offline-phone',
          name: '我的 Android',
          platform: DevicePlatform.android,
          pairStatus: PairStatus.paired,
        ),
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
    final merge = find.byKey(const ValueKey('sync-merge-button'));
    final receive = find.byKey(const ValueKey('sync-receive-button'));
    final reconnect = find.byKey(const ValueKey('sync-device-offline-phone'));
    expect(tester.widget<UiButton>(merge).enabled, isFalse);
    expect(tester.widget<UiButton>(receive).enabled, isFalse);
    expect(tester.widget<UiButton>(reconnect).enabled, isTrue);
    expect(find.text('重新连接'), findsOneWidget);

    await container
        .read(syncSelectionProvider.notifier)
        .set(
          const SyncSelection(
            readerSettings: false,
            readingProgress: false,
            favorites: false,
            bookmarks: false,
            tags: false,
            collections: false,
            pageColorIndex: false,
            pageOcrIndex: false,
            comicFiles: false,
          ),
        );
    await tester.pumpAndSettle();
    expect(tester.widget<UiButton>(reconnect).enabled, isTrue);
    await tester.tap(reconnect);
    await tester.pumpAndSettle();
    final controller =
        container.read(devicesControllerProvider.notifier)
            as SeededDevicesController;
    expect(controller.connectionTests, ['offline-phone']);
    expect(container.read(devicesControllerProvider).reachable, {
      'offline-phone',
    });
    expect(find.text('同步'), findsOneWidget);
    expect(reconnect, findsNothing);
    expect(tester.widget<UiButton>(merge).enabled, isFalse);
    expect(metadata.calls, isEmpty);
    expect(files.planCalls, 0);

    await container
        .read(syncSelectionProvider.notifier)
        .set(const SyncSelection());
    await tester.pumpAndSettle();
    expect(reconnect, findsNothing);
    expect(tester.widget<UiButton>(merge).enabled, isTrue);
    expect(tester.widget<UiButton>(receive).enabled, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('桌面通过一个同步按钮与全部在线设备交换所选内容', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final metadata = FakeMetadataSync();
    final files = FakeFileSyncService();
    final container = await createContainer(
      db,
      fileSync: files,
      metadataSync: metadata,
      pairedDevices: const [
        Device(
          deviceId: 'peer-1',
          name: '手机',
          platform: DevicePlatform.android,
          pairStatus: PairStatus.paired,
        ),
        Device(
          deviceId: 'peer-2',
          name: '平板',
          platform: DevicePlatform.android,
          pairStatus: PairStatus.paired,
        ),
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

    expect(find.text('同步'), findsOneWidget);
    expect(find.text('一键合并漫画库'), findsNothing);
    expect(find.byKey(const ValueKey('sync-device-peer-1')), findsNothing);
    expect(find.byKey(const ValueKey('sync-device-peer-2')), findsNothing);
    expect(find.text('阅读数据'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sync-merge-button')));
    await tester.pumpAndSettle();

    expect(find.text('以谁的阅读进度为主？'), findsNothing);
    expect(metadata.calls, ['peer-1', 'peer-2']);
    expect(metadata.fullSyncRequests, [false, false]);
    expect(files.planCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从设备接收：多选页全选 / 清空 / 接收所选', (tester) async {
    // 加高测试窗口，整页内容可见，避免滚动定位
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final fakeSync = FakeFileSyncService(
      createdTasks: 1,
      remoteLibrary: const [
        RemoteComicEntry(
          syncKey: 'comic-a',
          title: '漫画A',
          chapterCount: 2,
          totalBytes: 100,
        ),
        RemoteComicEntry(
          syncKey: 'comic-b',
          title: '漫画B',
          chapterCount: 1,
          totalBytes: 50,
        ),
        RemoteComicEntry(
          syncKey: 'duplicate',
          title: '同名漫画',
          chapterCount: 0,
          totalBytes: 0,
          ambiguous: true,
        ),
      ],
    );
    final container = await createContainer(
      db,
      fileSync: fakeSync,
      pairedDevices: const [
        Device(
          deviceId: 'peer-1',
          name: '对端设备',
          platform: DevicePlatform.macOS,
          address: '192.168.1.9:1234',
          pairStatus: PairStatus.paired,
        ),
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
    await tester.pump();

    // 接收漫画直接进入公开书库的设备选择。
    await tester.tap(find.text('接收漫画'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(EditableText));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('对端设备 ·'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('漫画A'), findsOneWidget);
    expect(find.text('对端有多个同名来源，请先区分目录或压缩包名称'), findsOneWidget);
    expect(find.text('已选 0 / 2 本'), findsOneWidget);
    expect(findForuiTooltip(tester, '全选'), findsOneWidget);
    expect(findForuiTooltip(tester, '清空所选'), findsOneWidget);

    // 一键全选
    await tester.tap(findForuiTooltip(tester, '全选'));
    await tester.pump();
    expect(find.text('已选 2 / 2 本'), findsOneWidget);
    expect(find.text('接收所选（2 本）'), findsOneWidget);

    // 一键清空所选
    await tester.tap(findForuiTooltip(tester, '清空所选'));
    await tester.pump();
    expect(find.text('已选 0 / 2 本'), findsOneWidget);

    // 复选框和整行共享选择状态，每次点击只切换一次。
    final firstCheck = find.descendant(
      of: find.byKey(const ValueKey('comic-a')),
      matching: find.byType(FCheckbox),
    );
    await tester.tapAt(tester.getCenter(firstCheck));
    await tester.pump();
    expect(find.text('已选 1 / 2 本'), findsOneWidget);
    await tester.tap(find.text('漫画A'));
    await tester.pump();
    expect(find.text('已选 0 / 2 本'), findsOneWidget);

    // 勾选漫画A → 接收所选
    await tester.tap(find.text('漫画A'));
    await tester.pump();
    expect(find.text('已选 1 / 2 本'), findsOneWidget);
    await tester.tap(find.text('接收所选（1 本）'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 返回同步页（多选页已 pop），按 comic-a 规划了整本同步
    expect(find.text('已创建 1 个下载任务，开始传输'), findsOneWidget);
    expect(fakeSync.planKeys, ['comic-a']);
    expect(fakeSync.lastStrategy, FileSyncStrategy.wholeComic);
    expect(fakeSync.runPendingCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('传输列表：一键清除全部任务', (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final fakeSync = FakeFileSyncService();
    final container = await createContainer(db, fileSync: fakeSync);
    addTearDown(container.dispose);
    addTearDown(db.close);

    await container
        .read(transferTaskStoreProvider)
        .insert(
          SyncTask(
            id: 'task-1',
            deviceId: 'peer-1',
            type: SyncTaskType.fileTransfer,
            direction: TransferDirection.download,
            comicSyncKey: 'comic-key',
            comicTitle: '测试漫画',
            chapterSortKey: 'ch-1',
            chapterTitle: '第 1 话',
            remoteRef: 'ref-1',
            fileName: '001.jpg',
            targetPath: '/tmp/001.jpg',
            totalBytes: 100,
            state: SyncTaskState.failed,
            error: '连接超时',
          ),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('本轮同步'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sync-task-options')));
    await tester.pumpAndSettle();
    expect(find.text('清理文件任务'), findsOneWidget);

    await tester.tap(find.text('清理文件任务'));
    await tester.pumpAndSettle();
    // 确认对话框
    expect(find.text('清除全部文件任务？'), findsOneWidget);
    await tester.tap(find.text('清除'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(fakeSync.clearAllCalls, 1);
    // fake 不操作真实任务表，手动清空后按钮随列表为空消失
    await container.read(transferTaskStoreProvider).remove('task-1');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('清理文件任务'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
