import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/page_ocr_schema.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/domain/entities/page_ocr.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/legacy_character_schema.dart';

void main() {
  late AppDatabase db;
  late PageOcrStore store;
  late OcrChapter chapter;
  final first = 'sha256-file:${'a' * 64}';
  final next = 'sha256-file:${'b' * 64}';
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = PageOcrStore(db);
    await db.customStatement(
      "INSERT INTO comics(id,title,sort_key,source_path) VALUES(1,'漫画','1','/demo')",
    );
    await db.customStatement(
      "INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count) VALUES(4,1,'第一话','a.cbz','1',0)",
    );
    await db.customStatement(
      "INSERT INTO file_references(chapter_id,path,file_hash) VALUES(4,'a.cbz',?)",
      [first],
    );
    chapter = (await store.pendingChaptersAfter(0)).single;
  });
  tearDown(() => db.close());
  test(
    'literal CJK, broken OCR lines, quotes, short terms, persistent blank checkpoints',
    () async {
      expect((await store.coverage()).pendingChapters, 1);
      await store.beginChapter(chapter, 3);
      await store.savePage(chapter, 0, '雨后又遇见\n了你。 "Hello World" 100%');
      await store.savePage(chapter, 1, '');
      await store.savePage(chapter, 1, '');
      expect(await store.completedInRange(chapter.id, 0, 3), {0, 1});
      for (final query in [
        '遇见了你',
        '遇见 了你',
        '雨',
        '遇见',
        'HELLO WORLD',
        '"Hello',
        '100%',
        '%',
      ]) {
        final hit = (await store.search(query)).single;
        expect(
          hit.snippet.toLowerCase(),
          contains(query == '遇见 了你' ? '遇见了你' : query.toLowerCase()),
        );
        expect((hit.chapterId, hit.comicId, hit.page), (4, 1, 0));
        expect(await store.isHitCurrent(hit), true);
      }
      expect(await store.search('"% OR *'), isEmpty);
      expect(await store.search(' '), isEmpty);
      expect((await store.coverage()).indexedPages, 2);
      await store.savePage(chapter, 2, '读完');
      expect(await store.pendingChaptersAfter(0), isEmpty);
      expect((await store.coverage()).totalPages, 3);
    },
  );

  test(
    'page JSON preserves recognized text and either script finds the original excerpt',
    () async {
      const raw = '開始。\n一隻貓走過臺灣的街道！ 🐈🐾 100%';
      await store.beginChapter(chapter, 2);
      await store.savePage(chapter, 0, raw);
      // A late duplicate may not replace the canonical text or add postings.
      await store.savePage(chapter, 0, '另一句');
      await store.savePage(chapter, 1, '');
      final docs = await db
          .customSelect('SELECT document FROM page_ocr_pages ORDER BY page')
          .get();
      final doc = jsonDecode(docs.first.read<String>('document')) as Map;
      expect(doc['text'], raw);
      expect(doc['searchText'], contains('一只猫走过台湾'));
      expect(jsonDecode(docs.last.read<String>('document')), {
        'text': '',
        'searchText': '',
        'algorithm': PageOcrStore.algorithm,
      });
      for (final query in [
        '猫',
        '貓',
        '台湾',
        '臺灣',
        '只猫走过台湾',
        '隻貓走過臺灣',
        '🐈🐾',
        '🐾',
        '100%',
      ]) {
        final hit = (await store.search(query)).single;
        expect(hit.page, 0);
        expect(hit.snippet, contains('一隻貓走過臺灣'));
      }
      expect(await store.search('另一句'), isEmpty);
      expect(await store.search('🐾🐈'), isEmpty);
    },
  );

  test('旧识别结果逐页替换，重启只补未完成页，暂停仍能搜索原文', () async {
    await db.customStatement(
      '''INSERT INTO page_ocr_chapters(chapter_id,revision,algorithm,page_count,document_start)
         VALUES(?,?,3,3,1)''',
      [chapter.id, chapter.revision],
    );
    await db.transaction(() async {
      await insertPageOcrDocument(db, chapter.id, 0, '');
      await insertPageOcrDocument(db, chapter.id, 1, '旧台词', algorithm: 3);
      await insertPageOcrDocument(db, chapter.id, 2, '尚未重识别', algorithm: 3);
    });
    expect(await store.pendingChaptersAfter(0), [chapter]);
    expect((await store.coverage()).totalPages, 3);
    expect((await store.coverage()).indexedPages, 0);
    final previous = (await store.search('旧台词')).single;
    expect(await store.isHitCurrent(previous), isTrue);

    await store.beginChapter(chapter, 3);
    expect(await store.completedInRange(chapter.id, 0, 3), isEmpty);
    expect((await store.search('旧台词')).single.page, 1);
    await store.savePage(chapter, 0, '原先漏掉的竖排');
    await store.savePage(chapter, 1, '正确的台词');
    await store.savePage(chapter, 1, '重复写入');
    // A new worker can reopen the same chapter without losing its progress.
    await store.beginChapter(chapter, 3);
    expect(await store.completedInRange(chapter.id, 0, 3), {0, 1});
    expect((await store.coverage()).indexedPages, 2);
    expect(await store.search('旧台词'), isEmpty);
    expect((await store.search('正确的台词')).single.page, 1);
    expect(await store.search('重复写入'), isEmpty);
    expect((await store.search('尚未重识别')).single.page, 2);
    // A late cancellation rolls back the replacement and both FTS postings.
    var checks = 0;
    expect(
      await store.savePage(chapter, 2, '已取消', canWrite: () => ++checks <= 2),
      isFalse,
    );
    expect((await store.coverage()).indexedPages, 2);
    expect(await store.search('已取消'), isEmpty);
    expect((await store.search('尚未重识别')).single.page, 2);
    await store.savePage(chapter, 2, '完成');
    expect(await store.pendingChaptersAfter(0), isEmpty);
    expect(await store.search('尚未重识别'), isEmpty);
  });

  test(
    'phrase-specific simplifications remain searchable by an isolated character',
    () async {
      await store.beginChapter(chapter, 1);
      await store.savePage(chapter, 0, '${'🀄' * 60}乾坤與著作');
      for (final query in ['干', '乾', '乾坤', '著', '着', '著作']) {
        final hit = (await store.search(query)).single;
        expect(hit.snippet, startsWith('…'));
        expect(hit.snippet, contains('乾坤與著作'));
      }
    },
  );

  test('台词问叹号兼容旧索引的全半角和新版识字结果，保留标点顺序与分页', () async {
    const original = '原諒\n妳個頭啊';
    const query = '原谅你个头啊';
    const marks = ['！！', '!！', '!!', '？！', '？'];
    await store.beginChapter(chapter, marks.length);
    for (var i = 0; i < marks.length; i++) {
      await store.savePage(chapter, i, '$original${marks[i]}');
    }
    // The first two postings predate punctuation folding. Keep their actual
    // serialized trigram terms so this checks old indexes without rebuilding.
    for (var i = 0; i < 2; i++) {
      final row = await db
          .customSelect(
            'SELECT id FROM page_ocr_pages WHERE chapter_id=? AND page=?',
            variables: [Variable.withInt(chapter.id), Variable.withInt(i)],
          )
          .getSingle();
      final id = row.read<int>('id');
      final text = '$query${marks[i]}';
      final framed = '\u001f${text.split('').join('\u001f')}\u001f';
      await db.customStatement('DELETE FROM page_ocr_fts WHERE rowid=?', [id]);
      await db.customStatement(
        'INSERT INTO page_ocr_fts(rowid,text) VALUES(?,?)',
        [id, framed],
      );
    }
    expect((await store.search(query)).map((hit) => hit.page), [0, 1, 2, 3, 4]);
    for (final term in ['$query！！', '$query!!', '原諒妳個頭啊!！']) {
      expect((await store.search(term)).map((hit) => hit.page), [0, 1, 2]);
      expect((await store.search(term, offset: 1, limit: 1)).single.page, 1);
    }
    expect((await store.search('$query?！')).single.page, 3);
    expect((await store.search('$query？')).map((hit) => hit.page), [3, 4]);
    for (final miss in ['$query！？', '$query!!!', '$query。', '原谅你啊!!']) {
      expect(await store.search(miss), isEmpty, reason: miss);
    }
  });

  test(
    'FTS matches literal controls, adjacent runes and quoted operators',
    () async {
      await store.beginChapter(chapter, 1);
      await store.savePage(chapter, 0, 'AB\u001fx_"% OR *凪');
      for (final query in ['b\u001f', '\u001fx', 'x_', '"', '"% OR *', '凪']) {
        expect(await store.search(query), hasLength(1), reason: query);
      }
      for (final query in ['x\u001f', '\u001f\u001f', 'A B', 'OR*', 'ABx']) {
        expect(await store.search(query), isEmpty, reason: query);
      }
      for (final query in ['凪', 'ab', 'OR *']) {
        final plan = await db
            .customSelect(
              'EXPLAIN QUERY PLAN SELECT p.id FROM ${PageOcrStore.matchingPages} '
              'WHERE page_ocr_fts MATCH ? ORDER BY page_ocr_fts.rowid LIMIT 10',
              variables: [Variable.withString(pageOcrMatchTerm(query))],
            )
            .get();
        final details = plan.map((r) => r.read<String>('detail')).join(' ');
        expect(details, contains('VIRTUAL TABLE INDEX'));
        expect(details, isNot(contains('SCAN p ')));
        expect(details, isNot(contains('TEMP B-TREE')));
      }
    },
  );

  test(
    'public and current chapter is rechecked for writes, reads, and open',
    () async {
      await store.beginChapter(chapter, 2);
      await store.savePage(chapter, 0, '旧的一页');
      final hit = (await store.search('旧的一页')).single;
      await db.customStatement('UPDATE comics SET is_private=1');
      expect(await store.isHitCurrent(hit), false);
      expect(await store.savePage(chapter, 1, '秘密'), false);
      expect(await store.search('旧的'), isEmpty);
      expect((await store.coverage()).indexedPages, 0);
      await db.customStatement('UPDATE comics SET is_private=0');
      final key = '${LibraryStorageKeys.missingChapterSourcePrefix}4';
      await db.appSettingDao.set(key, '1');
      expect(await store.search('旧的一页'), isEmpty);
      await db.appSettingDao.remove(key);
      await db.customStatement('UPDATE file_references SET file_hash=?', [
        next,
      ]);
      expect(await store.search('旧的一页'), isEmpty);
      expect(await store.isHitCurrent(hit), false);
      expect(await store.savePage(chapter, 1, '迟到结果'), false);
      final current = (await store.pendingChaptersAfter(0)).single;
      await store.beginChapter(current, 1);
      await store.savePage(current, 0, '新的对白');
      expect(await store.search('新的对白'), hasLength(1));
      expect(
        await db
            .customSelect(
              'SELECT rowid FROM page_ocr_fts WHERE page_ocr_fts MATCH ?',
              variables: [Variable.withString(pageOcrMatchTerm('旧的一页'))],
            )
            .get(),
        isEmpty,
      );
      await db.customStatement('DELETE FROM chapters WHERE id=4');
      expect(
        await db
            .customSelect(
              'SELECT rowid FROM page_ocr_fts WHERE page_ocr_fts MATCH ?',
              variables: [Variable.withString(pageOcrMatchTerm('新的对白'))],
            )
            .get(),
        isEmpty,
      );
    },
  );

  test(
    'a superseded or stopped write does not leave a checkpoint or posting',
    () async {
      await store.beginChapter(chapter, 1);
      var checks = 0;
      final saved = await store.savePage(
        chapter,
        0,
        '迟到结果',
        canWrite: () => ++checks <= 2,
      );
      expect(saved, false);
      expect((await store.coverage()).indexedPages, 0);
      expect(await store.search('迟到结果'), isEmpty);
      expect(await store.completedInRange(chapter.id, 0, 1), isEmpty);

      await store.savePage(chapter, 0, '上次成功的台词');
      checks = 0;
      final replaced = await store.savePage(
        chapter,
        0,
        '中断的单页重识',
        refreshedPageCount: 1,
        canWrite: () => ++checks <= 2,
      );
      expect(replaced, isFalse);
      expect((await store.coverage()).indexedPages, 1);
      expect((await store.search('上次成功')).single.page, 0);
      expect(await store.search('中断的单页重识'), isEmpty);
    },
  );

  test(
    'changes during a query coalesce into one fresh public result',
    () async {
      final began = Completer<void>();
      final readFirst = Completer<int>();
      var reads = 0;
      final result = store.watch(() async {
        reads++;
        if (reads == 1) {
          began.complete();
          return readFirst.future;
        }
        return reads;
      }).first;
      await began.future;
      for (var i = 0; i < 8; i++) {
        await db.appSettingDao.set('unrelated', i.toString());
      }
      await Future<void>.delayed(Duration.zero);
      readFirst.complete(1);
      expect(await result, 2);
      expect(reads, 2);
    },
  );

  test(
    'retry fills its original physical position after another chapter is indexed',
    () async {
      await store.beginChapter(chapter, 3);
      await store.savePage(chapter, 2, '共同台词');
      await db.customStatement(
        "INSERT INTO chapters(id,comic_id,title,path,sort_key) VALUES(8,1,'第二话','b.cbz','2')",
      );
      await db.customStatement(
        "INSERT INTO file_references(chapter_id,path,file_hash) VALUES(8,'b.cbz',?)",
        [next],
      );
      final other = (await store.pendingChaptersAfter(chapter.id)).single;
      await store.beginChapter(other, 2);
      await store.savePage(other, 0, '共同台词');
      await store.savePage(chapter, 0, '共同台词');
      await store.savePage(other, 1, '共同台词');
      await store.savePage(chapter, 1, '共同台词');
      expect(
        (await store.search(
          '同',
          offset: 1,
          limit: 3,
        )).map((hit) => (hit.chapterId, hit.page)),
        [(4, 1), (4, 2), (8, 0)],
      );
    },
  );

  test('stable pages of results retain their physical page numbers', () async {
    await store.beginChapter(chapter, 48);
    await db.transaction(() async {
      for (var i = 0; i < 48; i++) {
        await store.savePage(chapter, i, '相同的对白');
      }
    });
    expect(
      (await store.search('相同的对白')).map((r) => r.page),
      List.generate(41, (i) => i),
    );
    expect(
      (await store.search('相同的对白', offset: 40)).map((r) => r.page),
      List.generate(8, (i) => i + 40),
    );
    expect(
      (await store.search('相同的对白', offset: 4, limit: 2)).map((r) => r.page),
      [4, 5],
    );
  });

  test('书内台词先限定漫画再分页，覆盖率只统计本书的公开可用章节', () async {
    await store.beginChapter(chapter, 6);
    for (var page = 0; page < 6; page++) {
      await store.savePage(chapter, page, '共同台词');
    }
    await db.customStatement(
      "INSERT INTO comics(id,title,sort_key,source_path) VALUES(2,'第二本','2','/second')",
    );
    await db.customStatement(
      "INSERT INTO chapters(id,comic_id,title,path,sort_key) VALUES(8,2,'一','b.cbz','1')",
    );
    await db.customStatement(
      "INSERT INTO file_references(chapter_id,path,file_hash) VALUES(8,'b.cbz',?)",
      [next],
    );
    final other = (await store.pendingChaptersAfter(chapter.id)).single;
    await store.beginChapter(other, 4);
    await store.savePage(other, 0, '共同台词');
    await store.savePage(other, 2, '別的台詞');
    await store.savePage(other, 3, '共同台詞');
    final hits = await store.search('共同台词', comicId: 2, limit: 1, offset: 1);
    expect(hits.map((r) => (r.comicId, r.chapterId, r.page)), [(2, 8, 3)]);
    final coverage = await store.coverage(comicId: 2);
    expect((coverage.indexedPages, coverage.totalPages), (3, 4));
    await db.customStatement('UPDATE comics SET is_private=1 WHERE id=2');
    expect(await store.search('台词', comicId: 2), isEmpty);
    expect((await store.coverage(comicId: 2)).totalPages, 0);
    expect(await store.search('共同台词'), hasLength(6));
  });

  test('单页区分未识别、空结果、原文和旧版；漫画/内容不符、缺失或私有时隐藏原文', () async {
    Future<PageOcrPageText> read(int page, {int comicId = 1}) =>
        store.readPageText(comicId: comicId, chapterId: chapter.id, page: page);
    expect((await read(0)).status, PageOcrPageStatus.pending);
    await db.customStatement(
      '''INSERT INTO page_ocr_chapters(chapter_id,revision,algorithm,page_count,document_start)
         VALUES(?,?,2,3,1)''',
      [chapter.id, chapter.revision],
    );
    await db.transaction(() async {
      await insertPageOcrDocument(db, chapter.id, 0, '舊字', algorithm: 2);
      await insertPageOcrDocument(db, chapter.id, 1, '', algorithm: 2);
    });
    await store.beginChapter(chapter, 3);
    final old = await read(0);
    expect((old.status, old.text), (PageOcrPageStatus.outdated, '舊字'));
    expect((await read(1)).status, PageOcrPageStatus.outdated);
    const raw = '原諒\n妳個頭啊！！';
    await store.savePage(chapter, 0, raw);
    await store.savePage(chapter, 1, '');
    final current = await read(0);
    expect((current.status, current.text), (PageOcrPageStatus.recognized, raw));
    expect((await read(1)).status, PageOcrPageStatus.empty);
    expect((await read(2)).status, PageOcrPageStatus.pending);
    expect((await read(0, comicId: 2)).text, isEmpty);
    await db.customStatement('UPDATE comics SET is_private=1');
    expect((await read(0)).text, isEmpty);
    await db.customStatement('UPDATE comics SET is_private=0');
    final key = '${LibraryStorageKeys.missingChapterSourcePrefix}${chapter.id}';
    await db.appSettingDao.set(key, '1');
    expect((await read(0)).text, isEmpty);
    await db.appSettingDao.remove(key);
    await db.customStatement('UPDATE file_references SET file_hash=?', [next]);
    expect((await read(0)).status, PageOcrPageStatus.pending);
    expect((await read(0)).text, isEmpty);
  });

  test('upgrade from v12 keeps chapters and adds empty OCR tables', () async {
    final old = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (sql) {
          sql.execute(
            'CREATE TABLE chapters(id INTEGER PRIMARY KEY,comic_id INTEGER,sort_key TEXT)',
          );
          sql.execute('INSERT INTO chapters(id) VALUES(42)');
          sql.execute(legacyCharacterSchema);
          sql.execute('PRAGMA user_version=12');
        },
      ),
    );
    addTearDown(old.close);
    expect(
      (await old.customSelect('SELECT id FROM chapters').getSingle()).read<int>(
        'id',
      ),
      42,
    );
    expect(
      await old.customSelect('SELECT * FROM page_ocr_pages').get(),
      isEmpty,
    );
    expect(
      await old.customSelect('SELECT rowid FROM page_ocr_fts').get(),
      isEmpty,
    );
  });
}
