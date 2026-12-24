import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/settings/data/automatic_backup_service.dart';
import 'package:flutter_starter/features/settings/data/backup_file_store.dart';
import 'package:flutter_starter/features/settings/data/library_backup_service.dart';
import 'package:flutter_starter/features/settings/domain/automatic_backup.dart';
import 'package:flutter_starter/features/settings/domain/library_backup.dart';
import 'package:flutter_starter/features/settings/presentation/providers/backup_providers.dart';
import 'package:flutter_starter/features/settings/presentation/widgets/automatic_backup_panel.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';

final _backup = LibraryBackup.parse(
  jsonEncode({
    'format': LibraryBackup.format,
    'version': 1,
    'createdAt': '2026-01-01T00:00:00Z',
    'tags': [],
    'collections': [],
    'comics': [
      {
        'key': 'missing',
        'title': 'Missing comic',
        'sortKey': 'missing',
        'favorite': false,
        'private': false,
        'updatedAt': '2026-01-01T00:00:00Z',
        'tags': [],
        'collections': [],
        'favoritePages': [],
        'pairings': [],
      },
    ],
  }),
);

class _Metadata extends LibraryBackupService {
  _Metadata(super.db);
  Map<int, int>? restoredMappings;
  @override
  Future<BackupPreview> preview(LibraryBackup backup) async => BackupPreview(
    backup: backup,
    matched: 0,
    missing: 1,
    ambiguous: 0,
    missingChapters: 0,
    privateComics: 0,
  );
  @override
  Future<List<BackupMappingOption>> mappingOptions(
    LibraryBackup backup,
  ) async => [
    const BackupMappingOption(
      index: 0,
      title: 'Missing comic',
      key: 'missing',
      automaticComicId: null,
    ),
  ];
  @override
  Future<List<BackupLocalTarget>> localMappingTargets() async => [
    const BackupLocalTarget(id: 9, title: 'Authorized local comic'),
  ];
  @override
  Future<BackupPreview> previewMapped(
    LibraryBackup backup,
    Map<int, int> mappings,
  ) async => BackupPreview(
    backup: backup,
    matched: mappings.length,
    missing: 1 - mappings.length,
    ambiguous: 0,
    missingChapters: 0,
    privateComics: 0,
  );
  @override
  Future<BackupRestoreResult> restoreMapped(
    LibraryBackup backup,
    Map<int, int> mappings,
  ) async {
    restoredMappings = {...mappings};
    return const BackupRestoreResult(1, 0, 0);
  }
}

class _FileStore extends BackupFileStore {
  int saves = 0;
  @override
  Future<LibraryBackup?> pick() async => _backup;
  @override
  Future<bool> save(LibraryBackup backup) async {
    saves++;
    return true;
  }
}

class _Automatic extends AutomaticBackupService {
  _Automatic(super.db, super.metadata, super.directory);
  final _events = StreamController<AutomaticBackupState>.broadcast();
  AutomaticBackupState current = const AutomaticBackupState();
  final configured = <AutomaticBackupOptions>[];
  int creates = 0;
  int deletes = 0;
  final activeStates = <bool>[];
  @override
  void setActive(bool active) => activeStates.add(active);
  @override
  AutomaticBackupState get state => current;
  @override
  Stream<AutomaticBackupState> get changes => _events.stream;
  @override
  Future<void> start() async {}
  @override
  Future<void> configure(AutomaticBackupOptions options) async {
    configured.add(options);
    current = AutomaticBackupState(options: options, entries: current.entries);
    _events.add(current);
  }

  @override
  Future<AutomaticBackupEntry?> createNow() async {
    creates++;
    final entry = AutomaticBackupEntry(
      name: 'metadata-1-0000000000000000.json',
      createdAt: DateTime.utc(2026, 1, 2),
      bytes: 1024,
    );
    current = AutomaticBackupState(options: current.options, entries: [entry]);
    _events.add(current);
    return entry;
  }

  @override
  Future<LibraryBackup> read(AutomaticBackupEntry entry) async => _backup;
  @override
  Future<void> delete(AutomaticBackupEntry entry) async {
    deletes++;
    current = AutomaticBackupState(options: current.options);
    _events.add(current);
  }

  @override
  Future<void> dispose() => _events.close();
}

void main() {
  late AppDatabase db;
  late _Metadata metadata;
  late _Automatic automatic;
  late _FileStore store;
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    metadata = _Metadata(db);
    automatic = _Automatic(db, metadata, Directory('/unused'));
    store = _FileStore();
  });
  tearDown(() async {
    await automatic.dispose();
    await db.close();
  });
  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryBackupServiceProvider.overrideWithValue(metadata),
        automaticBackupServiceProvider.overrideWithValue(automatic),
        backupFileStoreProvider.overrideWithValue(store),
      ],
      child: MaterialApp(
        builder: withForuiTheme,
        home: const BackupSettingsPage(),
      ),
    ),
  );

  Future<void> showPanel(WidgetTester tester) async {
    await pump(tester);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'automatic controls persist enabling, create, export and confirmed delete',
    (tester) async {
      await showPanel(tester);
      await tester.tap(
        find
            .descendant(
              of: find.byType(AutomaticBackupPanel),
              matching: find.byType(FSwitch),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(automatic.configured.single.enabled, isTrue);
      await tester.ensureVisible(find.text('保存间隔'));
      await tester.tap(find.text('保存间隔'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('每 5 分钟'));
      await tester.pumpAndSettle();
      expect(automatic.configured.last.intervalMinutes, 5);
      expect(find.text('每 5 分钟'), findsOneWidget);
      await tester.ensureVisible(find.text('立即保存本地备份'));
      await tester.tap(find.text('立即保存本地备份'));
      await tester.pumpAndSettle();
      expect(automatic.creates, 1);
      final export = find.descendant(
        of: find.byType(AutomaticBackupPanel),
        matching: find.byIcon(AppIcons.upload),
      );
      await tester.ensureVisible(export);
      await tester.tap(export);
      await tester.pumpAndSettle();
      expect(store.saves, 1);
      final remove = find.descendant(
        of: find.byType(AutomaticBackupPanel),
        matching: find.byIcon(AppIcons.trash),
      );
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
      expect(automatic.deletes, 0);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除').last);
      await tester.pumpAndSettle();
      expect(automatic.deletes, 1);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'startup scheduling observes foreground lifecycle and releases its observer',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          automaticBackupServiceProvider.overrideWithValue(automatic),
        ],
      );
      await container.read(automaticBackupAutoStartProvider.future);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(automatic.activeStates.last, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(automatic.activeStates.last, isTrue);
      container.dispose();
      final before = automatic.activeStates.length;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(automatic.activeStates, hasLength(before));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  );

  testWidgets('local backup settings fit a narrow phone with scrolling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await showPanel(tester);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('立即保存本地备份'));
    await tester.tap(find.text('立即保存本地备份'));
    await tester.pumpAndSettle();
    expect(automatic.creates, 1);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('including private metadata requires its concrete confirmation', (
    tester,
  ) async {
    await showPanel(tester);
    final toggle = find
        .descendant(
          of: find.byType(AutomaticBackupPanel),
          matching: find.byType(FSwitch),
        )
        .last;
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.textContaining('备份文件未加密'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(automatic.configured, isEmpty);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('包含隐私内容'));
    await tester.pumpAndSettle();
    expect(automatic.configured.single.includePrivate, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'missing source mapping returns to preflight before a concrete merge',
    (tester) async {
      await pump(tester);
      await tester.tap(find.text('从备份恢复'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重新关联'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('backup-mapping-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Authorized local comic').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('重新预检'));
      await tester.pumpAndSettle();
      expect(find.textContaining('可匹配 1 本'), findsOneWidget);
      expect(metadata.restoredMappings, isNull);
      await tester.tap(find.text('合并恢复'));
      await tester.pumpAndSettle();
      expect(metadata.restoredMappings, {0: 9});
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
