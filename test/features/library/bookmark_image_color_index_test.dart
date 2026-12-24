import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_starter/features/library/data/local/bookmark_palette_cache.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_image_color_index.dart';
import 'package:flutter_test/flutter_test.dart';

BookmarkOverviewEntry _entry(
  int page, {
  String? revision,
  BookmarkCoverCrop? crop,
  Uint8List? snapshot,
}) => BookmarkOverviewEntry(
  comicTitle: '漫画',
  sourceRevision: revision,
  chapter: const Chapter(
    id: 1,
    comicId: 1,
    path: '/comic.cbz',
    title: '章节',
    sortKey: '1',
  ),
  bookmark: Bookmark(
    id: page,
    comicId: 1,
    chapterId: 1,
    page: page,
    coverCrop: crop,
    snapshot: snapshot,
  ),
);

final _pixel = Uint8List.fromList([255, 0, 0, 255]);
Future<void> _flush() => Future<void>.delayed(Duration.zero);

class _CountingCache extends BookmarkPaletteCache {
  _CountingCache(super.file);
  final lookups = <int>[];

  @override
  Future<Map<String, BookmarkImagePalette>> readMany(Iterable<String> keys) {
    lookups.add(keys.length);
    return super.readMany(keys);
  }
}

Future<void> _completeSearch(
  BookmarkImageColorIndex index,
  List<BookmarkOverviewEntry> entries,
) async {
  final done = Completer<void>();
  void check() {
    if (!index.loading &&
        index.completed == entries.length &&
        !done.isCompleted) {
      done.complete();
    }
  }

  index.addListener(check);
  try {
    index.update(entries, active: true);
    check();
    await done.future.timeout(const Duration(seconds: 15));
    // Let the worker publish the final batch to the cache writer.
    await _flush();
  } finally {
    index.removeListener(check);
  }
}

void main() {
  test('颜色排名增量合并，保留旧快照，同分按列表顺序，撤回后清理', () async {
    final first = _entry(1), second = _entry(2);
    final pending = Completer<Uint8List?>();
    final index = BookmarkImageColorIndex((entry, _, _) async {
      if (entry == second) return pending.future;
      return _pixel;
    });
    addTearDown(index.dispose);
    final entries = [first, second];
    index.update(entries, active: true);
    List<BookmarkOverviewEntry> red() => index.ranked(0xff0000, accuracy: .8);
    expect(red(), isEmpty);
    await _flush();
    final initial = red();
    expect(initial, [first]);
    expect(red(), same(initial));
    pending.complete(_pixel);
    await _completeSearch(index, entries);
    expect(red(), entries);
    expect(initial, [first]);
    expect(index.ranked(0x0000ff, accuracy: .8), isEmpty);
    expect(red(), entries);
    index.update([second, first], active: true);
    expect(red(), [second, first]);
    index.update([second], active: true);
    expect(red(), [second]);
    index.update([second], active: false);
    expect(red(), isEmpty);
  });

  test('公开列表按需取色，转场暂停并恢复订阅，筛选补齐其余书签，撤回后旧对象失效', () async {
    final entries = List.generate(100, (i) => _entry(i));
    BookmarkOverviewList overview(Iterable<BookmarkOverviewEntry> source) =>
        BookmarkOverviewList.fromMerged({
          for (final entry in source) entry.bookmark.identity: entry,
        }, (a, b) => a.bookmark.page.compareTo(b.bookmark.page));
    final items = overview(entries);
    final calls = <int>[];
    final pending = Completer<Uint8List?>();
    final index = BookmarkImageColorIndex((entry, _, _) async {
      calls.add(entry.bookmark.page);
      return calls.length == 1 ? pending.future : _pixel;
    });
    addTearDown(index.dispose);
    index.update(items, active: false);
    expect(index.total, 100);
    final mark = items.last.bookmark;
    final signal = index.signalForBookmark(mark)!;
    void observe() {}
    signal.addListener(observe);
    await _flush();
    index.update(items, active: false, visible: false);
    pending.complete(_pixel);
    await _flush();
    expect(index.completed, 0);
    index.update(items, active: false);
    await _flush();
    expect(calls, [99, 99]);
    await _completeSearch(index, items);
    expect(calls, hasLength(101));
    expect(index.completed, 100);
    index.update(overview(entries.take(99)), active: false);
    expect(index.total, 99);
    expect(index.signalForBookmark(mark), isNull);
    expect(index.paletteForBookmark(mark), isNull);
    signal.removeListener(observe);
  });

  test('仅在筛选时读取，隐私撤回丢弃在途采样，队列保持串行', () async {
    final first = _entry(1);
    final second = _entry(2);
    final calls = <(int, bool Function(), Completer<Uint8List?>)>[];
    final index = BookmarkImageColorIndex((entry, cancelled, _) {
      final result = Completer<Uint8List?>();
      calls.add((entry.bookmark.page, cancelled, result));
      return result.future;
    });
    addTearDown(index.dispose);
    final entries = [first, second];
    index.update(entries, active: false);
    await _flush();
    expect(calls, isEmpty);
    index.update(entries, active: true);
    await _flush();
    expect(calls.length, 1);
    index.update([second], active: true);
    expect(calls.first.$2(), isTrue);
    calls.first.$3.complete(_pixel);
    await _flush();
    expect(calls.map((call) => call.$1), [1, 2]);
    calls.last.$3.complete(_pixel);
    await _flush();
    expect(index.completed, 1);
    expect(index.total, 1);
    expect(index.paletteFor(first), isNull);
    expect(index.paletteFor(second)!.swatches.first.rgb, 0xff0000);

    index.update([second], active: false);
    index.update([second], active: true);
    await _flush();
    expect(calls.length, 2);
  });

  test('来源摘要、选区、快照变化时更新，重新选择颜色无需重读', () async {
    var reads = 0;
    final index = BookmarkImageColorIndex((entry, cancelled, _) async {
      reads++;
      return _pixel;
    });
    addTearDown(index.dispose);
    Future<void> update(BookmarkOverviewEntry entry) async {
      index.update([entry], active: true);
      await _flush();
    }

    await update(_entry(1, revision: 'a'));
    await update(_entry(1, revision: 'a'));
    expect(reads, 1);
    await update(_entry(1, revision: 'b'));
    expect(reads, 2);
    await update(
      _entry(
        1,
        revision: 'b',
        crop: const BookmarkCoverCrop(left: 0, top: 0, width: .5, height: 1),
      ),
    );
    expect(reads, 3);
    await update(_entry(1, snapshot: Uint8List.fromList([1])));
    await update(_entry(1, revision: 'c', snapshot: Uint8List.fromList([1])));
    expect(reads, 4);
    await update(_entry(1, snapshot: Uint8List.fromList([2])));
    expect(reads, 5);
  });

  test('失败独立计数并只重试失败项，关掉筛选和离开页面可取消', () async {
    final pending = Completer<Uint8List?>();
    final retried = Completer<Uint8List?>();
    final calls = <(int, bool Function())>[];
    final index = BookmarkImageColorIndex((entry, cancelled, _) async {
      calls.add((entry.bookmark.page, cancelled));
      if (entry.bookmark.page == 1) return _pixel;
      if (calls.length == 2) throw StateError('缺页');
      return calls.length == 3 ? pending.future : retried.future;
    });

    final entries = [_entry(1), _entry(2)];
    index.update(entries, active: true);
    await _flush();
    expect(index.completed, 2);
    expect(index.failed, 1);
    index.retryFailed();
    await _flush();
    expect(index.failed, 0);
    expect(index.loading, isTrue);
    index.update(entries, active: false);
    expect(calls.last.$2(), isTrue);
    index.update(entries, active: true);
    pending.complete(_pixel);
    await _flush();
    expect(calls.map((c) => c.$1), [1, 2, 2, 2]);
    index.dispose();
    expect(calls.last.$2(), isTrue);
    retried.complete(_pixel);
    await _flush();
    expect(index.paletteFor(entries.last), isNull);
  });

  test('可见订阅独立发布、优先取色，搜索和重复订阅复用在途采样', () async {
    final calls = <(int, Completer<Uint8List?>)>[];
    final index = BookmarkImageColorIndex((entry, cancelled, _) {
      final gate = Completer<Uint8List?>();
      calls.add((entry.bookmark.page, gate));
      return gate.future;
    });
    addTearDown(index.dispose);
    final entries = List.generate(4, (i) => _entry(i));
    index.update(entries, active: false);
    var aggregate = 0;
    index.addListener(() => aggregate++);
    var card = 0;
    void observe() => card++;
    void secondObserver() {}
    final last = index.signalForBookmark(entries.last.bookmark)!;
    last.addListener(observe);
    last.addListener(secondObserver);
    await _flush();
    expect(calls.map((e) => e.$1), [3]);
    calls.single.$2.complete(_pixel);
    await _flush();
    expect(card, 1);
    expect(aggregate, 0);
    last.removeListener(observe);
    last.removeListener(secondObserver);

    index.update(entries, active: true);
    await _flush();
    expect(calls.last.$1, 0);
    final third = index.signalForBookmark(entries[2].bookmark)!;
    third.addListener(observe);
    index.update(entries, active: true);
    calls.last.$2.complete(_pixel);
    await _flush();
    expect(calls.last.$1, 2);
    calls.last.$2.complete(_pixel);
    await _flush();
    expect(calls.last.$1, 1);
    calls.last.$2.complete(_pixel);
    await _flush();
    expect(calls.length, 4);
    expect(index.completed, 4);
    third.removeListener(observe);
  });

  test('批量恢复跨会话色板，缺源回退不会污染来源缓存', () async {
    final dir = Directory.systemTemp.createTempSync('bookmark-index-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/colors');
    final cache = _CountingCache(file);
    final revision = 'sha256-file:${'a' * 64}';
    final entries = List.generate(70, (i) => _entry(i, revision: revision));
    var reads = 0;
    Future<Uint8List> sample(
      BookmarkOverviewEntry entry,
      bool Function() cancelled,
      void Function() fallback,
    ) async {
      if (entry.bookmark.page == 0) fallback();
      reads++;
      return _pixel;
    }

    final first = BookmarkImageColorIndex(sample, cache: cache);
    await _completeSearch(first, entries);
    first.dispose();
    await cache.readMany([]);
    expect(reads, 70);
    final reopened = _CountingCache(file);
    final second = BookmarkImageColorIndex(sample, cache: reopened);
    await _completeSearch(second, entries);
    expect(reads, 71);
    expect(reopened.lookups, [64, 6]);
    expect(second.paletteFor(entries.last)!.swatches.first.rgb, 0xff0000);
    second.dispose();
  });

  test('整页书签复用全库已索引色板，局部封面和快照按实际画面取色', () async {
    final dir = await Directory.systemTemp.createTemp('bookmark-full-page-');
    addTearDown(() => dir.delete(recursive: true));
    final version = 'sha256-file:${'a' * 64}';
    final entries = [
      _entry(0, revision: version),
      _entry(
        1,
        revision: version,
        crop: const BookmarkCoverCrop(left: 0, top: 0, width: 1, height: 1),
      ),
      _entry(
        2,
        revision: version,
        crop: const BookmarkCoverCrop(left: .1, top: 0, width: .5, height: .8),
      ),
      _entry(3, revision: version, snapshot: Uint8List.fromList([1, 2])),
    ];
    final sampled = <int>[];
    final blue = BookmarkImagePalette([
      const BookmarkImageSwatch(rgb: 0x0000ff, fraction: 1),
    ]);
    final cache = BookmarkPaletteCache(File('${dir.path}/palettes'));
    final index = BookmarkImageColorIndex(
      (entry, _, _) async {
        sampled.add(entry.bookmark.page);
        return _pixel;
      },
      cache: cache,
      readPagePalettes: (pages) async {
        expect(pages.map((p) => p.page), unorderedEquals([0, 1]));
        return {for (final page in pages) page: blue};
      },
    );
    addTearDown(() async {
      index.dispose();
      // Disposal schedules a final palette write on the cache queue.
      await cache.readMany([]);
    });
    await _completeSearch(index, entries);
    expect(sampled, unorderedEquals([2, 3]));
    expect(index.paletteFor(entries[0]), same(blue));
    expect(index.paletteFor(entries[2])!.swatches.single.rgb, 0xff0000);
  });

  test('清缓存期间在途与排队的旧任务都不能重新落盘', () async {
    final dir = Directory.systemTemp.createTempSync('bookmark-index-clear');
    addTearDown(() => dir.deleteSync(recursive: true));
    final cache = BookmarkPaletteCache(File('${dir.path}/colors'));
    final started = Completer<void>(), allow = Completer<void>();
    final entries = List.generate(
      2,
      (i) => _entry(i, revision: 'sha256-file:${'b' * 64}'),
    );
    final index = BookmarkImageColorIndex((entry, _, _) async {
      if (!started.isCompleted) started.complete();
      await allow.future;
      return _pixel;
    }, cache: cache);
    final completion = _completeSearch(index, entries);
    await started.future.timeout(const Duration(seconds: 15));
    await cache.clear();
    allow.complete();
    await completion;
    index.dispose();
    final keys = (await bookmarkPaletteCacheKeys(entries)).nonNulls;
    expect(await cache.readMany(keys), isEmpty);
  });
}
