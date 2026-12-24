import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/settings/data/automatic_backup_service.dart';
import 'package:flutter_starter/features/settings/data/library_backup_service.dart';
import 'package:flutter_starter/features/settings/domain/automatic_backup.dart';
import 'package:flutter_starter/features/settings/domain/library_backup.dart';

import 'library_backup_test.dart' show seed;

class _Metadata extends LibraryBackupService {
  _Metadata(super.db);
  bool fail = false;
  @override
  Future<LibraryBackup> export() async {
    if (fail) throw StateError('synthetic export failure');
    return super.export();
  }

  @override
  Future<LibraryBackup> exportPublic() async {
    if (fail) throw StateError('synthetic export failure');
    return super.exportPublic();
  }
}

void main() {
  late AppDatabase db;
  late Directory directory;
  late AutomaticBackupService service;
  late _Metadata metadata;
  var tick = 0;

  setUp(() async {
    tick = 0;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    directory = await Directory.systemTemp.createTemp('automatic_backup_');
    metadata = _Metadata(db);
    service = AutomaticBackupService(
      db,
      metadata,
      directory,
      debounce: const Duration(milliseconds: 20),
      clock: () => DateTime.utc(2026).add(Duration(microseconds: ++tick)),
    );
  });
  tearDown(() async {
    await service.dispose();
    await db.close();
    await directory.delete(recursive: true);
  });

  Future<void> waitFor(bool Function(AutomaticBackupState) condition) async {
    if (condition(service.state)) return;
    await service.changes
        .firstWhere(condition)
        .timeout(const Duration(seconds: 3));
  }

  test(
    'defaults disabled; manual local snapshot excludes private rows and secret settings',
    () async {
      await seed(db, path: '/comics/Public');
      await seed(db, path: '/comics/Private', private: true);
      await db.appSettingDao.set('trusted_token', 'secret-token');
      await service.start();
      expect(service.state.options.enabled, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(service.state.entries, isEmpty);
      final entry = (await service.createNow())!;
      final backup = await service.read(entry);
      expect(backup.comics, hasLength(1));
      expect(backup.comics.single['key'], 'public');
      expect(backup.encode(), isNot(contains('secret-token')));
      expect(backup.encode(), isNot(contains('/comics/')));
    },
  );

  test(
    'enabled database changes debounce to a snapshot; its own status writes do not loop',
    () async {
      final (id, _) = await seed(db);
      await service.configure(const AutomaticBackupOptions(enabled: true));
      for (var i = 0; i < 5; i++) {
        await (db.update(db.comics)..where((t) => t.id.equals(id))).write(
          ComicsCompanion(author: Value('Author $i')),
        );
      }
      await waitFor((state) => !state.busy && state.entries.length == 1);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(service.state.entries, hasLength(1));
      expect(
        (await service.read(
          service.state.entries.single,
        )).comics.single['author'],
        'Author 4',
      );
    },
  );

  test('自动备份观察同页新增书签并保存各自标识', () async {
    final (comic, chapter) = await seed(db);
    final store = BookmarkLocalStore(db);
    final firstId = Bookmark.newEntryId();
    final secondId = Bookmark.newEntryId();
    await store.save(
      Bookmark(
        id: 1,
        comicId: comic,
        chapterId: chapter,
        page: 2,
        entryId: firstId,
      ),
    );
    await service.configure(const AutomaticBackupOptions(enabled: true));
    await waitFor((state) => !state.busy && state.entries.length == 1);
    await store.save(
      Bookmark(
        id: 2,
        comicId: comic,
        chapterId: chapter,
        page: 2,
        entryId: secondId,
      ),
    );
    await waitFor((state) => !state.busy && state.entries.length == 2);
    final backup = await service.read(service.state.entries.first);
    final records = (backup.comics.single['bookmarks'] as List).cast<Map>();
    expect(
      records.map((b) => b['entryId']),
      unorderedEquals([firstId, secondId]),
    );
  });
  test(
    'public-only snapshot excludes invalid private annotations before serialization',
    () async {
      await seed(db, path: '/comics/Public');
      final (comic, chapter) = await seed(
        db,
        path: '/comics/Private',
        private: true,
      );
      await db.appSettingDao.set(
        'library_bookmark_v1_${comic}_${chapter}_1',
        '{"note":"${'x' * 8193}"}',
      );
      final entry = (await service.createNow())!;
      expect((await service.read(entry)).comics.single['key'], 'public');
      await expectLater(metadata.export(), throwsFormatException);
    },
  );

  test(
    'suspend leaves changes dirty and resume creates only the latest snapshot',
    () async {
      final (id, _) = await seed(db);
      service.setActive(false);
      await service.configure(const AutomaticBackupOptions(enabled: true));
      await (db.update(db.comics)..where((t) => t.id.equals(id))).write(
        const ComicsCompanion(author: Value('While inactive')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(service.state.entries, isEmpty);
      service.setActive(true);
      await waitFor((state) => !state.busy && state.entries.length == 1);
      expect(
        (await service.read(
          service.state.entries.single,
        )).comics.single['author'],
        'While inactive',
      );
    },
  );

  test(
    'retention applies count and byte quota without deleting unrelated files',
    () async {
      await seed(db);
      final unrelated = await File(
        '${directory.path}/personal.json',
      ).writeAsString('keep me');
      for (var i = 1; i <= 2; i++) {
        final file = await File(
          '${directory.path}/metadata-$i-0000000000000000.json',
        ).open(mode: FileMode.write);
        await file.truncate(20 * 1024 * 1024);
        await file.close();
      }
      await service.configure(
        const AutomaticBackupOptions(maxCount: 3, maxMiB: 32),
      );
      expect(
        service.state.entries.fold<int>(
          0,
          (total, entry) => total + entry.bytes,
        ),
        lessThanOrEqualTo(32 * 1024 * 1024),
      );
      await service.createNow();
      await service.createNow();
      await service.configure(
        const AutomaticBackupOptions(maxCount: 1, maxMiB: 32),
      );
      expect(service.state.entries, hasLength(1));
      expect(await unrelated.readAsString(), 'keep me');
    },
  );

  test(
    'failed export preserves previous file and exposes persistent error; retry clears it',
    () async {
      await seed(db);
      final before = (await service.createNow())!;
      final beforeText = (await service.read(before)).encode();
      metadata.fail = true;
      await expectLater(service.createNow(), throwsStateError);
      expect(service.state.error, contains('synthetic export failure'));
      expect((await service.read(before)).encode(), beforeText);
      expect(
        await db.appSettingDao.get(AutomaticBackupService.statusKey),
        contains('synthetic export failure'),
      );
      metadata.fail = false;
      await service.createNow();
      expect(service.state.error, isNull);
      expect(
        await directory.list().where((entity) => entity is Directory).toList(),
        isEmpty,
      );
    },
  );

  test(
    'configuration and success survive service recreation; unchanged metadata is not duplicated automatically',
    () async {
      await seed(db);
      await service.configure(
        const AutomaticBackupOptions(
          enabled: true,
          maxCount: 3,
          includePrivate: true,
        ),
      );
      await waitFor((state) => !state.busy && state.entries.length == 1);
      await service.dispose();
      service = AutomaticBackupService(
        db,
        metadata,
        directory,
        debounce: const Duration(milliseconds: 20),
      );
      await service.start();
      expect(service.state.options.includePrivate, isTrue);
      expect(service.state.options.maxCount, 3);
      expect(service.state.lastSuccess, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(service.state.entries, hasLength(1));
    },
  );

  test(
    'disabling stops queued scheduling but retains existing snapshots and explicit create works',
    () async {
      await seed(db);
      await service.configure(const AutomaticBackupOptions(enabled: true));
      await service.configure(const AutomaticBackupOptions(enabled: false));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(service.state.entries, isEmpty);
      await service.createNow();
      expect(service.state.entries, hasLength(1));
    },
  );

  test('invalid owned name cannot read or delete an arbitrary file', () async {
    final entry = AutomaticBackupEntry(
      name: '../outside.json',
      createdAt: DateTime.utc(2026),
      bytes: 1,
    );
    await service.start();
    await expectLater(service.read(entry), throwsFormatException);
    await expectLater(service.delete(entry), throwsFormatException);
  });
}
