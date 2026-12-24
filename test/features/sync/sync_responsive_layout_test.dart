import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_report_provider.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/presentation/models/sync_views.dart';
import 'package:flutter_starter/features/sync/presentation/pages/sync_page.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/features/sync/presentation/widgets/sync_selection_card.dart';
import 'package:flutter_starter/features/sync/presentation/widgets/sync_transfer_panel.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';
import 'sync_page_repro_test.dart'
    show
        FakeMetadataSync,
        FakeFileSyncService,
        FakeDeviceDiscovery,
        MemorySecureStorage,
        SeededDevicesController;

class _ReportRecorder extends SyncReportActions {
  _ReportRecorder() : super(() => {});
  int copies = 0, exports = 0;

  @override
  Future<void> copy() async {
    copies++;
  }

  @override
  Future<bool> export() async {
    exports++;
    return false;
  }
}

const _peer = Device(
  deviceId: 'peer',
  name: '我的 Android',
  platform: DevicePlatform.android,
  pairStatus: PairStatus.paired,
);

class _LayoutDevicesController extends SeededDevicesController {
  _LayoutDevicesController({required this.online, required List<Device> others})
    : super([_peer, ...others]);

  final bool online;

  @override
  DevicesState build() =>
      super.build().copyWith(reachable: online ? {_peer.deviceId} : const {});
}

void main() {
  late AppDatabase db;
  late LocalStorage storage;
  late ProviderContainer container;
  late _LayoutDevicesController devices;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    storage = LocalStorage(await SharedPreferences.getInstance());
  });

  void createContainer({
    bool online = true,
    List<Device> otherPeers = const [],
    PlatformCapabilities platform = const DesktopCapabilities(),
    List<TransferTaskView> tasks = const [],
    Map<String, PeerTransferSnapshot> peers = const {},
    SyncReportActions? reports,
    Stream<List<TransferTaskView>>? taskUpdates,
  }) {
    devices = _LayoutDevicesController(online: online, others: otherPeers);
    container = ProviderContainer(
      overrides: [
        platformCapabilitiesProvider.overrideWithValue(platform),
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(storage),
        secureStorageProvider.overrideWithValue(MemorySecureStorage()),
        syncStorageBaseDirProvider.overrideWithValue(Directory.systemTemp),
        metadataSyncServiceProvider.overrideWithValue(FakeMetadataSync()),
        fileSyncServiceProvider.overrideWithValue(FakeFileSyncService()),
        deviceDiscoveryProvider.overrideWithValue(FakeDeviceDiscovery()),
        devicesControllerProvider.overrideWith(() => devices),
        peerTransferSnapshotsProvider.overrideWithValue(peers),
        if (reports != null) syncReportProvider.overrideWithValue(reports),
        transferTasksProvider.overrideWith(
          (ref) => taskUpdates ?? Stream.value(tasks),
        ),
      ],
    );
  }

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(390, 1000),
    double scale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: brightness == Brightness.light
              ? AppTheme.light()
              : AppTheme.dark(),
          builder: (context, child) => withForuiTheme(
            context,
            MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: RepaintBoundary(
                key: const ValueKey('sync-layout-capture'),
                child: child!,
              ),
            ),
          ),
          home: const SyncPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pumpAndSettle();
    await db.close();
    tester.view.reset();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder.hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> snapshot(WidgetTester tester, String name) async {
    final directory = Platform.environment['SYNC_LAYOUT_SCREENSHOTS'];
    if (directory == null) return;
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('sync-layout-capture')),
      );
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '$directory/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  for (final width in [390.0, 1440.0]) {
    testWidgets('同步中心 $width 的滚动视口全宽且主体保留内距', (tester) async {
      createContainer(
        platform: width <= 650
            ? const MobileCapabilities()
            : const DesktopCapabilities(),
      );
      try {
        await mount(tester, size: Size(width, 800));
        final scroll = find.byKey(const ValueKey('sync-page-scroll'));
        final rect = tester.getRect(scroll);
        expect(rect.left, 0);
        expect(rect.right, width);
        final gutter = width <= 650 ? 16.0 : 42.0;
        final content = find.byKey(const ValueKey('sync-overview'));
        final contentRect = tester.getRect(content);
        expect(contentRect.left, closeTo(gutter, .01));
        expect(contentRect.right, closeTo(width - gutter, .01));
        expect(tester.takeException(), isNull);
      } finally {
        await close(tester);
      }
    });
  }

  testWidgets('桌面设备和任务位于左栏，同步与接收设置位于右栏', (tester) async {
    createContainer(online: false);
    try {
      await mount(tester, size: const Size(1440, 950));
      final deviceRect = tester.getRect(
        find.byKey(const ValueKey('sync-devices-panel')),
      );
      final taskRect = tester.getRect(find.byType(SyncTransferPanel));
      final settingsRect = tester.getRect(
        find.byKey(const ValueKey('sync-settings-panel')),
      );
      expect(deviceRect.bottom, lessThan(taskRect.top));
      expect(deviceRect.left, taskRect.left);
      expect(deviceRect.right, lessThan(settingsRect.left));
      expect(settingsRect.top, deviceRect.top);
      expect(settingsRect.bottom, closeTo(taskRect.bottom, .01));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('sync-settings-panel')),
          matching: find.byKey(const ValueKey('sync-receive-settings')),
        ),
        findsOneWidget,
      );
      expect(find.text('同步'), findsOneWidget);
      expect(find.text('接收隐私漫画'), findsOneWidget);
      expect(find.text('仅通过 Wi-Fi 传输'), findsNothing);
      expect(find.textContaining('自动接收'), findsNothing);
      expect(tester.takeException(), isNull);
      await snapshot(tester, 'sync-layout-desktop');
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
      final settingsWithWarning = tester.getRect(
        find.byKey(const ValueKey('sync-settings-panel')),
      );
      expect(find.text('请至少选择一项同步内容'), findsOneWidget);
      expect(
        settingsWithWarning.bottom,
        closeTo(tester.getBottomLeft(find.byType(SyncTransferPanel)).dy, .01),
      );
      expect(tester.takeException(), isNull);
    } finally {
      await close(tester);
    }
  });

  testWidgets('任务字节更新只刷新进度，状态变化才刷新概览', (tester) async {
    final updates = StreamController<List<TransferTaskView>>.broadcast();
    TransferTaskView task(String state, int bytes) => TransferTaskView(
      id: 'file',
      deviceId: _peer.deviceId,
      comicTitle: '漫画',
      chapterTitle: '',
      fileName: 'test.cbz',
      state: state,
      progress: bytes / 1024,
      transferredBytes: bytes,
      totalBytes: 1024,
    );
    Stream<List<TransferTaskView>> watchTasks() async* {
      yield [task('running', 256)];
      yield* updates.stream;
    }

    createContainer(taskUpdates: watchTasks());
    try {
      await mount(tester, size: const Size(1440, 950));
      final overview = find.byKey(const ValueKey('sync-overview'));
      final devices = find.byKey(const ValueKey('sync-devices-panel'));
      final heading = tester.widget<AppBar>(find.byType(AppBar));
      final initialOverview = tester.widget(overview);
      final overviewBounds = tester.getRect(overview);
      final initialDevices = tester.widget(devices);
      double? displayedProgress() => tester
          .widget<LinearProgressIndicator>(
            find.descendant(
              of: find.byType(SyncTransferPanel),
              matching: find.byType(LinearProgressIndicator),
            ),
          )
          .value;

      expect(displayedProgress(), .25);
      expect(find.text('传输中 1    |    校验中 0'), findsOneWidget);

      updates.add([task('running', 512)]);
      await tester.pumpAndSettle();
      expect(displayedProgress(), .5);
      expect(tester.widget(overview), same(initialOverview));
      expect(tester.widget(devices), same(initialDevices));
      expect(tester.widget(find.byType(AppBar)), same(heading));

      updates.add([task('verifying', 1024)]);
      await tester.pumpAndSettle();
      expect(displayedProgress(), 1);
      expect(find.text('传输中 0    |    校验中 1'), findsOneWidget);
      expect(tester.widget(overview), isNot(same(initialOverview)));
      expect(tester.getRect(overview), overviewBounds);
      expect(tester.widget(devices), same(initialDevices));
      expect(tester.takeException(), isNull);
    } finally {
      await close(tester);
      await updates.close();
    }
  });

  testWidgets('桌面两栏随任务筛选对齐，长队列保留独立滚动', (tester) async {
    createContainer(
      tasks: [
        for (var i = 0; i < 20; i++)
          TransferTaskView(
            id: 'file-$i',
            deviceId: _peer.deviceId,
            comicTitle: '漫画 $i',
            chapterTitle: '',
            fileName: 'file-$i.cbz',
            state: 'pending',
            progress: 0,
            transferredBytes: 0,
            totalBytes: 1024,
          ),
      ],
    );
    try {
      await mount(tester, size: const Size(1440, 1100));
      final settings = find.byKey(const ValueKey('sync-settings-panel'));
      final tasks = find.byType(SyncTransferPanel);
      final queue = find.descendant(of: tasks, matching: find.byType(ListView));
      final longBottom = tester.getBottomLeft(tasks).dy;
      expect(tester.getBottomLeft(settings).dy, closeTo(longBottom, .01));
      expect(tester.getSize(queue).height, 560);
      await tester.drag(queue, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(
        tester
            .state<ScrollableState>(
              find.descendant(of: queue, matching: find.byType(Scrollable)),
            )
            .position
            .pixels,
        greaterThan(0),
      );
      await snapshot(tester, 'sync-layout-desktop-tasks');

      await tester.tap(find.byKey(const ValueKey('sync-task-filter-metadata')));
      await tester.pumpAndSettle();
      final emptyBottom = tester.getBottomLeft(tasks).dy;
      expect(emptyBottom, lessThan(longBottom));
      expect(tester.getBottomLeft(settings).dy, closeTo(emptyBottom, .01));

      await tester.tap(find.byKey(const ValueKey('sync-task-filter-all')));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(tasks).dy, closeTo(longBottom, .01));
      expect(tester.getBottomLeft(settings).dy, closeTo(longBottom, .01));
      expect(tester.takeException(), isNull);
    } finally {
      await close(tester);
    }
  });

  testWidgets('手机只有一个同步按钮，配置浮框保存所选内容', (tester) async {
    createContainer(platform: const MobileCapabilities());
    try {
      await mount(tester);
      expect(find.text('同步'), findsOneWidget);
      expect(find.byType(SyncSelectionCard), findsNothing);
      expect(find.byType(SyncTransferPanel), findsNothing);
      expect(find.text('接收漫画'), findsNothing);
      expect(find.text('仅通过 Wi-Fi 传输'), findsNothing);
      await snapshot(tester, 'sync-layout-mobile');
      final open = find.byKey(const ValueKey('sync-mobile-options'));
      final closeOptions = find.byKey(
        const ValueKey('sync-mobile-options-close'),
      );
      await tapVisible(tester, open);
      expect(find.byType(UiDialog), findsOneWidget);
      expect(find.byType(SyncSelectionCard), findsOneWidget);
      expect(find.text('接收漫画'), findsNothing);
      expect(find.text('接收隐私漫画'), findsOneWidget);
      expect(find.text('仅通过 Wi-Fi 传输'), findsNothing);
      expect(find.textContaining('自动接收'), findsNothing);
      await snapshot(tester, 'sync-layout-sheet');
      await tapVisible(
        tester,
        find.byKey(const ValueKey('sync-selection-tags')),
      );
      await tapVisible(tester, closeOptions);
      expect(find.byType(UiDialog), findsNothing);
      await tapVisible(tester, open);
      final tags = find.byKey(const ValueKey('sync-selection-tags'));
      expect(tester.widget<FCheckbox>(tags).value, isFalse);
      expect(container.read(syncSelectionProvider).tags, isFalse);
      await tapVisible(tester, closeOptions);
      expect(tester.takeException(), isNull);
    } finally {
      await close(tester);
    }
  });

  testWidgets('手机同步概览在数据分页、文件比对和长错误之间保持同一位置', (tester) async {
    createContainer(platform: const MobileCapabilities());
    try {
      await mount(tester, size: const Size(320, 920), scale: 1.5);
      final summary = find.byKey(const ValueKey('sync-overview'));
      final initialRect = tester.getRect(summary);
      Future<void> updateStatus(String title) async {
        await tester.pump();
        await tester.pump();
        expect(
          find.descendant(of: summary, matching: find.text(title)),
          findsOneWidget,
        );
        expect(tester.getRect(summary), initialRect);
      }

      final store = container.read(syncActivityStoreProvider);
      final round = store.start(
        kind: SyncActivityKind.merge,
        deviceId: _peer.deviceId,
        phase: SyncActivityPhase.pulling,
      );
      final metadata = store.start(
        kind: SyncActivityKind.metadata,
        deviceId: _peer.deviceId,
        userInitiated: true,
        phase: SyncActivityPhase.pulling,
      );
      await updateStatus('正在同步阅读数据');

      store.update(metadata, phase: SyncActivityPhase.pushing);
      store.recordColorPages(metadata, 1000, sent: true);
      await updateStatus('正在同步阅读数据');

      store.complete(metadata);
      store.update(round, phase: SyncActivityPhase.planningFiles);
      await updateStatus('正在比对漫画文件');

      store.fail(round, '无法读取对端漫画文件状态。请检查对端设备和应用是否仍然在线并重试同步。');
      await updateStatus('漫画文件比对失败');
      expect(tester.takeException(), isNull);
    } finally {
      await close(tester);
    }
  });

  for (final width in [390.0, 1440.0]) {
    testWidgets('发送端没有下载任务时同样显示真实文件进度并结束动画 $width', (tester) async {
      final desktop = width > 650;
      const oldPeer = Device(
        deviceId: 'old-android-installation',
        name: '我的 Android',
        platform: DevicePlatform.android,
        pairStatus: PairStatus.paired,
      );
      createContainer(
        online: !desktop,
        otherPeers: desktop ? [oldPeer] : const [],
        platform: !desktop
            ? const MobileCapabilities()
            : const DesktopCapabilities(),
      );
      try {
        await mount(tester, size: Size(width, 900));
        final bytes = container
            .read(syncFileProgressStoreProvider)
            .openRequest(
              fileKey: '1',
              device: _peer.deviceId,
              sending: true,
              offset: 0,
              total: 512,
            );
        bytes(128, SyncTaskState.running);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.text('正在发送漫画文件'), findsOneWidget);
        expect(find.text('128 B / 512 B'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        if (width <= 650) {
          expect(find.text('取消同步'), findsOneWidget);
          expect(find.text('同步'), findsNothing);
        } else {
          expect(find.text('1 台设备正在传输 · 2 台已配对'), findsOneWidget);
          expect(find.text('传输中 1    |    校验中 0'), findsOneWidget);
          expect(find.text('传输中'), findsOneWidget);
          expect(find.text('离线'), findsOneWidget);
          expect(find.byKey(const ValueKey('sync-device-peer')), findsNothing);
          expect(
            find.byKey(const ValueKey('sync-device-old-android-installation')),
            findsOneWidget,
          );
        }
        bytes(512, SyncTaskState.completed);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(find.text('漫画文件已发送'), findsOneWidget);
        expect(find.text('512 B / 512 B'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('sync-overview')),
            matching: find.byType(UiLoading),
          ),
          findsNothing,
        );
        if (width <= 650) expect(find.text('同步'), findsOneWidget);
        if (desktop) expect(find.text('离线'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      } finally {
        await close(tester);
      }
    });
  }

  for (final width in [390.0, 1440.0]) {
    testWidgets('本轮步骤失败直接显示具体原因，可复制和导出报告 $width', (tester) async {
      final report = _ReportRecorder();
      createContainer(
        platform: width <= 650
            ? const MobileCapabilities()
            : const DesktopCapabilities(),
        reports: report,
      );
      final store = container.read(syncActivityStoreProvider);
      final round = store.start(
        kind: SyncActivityKind.merge,
        deviceId: _peer.deviceId,
      );
      final child = store.start(
        kind: SyncActivityKind.filePlanning,
        deviceId: _peer.deviceId,
      );
      store.fail(child, '请求对端接收漫画超时');
      store.fail(round, '同步失败，可重试');
      try {
        await mount(tester, size: Size(width, 1080));
        final summary = find.byKey(const ValueKey('sync-overview'));
        expect(
          find.descendant(of: summary, matching: find.text('请求对端接收漫画超时')),
          findsOneWidget,
        );
        expect(find.text('同步步骤 1'), findsOneWidget);
        expect(find.text('文件规划'), findsOneWidget);
        await snapshot(tester, 'sync-round-error-${width.toInt()}');
        await tapVisible(
          tester,
          find.byKey(const ValueKey('sync-copy-report')),
        );
        await tapVisible(
          tester,
          find.byKey(const ValueKey('sync-export-report')),
        );
        expect(report.copies, 1);
        expect(report.exports, 1);
        expect(find.text('已导出本轮同步报告'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await close(tester);
      }
    });

    testWidgets('发送端断开时可看到接收端上次校验状态 $width', (tester) async {
      TransferTaskView file(String state) => TransferTaskView(
        id: 'other/1',
        ownerTaskId: '1',
        deviceId: _peer.deviceId,
        fileName: '共享漫画.zip',
        comicTitle: '共享漫画',
        chapterTitle: '',
        state: state,
        progress: 1,
        transferredBytes: 100,
        totalBytes: 100,
        sending: true,
        isRemote: true,
      );
      createContainer(
        platform: width <= 650
            ? const MobileCapabilities()
            : const DesktopCapabilities(),
        tasks: [file('verifying')],
        peers: {
          _peer.deviceId: PeerTransferSnapshot(
            status: 'offline',
            receivedAt: DateTime(2026, 11, 24),
            tasks: [file('verifying')],
          ),
        },
      );
      try {
        await mount(tester, size: Size(width, 1080));
        expect(find.text('发送至 我的 Android'), findsOneWidget);
        expect(find.text('上次 · 校验中'), findsOneWidget);
        expect(find.textContaining('11-24 00:00:00 收到的任务状态'), findsOneWidget);
        expect(find.text('等待更新对端文件状态'), findsOneWidget);
        expect(find.byKey(const ValueKey('sync-task-options')), findsNothing);
        expect(find.text('正在校验漫画文件'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await close(tester);
      }
    });
  }

  testWidgets('对端更新校验、入库和完成时，同一文件只有一行且概览跟随接收端', (tester) async {
    final updates = StreamController<List<TransferTaskView>>.broadcast();
    TransferTaskView file(String state) => TransferTaskView(
      id: 'peer/1',
      ownerTaskId: '1',
      deviceId: _peer.deviceId,
      fileName: 'shared.cbz',
      comicTitle: '共享漫画',
      chapterTitle: '',
      state: state,
      progress: 1,
      transferredBytes: 100,
      totalBytes: 100,
      sending: true,
      isRemote: true,
    );
    Stream<List<TransferTaskView>> watchTasks() async* {
      yield [file('verifying')];
      yield* updates.stream;
    }

    createContainer(
      taskUpdates: watchTasks(),
      peers: {_peer.deviceId: const PeerTransferSnapshot(status: 'live')},
    );
    try {
      await mount(tester, size: const Size(1440, 1080));
      final summary = find.byKey(const ValueKey('sync-overview'));
      expect(
        find.descendant(of: summary, matching: find.text('正在校验漫画文件')),
        findsOneWidget,
      );
      expect(find.text('shared.cbz'), findsOneWidget);
      updates.add([file('merging')]);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: summary, matching: find.text('正在将漫画加入书架')),
        findsOneWidget,
      );
      expect(find.text('正在加入对端书架'), findsOneWidget);
      updates.add([file('completed')]);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: summary, matching: find.text('漫画文件传输完成')),
        findsOneWidget,
      );
      expect(find.text('已完成'), findsOneWidget);
      expect(find.text('shared.cbz'), findsOneWidget);
      expect(find.text('漫画文件 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('sync-task-options')), findsNothing);
    } finally {
      await close(tester);
      await updates.close();
    }
  });

  for (final size in [const Size(820, 1180), const Size(1180, 820)]) {
    testWidgets('移动平台平板在 $size 使用单一同步操作及两个浮框入口', (tester) async {
      createContainer(platform: const MobileCapabilities());
      try {
        await mount(tester, size: size);
        expect(find.text('同步'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('sync-mobile-options')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('sync-manage-devices')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('sync-settings-panel')), findsNothing);
        expect(find.byKey(const ValueKey('sync-device-peer')), findsNothing);
        await tapVisible(
          tester,
          find.byKey(const ValueKey('sync-manage-devices')),
        );
        expect(
          find.byKey(const ValueKey('sync-devices-dialog')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await close(tester);
      }
    });
  }

  testWidgets('同步页面和配置浮框在不同宽度字号与主题下无溢出', (tester) async {
    createContainer();
    try {
      for (final brightness in Brightness.values) {
        for (final scale in [1.0, 2.0]) {
          for (final width in [320.0, 650.0, 900.0, 1024.0, 1440.0, 1900.0]) {
            await mount(
              tester,
              size: Size(width, 1000),
              scale: scale,
              brightness: brightness,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '$brightness / $width / $scale',
            );
            if (width <= 650) {
              await tapVisible(
                tester,
                find.byKey(const ValueKey('sync-mobile-options')),
              );
              expect(
                tester.takeException(),
                isNull,
                reason: 'sheet: $brightness / $width / $scale',
              );
              await tester.ensureVisible(find.text('接收隐私漫画'));
              await tester.pumpAndSettle();
              await tapVisible(
                tester,
                find.byKey(const ValueKey('sync-mobile-options-close')),
              );
            } else {
              expect(
                find.byKey(const ValueKey('sync-receive-settings')),
                findsOneWidget,
              );
              final settings = find.byKey(
                const ValueKey('sync-settings-panel'),
              );
              if (settings.evaluate().isNotEmpty) {
                expect(
                  tester.getBottomLeft(settings).dy,
                  closeTo(
                    tester.getBottomLeft(find.byType(SyncTransferPanel)).dy,
                    .01,
                  ),
                );
              }
            }
          }
        }
      }
      expect(tester.takeException(), isNull);
    } finally {
      await close(tester);
    }
  });
}
