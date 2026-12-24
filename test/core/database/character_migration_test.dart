import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/constants/app_constants.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/characters/data/character_repository_impl.dart';
import 'package:flutter_starter/features/characters/domain/character_models.dart';

import '../../helpers/legacy_character_schema.dart';

void main() {
  test('v14 角色按所在漫画和原创建顺序编号，保留命名及人工归属', () async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (sql) {
          sql.execute(
            'CREATE TABLE comics(id INTEGER PRIMARY KEY,is_private INTEGER DEFAULT 0,sort_key TEXT,created_at INTEGER,last_read_at INTEGER,library_root_id INTEGER)',
          );
          sql.execute(
            'CREATE TABLE chapters(id INTEGER PRIMARY KEY,comic_id INTEGER,sort_key TEXT)',
          );
          sql.execute('INSERT INTO comics(id) VALUES(2),(4)');
          sql.execute('INSERT INTO chapters(id) VALUES(1)');
          sql.execute(legacyCharacterSchema);
          sql.execute("""
            INSERT INTO character_groups(id,comic_id,name) VALUES
              (11,2,''),(18,4,'主角'),(25,4,''),(30,2,'')
          """);
          sql.execute("""
            INSERT INTO character_appearances
              (comic_id,chapter_id,group_id,page,source_key,source_revision,
               model_version,"left","top",width,height,confidence,embedding,manually_assigned)
            VALUES(4,1,18,0,'0.jpg','v1','m',0,0,1,1,0.9,X'ABCD',1)
          """);
          sql.execute('PRAGMA user_version=14');
        },
      ),
    );
    addTearDown(db.close);
    final groups = await db.select(db.characterGroups).get();
    expect(
      {for (final g in groups) g.id: (g.comicId, g.localNumber, g.name)},
      {11: (2, 1, ''), 18: (4, 1, '主角'), 25: (4, 2, ''), 30: (2, 2, '')},
    );
    final face = await db.select(db.characterAppearances).getSingle();
    expect(face.groupId, 18);
    expect(face.manuallyAssigned, isTrue);
    expect(face.embedding, [0xab, 0xcd]);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    final indexes = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type='index'")
        .get();
    expect(
      indexes.map((r) => r.read<String>('name')),
      containsAll([
        'idx_character_groups_number',
        'idx_character_group_samples',
      ]),
    );
  });

  test('v9 升级新增角色数据表，保留原漫画、章节和精确阅读锚点', () async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (sqlite) {
          sqlite.execute(legacyTransferSchema);
          sqlite.execute(
            'CREATE TABLE file_references (chapter_id INTEGER NOT NULL,file_hash TEXT)',
          );
          // This is the existing v9 schema, before character tables existed.
          sqlite.execute('''
            CREATE TABLE comics (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              title TEXT NOT NULL, sort_key TEXT NOT NULL,
              source_path TEXT NOT NULL, author TEXT, cover_path TEXT,
              library_root_id INTEGER, favorite INTEGER NOT NULL DEFAULT 0,
              is_private INTEGER NOT NULL DEFAULT 0, last_read_at INTEGER,
              created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
            )
          ''');
          sqlite.execute('''
            CREATE TABLE chapters (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              comic_id INTEGER NOT NULL REFERENCES comics(id) ON DELETE CASCADE,
              title TEXT NOT NULL, path TEXT NOT NULL, sort_key TEXT NOT NULL,
              page_count INTEGER NOT NULL DEFAULT 0,
              file_size INTEGER NOT NULL DEFAULT 0,
              file_modified_at INTEGER, created_at INTEGER NOT NULL
            )
          ''');
          sqlite.execute('''
            CREATE TABLE reading_progress (
              id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
              comic_id INTEGER NOT NULL UNIQUE REFERENCES comics(id) ON DELETE CASCADE,
              chapter_id INTEGER REFERENCES chapters(id) ON DELETE SET NULL,
              page INTEGER NOT NULL DEFAULT 0,
              page_part TEXT NOT NULL DEFAULT 'full',
              scroll_offset REAL NOT NULL DEFAULT 0,
              page_fraction REAL,
              viewport_fraction REAL NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL
            )
          ''');
          sqlite.execute('''
            INSERT INTO comics
              (id,title,sort_key,source_path,favorite,created_at,updated_at)
              VALUES (42,'原漫画','原漫画','/original.cbz',1,1000,2000)
          ''');
          sqlite.execute('''
            INSERT INTO chapters
              (id,comic_id,title,path,sort_key,page_count,file_size,created_at)
              VALUES (7,42,'原章节','/original.cbz','1',10,123456,1000)
          ''');
          sqlite.execute('''
            INSERT INTO reading_progress
              (id,comic_id,chapter_id,page,page_part,scroll_offset,
               page_fraction,viewport_fraction,updated_at)
              VALUES (9,42,7,5,'right',1234.5,0.6,0.2,2000)
          ''');
          sqlite.execute('PRAGMA user_version = 9');
        },
      ),
    );
    addTearDown(db.close);

    final comic = await db.comicDao.getById(42);
    expect(comic!.title, '原漫画');
    expect(comic.sourcePath, '/original.cbz');
    expect(comic.favorite, isTrue);
    final progress = await db.readingProgressDao.getByComic(42);
    expect(progress!.chapterId, 7);
    expect(progress.page, 5);
    expect(progress.pagePart, 'right');
    expect(progress.scrollOffset, 1234.5);
    expect(progress.pageFraction, 0.6);
    expect(progress.viewportFraction, 0.2);
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      AppConstants.databaseVersion,
    );
    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    expect(
      tables.map((row) => row.read<String>('name')),
      containsAll([
        'character_groups',
        'character_appearances',
        'character_analyzed_pages',
      ]),
    );

    final repository = CharacterRepositoryImpl(db);
    await repository.savePage(
      comicId: 42,
      chapterId: 7,
      page: 0,
      sourceKey: 'page-0.jpg',
      sourceRevision: 'page-0-v1',
      modelVersion: 'ccip-v1',
      detections: [
        CharacterDetectionAssignment(
          box: const CharacterBox(left: 0.1, top: 0.1, width: 0.2, height: 0.2),
          embedding: Float32List.fromList(List.filled(768, 0.1)),
          confidence: 0.95,
          newGroupKey: 'hero',
        ),
      ],
    );
    final groups = await repository.watchGroups(42).first;
    expect(groups, hasLength(1));
    expect(groups.single.name, '角色 1');
    expect(groups.single.appearanceCount, 1);
    expect((await db.readingProgressDao.getByComic(42))!.page, 5);
  });
}
