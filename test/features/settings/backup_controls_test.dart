import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/settings/data/backup_file_store.dart';
import 'package:flutter_starter/features/settings/data/library_backup_service.dart';
import 'package:flutter_starter/features/settings/domain/library_backup.dart';
import 'package:flutter_starter/features/settings/presentation/providers/backup_providers.dart';
import 'package:flutter_starter/features/settings/presentation/widgets/backup_controls.dart';

import '../../helpers/forui_test_app.dart';

class _Service extends LibraryBackupService {
  _Service(super.db);
  int restores = 0;
  final backup = LibraryBackup.parse(
    jsonEncode({
      'format': LibraryBackup.format,
      'version': 1,
      'createdAt': '2026-01-01T00:00:00Z',
      'comics': [],
      'tags': [],
      'collections': [],
    }),
  );

  @override
  Future<LibraryBackup> export() async => backup;

  @override
  Future<BackupPreview> preview(LibraryBackup backup) async => BackupPreview(
    backup: backup,
    matched: 3,
    missing: 2,
    ambiguous: 1,
    missingChapters: 4,
    privateComics: 0,
  );

  @override
  Future<BackupRestoreResult> restore(LibraryBackup backup) async {
    restores++;
    return const BackupRestoreResult(3, 3, 4);
  }
}

class _Store extends BackupFileStore {
  _Store(this.backup);
  final LibraryBackup backup;
  int saves = 0;
  @override
  Future<LibraryBackup?> pick() async => backup;
  @override
  Future<bool> save(LibraryBackup backup) async {
    saves++;
    return true;
  }
}

void main() {
  late AppDatabase db;
  late _Service service;
  late _Store store;
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = _Service(db);
    store = _Store(service.backup);
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        libraryBackupServiceProvider.overrideWithValue(service),
        backupFileStoreProvider.overrideWithValue(store),
      ],
      child: MaterialApp(
        builder: withForuiTheme,
        home: const Scaffold(body: BackupControls()),
      ),
    ),
  );

  testWidgets(
    'restore preview gives concrete matches and cancel leaves data unchanged',
    (tester) async {
      await pump(tester);
      await tester.tap(find.text('从备份恢复'));
      await tester.pumpAndSettle();
      expect(find.text('恢复预检'), findsOneWidget);
      expect(find.textContaining('可匹配 3 本'), findsOneWidget);
      expect(find.textContaining('未找到 2 本'), findsOneWidget);
      expect(service.restores, 0);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(service.restores, 0);
    },
  );

  testWidgets(
    'restore commits after confirmation and reports its actual result',
    (tester) async {
      await pump(tester);
      await tester.tap(find.text('从备份恢复'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('合并恢复'));
      await tester.pumpAndSettle();
      expect(service.restores, 1);
      expect(find.textContaining('已恢复 3 本'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'export explains metadata and excludes secrets before save picker',
    (tester) async {
      await pump(tester);
      await tester.tap(find.text('导出元数据备份'));
      await tester.pumpAndSettle();
      expect(find.textContaining('不包含漫画文件'), findsOneWidget);
      expect(store.saves, 0);
      await tester.tap(find.text('选择保存位置'));
      await tester.pumpAndSettle();
      expect(store.saves, 1);
      expect(find.text('备份已导出'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    },
  );
}
