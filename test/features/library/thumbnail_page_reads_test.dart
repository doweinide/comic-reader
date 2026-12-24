import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';
import 'package:flutter_starter/features/reader/data/services/reader_page_cache.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_cache_providers.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

final _page = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
);

class _Pages implements ReaderEngine, ComicSource {
  final reads = <int>[];
  Completer<void>? blocked;
  Uint8List data = _page;

  @override
  ComicSource sourceFor(String path) => this;
  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    reads.add(pageIndex);
    await blocked?.future;
    return Uint8List.fromList(data);
  }

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => [];
  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late ReaderPageCache cache;
  late ProviderContainer container;
  late _Pages source;
  final revision = 'sha256-file:${'a' * 64}';
  final changed = 'sha256-file:${'b' * 64}';

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('thumbnail-reads-');
    source = _Pages();
    cache = ReaderPageCache(
      directory: directory,
      memoryBytes: 2 * _page.length,
      diskBytes: 1024 * 1024,
    );
    container = ProviderContainer(
      overrides: [
        readerEngineProvider.overrideWithValue(source),
        readerPageCacheProvider.overrideWithValue(cache),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    cache.dispose();
    await directory.delete(recursive: true);
  });

  Future<Uint8List> visit(int page, String? version) async {
    final provider = bookmarkThumbBytesProvider(('book', page, version));
    final subscription = container.listen(provider, (_, _) {});
    try {
      return await container.read(provider.future);
    } finally {
      subscription.close();
      await container.pump();
    }
  }

  test('回滚复用可信原页，版本、容量和内存压力独立生效', () async {
    container.read(readerCacheMemoryPressureProvider);
    final first = await visit(0, revision);
    await visit(1, revision);
    expect(await visit(0, revision), same(first));
    await visit(2, revision);
    await visit(1, revision);
    expect(source.reads, [0, 1, 2, 1]);
    final previous = await visit(2, revision);
    expect(await visit(2, changed), isNot(same(previous)));
    expect(cache.memoryEntryCount, 2);
    WidgetsBinding.instance.handleMemoryPressure();
    expect(cache.memoryEntryCount, 0);
    await visit(2, changed);
    await visit(0, null);
    await visit(0, null);
    expect(source.reads, [0, 1, 2, 1, 2, 2, 0, 0]);
    expect(await directory.list().isEmpty, isTrue);
  });

  test('清除已离屏的排队请求，快速回到读取中的同页不重复 I/O', () async {
    source.blocked = Completer();
    final subscriptions = [
      for (var page = 0; page < 5; page++)
        container.listen(
          bookmarkThumbBytesProvider(('book', page, null)),
          (_, _) {},
        ),
    ];
    await container.pump();
    expect(source.reads, [0, 1, 2]);
    subscriptions[0].close();
    subscriptions[3].close();
    await container.pump();
    final revisit = container.listen(
      bookmarkThumbBytesProvider(('book', 0, null)),
      (_, _) {},
    );
    source.blocked!.complete();
    await container.read(bookmarkThumbBytesProvider(('book', 4, null)).future);
    expect(source.reads, [0, 1, 2, 4]);
    revisit.close();
    for (final i in [1, 2, 4]) {
      subscriptions[i].close();
    }
  });

  test('同路径更新摘要后旧读取无法把替换文件的字节写回旧键', () async {
    source.blocked = Completer();
    final pending = source.blocked!;
    final oldProvider = bookmarkThumbBytesProvider(('book', 0, revision));
    final watch = container.listen(oldProvider, (_, _) {});
    final oldRead = container.read(oldProvider.future);
    await container.pump();
    expect(source.reads, [0]);
    final replacement = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
    );
    source
      ..data = replacement
      ..blocked = null;
    expect(await visit(0, changed), replacement);
    pending.complete();
    await oldRead;
    watch.close();
    await container.pump();
    source.data = _page;
    expect(await visit(0, revision), _page);
    expect(source.reads, [0, 0, 0]);
  });

  test('相同版本离屏重入保留归档目录，新版本使同路径索引失效', () async {
    final file = File('${directory.path}/book.cbz');
    final archive = Archive()
      ..addFile(ArchiveFile('page.png', _page.length, _page));
    await file.writeAsBytes(ZipEncoder().encode(archive));
    final archiveSource = ArchiveComicSource();
    addTearDown(ArchiveComicSource.closeAll);
    Future<List<PageEntry>> directoryFor(String version) async {
      final provider = bookmarkThumbSourceProvider((file.path, version));
      final watch = container.listen(provider, (_, _) {});
      try {
        return await archiveSource.getPages(file.path);
      } finally {
        watch.close();
        await container.pump();
      }
    }

    final before = await directoryFor(revision);
    expect(await directoryFor(revision), same(before));
    expect(await directoryFor(changed), isNot(same(before)));
  });
}
