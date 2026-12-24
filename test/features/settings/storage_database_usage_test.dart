import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/settings/data/storage_database_usage.dart';

void main() {
  test(
    'attributes shared rows and keeps WAL bytes in the physical total',
    () async {
      final directory = await Directory.systemTemp.createTemp('comic_storage_');
      final file = File('${directory.path}/reader.sqlite');
      final db = AppDatabase.forTesting(
        NativeDatabase(
          file,
          setup: (sqlite) {
            sqlite.execute('PRAGMA journal_mode = WAL');
            sqlite.execute('PRAGMA wal_autocheckpoint = 0');
          },
        ),
      );
      addTearDown(() async {
        await db.close();
        await directory.delete(recursive: true);
      });

      final before = await readStorageDatabaseUsage(db);
      final bookmarkKey = LibraryStorageKeys.bookmark(10, 20, 3);
      final bookmarkValue = '书签${'X' * (128 * 1024)}';
      const cacheKey = 'reader_crop_v1_chapter_10';
      const cacheValue = '{"hit":false}';
      const settingsKey = 'reader_config';
      const settingsValue = '暗色';
      await db.appSettingDao.set(bookmarkKey, bookmarkValue);
      await db.appSettingDao.set(cacheKey, cacheValue);
      await db.appSettingDao.set(settingsKey, settingsValue);
      final usage = await readStorageDatabaseUsage(db);

      expect(usage.libraryIndexBytes, greaterThan(0));
      expect(usage.pageColorIndexBytes, greaterThan(0));
      expect(usage.characterBytes, greaterThan(0));
      expect(usage.readingDataBytes, greaterThan(0));
      expect(usage.syncDataBytes, greaterThan(0));
      expect(
        usage.bookmarkBytes - before.bookmarkBytes,
        utf8.encode(bookmarkKey + bookmarkValue).length,
      );
      expect(usage.cacheBytes, utf8.encode(cacheKey + cacheValue).length);
      expect(
        usage.settingsBytes,
        utf8.encode(settingsKey + settingsValue).length,
      );
      expect(usage.isEstimated, isTrue);
      expect(usage.hasUnreadableFiles, isFalse);

      final files = [file, File('${file.path}-wal'), File('${file.path}-shm')];
      final lengths = [for (final part in files) await part.length()];
      expect(lengths[1], greaterThan(0));
      expect(usage.filePaths.map((path) => File(path).uri.pathSegments.last), {
        'reader.sqlite',
        'reader.sqlite-wal',
        'reader.sqlite-shm',
        'reader.sqlite-journal',
      });
      expect(
        usage.libraryIndexBytes +
            usage.pageColorIndexBytes +
            usage.bookmarkBytes +
            usage.readingDataBytes +
            usage.characterBytes +
            usage.syncDataBytes +
            usage.cacheBytes +
            usage.settingsBytes +
            usage.otherBytes,
        lengths.fold(0, (total, length) => total + length),
      );
    },
  );
}
