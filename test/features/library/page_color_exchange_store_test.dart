import 'package:drift/native.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/local/page_color_index_store.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late PageColorIndexStore store;
  final a = 'sha256-file:${'a' * 64}';
  final b = 'sha256-pages:${'b' * 64}';
  final c = 'sha256-file:${'c' * 64}';
  final red = BookmarkImagePalette([
    const BookmarkImageSwatch(rgb: 0xff2200, fraction: .8),
  ]);
  final blue = BookmarkImagePalette([
    const BookmarkImageSwatch(rgb: 0x2277ff, fraction: 1),
  ]);
  final transparent = BookmarkImagePalette([]);
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = PageColorIndexStore(db);
  });
  tearDown(() => db.close());
  Future<PageColorChapter> chapter(
    int id,
    String revision, {
    int count = 0,
    bool private = false,
    String? path,
  }) async {
    final source = path ?? '/book-$id/chapter.cbz';
    await db.customStatement(
      'INSERT INTO comics(id,title,sort_key,source_path,is_private) VALUES(?,?,?,?,?)',
      [id, '漫画', '$id', source, private ? 1 : 0],
    );
    await db.customStatement(
      'INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count) VALUES(?,?,?,?,?,?)',
      [id, id, '第一话', source, '1', count],
    );
    await db.customStatement(
      'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
      [id, source, revision],
    );
    return PageColorChapter(
      id: id,
      comicId: id,
      path: source,
      revision: revision,
      pageCount: count,
      comicTitle: '漫画',
      chapterTitle: '第一话',
    );
  }

  Future<void> complete(PageColorChapter target) async {
    await store.setPageCount(target, 2);
    await store.savePages(target, {0: red, 1: transparent});
  }

  test('发送端仅列公开完整版本，按摘要分页、去重并按需导出透明页', () async {
    await complete(await chapter(1, a));
    await complete(await chapter(2, b));
    await complete(await chapter(3, a));
    final partial = await chapter(4, c);
    await store.setPageCount(partial, 2);
    await store.savePages(partial, {0: blue, 1: null});
    final editionA = PageColorEdition(revision: a, pageCount: 2);
    final editionB = PageColorEdition(revision: b, pageCount: 2);
    expect(await store.listColorEditions(limit: 1), [editionA]);
    expect(await store.listColorEditions(afterRevision: a), [editionB]);
    final sent = (await store.exportColorPages(editionA, [1, 0]))!;
    expect(sent.keys, [0, 1]);
    expect(sent[0]!.swatches.single.rgb, red.swatches.single.rgb);
    expect(sent[1]!.swatches, isEmpty);
    expect(
      await store.exportColorPages(
        PageColorEdition(revision: c, pageCount: 2),
        [0],
      ),
      isNull,
    );
    await db.customStatement(
      'UPDATE comics SET is_private=1 WHERE id IN (1,3)',
    );
    expect(await store.exportColorPages(editionA, [0]), isNull);
    expect(await store.listColorEditions(), [editionB]);
    await db.customStatement(
      "INSERT INTO app_settings(key,value) VALUES('library_missing_chapter_2','1')",
    );
    expect(await store.exportColorPages(editionB, [0]), isNull);
    await db.customStatement(
      "DELETE FROM app_settings WHERE key='library_missing_chapter_2'",
    );
    await db.customStatement(
      'UPDATE file_references SET file_hash=? WHERE chapter_id=2',
      [a],
    );
    expect(await store.listColorEditions(), isEmpty);
    expect(await store.exportColorPages(editionB, [0]), isNull);
  });

  test('仅给当前公开同摘要章节补缺，重复和并发接收不覆盖成功页，旧页数估计可纠正', () async {
    final local = await chapter(11, a, count: 500);
    final duplicate = await chapter(19, a);
    await chapter(3, a, private: true);
    await chapter(
      4,
      b,
      path: local.path,
    ); // Identical path string alone never matches.
    await store.setPageCount(local, 3);
    await store.savePages(local, {0: blue, 1: null});
    final edition = PageColorEdition(revision: a, pageCount: 3);
    expect(await store.missingColorPages(edition, afterPage: -1, limit: 2), [
      0,
      1,
    ]);
    expect(await store.missingColorPages(edition, afterPage: 1), [2]);
    final batches = await Future.wait([
      store.importColorPages(edition, {0: red, 1: transparent}),
      store.importColorPages(edition, {0: red, 1: transparent}),
    ]);
    expect(batches.reduce((a, b) => a + b), 3);
    final hits = await store.palettesForPages({
      (chapterId: local.id, page: 0, revision: a),
      (chapterId: duplicate.id, page: 0, revision: a),
      (chapterId: 3, page: 0, revision: a),
      (chapterId: 4, page: 0, revision: b),
    });
    expect(hits.length, 2);
    expect(
      hits[(chapterId: local.id, page: 0, revision: a)]!.swatches.single.rgb,
      0x2277ff,
    );
    expect(await store.missingColorPages(edition, afterPage: -1), [2]);
    expect(await store.importColorPages(edition, {2: blue}), 2);
    expect(await store.missingColorPages(edition, afterPage: -1), isEmpty);
    expect(await store.importColorPages(edition, {0: red}), 0);
    expect((await store.coverage()).indexedPages, 6);
    await store.savePages(local, {1: null});
    expect((await store.coverage()).failedPages, 0);

    // With no measured edition, old catalog guesses do not reject a valid transfer.
    final added = await chapter(27, a, count: 25);
    expect(await store.importColorPages(edition, {2: blue}), 1);
    expect((await store.chaptersAfter(26)).single.pageCount, 3);
    expect(
      await store.missingColorPages(
        PageColorEdition(revision: a, pageCount: 2),
        afterPage: -1,
      ),
      isEmpty,
    );
    expect(await store.pendingPages(added, afterPage: -1), [0, 1]);
  });

  test('算法、来源冲突、歧义、无效批次、隐私撤回与提交前取消均不写入', () async {
    final local = await chapter(1, a);
    final edition = PageColorEdition(revision: a, pageCount: 2);
    final futureVersion = PageColorEdition(
      revision: a,
      pageCount: 2,
      algorithm: 2,
    );
    expect(
      await store.missingColorPages(futureVersion, afterPage: -1),
      isEmpty,
    );
    expect(await store.importColorPages(futureVersion, {0: red}), 0);
    expect(await store.exportColorPages(futureVersion, [0]), isNull);
    await expectLater(
      store.importColorPages(edition, {0: red, 2: red}),
      throwsFormatException,
    );
    await expectLater(
      store.importColorPages(edition, {
        0: red,
        1: BookmarkImagePalette([
          const BookmarkImageSwatch(rgb: 2, fraction: 1),
          const BookmarkImageSwatch(rgb: 3, fraction: 1),
        ]),
      }),
      throwsFormatException,
    );
    await db.customStatement(
      'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
      [local.id, local.path, b],
    );
    expect(await store.importColorPages(edition, {0: red}), 0);
    await db.customStatement('DELETE FROM file_references WHERE file_hash=?', [
      b,
    ]);
    var checks = 0;
    expect(
      await store.importColorPages(edition, {
        0: red,
      }, canApply: () => ++checks < 3),
      0,
    );
    expect((await store.coverage()).indexedPages, 0);
    await db.customStatement('UPDATE comics SET is_private=1');
    expect(await store.importColorPages(edition, {0: red}), 0);
    await db.customStatement('UPDATE comics SET is_private=0');
    await complete(local);
    await db.customStatement('UPDATE page_color_chapters SET algorithm=99');
    expect(await store.listColorEditions(), isEmpty);
    expect(await store.search(0xff2200), isEmpty);
    expect(
      await store.pendingPages(local, afterPage: -1),
      isEmpty,
    ); // raw ZIP count remains unknown
    expect(await store.importColorPages(edition, {0: blue}), 1);
    expect((await store.coverage()).indexedPages, 1);
    expect(await store.missingColorPages(edition, afterPage: -1), [1]);
  });

  test('本机副本分批补齐失败与透明页，暂停可续传，公开状态与页数在复用时核对', () async {
    const count = 131;
    final donor = await chapter(1, a);
    final target = await chapter(2, a);
    expect(await store.reuseLocalEdition(target), isFalse);
    await store.setPageCount(donor, count);
    await store.savePages(donor, {
      for (var page = 0; page < count; page++)
        page: page == count - 1 ? transparent : red,
    });
    await store.setPageCount(target, count);
    await store.savePages(target, {0: blue, 1: null});
    var checks = 0;
    expect(
      await store.reuseLocalEdition(target, canApply: () => ++checks <= 2),
      isFalse,
    );
    expect(await store.pendingPages(target, afterPage: -1, retryFailed: true), [
      129,
      130,
    ]);
    await db.customStatement('UPDATE comics SET is_private=1 WHERE id=1');
    expect(await store.reuseLocalEdition(target), isFalse);
    await db.customStatement('UPDATE comics SET is_private=0 WHERE id=1');
    expect(await store.reuseLocalEdition(target), isTrue);
    final results = await store.palettesForPages({
      for (final page in [0, 1, count - 1])
        (chapterId: target.id, page: page, revision: a),
    });
    expect(
      results[(chapterId: target.id, page: 0, revision: a)]!
          .swatches
          .single
          .rgb,
      blue.swatches.single.rgb,
    );
    expect(
      results[(chapterId: target.id, page: 1, revision: a)]!
          .swatches
          .single
          .rgb,
      red.swatches.single.rgb,
    );
    expect(
      results[(chapterId: target.id, page: count - 1, revision: a)]!.swatches,
      isEmpty,
    );
    expect(await store.reuseLocalEdition(target), isTrue);
    final unknown = await chapter(3, a, count: 999);
    expect(await store.reuseLocalEdition(unknown), isTrue);
    expect((await store.chaptersAfter(2)).single.pageCount, count);
    final conflict = await chapter(4, a);
    await store.setPageCount(conflict, count - 1);
    expect(await store.reuseLocalEdition(conflict), isFalse);
    expect(
      await store.reuseLocalEdition(await chapter(5, a, private: true)),
      isFalse,
    );
    expect((await store.coverage()).indexedPages, count * 3);
  });

  test('页数尚未枚举的章节计入待处理，即使已知页数全部完成', () async {
    await complete(await chapter(1, a));
    final unknown = await chapter(2, b);
    final before = await store.coverage();
    expect(
      [before.indexedPages, before.totalPages, before.pendingChapters],
      [2, 2, 1],
    );
    await store.setPageCount(unknown, 0); // measured empty chapter
    expect((await store.coverage()).pendingChapters, 0);
  });
}
