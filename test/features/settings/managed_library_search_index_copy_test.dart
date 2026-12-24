import 'package:drift/native.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/local/page_color_index_store.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/domain/entities/page_ocr.dart';
import 'package:flutter_starter/features/settings/data/managed_library_search_index_copy.dart';
import 'package:flutter_test/flutter_test.dart';

final _digest = 'sha256-file:${'a' * 64}';
final _changed = 'sha256-file:${'b' * 64}';
const _red = 0xc22542;
final _palette = BookmarkImagePalette([
  const BookmarkImageSwatch(rgb: _red, fraction: .75),
  const BookmarkImageSwatch(rgb: 0xf1dab3, fraction: .25),
]);

Future<void> _addChapter(
  AppDatabase db,
  int id,
  String directory,
  int count,
) async {
  final path = '$directory/$id.cbz';
  await db.customStatement(
    'INSERT INTO comics(id,title,sort_key,source_path) VALUES(?,?,?,?)',
    [id, '漫画$id', '$id', path],
  );
  await db.customStatement(
    'INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count) VALUES(?,?,?,?,?,?)',
    [id, id, '第一卷', path, '0', count],
  );
  await db.customStatement(
    'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
    [id, path, _digest],
  );
}

void main() {
  late AppDatabase source;
  late AppDatabase destination;
  late PageColorIndexStore sourceColor;
  late PageOcrStore sourceOcr;
  late PageColorIndexStore migratedColor;
  late PageOcrStore migratedOcr;
  setUp(() {
    source = AppDatabase.forTesting(NativeDatabase.memory());
    destination = AppDatabase.forTesting(NativeDatabase.memory());
    sourceColor = PageColorIndexStore(source);
    sourceOcr = PageOcrStore(source);
    migratedColor = PageColorIndexStore(destination);
    migratedOcr = PageOcrStore(destination);
  });
  tearDown(() async {
    await destination.close();
    await source.close();
  });

  test('搬迁色板、重试检查点和台词检索，跨批次保留物理页', () async {
    const id = 7;
    const count = 70;
    const rawText = '一隻貓走過臺灣的街道！';
    await _addChapter(source, id, '/old', count);
    await _addChapter(destination, id, '/new', count);
    final colors = (await sourceColor.chaptersAfter(0)).single;
    await sourceColor.savePages(colors, {
      for (var page = 0; page < 66; page++)
        page: page == 0 || page == 65 ? _palette : BookmarkImagePalette([]),
      66: null,
    });
    final dialogue = (await sourceOcr.pendingChaptersAfter(0)).single;
    await sourceOcr.beginChapter(dialogue, count);
    for (var page = 0; page < 66; page++) {
      await sourceOcr.savePage(dialogue, page, page == 65 ? rawText : '');
    }
    await source.customStatement(
      'INSERT INTO page_ocr_sync_digests(chapter_id,digest) VALUES(?,?)',
      [id, 'per-device-cache'],
    );

    await destination.transaction(
      () => copyManagedLibrarySearchIndexes(
        source: source,
        destination: destination,
        chapters: {id: (digest: _digest, pageCount: count)},
      ),
    );

    final coverage = await migratedColor.coverage();
    expect(
      (coverage.totalPages, coverage.indexedPages, coverage.failedPages),
      (count, 66, 1),
    );
    final current = (await migratedColor.chaptersAfter(0)).single;
    expect(current.path, '/new/7.cbz');
    expect(await migratedColor.pendingPages(current, afterPage: -1), [
      67,
      68,
      69,
    ]);
    expect(
      await migratedColor.pendingPages(
        current,
        afterPage: -1,
        retryFailed: true,
      ),
      [66, 67, 68, 69],
    );
    final hits = await migratedColor.search(_red);
    expect(hits.map((hit) => hit.page), unorderedEquals([0, 65]));
    expect(hits.first.swatches.map((swatch) => (swatch.rgb, swatch.fraction)), [
      (_red, .75),
      (0xf1dab3, .25),
    ]);

    expect((await migratedOcr.coverage()).indexedPages, 66);
    expect(await migratedOcr.completedInRange(id, 63, count), {63, 64, 65});
    final blank = await migratedOcr.readPageText(
      comicId: id,
      chapterId: id,
      page: 64,
    );
    expect(blank.status, PageOcrPageStatus.empty);
    for (final term in ['猫', '臺灣', '台湾', '街道!']) {
      final hit = (await migratedOcr.search(term, comicId: id)).single;
      expect((hit.chapterId, hit.page, hit.path), (id, 65, '/new/7.cbz'));
      expect(hit.snippet, rawText);
    }
    expect(
      await destination
          .customSelect('SELECT * FROM page_ocr_sync_digests')
          .get(),
      isEmpty,
    );
  });

  test('跳过已变更和隐私状态不匹配的章节，私有索引保持隐藏及重识状态', () async {
    for (final db in [source, destination]) {
      for (final id in [7, 8, 9]) {
        await _addChapter(db, id, identical(db, source) ? '/old' : '/new', 1);
      }
    }
    for (final chapter in await sourceColor.chaptersAfter(0)) {
      await sourceColor.savePages(chapter, {0: _palette});
    }
    for (final chapter in await sourceOcr.pendingChaptersAfter(0)) {
      await sourceOcr.beginChapter(chapter, 1);
      await sourceOcr.savePage(chapter, 0, '保留的臺詞');
    }
    await sourceOcr.resetCheckpoints();
    await source.customStatement(
      'UPDATE file_references SET file_hash=? WHERE chapter_id=7',
      [_changed],
    );
    await source.customStatement(
      'UPDATE comics SET is_private=1 WHERE id IN (8,9)',
    );
    await destination.customStatement(
      'UPDATE comics SET is_private=1 WHERE id=9',
    );

    await copyManagedLibrarySearchIndexes(
      source: source,
      destination: destination,
      chapters: {
        for (final id in [7, 8, 9]) id: (digest: _digest, pageCount: 1),
      },
    );
    for (final table in ['page_color_chapters', 'page_ocr_chapters']) {
      final rows = await destination
          .customSelect('SELECT chapter_id FROM $table')
          .get();
      expect(rows.map((row) => row.read<int>('chapter_id')), [9]);
    }
    expect(await migratedColor.search(_red), isEmpty);
    expect(await migratedOcr.search('台词'), isEmpty);

    await destination.customStatement(
      'UPDATE comics SET is_private=0 WHERE id=9',
    );
    expect((await migratedColor.search(_red)).single.chapterId, 9);
    expect((await migratedOcr.search('台词')).single.chapterId, 9);
    expect((await migratedOcr.coverage(comicId: 9)).indexedPages, 0);
    final chapter = (await migratedOcr.pendingChaptersAfter(8)).single;
    expect(await migratedOcr.beginChapter(chapter, 1), isTrue);
    expect(await migratedOcr.savePage(chapter, 0, '重新识别'), isTrue);
    expect((await migratedOcr.coverage(comicId: 9)).indexedPages, 1);
    expect((await migratedOcr.search('重新识别')).single.chapterId, 9);
  });
}
