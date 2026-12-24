import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_task_local_data_source.dart';

void main() {
  test('v17 升级保留暂停断点，章节齐套检查使用漫画、章节与状态索引', () async {
    final folder = await Directory.systemTemp.createTemp('transfer-index-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/library.sqlite');
    final old = AppDatabase.forTesting(NativeDatabase(file));
    await old.customStatement('DROP INDEX idx_transfer_chapter_state');
    await old.customStatement('''
      WITH RECURSIVE seq(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM seq WHERE i<10000)
      INSERT INTO transfer_tasks(id,device_id,comic_sync_key,chapter_sort_key,
        remote_ref,file_name,target_path,state,file_size,transferred_bytes)
      SELECT 'task-'||i,'peer','book-'||(i/100),'chapter-'||(i%10),
        'ref',i||'.jpg','/books/'||i||'.jpg',
        CASE WHEN i=5050 THEN 'paused' ELSE 'completed' END,1024,
        CASE WHEN i=5050 THEN 512 ELSE 1024 END FROM seq
    ''');
    await old.customStatement('PRAGMA user_version=17');
    await old.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final store = TransferTaskLocalDataSource(db);
    final paused = (await store.getById('task-5050'))!;
    expect(paused.transferredBytes, 512);
    expect(paused.state.name, 'paused');
    expect(await store.readyChapter('book-50', 'chapter-0'), isEmpty);
    expect(await store.readyChapter('book-50', 'chapter-1'), hasLength(10));
    final plan = await db.customSelect('''
      EXPLAIN QUERY PLAN SELECT 1 FROM transfer_tasks
      WHERE comic_sync_key='book-50' AND chapter_sort_key='chapter-0'
        AND state NOT IN ('completed','merging')
    ''').get();
    expect(
      plan.map((row) => row.read<String>('detail')).join(' '),
      contains('idx_transfer_chapter_state'),
    );
  });

  test(
    'v16 large library upgrade preserves rows and uses ordered public indexes',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'large-library-index-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/library.sqlite');
      final old = AppDatabase.forTesting(NativeDatabase(file));
      const count = 10000;
      await old.batch((batch) {
        batch.insertAll(old.comics, [
          for (var i = 0; i < count; i++)
            ComicsCompanion.insert(
              title: 'Book $i',
              sortKey: i.toString().padLeft(6, '0'),
              sourcePath: '/library/$i.cbz',
              isPrivate: Value(i % 10 == 0),
            ),
        ]);
      });
      const indexes = [
        'idx_chapter_reading_order',
        'idx_comic_public_title',
        'idx_comic_public_added',
        'idx_comic_public_history',
        'idx_comic_root_public_title',
      ];
      for (final name in indexes) {
        await old.customStatement('DROP INDEX $name');
      }
      await old.customStatement('PRAGMA user_version=16');
      await old.close();

      final db = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(db.close);
      expect(await db.comicDao.watchPublicCount().first, 9000);
      expect(
        (await db.comicDao.watchPublicSearch('Book', 4, resultLimit: 20).first)
            .length,
        20,
      );
      final plans = await db
          .customSelect(
            'EXPLAIN QUERY PLAN SELECT id FROM comics WHERE is_private=0 ORDER BY sort_key,id LIMIT 20',
          )
          .get();
      expect(
        plans.map((row) => row.data.values.join(' ')).join(' '),
        contains('idx_comic_public_title'),
      );
      final rows = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type='index'")
          .get();
      expect(rows.map((row) => row.read<String>('name')), containsAll(indexes));
      expect((await db.comicDao.getById(1))!.isPrivate, isTrue);
      expect((await db.comicDao.getById(count))!.title, 'Book 9999');
    },
  );
}
