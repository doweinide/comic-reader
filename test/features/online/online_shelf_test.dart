import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/online/data/offline_bookmarks.dart';
import 'package:flutter_starter/features/online/domain/online_source.dart';
import 'package:flutter_starter/features/online/data/online_shelf.dart';
import 'package:flutter_starter/features/online/data/source_catalog.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/data/online_reader_engine.dart';
import 'package:flutter_starter/features/online/data/offline_chapters.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';

const book = (
  site: OnlineSite.mangaDex,
  id: '../scan.zh',
  title: '同名书',
  subtitle: '简中',
  cover: null,
);
const other = (
  site: OnlineSite.commons,
  id: '../scan.zh',
  title: '同名书',
  subtitle: '',
  cover: null,
);
const first = (id: 'a/../1', title: '第一话', pages: 3);
const second = (id: 'b.1', title: '第二话', pages: 3);
const revised = (id: 'b.2', title: '第二话', pages: 3);

class _Source implements OnlineSource {
  _Source([this.site = OnlineSite.mangaDex]);
  @override
  final OnlineSite site;
  bool reverse = false;
  int attempts = 0;
  int reads = 0;
  int? failPage;
  bool closed = false;
  Future<void>? waitForPages;
  String revision = 'v1';

  @override
  Future<OnlineResults> search(String keyword, int offset) =>
      throw UnimplementedError();
  @override
  Future<List<OnlineChapter>> chapters(String bookId) =>
      throw UnimplementedError();
  @override
  Future<OnlinePages> pages(String bookId, String chapterId) async {
    attempts++;
    if (waitForPages != null) await waitForPages;
    return OnlinePages(
      keys: List.generate(3, (i) => '$revision/$chapterId/$i'),
      read: (i) async {
        reads++;
        if (i == failPage) throw const NetworkException(message: '网络中断');
        if (reverse) i = 2 - i;
        final data = Uint8List(i == 2 ? 135000 : i + 1);
        data.last = 30 + i;
        return data;
      },
    );
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  late Directory base;
  late OnlineLibrary lib;
  late OfflineChapters store;
  late _Source source;
  late OnlineShelf shelf;
  final path = onlineChapterPath(book, first);
  void setup() {
    lib = OnlineLibrary(OnlineDatabase(base));
    store = OfflineChapters(lib, base);
    shelf = OnlineShelf(lib.database);
  }

  setUp(() async {
    base = await Directory.systemTemp.createTemp('shelf-reader-');
    source = _Source();
    setup();
  });
  tearDown(() async {
    await lib.database.close();
    await base.delete(recursive: true);
  });

  Future<void> save() => store.download(
    book,
    first,
    0,
    source,
    cancelled: () => false,
    progress: (_, _) {},
  );

  Future<void> otherCopy({bool reverse = false}) => store.download(
    other,
    second,
    2,
    _Source(other.site)..reverse = reverse,
    cancelled: () => false,
    progress: (_, _) {},
  );

  Future<Bookmark> prepareMark() async {
    await save();
    final ids = await lib.open(book, [first], first);
    return BookmarkLocalStore(lib.database).save(
      Bookmark(
        id: 123,
        comicId: ids.comicId,
        chapterId: ids.chapterId,
        page: 0,
        note: '跨页',
        entryId: Bookmark.newEntryId(),
        coverCrop: const BookmarkCoverCrop(
          left: 0,
          top: .5,
          width: 1,
          height: .3,
          firstPage: 0,
          secondPage: 2,
        ),
      ),
    );
  }

  test('不同来源按整章页序匹配，复制跨页选区、保留已有笔记和进度，不改变目录', () async {
    final mark = await prepareMark();
    final marks = BookmarkLocalStore(lib.database);
    await marks.save(
      Bookmark(
        id: 7,
        comicId: mark.comicId,
        chapterId: mark.chapterId,
        page: 0,
        note: '原笔记',
      ),
    );
    final matcher = OfflineBookmarks(store);
    await otherCopy(reverse: true);
    final target = onlineChapterPath(other, second);
    Future<OfflineChapter> copy() async => (await store.list())[target]!;
    expect(await matcher.find(await copy()), isEmpty);
    await store.remove(await copy());
    await otherCopy();
    final match = (await matcher.find(await copy())).single;
    expect(match.count, 2);
    expect(await lib.bookmarkChapter(other, second), isNull);
    final before = await lib.open(other, [revised], revised);
    await lib.saveProgress(
      ReadingProgress(
        comicId: before.comicId,
        chapterId: before.chapterId,
        page: 2,
      ),
    );
    expect(await matcher.copy(match), 2);
    final row = (await lib.bookmarkChapter(other, second))!;
    final result = await marks.getAt(
      row.comicId,
      row.id,
      0,
      entryId: mark.entryId,
    );
    expect(result?.coverCrop, mark.coverCrop);
    expect(result?.note, '跨页');
    await marks.save(
      Bookmark(
        id: 7,
        comicId: row.comicId,
        chapterId: row.id,
        page: 0,
        note: '已修改',
      ),
    );
    expect(await matcher.copy(match), 0);
    expect((await marks.getAt(row.comicId, row.id, 0))?.note, '已修改');
    expect((await marks.getAt(mark.comicId, mark.chapterId, 0))?.note, '原笔记');
    expect(
      (await lib.position(other))?.chapterPath,
      onlineChapterPath(other, revised),
    );
    expect(
      lib
          .mapChapters(await lib.database.chapterDao.getByComic(row.comicId))
          .single
          .id,
      before.chapterId,
    );
    expect(
      (await lib.open(other, [second, revised], second)).chapterId,
      row.id,
    );
    expect(await lib.database.select(lib.database.syncEvents).get(), isEmpty);
  });

  test('跨源匹配拒绝预览后换副本、改书签或跨页末页损坏，失败不写入目标书', () async {
    final mark = await prepareMark();
    final matcher = OfflineBookmarks(store);
    final target = onlineChapterPath(other, second);
    Future<OfflineChapter> copy() async => (await store.list())[target]!;
    await otherCopy();
    final stale = (await matcher.find(await copy())).single;
    await store.remove(await copy());
    await otherCopy();
    await expectLater(matcher.copy(stale), throwsA(isA<CacheException>()));
    final match = (await matcher.find(await copy())).single;
    final marks = BookmarkLocalStore(lib.database);
    await marks.remove(
      mark.comicId,
      mark.chapterId,
      mark.page,
      entryId: mark.entryId,
    );
    await expectLater(matcher.copy(match), throwsA(isA<CacheException>()));
    await marks.save(mark);
    final file = base
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((f) => f.path.endsWith('${match.target.token}.pages'));
    final bytes = await file.readAsBytes();
    bytes.last ^= 1;
    await file.writeAsBytes(bytes);
    await expectLater(matcher.copy(match), throwsA(isA<CacheException>()));
    expect(await lib.bookmarkChapter(other, second), isNull);
    expect(await lib.database.comicDao.getAll(), hasLength(1));
  });

  test('分源追更保留更新，目录乱序、下架和重新上架不重复计数', () async {
    await shelf.follow(book, [first, second]);
    await shelf.follow(other, [first]);
    await shelf.follow(book, [first]);
    Future<OnlineFollow> current() async =>
        (await shelf.list()).singleWhere((e) => e.book.site == book.site);
    expect(await shelf.check(await current(), [second, first]), 0);
    expect(await shelf.check(await current(), [first]), 0);
    expect(await shelf.check(await current(), [first, second, revised]), 1);
    expect(await shelf.check(await current(), [first, second, revised]), 0);
    await lib.database.close();
    setup();
    expect((await current()).updates, {revised.id});
    await shelf.markSeen(book, [first, second, revised]);
    final old = await current();
    expect(old.updates, isEmpty);
    await shelf.unfollow(book);
    await shelf.check(old, [first, second]);
    expect((await shelf.list()).single.book, other);
    expect((await lib.database.comicDao.getAll()), isEmpty);
  });

  test('磁盘重开后离线翻页，在线优先复用副本，移除不影响进度与追更', () async {
    await shelf.follow(book, [first]);
    final ids = await lib.open(book, [first], first);
    await lib.saveProgress(
      ReadingProgress(comicId: ids.comicId, chapterId: ids.chapterId, page: 2),
    );
    final progress = <int>[];
    await store.download(
      book,
      first,
      0,
      source,
      cancelled: () => false,
      progress: (n, _) => progress.add(n),
    );
    expect(progress, [0, 1, 2, 3]);
    await lib.database.close();
    setup();
    final copy = (await store.list())[path]!;
    expect(copy.size, 135003);
    final engine = OnlineReaderEngine.offline(
      book.site,
      verifyPages: lib.verifyPages,
      offlinePages: store.open,
    );
    expect((await engine.getPages(path)).length, 3);
    expect((await engine.readPage(path, 2)).last, 32);
    expect(await engine.readPage(path, 0), [30]);
    await expectLater(
      engine.getPages(onlineChapterPath(book, second)),
      throwsA(isA<CacheException>()),
    );
    await engine.dispose();
    final online = OnlineReaderEngine(
      source,
      verifyPages: lib.verifyPages,
      offlinePages: store.open,
    );
    expect(await online.readPage(path, 1), [0, 31]);
    expect(source.attempts, 1);
    await online.dispose();
    await store.remove(copy);
    expect(await store.list(), isEmpty);
    expect(await store.open(path), isNull);
    expect((await lib.position(book))?.page, 2);
    expect((await shelf.list()).single.book, book);
    expect(await lib.database.select(lib.database.syncEvents).get(), isEmpty);
    expect(
      await lib.database.select(lib.database.fileReferences).get(),
      isEmpty,
    );
  });

  test('失败、取消和版本变化不会发布部分下载或覆盖原记录', () async {
    source.failPage = 1;
    await expectLater(save(), throwsA(isA<NetworkException>()));
    expect(await store.open(path), isNull);
    expect((await store.list())[path]?.done, 1);
    source.failPage = null;
    bool stop = false;
    await expectLater(
      store.download(
        book,
        first,
        0,
        source,
        cancelled: () => stop,
        progress: (n, _) => stop = n == 1,
      ),
      throwsA(isA<CacheException>()),
    );
    expect(await store.open(path), isNull);
    expect(await store.list(), isEmpty);
    await save();
    final item = (await store.list())[path]!;
    await expectLater(save(), throwsA(isA<CacheException>()));
    await store.remove(item);
    source.revision = 'v2';
    final before = source.reads;
    await expectLater(save(), throwsA(isA<ParseException>()));
    expect(source.reads, before);
    expect(await store.list(), isEmpty);
    expect(
      base.listSync(recursive: true).where((f) => f.path.endsWith('.pages')),
      isEmpty,
    );
    source.revision = 'v1';
    await save();
    await store.remove(item);
    expect((await store.list())[path]!.token, isNot(item.token));
  });

  test('断网后重开只补缺页，未提交的文件尾不会混进副本，旧断点不能移除成品', () async {
    source.failPage = 2;
    await expectLater(save(), throwsA(isA<NetworkException>()));
    final partial = (await store.list())[path]!;
    expect(partial.size, 0);
    expect(partial.done, 2);
    expect(partial.partialBytes, 3);
    expect(await store.open(path), isNull);
    await lib.database.close();
    final file = base
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((file) => file.path.endsWith('.pages'));
    await file.writeAsBytes([80, 81, 82], mode: FileMode.append);
    setup();
    source = _Source();
    final seen = <int>[];
    await store.download(
      book,
      first,
      0,
      source,
      cancelled: () => false,
      progress: (n, _) => seen.add(n),
    );
    expect(seen, [2, 3]);
    expect(source.reads, 1);
    await store.remove(partial);
    final pages = (await store.open(path))!;
    expect(await pages.read(0), [30]);
    expect(await pages.read(1), [0, 31]);
    expect((await pages.read(2)).last, 32);
    expect(await file.length(), 135003);
    expect(
      (await lib.database.select(lib.database.appSettings).get()).where(
        (e) => e.key.startsWith('online_partial_'),
      ),
      isEmpty,
    );
  });

  test('断点复用核对全章版本与已有文件摘要，异常保留记录，可主动移除后重下', () async {
    source.failPage = 1;
    await expectLater(save(), throwsA(isA<NetworkException>()));
    final partial = (await store.list())[path]!;
    source = _Source()..revision = 'v2';
    await expectLater(save(), throwsA(isA<ParseException>()));
    expect(source.reads, 0);
    expect(await store.open(path), isNull);
    source.revision = 'v1';
    final file = base
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((file) => file.path.endsWith('.pages'));
    await file.writeAsBytes([55]);
    await expectLater(save(), throwsA(isA<CacheException>()));
    expect(source.reads, 0);
    expect(await file.readAsBytes(), [55]);
    expect((await store.list())[path], partial);
    await store.remove(partial);
    expect(await file.exists(), isFalse);
    expect(await store.list(), isEmpty);
    source.revision = 'v2';
    await save();
    expect((await store.open(path))!.keys.first, startsWith('v2/'));
  });

  test('暂停保留当前章断点和后续选章，继续后按原顺序下载，已完成章不重取', () async {
    final clients = <_Source>[];
    final controller = OnlineDownload(store, (_) {
      final client = _Source();
      clients.add(client);
      return client;
    }, () {});
    addTearDown(controller.dispose);
    final stop = controller.addListener((job) {
      if (job?.active == true &&
          job?.done == 1 &&
          job?.path == onlineChapterPath(book, second)) {
        controller.pause();
      }
    });
    await controller.startBatch(book, [(0, first), (1, second), (3, revised)]);
    stop();
    expect(controller.state?.paused, isTrue);
    expect(controller.state?.error, isNull);
    expect(await store.open(path), isNotNull);
    expect(await store.open(onlineChapterPath(book, second)), isNull);
    expect((await store.list())[onlineChapterPath(book, second)]?.done, 1);
    expect(clients.map((e) => e.reads), [3, 1]);
    await controller.resume();
    expect(controller.state?.paused, isFalse);
    expect(controller.state?.error, isNull);
    expect(clients.map((e) => e.reads), [3, 1, 2, 3]);
    expect(clients.every((e) => e.closed), isTrue);
    expect(
      (await store.list()).values.map((e) => e.order),
      unorderedEquals([0, 1, 3]),
    );
  });

  test('文件损坏和符号链接替换均拒绝读取和越界删除', () async {
    await save();
    final file = base
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((f) => f.path.endsWith('.pages'));
    final item = (await store.list())[path]!;
    final fileBytes = await file.readAsBytes();
    fileBytes[0] ^= 1;
    await file.writeAsBytes(fileBytes);
    await expectLater(
      (await store.open(path))!.read(0),
      throwsA(isA<CacheException>()),
    );
    await file.writeAsBytes([1, 2, 3]);
    await expectLater(store.open(path), throwsA(isA<CacheException>()));
    if (!Platform.isWindows) {
      final user = await File('${base.path}/unrelated').writeAsString('test');
      await file.delete();
      await Link(file.path).create(user.path);
      await expectLater(store.remove(item), throwsA(isA<CacheException>()));
      expect(await user.readAsString(), 'test');
      expect(await store.list(), isNotEmpty);
    }
  });

  test('来源排序不影响下载，停用当前源会关闭请求，重开书库保留顺序和开关', () async {
    final container = ProviderContainer(
      overrides: [
        onlineLibraryProvider.overrideWithValue(lib),
        offlineChaptersProvider.overrideWithValue(store),
        onlineSourceFactoryProvider.overrideWithValue((_) => source),
      ],
    );
    try {
      final current = await container.read(onlineCatalogProvider.future);
      final controller = container.read(onlineCatalogProvider.notifier);
      final gate = Completer<void>();
      source.waitForPages = gate.future;
      final transfer = container
          .read(onlineDownloadProvider.notifier)
          .start(book, first, 0);
      final moved = current.move(0, 1);
      await controller.save(current, moved);
      expect(source.closed, isFalse);
      expect(container.read(onlineDownloadProvider)?.active, isTrue);
      await controller.save(moved, moved.toggle(book.site, false));
      expect(source.closed, isTrue);
      gate.complete();
      await transfer;
      expect(container.read(onlineDownloadProvider), isNull);
      expect(source.reads, 0);
      expect(await store.list(), isEmpty);
    } finally {
      container.dispose();
    }
    await lib.database.close();
    setup();
    final saved = await SourceCatalog.load(lib.database);
    expect(saved.entries.last.site, book.site);
    expect(saved.active, [OnlineSite.commons]);
  });

  test('下载状态可取消、失败后可重试，完成后释放来源', () async {
    var refresh = 0;
    final controller = OnlineDownload(store, (_) => source, () => refresh++);
    addTearDown(controller.dispose);
    final release = controller.addListener((job) {
      if (job?.active == true && job?.done == 1) controller.dismiss();
    });
    await controller.start(book, first, 0);
    expect(controller.state, isNull);
    expect(source.closed, isTrue);
    expect(await store.list(), isEmpty);
    release();
    source = _Source()..failPage = 1;
    await controller.start(book, first, 0);
    expect(controller.state?.error, '网络中断');
    source = _Source();
    await controller.start(book, first, 0);
    expect(controller.state?.error, isNull);
    expect(controller.state?.done, 3);
    expect(controller.state?.active, false);
    expect(source.closed, isTrue);
    expect(refresh, 3);
  });
}
