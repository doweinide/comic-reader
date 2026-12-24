import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/settings/data/automatic_backup_service.dart';
import 'package:flutter_starter/features/settings/data/library_backup_service.dart';
import 'package:flutter_starter/features/settings/domain/automatic_backup.dart';
import 'package:flutter_starter/features/settings/domain/library_backup.dart';

import 'library_backup_test.dart' show seed;

class _GatedSettings extends AppSettingDao {
  _GatedSettings(super.db);
  final entered = Completer<void>();
  final release = Completer<void>();
  final reads = <String>[];
  final writes = <String>[];
  @override
  Future<String?> get(String key) async {
    reads.add(key);
    final value = await super.get(key);
    if (key == AutomaticBackupService.optionsKey) {
      if (!entered.isCompleted) entered.complete();
      await release.future;
    }
    return value;
  }

  @override
  Future<void> set(String key, String value) async {
    writes.add(key);
    return super.set(key, value);
  }
}

class _GatedDatabase extends AppDatabase {
  _GatedDatabase() : super.forTesting(NativeDatabase.memory());
  late final gated = _GatedSettings(this);
  @override
  AppSettingDao get appSettingDao => gated;
}

class _GatedDirectory implements Directory {
  _GatedDirectory(this.delegate);
  final Directory delegate;
  final entered = Completer<void>();
  final release = Completer<void>();
  int lists = 0;
  @override
  String get path => delegate.path;
  @override
  Future<bool> exists() async {
    if (!entered.isCompleted) entered.complete();
    await release.future;
    return true;
  }

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) {
    lists++;
    return delegate.list(recursive: recursive, followLinks: followLinks);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GatedMetadata extends LibraryBackupService {
  _GatedMetadata(super.db);
  final entered = Completer<void>();
  final release = Completer<void>();
  @override
  Future<LibraryBackup> exportPublic() async {
    final backup = await super.exportPublic();
    entered.complete();
    await release.future;
    return backup;
  }
}

void main() {
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('backup_dispose_');
  });
  tearDown(() => directory.delete(recursive: true));

  test(
    'dispose during initial settings read prevents status reads, queued configure and create after DB close',
    () async {
      final db = _GatedDatabase();
      final service = AutomaticBackupService(
        db,
        LibraryBackupService(db),
        directory,
      );
      final start = service.start();
      final configure = service.configure(
        const AutomaticBackupOptions(enabled: true),
      );
      final create = service.createNow();
      await db.gated.entered.future;
      await service.dispose();
      await db.close();
      db.gated.release.complete();
      await start;
      await configure;
      expect(await create, null);
      expect(db.gated.reads, [AutomaticBackupService.optionsKey]);
      expect(db.gated.writes, isEmpty);
      await service.start();
      await service.dispose();
      expect(await directory.list().toList(), isEmpty);
    },
  );

  test(
    'dispose during directory listing initialization does not continue IO or revive listeners',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final gate = _GatedDirectory(directory);
      final service = AutomaticBackupService(
        db,
        LibraryBackupService(db),
        gate,
      );
      final start = service.start();
      await gate.entered.future;
      await service.dispose();
      await db.close();
      gate.release.complete();
      await start;
      expect(gate.lists, 0);
      service.setActive(true);
      service.notifyChanged();
      await service.dispose();
    },
  );

  test(
    'dispose during snapshot export waits for safe cancellation without files or status writes',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await seed(db);
      final metadata = _GatedMetadata(db);
      final service = AutomaticBackupService(db, metadata, directory);
      final create = service.createNow();
      await metadata.entered.future;
      final closing = service.dispose();
      metadata.release.complete();
      expect(await create, null);
      await closing;
      expect(
        await db.appSettingDao.get(AutomaticBackupService.statusKey),
        null,
      );
      expect(await directory.list().toList(), isEmpty);
      await db.close();
    },
  );
}
