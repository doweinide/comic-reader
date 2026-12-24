import 'package:drift/native.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/local/page_color_index_store.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late PageColorIndexStore store;
  final sha = 'sha256-file:${'a' * 64}';
  final replacement = 'sha256-file:${'b' * 64}';
  Future<void> book(
    int id,
    String sort, {
    bool private = false,
  }) => db.customStatement(
    'INSERT INTO comics(id,title,sort_key,source_path,is_private) VALUES(?,?,?,?,?)',
    [id, '书 $id', sort, '/$id', private ? 1 : 0],
  );
  Future<void> chapter(
    int id,
    int book,
    String sort,
    int count, {
    String? digest,
  }) async {
    final path = '/$book/$id.cbz';
    await db.customStatement(
      'INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count,file_size,file_modified_at) VALUES(?,?,?,?,?,?,20,5)',
      [id, book, '话 $id', path, sort, count],
    );
    if (digest != null) {
      await db.customStatement(
        'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
        [id, path, digest],
      );
    }
  }

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = PageColorIndexStore(db);
  });
  tearDown(() => db.close());

  test('公开章节按书架、章节顺序枚举；索引未完成、失败、透明和百万页远端都可浏览', () async {
    await book(1, 'b');
    await book(2, 'a');
    await book(3, 'a', private: true);
    await chapter(1, 1, 'b', 0, digest: sha);
    await chapter(2, 1, 'a', 1);
    await chapter(3, 2, 'a', 1000000);
    await chapter(4, 2, 'b', 0);
    await chapter(5, 3, 'a', 4, digest: sha);
    await chapter(6, 2, 'a', 5);
    await db.customStatement(
      "INSERT INTO app_settings(key,value) VALUES('library_missing_chapter_6','1')",
    );
    final measured = (await store.chaptersAfter(0)).single;
    await store.setPageCount(measured, 5);
    final palette = BookmarkImagePalette([
      const BookmarkImageSwatch(rgb: 0x1133ee, fraction: .7),
      const BookmarkImageSwatch(rgb: 0xff1100, fraction: .3),
    ]);
    await store.savePages(measured, {
      0: palette,
      1: BookmarkImagePalette([]),
      2: null,
    });
    final catalog = await store.browseChapters();
    expect(catalog.map((entry) => entry.id), [3, 2, 1]);
    expect(catalog.map((entry) => entry.pageCount), [1000000, 1, 5]);
    final far = catalog.first.browseHit(999999);
    expect(await store.isHitCurrent(far), isTrue);
    expect(() => catalog.first.browseHit(1000000), throwsRangeError);
    final pages = List.generate(5, catalog.last.browseHit);
    for (final page in pages) {
      expect(await store.isHitCurrent(page), isTrue);
      expect(page.rgb, isNull);
    }
    final palettes = await store.palettesForPages({
      for (final page in [...pages, far]) page.pageKey,
    });
    expect(
      palettes.keys,
      unorderedEquals([pages[0].pageKey, pages[1].pageKey]),
    );
    expect(palettes[pages[1].pageKey]!.swatches, isEmpty);
    final filtered = (await store.search(0xff1100)).single;
    expect(filtered.rgb, 0xff1100);
    expect(filtered.swatches.map((s) => (s.rgb, s.fraction)), [
      (0x1133ee, .7),
      (0xff1100, .3),
    ]);
    final card = catalog.last.browseHit(
      0,
      swatches: palettes[pages[0].pageKey]!.swatches,
    );
    expect(
      card.swatches.map((s) => (s.rgb, s.fraction)),
      filtered.swatches.map((s) => (s.rgb, s.fraction)),
    );
    await db.customStatement(
      'UPDATE file_references SET file_hash=? WHERE chapter_id=1',
      [replacement],
    );
    expect(await store.isHitCurrent(filtered), isFalse);
    expect((await store.browseChapters()).map((c) => c.id), [3, 2]);
  });

  test('无摘要的本地页验证目录版本与权限，摘要补齐后重新定位同一页', () async {
    await book(1, 'a');
    await chapter(1, 1, 'a', 3);
    Future<PageColorHit> current() async =>
        (await store.browseChapters()).single.browseHit(2);
    var hit = await current();
    expect(await store.isHitCurrent(hit), isTrue);
    expect(await store.palettesForPages({hit.pageKey}), isEmpty);
    await db.customStatement('UPDATE chapters SET file_modified_at=100');
    expect(await store.isHitCurrent(hit), isFalse);
    hit = await current();
    await db.customStatement(
      'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(1,?,?)',
      [hit.path, sha],
    );
    expect(await store.isHitCurrent(hit), isFalse);
    hit = await current();
    expect(hit.revision, sha);
    await db.customStatement('UPDATE comics SET is_private=1');
    expect(await store.isHitCurrent(hit), isFalse);
    expect(await store.browseChapters(), isEmpty);
    await db.customStatement('UPDATE comics SET is_private=0');
    await db.customStatement(
      "INSERT INTO app_settings(key,value) VALUES('library_missing_comic_1','1')",
    );
    expect(await store.isHitCurrent(hit), isFalse);
  });
}
