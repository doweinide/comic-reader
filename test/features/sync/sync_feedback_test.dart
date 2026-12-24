import 'dart:async';
import 'dart:io';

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
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/presentation/pages/sync_page.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import '../../helpers/forui_test_app.dart';
import 'sync_page_repro_test.dart'
    show
        FakeMetadataSync,
        FakeFileSyncService,
        MemorySecureStorage,
        SeededDevicesController;

class _PendingMetadata extends FakeMetadataSync {
  final gate = Completer<List<String>>();
  var merges = 0;
  @override
  Future<List<String>> mergeWithDevices(List<String> ids) {
    merges++;
    return gate.future;
  }
}

class _PendingFiles extends FakeFileSyncService {
  _PendingFiles() : super(createdTasks: 2);
  final gate = Completer<int>();
  @override
  Future<int> planSync({
    required Device peer,
    required FileSyncStrategy strategy,
    String? comicSyncKey,
    String? chapterSortKey,
    int recentLimit = 20,
    String? privacyPassword,
  }) => gate.future;
}

void main() {
  const peer = Device(
    deviceId: 'peer',
    name: '我的 Mac',
    platform: DevicePlatform.macOS,
    pairStatus: PairStatus.paired,
  );
  Future<ProviderContainer> containerFor(
    AppDatabase db, {
    FakeMetadataSync? metadata,
    FakeFileSyncService? files,
    bool broken = false,
    PlatformCapabilities platform = const DesktopCapabilities(),
  }) async {
    SharedPreferences.setMockInitialValues({});
    return ProviderContainer(
      overrides: [
        platformCapabilitiesProvider.overrideWithValue(platform),
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        secureStorageProvider.overrideWithValue(MemorySecureStorage()),
        syncStorageBaseDirProvider.overrideWithValue(Directory.systemTemp),
        metadataSyncServiceProvider.overrideWithValue(
          metadata ?? FakeMetadataSync(),
        ),
        fileSyncServiceProvider.overrideWithValue(
          files ?? FakeFileSyncService(),
        ),
        devicesControllerProvider.overrideWith(
          () => SeededDevicesController([peer]),
        ),
        if (broken)
          libraryMergeServiceProvider.overrideWith(
            (ref) => throw StateError('service unavailable'),
          ),
      ],
    );
  }

  Future<void> showAndSync(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sync-merge-button')));
    await tester.pump(const Duration(milliseconds: 350));
  }

  for (final disableAnimations in [false, true]) {
    testWidgets('pending merge stays animated through all phases '
        '(system animations disabled: $disableAnimations)', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: disableAnimations);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final metadata = _PendingMetadata();
      final files = _PendingFiles();
      final container = await containerFor(
        db,
        metadata: metadata,
        files: files,
      );
      addTearDown(container.dispose);
      addTearDown(db.close);
      await showAndSync(tester, container);
      expect(find.text('比对漫画文件…'), findsOneWidget);
      expect(find.text('暂无传输任务'), findsNothing);
      final button = find
          .ancestor(of: find.text('比对漫画文件…'), matching: find.byType(UiButton))
          .first;
      // The surrounding page still honors the system motion preference.
      expect(
        FAccessibilityScope.motionOf(tester.element(button)),
        disableAnimations
            ? FAccessibilityMotion.disabled
            : FAccessibilityMotion.all,
      );
      Future<void> expectAnimated(Finder button, Duration elapsed) async {
        final spinner = find.descendant(
          of: button,
          matching: find.byType(UiLoading),
        );
        expect(spinner, findsOneWidget);
        final painter = tester
            .widget<CustomPaint>(
              find.descendant(of: spinner, matching: find.byType(CustomPaint)),
            )
            .painter!;
        var repaints = 0;
        void countRepaint() => repaints++;
        painter.addListener(countRepaint);
        await tester.pump(elapsed);
        painter.removeListener(countRepaint);
        expect(repaints, isPositive);
      }

      await expectAnimated(button, const Duration(milliseconds: 250));
      await tester.tap(find.text('比对漫画文件…'));
      await tester.pump();
      expect(metadata.merges, 0);
      files.gate.complete(2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('同步阅读数据…'), findsOneWidget);
      await expectAnimated(
        find
            .ancestor(of: find.text('同步阅读数据…'), matching: find.byType(UiButton))
            .first,
        const Duration(seconds: 10, milliseconds: 250),
      );
      await tester.tap(find.text('同步阅读数据…'));
      await tester.pump();
      expect(metadata.merges, 1);
      expect(
        container
            .read(syncActivityStoreProvider)
            .activities
            .any(
              (job) =>
                  job.kind == SyncActivityKind.filePlanning && job.isActive,
            ),
        isFalse,
      );
      metadata.gate.complete([]);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sync-merge-button')), findsOneWidget);
      expect(files.runPendingCalls, 1);
      expect(
        container
            .read(syncActivityStoreProvider)
            .activities
            .any((job) => job.isActive),
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  testWidgets('service initialization failure restores the merge action', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await containerFor(db, broken: true);
    addTearDown(container.dispose);
    addTearDown(db.close);
    await showAndSync(tester, container);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sync-merge-button')), findsOneWidget);
    expect(find.textContaining('service unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'metadata and file planning feedback fit a narrow large-text page',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final container = await containerFor(
        db,
        platform: const MobileCapabilities(),
      );
      addTearDown(container.dispose);
      addTearDown(db.close);
      final store = container.read(syncActivityStoreProvider);
      final id = store.start(
        kind: SyncActivityKind.metadata,
        deviceId: 'peer',
        deviceName: '我的 Mac',
        phase: SyncActivityPhase.pulling,
      );
      store.recordColorPages(id, 3, sent: false);
      store.recordOcrPages(id, 4, sent: true);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: (context, child) => withForuiTheme(
              context,
              MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
            ),
            home: const SyncPage(),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('接收 3 条 · 发送 4 条'), findsWidgets);
      expect(find.textContaining('漫画页台词 4 页'), findsWidgets);
      expect(tester.takeException(), isNull);
      store.complete(id);
      await tester.pumpAndSettle();
      final more = find.byKey(const ValueKey('sync-task-options'));
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('清除同步记录'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
  testWidgets('pending file work stays ahead of completed metadata history', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = await containerFor(db);
    addTearDown(container.dispose);
    addTearDown(db.close);
    final store = container.read(syncActivityStoreProvider);
    for (var index = 0; index < 20; index++) {
      final id = store.start(kind: SyncActivityKind.metadata, deviceId: 'peer');
      store.complete(id);
    }
    await container
        .read(transferTaskStoreProvider)
        .insert(
          const SyncTask(
            id: 'current-file',
            deviceId: 'peer',
            type: SyncTaskType.fileTransfer,
            direction: TransferDirection.download,
            comicSyncKey: 'comic',
            comicTitle: 'Current comic',
            chapterSortKey: '001',
            chapterTitle: '001',
            remoteRef: 'ref',
            fileName: 'current.jpg',
            targetPath: '/tmp/current.jpg',
            totalBytes: 100,
            state: SyncTaskState.pending,
          ),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(builder: withForuiTheme, home: SyncPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('current.jpg'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
