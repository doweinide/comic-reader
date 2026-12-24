import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/constants/app_constants.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/page_color_schema.dart';

import '../../helpers/legacy_character_schema.dart';

void main() {
  test('v11 现有色板、透明页、失败页与进度在升级后保留', () async {
    final revision = 'sha256-file:${'a' * 64}';
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (sql) {
          sql.execute(
            'CREATE TABLE chapters (id INTEGER PRIMARY KEY,comic_id INTEGER,sort_key TEXT)',
          );
          sql.execute(
            'CREATE TABLE file_references (chapter_id INTEGER NOT NULL, file_hash TEXT)',
          );
          for (final statement in pageColorSchema) {
            sql.execute(statement);
          }
          sql.execute('INSERT INTO chapters(id) VALUES (7)');
          sql.execute(
            'INSERT INTO page_color_chapters VALUES (7, ?, 3, 3, 2, 1)',
            [revision],
          );
          sql.execute(
            'INSERT INTO page_color_pages VALUES (7,0,0),(7,1,0),(7,2,1)',
          );
          sql.execute(
            'INSERT INTO page_color_tones VALUES (16711680,1,.2,.1,.1)',
          );
          sql.execute(
            'INSERT INTO page_color_swatches VALUES (7,0,0,16711680,.8)',
          );
          sql.execute(legacyCharacterSchema);
          sql.execute('PRAGMA user_version = 11');
        },
      ),
    );
    addTearDown(db.close);
    expect(
      (await db.customSelect('SELECT * FROM page_color_chapters').getSingle())
          .data,
      {
        'chapter_id': 7,
        'revision': revision,
        'page_count': 3,
        'next_page': 3,
        'indexed_pages': 2,
        'failed_pages': 1,
        'algorithm': 1,
      },
    );
    final pages = await db.customSelect('''
      SELECT p.failed, s.rgb, s.fraction FROM page_color_pages p
      LEFT JOIN page_color_swatches s USING (chapter_id, page)
      ORDER BY p.page
    ''').get();
    expect(pages.map((row) => row.data), [
      {'failed': 0, 'rgb': 16711680, 'fraction': .8},
      {'failed': 0, 'rgb': null, 'fraction': null},
      {'failed': 1, 'rgb': null, 'fraction': null},
    ]);
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      AppConstants.databaseVersion,
    );
  });
}
