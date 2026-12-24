import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/reader/data/datasources/folder_comic_source.dart';

/// FolderComicSource 测试（真实临时目录）
void main() {
  late Directory tempDir;
  late FolderComicSource source;

  /// 1x1 红色 PNG
  final pngBytes = Uint8List.fromList(const [
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x02,
    0x00,
    0x00,
    0x00,
    0x90,
    0x77,
    0x53,
    0xDE,
    0x00,
    0x00,
    0x00,
    0x0C,
    0x49,
    0x44,
    0x41,
    0x54,
    0x08,
    0xD7,
    0x63,
    0xF8,
    0xCF,
    0xC0,
    0x00,
    0x00,
    0x03,
    0x01,
    0x01,
    0x00,
    0x18,
    0xDD,
    0x8D,
    0xB0,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('reader_test_');
    source = FolderComicSource(const FileSystemServiceImpl());

    // 构造章节目录：图片 + 干扰文件
    // 注意：listDirectory 返回顺序不定，文件名构造已覆盖排序场景
    for (final name in ['2.png', '10.png', '1.png']) {
      await File('${tempDir.path}/$name').writeAsBytes(pngBytes);
    }
    // 应被过滤的文件
    await File('${tempDir.path}/.hidden.png').writeAsBytes(pngBytes);
    await File('${tempDir.path}/note.txt').writeAsString('ignore');
    await File('${tempDir.path}/cover.tmp').writeAsBytes(pngBytes);
  });

  tearDown(() async {
    FolderComicSource.closeAll();
    await tempDir.delete(recursive: true);
  });

  test('getPages：只保留图片并按自然排序（1 < 2 < 10）', () async {
    final pages = await source.getPages(tempDir.path);
    expect(pages.map((p) => p.name).toList(), ['1.png', '2.png', '10.png']);
    expect(pages.map((p) => p.sourceKey).toList(), [
      '1.png',
      '2.png',
      '10.png',
    ]);
    expect(pages[0].index, 0);
    expect(pages[2].index, 2);
    // 阅读器目录遍历关闭 metadata 采集，PageEntry.size 在这里保持 0。
    expect(pages.every((p) => p.size == 0), isTrue);
  });

  test('readPage：返回图片原始字节', () async {
    final bytes = await source.readPage(tempDir.path, 0);
    expect(bytes, pngBytes);
  });

  test('readPage：页码越界抛 RangeError', () async {
    expect(() => source.readPage(tempDir.path, 99), throwsA(isA<RangeError>()));
    expect(() => source.readPage(tempDir.path, -1), throwsA(isA<RangeError>()));
  });

  test('空目录返回空页面列表', () async {
    final emptyDir = await Directory.systemTemp.createTemp('reader_empty_');
    addTearDown(() => emptyDir.delete(recursive: true));
    final pages = await source.getPages(emptyDir.path);
    expect(pages, isEmpty);
  });

  test('冷目录的页表和原图请求共用一次列举', () async {
    const parent = 'content://provider/tree/concurrent';
    final fs = _DeferredDirectoryFs(pngBytes);
    final first = FolderComicSource(fs);
    final second = FolderComicSource(fs);
    final listing = first.getPages(parent);
    final joined = second.getPages(parent);
    final image = second.readPage(parent, 0);

    expect(fs.requests, hasLength(1));
    fs.complete(0, '1.png');
    final pages = await listing;
    expect(await joined, same(pages));
    expect(await image, pngBytes);
    expect(fs.lastRead, fs.child);
    expect(await second.getPages(parent), same(pages));
    expect(fs.requests, hasLength(1));
  });

  for (final clearAll in [false, true]) {
    test('${clearAll ? '关闭缓存' : '失效路径'}后旧列举不能替换新请求', () async {
      const parent = 'content://provider/tree/invalidation';
      final fs = _DeferredDirectoryFs(pngBytes);
      final source = FolderComicSource(fs);
      final stale = source.getPages(parent);

      if (clearAll) {
        FolderComicSource.closeAll();
      } else {
        FolderComicSource.invalidate(parent);
      }
      final latest = source.getPages(parent);
      expect(fs.requests, hasLength(2));

      fs.complete(0, 'old.png');
      expect((await stale).single.name, 'old.png');
      final joined = source.getPages(parent);
      expect(fs.requests, hasLength(2));

      fs.complete(1, 'new.png');
      final pages = await latest;
      expect(pages.single.name, 'new.png');
      expect(await joined, same(pages));
      expect(await source.getPages(parent), same(pages));
    });
  }

  test('列举失败后可重新读取目录', () async {
    const parent = 'content://provider/tree/retry';
    final fs = _DeferredDirectoryFs(pngBytes);
    final source = FolderComicSource(fs);
    final failed = expectLater(source.getPages(parent), throwsStateError);
    fs.requests.single.completeError(StateError('暂时无法读取目录'));
    await failed;

    final retried = source.getPages(parent);
    expect(fs.requests, hasLength(2));
    fs.complete(1, 'new.png');
    expect((await retried).single.name, 'new.png');
  });

  test(
    'SAF opaque child URI is preserved while pairing identity stays filename-based',
    () async {
      const parent = 'content://provider/tree/opaque-parent';
      const child = 'content://provider/document/unrelated%3A8c641';
      final fs = _OpaqueDocumentFs(child, pngBytes);
      final source = FolderComicSource(fs);
      final pages = await source.getPages(parent);
      expect(pages.single.sourceKey, '001.png');
      expect(pages.single.filePath, child);
      expect(await source.readPage(parent, 0), pngBytes);
      expect(fs.lastRead, child);
      FolderComicSource.invalidate(parent);
    },
  );
}

class _OpaqueDocumentFs implements FileSystemService {
  _OpaqueDocumentFs(this.child, this.bytes);
  final String child;
  final Uint8List bytes;
  String? lastRead;

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async => [
    FileEntry(name: '001.png', path: child, type: FileEntryType.image),
  ];
  @override
  Future<Uint8List> readFile(String path) async {
    lastRead = path;
    if (path != child) throw StateError('Opaque child URI was reconstructed');
    return bytes;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DeferredDirectoryFs extends _OpaqueDocumentFs {
  _DeferredDirectoryFs(Uint8List bytes)
    : super('content://provider/document/opaque', bytes);

  final requests = <Completer<List<FileEntry>>>[];

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) {
    expect(includeMetadata, isFalse);
    final request = Completer<List<FileEntry>>();
    requests.add(request);
    return request.future;
  }

  void complete(int index, String name) {
    requests[index].complete([
      FileEntry(name: name, path: child, type: FileEntryType.image),
    ]);
  }
}
