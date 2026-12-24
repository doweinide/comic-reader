import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/constants/app_constants.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/local/page_color_index_store.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';

import '../../helpers/legacy_character_schema.dart';

void main() {
  late AppDatabase db;
  late PageColorIndexStore store;
  late PageColorChapter chapter;
  final digest = 'sha256-file:${'a' * 64}';
  final replacement = 'sha256-file:${'b' * 64}';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = PageColorIndexStore(db);
    await db.customStatement(
      "INSERT INTO comics (id,title,sort_key,source_path) VALUES(1,'漫画','1','/demo')",
    );
    await db.customStatement(
      "INSERT INTO chapters (id,comic_id,title,path,sort_key,page_count) VALUES(7,1,'第一话','/demo/1.cbz','1',0)",
    );
    await db.customStatement(
      "INSERT INTO file_references (chapter_id,path,file_hash) VALUES(7,'/demo/1.cbz',?)",
      [digest],
    );
    chapter = (await store.chaptersAfter(0)).single;
  });
  tearDown(() => db.close());
  BookmarkImagePalette palette(int rgb, double fraction) =>
      BookmarkImagePalette([BookmarkImageSwatch(rgb: rgb, fraction: fraction)]);
  test('归档实测页数、失败重试、断点与公开目录版本共同约束查询', () async {
    expect(chapter.pageCount, 0);
    expect(await store.setPageCount(chapter, 6), isTrue);
    expect(await store.pendingPages(chapter, afterPage: -1), [
      0,
      1,
      2,
      3,
      4,
      5,
    ]);
    final red = palette(0xff0000, .9);
    expect(
      await store.savePages(chapter, {
        0: red,
        1: null,
        2: BookmarkImagePalette([]),
      }),
      isTrue,
    );
    expect(await store.pendingPages(chapter, afterPage: -1), [3, 4, 5]);
    expect(
      await store.pendingPages(chapter, afterPage: -1, retryFailed: true),
      [1, 3, 4, 5],
    );
    var coverage = await store.coverage();
    expect(
      [
        coverage.indexedPages,
        coverage.failedPages,
        coverage.eligiblePages,
        coverage.totalPages,
      ],
      [2, 1, 6, 6],
    );
    final hit = (await store.search(0xff0000)).single;
    final bookmarked = (chapterId: 7, page: 0, revision: digest);
    final transparent = (chapterId: 7, page: 2, revision: digest);
    final palettes = await store.palettesForPages({
      bookmarked,
      transparent,
      (chapterId: 7, page: 1, revision: digest),
    });
    expect(palettes.length, 2);
    expect(palettes[bookmarked]!.swatches.single.fraction, .9);
    expect(palettes[transparent]!.swatches, isEmpty);
    expect(hit.page, 0);
    expect(await store.isHitCurrent(hit), isTrue);
    await store.savePages(chapter, {3: red, 4: red, 5: red});
    expect(await store.chaptersAfter(0, onlyPending: true), isEmpty);
    expect(
      (await store.chaptersAfter(
        0,
        onlyPending: true,
        retryFailed: true,
      )).map((c) => c.id),
      [chapter.id],
    );
    await db.customStatement('UPDATE comics SET is_private=1');
    expect(await store.palettesForPages({bookmarked}), isEmpty);
    expect(await store.search(0xff0000), isEmpty);
    expect(await store.isHitCurrent(hit), isFalse);
    expect(await store.savePages(chapter, {3: red}), isFalse);
    expect((await store.coverage()).totalPages, 0);
    await db.customStatement('UPDATE comics SET is_private=0');
    await db.customStatement('UPDATE file_references SET file_hash=?', [
      replacement,
    ]);
    expect(await store.savePages(chapter, {3: red}), isFalse);
    expect(await store.search(0xff0000), isEmpty);
    expect(await store.palettesForPages({bookmarked}), isEmpty);
    final next = (await store.chaptersAfter(0)).single;
    await store.setPageCount(next, 3);
    expect(await store.pendingPages(next, afterPage: -1), [0, 1, 2]);
    await store.savePages(next, {1: palette(0xffffff, 1)});
    coverage = await store.coverage();
    expect(
      [coverage.indexedPages, coverage.failedPages, coverage.eligiblePages],
      [1, 0, 3],
    );
    await db.customStatement('DELETE FROM comics WHERE id=1');
    expect(
      (await db
              .customSelect('SELECT count(*) n FROM page_color_swatches')
              .getSingle())
          .read<int>('n'),
      0,
    );
  });
  test('同一个桶含众多近色时，前两页排序与完整 Oklab 遍历一致', () async {
    const count = 100;
    await store.setPageCount(chapter, count);
    final data = <int, BookmarkImagePalette>{};
    for (var i = 0; i < count; i++) {
      data[i] = BookmarkImagePalette([
        BookmarkImageSwatch(
          rgb: 0xe5e5e5 + ((i % 6) << 16) + (((i ~/ 6) % 6) << 8) + (i ~/ 36),
          fraction: (i % 5 + 1) / 8,
        ),
        BookmarkImageSwatch(rgb: i.isEven ? 0x181818 : 0x1731aa, fraction: 0.2),
      ]);
    }
    await store.savePages(chapter, data);
    for (final color in [0xeeeeee, 0x181818, 0x1030aa, 0xff0000]) {
      for (final accuracy in [0.0, .6, .95]) {
        final query = BookmarkImageColorQuery(color, accuracy: accuracy);
        final expected =
            <({int page, double score})>[
              for (final pair in data.entries)
                if (query.score(pair.value) case final score?)
                  (page: pair.key, score: score),
            ]..sort(
              (a, b) => b.score.compareTo(a.score) != 0
                  ? b.score.compareTo(a.score)
                  : a.page.compareTo(b.page),
            );
        for (final offset in [0, 8]) {
          final hits = await store.search(
            color,
            accuracy: accuracy,
            offset: offset,
            limit: 8,
          );
          final want = expected.skip(offset).take(8).toList();
          expect(hits.map((e) => e.page), want.map((e) => e.page));
          for (var i = 0; i < hits.length; i++) {
            expect(hits[i].score, closeTo(want[i].score, 1e-12));
          }
        }
      }
    }
  });
  test('颜色和台词在同一原页相交，再按颜色得分分页', () async {
    final ocr = PageOcrStore(db);
    final edition = (await ocr.pendingChaptersAfter(0)).single;
    await ocr.beginChapter(edition, 6);
    await ocr.savePage(edition, 0, '另一页');
    await ocr.savePage(edition, 1, '遇见了你');
    await ocr.savePage(edition, 2, '遇见\n了你。"Ready"。臺灣');
    await ocr.savePage(edition, 3, '遇见了你 100%');
    await ocr.savePage(edition, 4, '遇见了你');
    await store.setPageCount(chapter, 6);
    await store.savePages(chapter, {
      0: palette(0xff0000, .99),
      1: palette(0x0000ff, 1),
      2: palette(0xff0000, .4),
      3: palette(0xff0500, .75),
      4: palette(0xff0000, .4),
      5: palette(0xff0000, .95),
    });

    final byColor = await store.search(0xff0000);
    final expected = byColor
        .where((hit) => [2, 3, 4].contains(hit.page))
        .toList();
    expect(expected.map((hit) => hit.page), [3, 2, 4]);
    for (final (offset, ranked) in expected.indexed) {
      final hit = (await store.search(
        0xff0000,
        textQuery: ' 遇见 了你 ',
        offset: offset,
        limit: 1,
      )).single;
      expect(hit.pageKey, ranked.pageKey);
      expect(hit.score, closeTo(ranked.score, 1e-12));
      expect(hit.textSnippet, contains('遇见了你'));
      expect(hit.swatches.single.rgb, ranked.swatches.single.rgb);
    }
    expect(await store.search(0xff0000, textQuery: '遇', offset: 3), isEmpty);
    expect(
      (await store.search(0xff0000, textQuery: '遇')).map((hit) => hit.page),
      [3, 2, 4],
    );
    expect((await store.search(0xff0000, textQuery: '"READY')).single.page, 2);
    for (final input in ['台', '台湾', '臺灣']) {
      final hit = (await store.search(0xff0000, textQuery: input)).single;
      expect(hit.page, 2);
      expect(hit.textSnippet, contains('臺灣'));
    }
    expect((await store.search(0xff0000, textQuery: '%')).single.page, 3);
    expect(await store.search(0xff0000, textQuery: '"% OR *'), isEmpty);
  });

  test('组合查询仅返回当前公开来源版本的颜色和台词', () async {
    final ocr = PageOcrStore(db);
    final edition = (await ocr.pendingChaptersAfter(0)).single;
    await ocr.beginChapter(edition, 1);
    await ocr.savePage(edition, 0, '旧的一页');
    await store.setPageCount(chapter, 1);
    final red = palette(0xff0000, 1);
    await store.savePages(chapter, {0: red});
    final hit = (await store.search(0xff0000, textQuery: '旧的一页')).single;
    expect(await store.isHitCurrent(hit), isTrue);

    await db.customStatement('UPDATE comics SET is_private=1');
    expect(await store.search(0xff0000, textQuery: '旧的一页'), isEmpty);
    expect(await store.isHitCurrent(hit), isFalse);
    await db.customStatement('UPDATE comics SET is_private=0');
    final missingKey =
        '${LibraryStorageKeys.missingChapterSourcePrefix}${chapter.id}';
    await db.appSettingDao.set(missingKey, '1');
    expect(await store.search(0xff0000, textQuery: '旧的一页'), isEmpty);
    await db.appSettingDao.remove(missingKey);

    await db.customStatement('UPDATE file_references SET file_hash=?', [
      replacement,
    ]);
    final current = (await store.chaptersAfter(0)).single;
    await store.setPageCount(current, 1);
    await store.savePages(current, {0: red});
    expect(await store.search(0xff0000), hasLength(1));
    expect(await store.search(0xff0000, textQuery: '旧的一页'), isEmpty);
    final currentOcr = (await ocr.pendingChaptersAfter(0)).single;
    await ocr.beginChapter(currentOcr, 1);
    await ocr.savePage(currentOcr, 0, '新的一页');
    expect(
      (await store.search(0xff0000, textQuery: '新的一页')).single.revision,
      replacement,
    );
  });

  test('v10 派生索引迁移保留业务数据', () async {
    final old = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (sql) {
          sql.execute(
            'CREATE TABLE file_references (chapter_id INTEGER NOT NULL,file_hash TEXT)',
          );
          sql.execute(
            'CREATE TABLE chapters (id INTEGER PRIMARY KEY,comic_id INTEGER,sort_key TEXT)',
          );
          sql.execute('INSERT INTO chapters(id) VALUES(42)');
          sql.execute(legacyCharacterSchema);
          sql.execute('PRAGMA user_version=10');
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
      (await old.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      AppConstants.databaseVersion,
    );
    expect(
      (await old
              .customSelect('SELECT count(*) n FROM page_color_chapters')
              .getSingle())
          .read<int>('n'),
      0,
    );
  });
}
