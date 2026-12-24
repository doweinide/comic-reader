import 'dart:collection';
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
import 'package:flutter_starter/features/sync/domain/entities/manifest.dart';
import 'package:flutter_starter/features/sync/presentation/pages/remote_library_picker_page.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/presentation/pages/sync_page.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';
import 'sync_page_repro_test.dart'
    show
        FakeMetadataSync,
        FakeFileSyncService,
        MemorySecureStorage,
        SeededDevicesController;

const _none = SyncSelection(
  readerSettings: false,
  readingProgress: false,
  favorites: false,
  bookmarks: false,
  tags: false,
  collections: false,
  pageColorIndex: false,
  pageOcrIndex: false,
  comicFiles: false,
);

class _Catalog extends ListBase<RemoteComicEntry> {
  _Catalog(this.length);

  @override
  final int length;
  int reads = 0;

  @override
  set length(int value) => throw UnsupportedError('read-only');

  @override
  void operator []=(int index, RemoteComicEntry value) =>
      throw UnsupportedError('read-only');

  @override
  RemoteComicEntry operator [](int index) {
    RangeError.checkValidIndex(index, this);
    reads++;
    return RemoteComicEntry(
      syncKey: 'key-$index',
      title: 'Book $index',
      chapterCount: 1,
      totalBytes: 100,
      ambiguous: index == 1,
    );
  }
}

class _Metadata extends FakeMetadataSync {
  final merges = <List<String>>[];

  @override
  Future<List<String>> mergeWithDevices(List<String> deviceIds) async {
    merges.add(deviceIds);
    return [];
  }
}

void main() {
  const peer = Device(
    deviceId: 'peer',
    name: '我的 Mac',
    platform: DevicePlatform.macOS,
    pairStatus: PairStatus.paired,
  );
  late AppDatabase db;
  late LocalStorage storage;
  late _Metadata metadata;
  late FakeFileSyncService files;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    storage = LocalStorage(await SharedPreferences.getInstance());
    metadata = _Metadata();
    files = FakeFileSyncService(createdTasks: 1);
  });

  ProviderContainer createContainer() => ProviderContainer(
    overrides: [
      platformCapabilitiesProvider.overrideWithValue(
        const DesktopCapabilities(),
      ),
      appDatabaseProvider.overrideWithValue(db),
      localStorageProvider.overrideWithValue(storage),
      secureStorageProvider.overrideWithValue(MemorySecureStorage()),
      syncStorageBaseDirProvider.overrideWithValue(Directory.systemTemp),
      metadataSyncServiceProvider.overrideWithValue(metadata),
      fileSyncServiceProvider.overrideWithValue(files),
      devicesControllerProvider.overrideWith(
        () => SeededDevicesController([peer]),
      ),
    ],
  );

  Future<void> showPage(
    WidgetTester tester,
    ProviderContainer container, {
    double scale = 1,
    Widget home = const SyncPage(),
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => withForuiTheme(
            context,
            MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
          ),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('万册书库切换勾选不遍历全库，全选跳过歧义来源，换清单清除失效选择', (tester) async {
    final container = createContainer();
    addTearDown(db.close);
    addTearDown(container.dispose);
    final catalog = _Catalog(10000);
    Future<void> showCatalog(List<RemoteComicEntry> comics) => showPage(
      tester,
      container,
      home: RemoteLibraryPickerPage(device: peer, comics: comics),
    );
    await showCatalog(catalog);
    expect(find.text('已选 0 / 9999 本'), findsOneWidget);
    catalog.reads = 0;
    await tap(tester, find.text('Book 0'));
    expect(find.text('已选 1 / 9999 本'), findsOneWidget);
    expect(catalog.reads, lessThan(1000));
    await tap(tester, find.text('全选'));
    expect(find.text('已选 9999 / 9999 本'), findsOneWidget);
    await showCatalog([catalog[0], catalog[1]]);
    expect(find.text('已选 1 / 1 本'), findsOneWidget);
    await showCatalog([catalog[1]]);
    expect(find.text('已选 0 / 0 本'), findsOneWidget);
  });

  testWidgets(
    'checkbox selection persists and bookmarks-only sync skips progress choice and files',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var container = createContainer();
      addTearDown(() => container.dispose());
      addTearDown(db.close);
      await showPage(tester, container);
      for (final key in [
        'readingProgress',
        'readerSettings',
        'favorites',
        'bookmarks',
        'tags',
        'collections',
        'pageColorIndex',
        'pageOcrIndex',
        'comicFiles',
      ]) {
        expect(
          tester
              .widget<FCheckbox>(find.byKey(ValueKey('sync-selection-$key')))
              .value,
          isTrue,
        );
        if (key != 'bookmarks') {
          await tap(tester, find.byKey(ValueKey('sync-selection-$key')));
        }
      }
      expect(
        container.read(syncSelectionProvider),
        _none.copyWith(bookmarks: true),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
      container = createContainer();
      await showPage(tester, container);
      expect(
        container.read(syncSelectionProvider),
        _none.copyWith(bookmarks: true),
      );
      expect(
        tester
            .widget<FCheckbox>(
              find.byKey(const ValueKey('sync-selection-bookmarks')),
            )
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<FCheckbox>(
              find.byKey(const ValueKey('sync-selection-comicFiles')),
            )
            .value,
        isFalse,
      );

      await tap(tester, find.byKey(const ValueKey('sync-merge-button')));
      expect(find.text('以谁的阅读进度为主？'), findsNothing);
      expect(metadata.merges, hasLength(1));
      expect(metadata.merges.single, ['peer']);
      expect(files.planCalls, 0);
      expect(files.runPendingCalls, 0);
      expect(find.text('所选阅读数据已同步'), findsWidgets);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  for (final (key, label, selected) in [
    ('readerSettings', '阅读设置', _none.copyWith(readerSettings: true)),
    ('pageColorIndex', '漫画页颜色索引', _none.copyWith(pageColorIndex: true)),
    ('pageOcrIndex', '漫画页台词（OCR）', _none.copyWith(pageOcrIndex: true)),
  ]) {
    testWidgets(
      '$key alone persists and can start a sync without comic files',
      (tester) async {
        var container = createContainer();
        addTearDown(() => container.dispose());
        addTearDown(db.close);
        await container.read(syncSelectionProvider.notifier).set(_none);
        await showPage(tester, container);
        final index = find.byKey(ValueKey('sync-selection-$key'));
        expect(find.text(label), findsOneWidget);
        expect(tester.widget<FCheckbox>(index).value, isFalse);
        await tap(tester, index);
        expect(container.read(syncSelectionProvider), selected);
        expect(
          find.byKey(const ValueKey('sync-selection-empty')),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        container.dispose();

        container = createContainer();
        await showPage(tester, container);
        expect(tester.widget<FCheckbox>(index).value, isTrue);
        await tap(tester, find.byKey(const ValueKey('sync-merge-button')));
        expect(metadata.merges.single, ['peer']);
        expect(files.planCalls, 0);
        expect(files.runPendingCalls, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }

  testWidgets(
    'files-only merge plans files without metadata or source dialog',
    (tester) async {
      final container = createContainer();
      addTearDown(container.dispose);
      addTearDown(db.close);
      await container
          .read(syncSelectionProvider.notifier)
          .set(_none.copyWith(comicFiles: true));
      await showPage(tester, container);
      await tap(tester, find.byKey(const ValueKey('sync-merge-button')));
      expect(find.text('以谁的阅读进度为主？'), findsNothing);
      expect(metadata.merges, isEmpty);
      expect(metadata.calls, isEmpty);
      expect(files.planCalls, 1);
      expect(files.runPendingCalls, 1);
      expect(find.byKey(const ValueKey('sync-device-peer')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'empty selection disables all new sync actions and explains why',
    (tester) async {
      final container = createContainer();
      addTearDown(container.dispose);
      addTearDown(db.close);
      await container.read(syncSelectionProvider.notifier).set(_none);
      for (final state in [SyncTaskState.paused, SyncTaskState.failed]) {
        await container
            .read(transferTaskStoreProvider)
            .insert(
              SyncTask(
                id: state.name,
                deviceId: peer.deviceId,
                type: SyncTaskType.fileTransfer,
                comicSyncKey: 'comic',
                remoteRef: state.name,
                fileName: '${state.name}.jpg',
                targetPath: '/tmp/${state.name}.jpg',
                state: state,
              ),
            );
      }
      await showPage(tester, container);
      expect(
        tester
            .widget<UiButton>(find.byKey(const ValueKey('sync-merge-button')))
            .enabled,
        isFalse,
      );
      await tap(tester, find.byKey(const ValueKey('sync-merge-button')));
      await tester.ensureVisible(
        find.byKey(const ValueKey('sync-selection-empty')),
      );
      await tester.pumpAndSettle();
      expect(find.text('请至少选择一项同步内容'), findsOneWidget);
      expect(find.byKey(const ValueKey('sync-device-peer')), findsNothing);
      expect(metadata.merges, isEmpty);
      expect(metadata.calls, isEmpty);
      expect(files.planCalls, 0);
      final taskMenu = tester.widget<UiMenu>(
        find.ancestor(
          of: find.byKey(const ValueKey('sync-task-options')),
          matching: find.byType(UiMenu),
        ),
      );
      final resumeAll = taskMenu.items!.singleWhere(
        (entry) =>
            entry.child is Text && (entry.child as Text).data == '继续本机文件',
      );
      expect(resumeAll.enabled, isFalse);
      for (final key in ['sync-resume-paused', 'sync-retry-failed']) {
        final action = find.byKey(ValueKey(key));
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        expect(tester.widget<UiIconButton>(action).enabled, isFalse);
        await tester.tap(action);
        await tester.pumpAndSettle();
      }
      expect(files.runPendingCalls, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'selection uses two wide columns and one narrow large-text column',
    (tester) async {
      final container = createContainer();
      addTearDown(container.dispose);
      addTearDown(db.close);
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await showPage(tester, container);
      final progress = find.byKey(
        const ValueKey('sync-selection-readingProgress'),
      );
      final settings = find.byKey(
        const ValueKey('sync-selection-readerSettings'),
      );
      expect(tester.getTopLeft(progress).dy, tester.getTopLeft(settings).dy);
      expect(
        tester.getTopLeft(settings).dx,
        greaterThan(tester.getTopLeft(progress).dx),
      );
      tester.view.physicalSize = const Size(390, 1500);
      await showPage(tester, container, scale: 2);
      await tap(tester, find.byKey(const ValueKey('sync-mobile-options')));
      expect(
        tester.getTopLeft(settings).dy,
        greaterThan(tester.getTopLeft(progress).dy),
      );
      expect(tester.getTopLeft(settings).dx, tester.getTopLeft(progress).dx);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
