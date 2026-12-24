import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/constants/app_constants.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/database/page_ocr_schema.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/presentation/providers/public_chapter_version_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/legacy_character_schema.dart';

void main() {
  test('v15→v16 保留本机已识别台词、全文索引和进度，仅按需建立章节快照', () async {
    final temp = await Directory.systemTemp.createTemp('comic-v15-ocr-');
    addTearDown(() => temp.delete(recursive: true));
    final file = File('${temp.path}/library.db');
    final previous = AppDatabase.forTesting(NativeDatabase(file));
    try {
      await previous.customStatement(
        "INSERT INTO comics(id,title,sort_key,source_path) VALUES(1,'一本','1','/书')",
      );
      await previous.customStatement(
        "INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count) VALUES(2,1,'章','a.cbz','1',2)",
      );
      await previous.customStatement(
        'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(2,?,?)',
        ['a.cbz', 'sha256-file:${'c' * 64}'],
      );
      final oldStore = PageOcrStore(previous);
      final chapter = (await oldStore.currentEdition(1, 2))!;
      await oldStore.beginChapter(chapter, 2);
      await oldStore.savePage(chapter, 0, '舊台詞');
      await oldStore.savePage(chapter, 1, '');
      await previous.transaction(() async {
        for (final suffix in ['insert', 'update', 'delete']) {
          await previous.customStatement(
            'DROP TRIGGER page_ocr_digest_$suffix',
          );
        }
        await previous.customStatement('DROP TABLE page_ocr_sync_digests');
        await previous.customStatement('PRAGMA user_version=15');
      });
    } finally {
      await previous.close();
    }
    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    final store = PageOcrStore(db);
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      AppConstants.databaseVersion,
    );
    expect((await store.search('旧台词')).single.page, 0);
    expect((await store.coverage()).indexedPages, 2);
    expect(
      await db.customSelect('SELECT 1 FROM page_ocr_sync_digests').get(),
      isEmpty,
    );
    expect((await store.listOcrEditions()).single.digest, isNotNull);
    final chapter = (await store.currentEdition(1, 2))!;
    await store.savePage(chapter, 0, '新版台词', refreshedPageCount: 2);
    expect(
      await db.customSelect('SELECT 1 FROM page_ocr_sync_digests').get(),
      isEmpty,
    );
    expect((await store.search('新版台词')).single.page, 0);
    expect((await store.coverage()).indexedPages, 2);
  });

  test('v12 有部分 OCR 表时补齐触发器和全文索引', () async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (sql) {
          sql.execute(
            'CREATE TABLE chapters(id INTEGER PRIMARY KEY,comic_id INTEGER,sort_key TEXT)',
          );
          sql.execute('INSERT INTO chapters(id) VALUES(42)');
          sql.execute(_v13Chapters);
          sql.execute(_v13Pages);
          sql.execute(legacyCharacterSchema);
          sql.execute('PRAGMA user_version=12');
        },
      ),
    );
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO page_ocr_chapters(chapter_id,revision,algorithm,page_count,document_start) VALUES(42,'v',1,1,1)",
    );
    await db.transaction(() => insertPageOcrDocument(db, 42, 0, '原页对白'));
    final match = db.customSelect(
      'SELECT rowid FROM page_ocr_fts WHERE page_ocr_fts MATCH ?',
      variables: [Variable.withString(pageOcrMatchTerm('原页对白'))],
    );
    expect(await match.get(), hasLength(1));
    expect(
      (await db
              .customSelect('SELECT indexed_pages FROM page_ocr_chapters')
              .getSingle())
          .read<int>('indexed_pages'),
      1,
    );
    await db.customStatement('DELETE FROM chapters WHERE id=42');
    expect(await match.get(), isEmpty);
  });

  test('v13 批量迁移文字与空白页，保留物理页、版本和未完成章节', () async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (sql) {
          sql.execute(
            'CREATE TABLE chapters(id INTEGER PRIMARY KEY,comic_id INTEGER,sort_key TEXT)',
          );
          sql.execute('INSERT INTO chapters(id) VALUES(42)');
          sql.execute(_v13Chapters);
          sql.execute(_v13Pages);
          sql.execute(
            "CREATE VIRTUAL TABLE page_ocr_fts USING fts5(text, content='page_ocr_pages',content_rowid='id', tokenize='trigram')",
          );
          sql.execute(
            "CREATE TRIGGER page_ocr_insert AFTER INSERT ON page_ocr_pages BEGIN INSERT INTO page_ocr_fts(rowid,text) VALUES(new.id,new.text); END",
          );
          sql.execute(
            "CREATE TRIGGER page_ocr_delete AFTER DELETE ON page_ocr_pages BEGIN INSERT INTO page_ocr_fts(page_ocr_fts,rowid,text) VALUES('delete',old.id,old.text); END",
          );
          sql.execute(
            "INSERT INTO page_ocr_chapters VALUES(42,'known-revision',1,75,70)",
          );
          for (var i = 0; i < 70; i++) {
            sql.execute('INSERT INTO page_ocr_pages VALUES(?,42,?,?)', [
              500 + i * 2,
              i,
              i == 69 ? '龍飛過臺灣' : '',
            ]);
          }
          sql.execute(legacyCharacterSchema);
          sql.execute('PRAGMA user_version=13');
        },
      ),
    );
    addTearDown(db.close);
    final chapter = await db
        .customSelect('SELECT * FROM page_ocr_chapters')
        .getSingle();
    expect(chapter.read<int>('indexed_pages'), 70);
    expect(chapter.read<int>('page_count'), 75);
    expect(chapter.read<String>('revision'), 'known-revision');
    final data = await db
        .customSelect('SELECT id,document FROM page_ocr_pages WHERE page=69')
        .getSingle();
    expect(data.read<int>('id'), chapter.read<int>('document_start') + 69);
    expect(jsonDecode(data.read<String>('document')), {
      'text': '龍飛過臺灣',
      'searchText': '龙飞过台湾',
    });
    final blank = await db
        .customSelect('SELECT document FROM page_ocr_pages WHERE page=0')
        .getSingle();
    expect(jsonDecode(blank.read<String>('document')), {
      'text': '',
      'searchText': '',
    });
    for (final q in ['龙', '台湾', '龙飞过台湾']) {
      final hit = await db
          .customSelect(
            'SELECT rowid FROM page_ocr_fts WHERE page_ocr_fts MATCH ?',
            variables: [Variable.withString(pageOcrMatchTerm(q))],
          )
          .getSingle();
      expect(hit.read<int>('rowid'), data.read<int>('id'));
    }
  });

  test('迁移失败回滚 OCR 表和版本，下一次打开可从 v12 继续', () async {
    final temp = await Directory.systemTemp.createTemp('comic-ocr-migrate-');
    addTearDown(() => temp.delete(recursive: true));
    final file = File('${temp.path}/library.db');
    final interrupted = AppDatabase.forTesting(
      NativeDatabase(
        file,
        setup: (sql) {
          sql.execute(
            'CREATE TABLE chapters(id INTEGER PRIMARY KEY,comic_id INTEGER,sort_key TEXT)',
          );
          sql.execute('INSERT INTO chapters(id) VALUES(42)');
          // A view cannot be migrated as a legacy table.
          sql.execute(
            "CREATE VIEW page_ocr_pages AS SELECT 1 AS id, 0 AS page, '' AS text",
          );
          sql.execute(legacyCharacterSchema);
          sql.execute('PRAGMA user_version=12');
        },
      ),
    );
    try {
      await expectLater(
        interrupted.customSelect('SELECT id FROM chapters').get(),
        throwsA(predicate((e) => e.toString().contains('view'))),
      );
    } finally {
      await interrupted.close();
    }
    final recovered = AppDatabase.forTesting(
      NativeDatabase(
        file,
        setup: (sql) {
          expect(sql.select('PRAGMA user_version').single['user_version'], 12);
          expect(
            sql.select(
              "SELECT name FROM sqlite_master WHERE name IN ('page_ocr_chapters','page_ocr_fts')",
            ),
            isEmpty,
          );
          sql.execute('DROP VIEW page_ocr_pages');
        },
      ),
    );
    addTearDown(recovered.close);
    expect(
      (await recovered.customSelect('SELECT id FROM chapters').getSingle())
          .read<int>('id'),
      42,
    );
    expect(
      (await recovered.customSelect('PRAGMA user_version').getSingle())
          .read<int>('user_version'),
      AppConstants.databaseVersion,
    );
    expect(
      await recovered.customSelect('SELECT rowid FROM page_ocr_fts').get(),
      isEmpty,
    );
  });

  test('旧路径引用保留，当前路径补齐强摘要且重复执行不增行', () async {
    final temp = await Directory.systemTemp.createTemp('comic-ocr-version-');
    addTearDown(() => temp.delete(recursive: true));
    final file = File('${temp.path}/new.cbz');
    await file.writeAsBytes([1, 2, 3]);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO comics(id,title,sort_key,source_path) VALUES(1,'漫画','1','/demo')",
    );
    await db.customStatement(
      "INSERT INTO chapters(id,comic_id,title,path,sort_key) VALUES(4,1,'一',?,'1')",
      [file.path],
    );
    await db.customStatement(
      "INSERT INTO file_references(chapter_id,path,file_hash) VALUES(4,'old.cbz','old-hash')",
    );
    final store = PageOcrStore(db);
    final original = (await store.unversionedChaptersAfter(0)).single;
    SharedPreferences.setMockInitialValues({});
    final prefs = LocalStorage(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);
    final version = container.read(publicChapterVersionerProvider);
    await version(original, () => false);
    await version(original, () => false);
    expect(await store.unversionedChaptersAfter(0), isEmpty);
    final live = (await store.pendingChaptersAfter(0)).single;
    const hash =
        'sha256-file:039058c6f2c0cb492c533b0a4d14ef77cc0f78abccced5287d84a1a2011cfb81';
    expect(live.revision, hash);
    final refs = await db.fileReferenceDao.getByChapter(4);
    expect(refs, hasLength(2));
    expect(
      {for (final r in refs) r.path: r.fileHash},
      {'old.cbz': 'old-hash', file.path: hash},
    );
  });
}

const _v13Chapters = '''CREATE TABLE page_ocr_chapters (
       chapter_id INTEGER PRIMARY KEY REFERENCES chapters(id) ON DELETE CASCADE,
       revision TEXT NOT NULL, algorithm INTEGER NOT NULL, page_count INTEGER NOT NULL,
       indexed_pages INTEGER NOT NULL DEFAULT 0
     )''';

const _v13Pages = '''CREATE TABLE page_ocr_pages (
       id INTEGER PRIMARY KEY,
       chapter_id INTEGER NOT NULL REFERENCES page_ocr_chapters(chapter_id) ON DELETE CASCADE,
       page INTEGER NOT NULL, text TEXT NOT NULL, UNIQUE(chapter_id,page)
     )''';
