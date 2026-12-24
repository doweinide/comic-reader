import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/constants/app_constants.dart';

import '../../helpers/legacy_character_schema.dart' show legacyTransferSchema;

void main() {
  for (final version in [7, 8]) {
    test('v$version→当前版本 升级保留章节页码和原锚点，新增部位默认完整页', () async {
      final savedAt = DateTime(2026, 1, 1, 12);
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(
          setup: (sqlite) {
            sqlite.execute(legacyTransferSchema);
            sqlite.execute(
              'CREATE TABLE file_references (chapter_id INTEGER NOT NULL,file_hash TEXT)',
            );
            // 真实旧表定义：v7 没有比例字段，v8 没有显示部位。
            sqlite.execute(
              'CREATE TABLE comics (id INTEGER PRIMARY KEY,is_private INTEGER DEFAULT 0,sort_key TEXT,created_at INTEGER,last_read_at INTEGER,library_root_id INTEGER)',
            );
            sqlite.execute(
              'CREATE TABLE chapters (id INTEGER PRIMARY KEY,comic_id INTEGER,sort_key TEXT)',
            );
            sqlite.execute('''
        CREATE TABLE reading_progress (
          id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
          comic_id INTEGER NOT NULL UNIQUE REFERENCES comics(id) ON DELETE CASCADE,
          chapter_id INTEGER REFERENCES chapters(id) ON DELETE SET NULL,
          page INTEGER NOT NULL DEFAULT 0,
          scroll_offset REAL NOT NULL DEFAULT 0,
          ${version == 8 ? 'page_fraction REAL, viewport_fraction REAL NOT NULL DEFAULT 0,' : ''}
          updated_at INTEGER NOT NULL DEFAULT (strftime('%s', CURRENT_TIMESTAMP))
        )
      ''');
            sqlite.execute('INSERT INTO comics (id) VALUES (42)');
            sqlite.execute('INSERT INTO chapters (id) VALUES (7)');
            sqlite.execute(
              'INSERT INTO reading_progress '
              '(id, comic_id, chapter_id, page, scroll_offset, updated_at) '
              'VALUES (?, ?, ?, ?, ?, ?)',
              [9, 42, 7, 5, 1234.5, savedAt.millisecondsSinceEpoch ~/ 1000],
            );
            if (version == 8) {
              sqlite.execute(
                'UPDATE reading_progress SET page_fraction = 0.6, viewport_fraction = 0.2',
              );
            }
            sqlite.execute('PRAGMA user_version = $version');
          },
        ),
      );
      addTearDown(db.close);

      final row = await db.readingProgressDao.getByComic(42);
      expect(row!.id, 9);
      expect(row.chapterId, 7);
      expect(row.page, 5);
      expect(row.scrollOffset, 1234.5);
      expect(row.updatedAt, savedAt);
      expect(row.pageFraction, version == 8 ? 0.6 : null);
      expect(row.viewportFraction, version == 8 ? 0.2 : 0.0);
      expect(row.pagePart, 'full');
      expect(
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        ),
        AppConstants.databaseVersion,
      );

      await (db.update(
        db.readingProgresses,
      )..where((entry) => entry.comicId.equals(42))).write(
        const ReadingProgressesCompanion(
          pageFraction: Value(0.6),
          viewportFraction: Value(0.2),
          pagePart: Value('right'),
        ),
      );
      final anchored = await db.readingProgressDao.getByComic(42);
      expect(anchored!.pageFraction, 0.6);
      expect(anchored.viewportFraction, 0.2);
      expect(anchored.pagePart, 'right');
      expect(anchored.scrollOffset, 1234.5);
      expect(anchored.chapterId, 7);
    });
  }
}
