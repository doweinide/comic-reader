import 'package:drift/native.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/domain/contracts/page_ocr_exchange.dart';
import 'package:flutter_starter/features/library/domain/entities/page_ocr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late PageOcrStore store;
  final archive = 'sha256-file:${'a' * 64}';
  final folder = 'sha256-pages:${'b' * 64}';
  final edition = PageOcrEdition(revision: archive, pageCount: 8);
  const current = PageOcrEdition.currentAlgorithm;
  PageOcrRecord page(String text, {int model = current, int time = 0}) =>
      PageOcrRecord(algorithm: model, text: text, refreshedAt: time);

  Future<void> add(int id, String hash, {bool hidden = false}) async {
    await db.customStatement(
      'INSERT INTO comics(id,title,sort_key,source_path,is_private) VALUES(?,?,?,?,?)',
      [id, '漫画$id', '$id', '/$id', hidden ? 1 : 0],
    );
    await db.customStatement(
      'INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count) VALUES(?,?,?,?,?,?)',
      [id, id, '章', '$id.cbz', '1', 1],
    ); // the scanner may only know an estimate
    await db.customStatement(
      'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
      [id, '$id.cbz', hash],
    );
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = PageOcrStore(db);
    await add(1, archive);
  });
  tearDown(() => db.close());

  test(
    'exchange partial raw dialogue by content, rebuild local FTS, blank checkpoints and bounded cursors',
    () async {
      await add(2, folder);
      await add(3, 'legacy/42');
      expect(
        (await store.listOcrEditions()).map((e) => (e.revision, e.pageCount)),
        [(archive, 0), (folder, 0)],
      );
      expect(
        (await store.listOcrEditions(afterRevision: archive)).single.revision,
        folder,
      );
      final records = {1: page('原諒\n你個頭啊！！'), 3: page(''), 7: page('末页')};
      final updates = store.watchIndexChanges().first;
      expect(await store.importOcrPages(edition, records), 3);
      await updates;
      expect((await store.listOcrEditions()).first.pageCount, 8);
      expect(
        (await store.listOcrStamps(
          edition,
          afterPage: -1,
          limit: 2,
        )).map((r) => r.page),
        [1, 3],
      );
      expect((await store.listOcrStamps(edition, afterPage: 3)).single.page, 7);
      final exported = await store.exportOcrPages(edition, [2, 1, 3]);
      expect(exported!.keys, unorderedEquals([1, 3]));
      expect(exported[1]!.text, '原諒\n你個頭啊！！');
      expect((await store.search('原谅你个头', comicId: 1)).single.page, 1);
      expect(await store.search('原谅你个头', comicId: 2), isEmpty);
      expect(
        (await store.readPageText(comicId: 1, chapterId: 1, page: 3)).status,
        PageOcrPageStatus.empty,
      );
      expect(
        (await store.readPageText(comicId: 1, chapterId: 1, page: 2)).status,
        PageOcrPageStatus.pending,
      );
      expect(await store.importOcrPages(edition, records), 0);
      expect((await store.coverage(comicId: 1)).indexedPages, 3);
    },
  );
  test(
    'select non-empty, model, explicit reread and deterministic equal-time tie across identical public copies',
    () async {
      await add(2, archive);
      final records = {
        0: page('较长的旧版本对白', model: 3),
        1: page('普通扫描中较长的错误文本'),
        2: page('同甲'),
      };
      expect(await store.importOcrPages(edition, records), 3);
      final a = page('同甲'), b = page('同乙');
      final winner = a.stamp(2).compareQuality(b.stamp(2)) > 0 ? a : b;
      final manual = page('手工重识', time: 10);
      await store.importOcrPages(edition, {0: page(''), 1: manual, 2: b});
      expect(
        (await store.exportOcrPages(edition, [0]))![0]!.text,
        records[0]!.text,
      );
      expect(
        (await store.search('手工重识')).map((hit) => hit.comicId),
        unorderedEquals([1, 2]),
      );
      expect((await store.search('普通扫描')), isEmpty);
      expect((await store.exportOcrPages(edition, [2]))![2]!.text, winner.text);
      expect(
        await store.importOcrPages(edition, {1: page('旧手动', time: 8), 2: a}),
        0,
      );
      expect((await store.coverage(comicId: 1)).indexedPages, 2);
      expect(await store.importOcrPages(edition, {0: page('新模')}), 1);
      expect((await store.coverage(comicId: 1)).indexedPages, 3);
      await store.savePage(
        (await store.currentEdition(1, 1))!,
        1,
        '更正',
        refreshedPageCount: 8,
      );
      final refreshed = (await store.exportOcrPages(edition, [1]))![1]!;
      expect(refreshed.text, '更正');
      expect(refreshed.refreshedAt, greaterThan(manual.refreshedAt));
    },
  );
  test(
    'older peer documents, local OCR finding no text and explicit full reread keep accurate checkpoints',
    () async {
      final chapter = (await store.currentEdition(1, 1))!;
      await store.importOcrPages(edition, {
        0: page('早期好结果', model: 2),
        1: page('当前结果'),
      });
      expect((await store.coverage(comicId: 1)).indexedPages, 1);
      await store.savePage(chapter, 0, '');
      expect((await store.search('早期好结果')).single.page, 0);
      expect((await store.coverage(comicId: 1)).indexedPages, 2);
      expect((await store.exportOcrPages(edition, [0]))![0]!.algorithm, 2);
      await store.resetCheckpoints();
      expect(
        (await store.listOcrStamps(
          edition,
          afterPage: -1,
        )).map((r) => r.algorithm),
        [2, current],
      );
      await store.importOcrPages(edition, {
        0: page('新版台词'),
        1: page('新的手动台词', time: 1),
      });
      expect((await store.coverage(comicId: 1)).indexedPages, 0);
      expect(await store.completedInRange(1, 0, 2), isEmpty);
      expect((await store.search('新版台词')).single.page, 0);
      await store.savePage(chapter, 0, '自己的新版');
      expect(await store.completedInRange(1, 0, 2), {0});
    },
  );
  test(
    'recheck private/missing/changed sources and page counts on every batch; malformed and cancelled imports roll back',
    () async {
      await store.importOcrPages(edition, {0: page('原文')});
      final wrongCount = PageOcrEdition(revision: archive, pageCount: 9);
      expect(await store.exportOcrPages(wrongCount, [0]), isNull);
      expect(await store.importOcrPages(wrongCount, {1: page('错误页')}), 0);
      await expectLater(
        store.importOcrPages(edition, {1: page('一'), 8: page('越界')}),
        throwsFormatException,
      );
      await expectLater(
        store.importOcrPages(edition, {1: page('过长' * 40000)}),
        throwsFormatException,
      );
      var checks = 0;
      expect(
        await store.importOcrPages(edition, {
          1: page('甲'),
          2: page('乙'),
        }, canApply: () => ++checks < 3),
        0,
      );
      expect(await store.search('甲'), isEmpty);
      expect((await store.coverage(comicId: 1)).indexedPages, 1);
      await db.customStatement('UPDATE comics SET is_private=1 WHERE id=1');
      expect(await store.listOcrEditions(), isEmpty);
      expect(await store.listOcrStamps(edition, afterPage: -1), isEmpty);
      expect(await store.exportOcrPages(edition, [0]), isNull);
      expect(await store.importOcrPages(edition, {1: page('隐私')}), 0);
      await db.customStatement('UPDATE comics SET is_private=0 WHERE id=1');
      await db.customStatement(
        "INSERT INTO app_settings(key,value) VALUES('library_missing_chapter_1','1')",
      );
      expect(await store.exportOcrPages(edition, [0]), isNull);
      await db.customStatement(
        "DELETE FROM app_settings WHERE key='library_missing_chapter_1'",
      );
      await db.customStatement(
        'UPDATE file_references SET file_hash=? WHERE chapter_id=1',
        [folder],
      );
      expect(await store.exportOcrPages(edition, [0]), isNull);
      expect(await store.importOcrPages(edition, {1: page('过时版本')}), 0);
      expect(await store.search('原文'), isEmpty);
    },
  );
  test('单页重识返回空也保留对端原文与来源，状态和已完成数一致', () async {
    final record = page('对端已有原文', model: 3, time: 90);
    await store.importOcrPages(edition, {1: record});
    final chapter = (await store.currentEdition(1, 1))!;
    await store.savePage(chapter, 1, '  ', refreshedPageCount: 8);
    final exported = (await store.exportOcrPages(edition, [1]))![1]!;
    expect(
      (exported.text, exported.algorithm, exported.refreshedAt),
      (record.text, record.algorithm, record.refreshedAt),
    );
    expect((await store.search('已有原文')).single.page, 1);
    expect((await store.coverage(comicId: 1)).indexedPages, 1);
  });

  test(
    'cached chapter fingerprint covers partial and blank pages, refreshes across stores and rolls back with a failed write',
    () async {
      final other = PageOcrStore(db);
      await other.importOcrPages(edition, {2: page('部分台词')});
      Future<String?> digest() async =>
          (await store.listOcrEditions()).single.digest;
      Future<int> cachedCount() async =>
          (await db
                  .customSelect(
                    'SELECT COUNT(*) AS n FROM page_ocr_sync_digests',
                  )
                  .getSingle())
              .read<int>('n');
      final original = await digest();
      expect(original, matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(await cachedCount(), 1);
      await expectLater(
        db.transaction(() async {
          await other.importOcrPages(edition, {3: page('')});
          expect(await cachedCount(), 0);
          expect(await digest(), isNot(original));
          throw StateError('cancel');
        }),
        throwsStateError,
      );
      expect(await cachedCount(), 1);
      expect(await digest(), original);
      await other.importOcrPages(edition, {3: page('')});
      expect(await cachedCount(), 0);
      final blank = await digest();
      expect(blank, isNot(original));
      expect((await other.listOcrEditions()).single.digest, blank);
      await other.importOcrPages(edition, {2: page('新', time: 1)});
      expect(await cachedCount(), 0);
      final edited = await digest();
      expect(edited, isNot(blank));
      await db.customStatement(
        'DELETE FROM page_ocr_pages WHERE chapter_id=1 AND page=2',
      );
      expect(await cachedCount(), 0);
      expect(await digest(), isNot(edited));
      await db.customStatement('DELETE FROM chapters WHERE id=1');
      expect(await cachedCount(), 0);
      expect(await other.listOcrEditions(), isEmpty);
    },
  );
  test(
    'matched edition fills an unindexed public duplicate even when peer owns the same winning stamp',
    () async {
      await store.importOcrPages(edition, {1: page('两边本来都有'), 7: page('末页')});
      final sharedDigest = (await store.listOcrEditions()).single.digest;
      expect(sharedDigest, isNotNull);
      await add(
        2,
        archive,
      ); // same bytes, in a different book without local OCR
      await add(3, archive, hidden: true);
      expect((await store.listOcrEditions()).single.digest, isNull);
      expect(await store.search('两边本来都有', comicId: 2), isEmpty);
      expect(
        (await store.listOcrStamps(
          edition,
          afterPage: -1,
          limit: 1,
        )).single.page,
        1,
      );
      expect((await store.search('两边本来都有', comicId: 2)).single.page, 1);
      expect(
        (await store.readPageText(comicId: 2, chapterId: 2, page: 7)).status,
        PageOcrPageStatus.pending,
      );
      expect((await store.listOcrEditions()).single.digest, isNull);
      expect((await store.listOcrStamps(edition, afterPage: 1)).single.page, 7);
      expect((await store.search('末页', comicId: 2)).single.page, 7);
      expect((await store.listOcrEditions()).single.digest, sharedDigest);
      expect(await store.search('两边本来都有', comicId: 3), isEmpty);
      expect(
        (await db
                .customSelect(
                  'SELECT COUNT(*) AS n FROM page_ocr_pages WHERE chapter_id=3',
                )
                .getSingle())
            .read<int>('n'),
        0,
      );
    },
  );
}
