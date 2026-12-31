import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/reader/data/services/reader_page_cache.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_cache_providers.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_starter/features/files/data/services/archive_import_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/library/data/services/thumbnail_service_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('comic_reader/pdf');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const fs = FileSystemServiceImpl();
  late Directory temp;
  late File file;
  late ArchiveImportServiceImpl imports;
  final calls = <MethodCall>[];
  final png = img.encodePng(
    img.Image(width: 24, height: 32)..clear(img.ColorRgb8(80, 120, 240)),
  );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('comic-pdf-');
    file = await File('${temp.path}/第 2 卷.PDF').writeAsString('mock document');
    imports = ArchiveImportServiceImpl(
      fileSystem: fs,
      storageDirectory: Directory('${temp.path}/imports'),
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'pageCount') return 12;
      if (call.method == 'render') return png;
      throw MissingPluginException();
    });
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    calls.clear();
    ArchiveComicSource.closeAll();
    await temp.delete(recursive: true);
  });

  test('PDF 保持原件、扩展名和真实页数，导入与校验不预渲染整本', () async {
    final book = await imports.importArchive(file.path);
    expect(book.title, '第 2 卷');
    expect(book.path, endsWith('.pdf'));
    expect(book.pageCount, 12);
    expect(await File(book.path).readAsBytes(), await file.readAsBytes());
    expect((await imports.importArchive(file.path)).path, book.path);
    expect(await validateComicArchive(book.path, verifyContents: true), 12);
    expect(calls.map((c) => c.method), everyElement('pageCount'));
    expect(calls.last.arguments['verify'], isTrue);
  });

  test('物理页序、同页并发、缓存失效、越界和渲染失败重试', () async {
    final source = ReaderEngineImpl(fs).sourceFor(file.path);
    final pages = await source.getPages(file.path);
    expect(pages.map((p) => p.index), List.generate(12, (i) => i));
    expect(pages[9].name, '10.png');
    expect(calls.single.method, 'pageCount');
    await expectLater(source.readPage(file.path, 12), throwsRangeError);
    final results = await Future.wait([
      source.readPage(file.path, 9),
      source.readPage(file.path, 9),
    ]);
    expect(results.first, png);
    expect(results.last, png);
    expect(await source.readPage(file.path, 9), png);
    expect(calls, hasLength(2));
    expect(calls.last.arguments, {
      'path': file.path,
      'index': 9,
      'maxEdge': 2560,
    });
    await file.writeAsString('updated');
    expect(await source.readPage(file.path, 9), png);
    expect(calls, hasLength(4));
    var attempts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (++attempts == 1) throw PlatformException(code: 'invalid');
      return png;
    });
    await expectLater(source.readPage(file.path, 2), throwsFormatException);
    expect(await source.readPage(file.path, 2), png);
  });

  test('尺寸、缩略图、悬停图和正文按用途读取，同尺寸并发只渲染一次', () async {
    final source = ArchiveComicSource();
    final jpeg = img.encodeJpg(img.decodePng(png)!);
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'pageCount') return 12;
      if (call.method == 'pageSize') return [1920, 2560];
      return call.arguments['preview'] == true ? jpeg : png;
    });
    expect(await source.pagePixelSize(file.path, 3), (
      width: 1920,
      height: 2560,
    ));
    expect(calls.map((c) => c.method), ['pageCount', 'pageSize']);
    final small = await Future.wait([
      source.readPreview(file.path, 3),
      source.readPreview(file.path, 3),
    ]);
    expect(small.first, same(small.last));
    expect(small.first, jpeg);
    expect(
      await source.readPreview(file.path, 3, size: DocumentPreview.enlarged),
      jpeg,
    );
    expect(await source.readPage(file.path, 3), png);
    expect(await source.readPreview(file.path, 3), same(small.first));
    expect(
      calls
          .where((c) => c.method == 'render')
          .map((c) => (c.arguments['maxEdge'], c.arguments['preview'])),
      [(512, true), (1536, true), (2560, null)],
    );
  });

  test('公开 PDF 缩略图跨会话命中磁盘，换版本重画，无摘要不写盘', () async {
    final cache = ReaderPageCache(
      directory: Directory('${temp.path}/cache'),
      memoryBytes: 1024 * 1024,
      diskBytes: 1024 * 1024,
    );
    final container = ProviderContainer(
      overrides: [
        readerEngineProvider.overrideWithValue(ReaderEngineImpl(fs)),
        readerPageCacheProvider.overrideWithValue(cache),
      ],
    );
    Future<void> visit(String? version) async {
      final bytes = await readThumbnailPage(
        container,
        file.path,
        1,
        version,
        wholePagePreview: true,
      );
      expect(bytes, png);
      await container.pump();
      await cache.flush();
      cache.releaseSession();
      ArchiveComicSource.closeAll();
    }

    try {
      final revision = 'sha256-file:${'a' * 64}';
      await visit(revision);
      expect(calls.last.arguments['preview'], true);
      calls.clear();
      await visit(revision);
      expect(calls, isEmpty);
      await visit('sha256-file:${'b' * 64}');
      expect(calls.last.method, 'render');
      await visit(null);
      await visit(null);
      expect(calls.where((c) => c.method == 'render'), hasLength(3));
      expect(await cache.directory.list().length, 2);
      await cache.clear();
      calls.clear();
      await visit(revision);
      expect(calls.last.method, 'render');
    } finally {
      container.dispose();
      cache.dispose();
      await cache.flush();
    }
  });

  test('预览不等待读取中的大图，已离屏的缩略图不进入原生队列', () async {
    final cache = ReaderPageCache(
      directory: Directory('${temp.path}/cache'),
      memoryBytes: 1024 * 1024,
      diskBytes: 0,
    );
    final container = ProviderContainer(
      overrides: [
        readerEngineProvider.overrideWithValue(ReaderEngineImpl(fs)),
        readerPageCacheProvider.overrideWithValue(cache),
      ],
    );
    final blocked = Completer<Uint8List>();
    final full = [
      for (var i = 0; i < 2; i++)
        cache.read('full$i', load: () => blocked.future),
    ];
    final ready = Completer<void>();
    final previews = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pageCount') return 12;
      previews.add(call.arguments['index'] as int);
      if (previews.length == 2) ready.complete();
      return blocked.future;
    });
    final revision = 'sha256-file:${'b' * 64}';
    final providers = [
      for (var i = 0; i < 4; i++)
        pagePreviewBytesProvider((file.path, i, revision)),
    ];
    final watches = [
      for (final provider in providers) container.listen(provider, (_, _) {}),
    ];
    try {
      await ready.future.timeout(const Duration(seconds: 3));
      expect(previews, unorderedEquals([0, 1]));
      watches[2].close();
      await container.pump();
      blocked.complete(png);
      expect(await container.read(providers.last.future), png);
      expect(previews, unorderedEquals([0, 1, 3]));
    } finally {
      if (!blocked.isCompleted) blocked.complete(png);
      await Future.wait(full);
      container.dispose();
      cache.dispose();
    }
  });

  test('SAF 只向原生渲染器传递本地快照，缩略图单独读取首页', () async {
    const uri = 'content://docs/vol.pdf';
    final source = ArchiveComicSource(localize: (_) async => file.path);
    await source.readPage(uri, 1);
    expect(calls.map((c) => c.arguments['path']), everyElement(file.path));
    calls.clear();
    final covers = ThumbnailServiceImpl(
      directory: Directory('${temp.path}/covers'),
    );
    final comic = Comic(
      id: 1,
      title: 'vol',
      sortKey: '0',
      sourcePath: file.path,
    );
    final chapter = Chapter(
      id: 1,
      comicId: 1,
      title: 'vol',
      path: file.path,
      sortKey: '0',
    );
    expect(await covers.generate(comic, chapter), isTrue);
    expect(calls.single.arguments, {
      'path': file.path,
      'index': 0,
      'maxEdge': 512,
    });
    expect(await covers.exists(1), isTrue);
  });

  test('锁定、空文档、过多页与损坏文档导入失败，不保留临时副本', () async {
    for (final code in ['locked', 'invalid', 'empty', 'oversized']) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (code == 'empty') return 0;
        if (code == 'oversized') return 100001;
        throw PlatformException(code: code);
      });
      await expectLater(
        imports.importArchive(file.path),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(code == 'locked' ? '密码' : 'PDF'),
          ),
        ),
      );
    }
    expect(await file.exists(), isTrue);
    expect(await Directory('${temp.path}/imports').list().toList(), isEmpty);
  });
}
