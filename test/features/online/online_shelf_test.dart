import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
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
  @override
  OnlineSite get site => book.site;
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
    expect(await store.list(), isEmpty);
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
