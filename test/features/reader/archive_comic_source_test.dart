import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';

/// ArchiveComicSource 测试（真实临时 zip 文件）
void main() {
  late Directory tempDir;
  late ArchiveComicSource source;
  late String zipPath;

  final page1 = Uint8List.fromList(List.filled(16, 0x11));
  final page2 = Uint8List.fromList(List.filled(16, 0x22));
  final page10 = Uint8List.fromList(List.filled(16, 0xAA));

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('archive_test_');
    source = ArchiveComicSource();

    // 构造 CBZ：图片（乱序命名）+ 目录 entry + __MACOSX + 非图片 + 穿越 entry
    final archive = Archive()
      ..addFile(ArchiveFile('10.jpg', page10.length, page10))
      ..addFile(ArchiveFile('2.jpg', page2.length, page2))
      ..addFile(ArchiveFile('1.jpg', page1.length, page1))
      ..addFile(ArchiveFile('sub/', 0, Uint8List(0)))
      ..addFile(
        ArchiveFile('__MACOSX/junk', 4, Uint8List.fromList([1, 2, 3, 4])),
      )
      ..addFile(ArchiveFile('note.txt', 4, Uint8List.fromList([1, 2, 3, 4])))
      ..addFile(
        ArchiveFile('../evil.jpg', 4, Uint8List.fromList([1, 2, 3, 4])),
      );

    zipPath = '${tempDir.path}/chapter.cbz';
    final zipBytes = ZipEncoder().encode(archive);
    File(zipPath).writeAsBytesSync(zipBytes);
  });

  tearDown(() {
    ArchiveComicSource.closeAll();
    tempDir.deleteSync(recursive: true);
  });

  test('getPages：过滤目录/非图片/隐藏/穿越 entry，自然排序', () async {
    final pages = await source.getPages(zipPath);
    expect(pages.map((p) => p.name).toList(), ['1.jpg', '2.jpg', '10.jpg']);
    expect(pages.map((p) => p.sourceKey).toList(), [
      '1.jpg',
      '2.jpg',
      '10.jpg',
    ]);
    expect(pages.map((p) => p.size).toList(), [
      page1.length,
      page2.length,
      page10.length,
    ]);
  });

  test('暖索引复用只读页面列表，压缩包替换后重建', () async {
    final otherSource = ArchiveComicSource();
    final [pages, concurrent] = await Future.wait([
      source.getPages(zipPath),
      otherSource.getPages(zipPath),
    ]);
    expect(concurrent, same(pages));
    expect(pages.clear, throwsUnsupportedError);

    ArchiveComicSource.clearByteCache();
    expect(await source.getPages(zipPath), same(pages));

    final archive = Archive()
      ..addFile(ArchiveFile('replacement.jpg', page2.length, page2));
    await File(zipPath).writeAsBytes(ZipEncoder().encode(archive));

    final updated = await otherSource.getPages(zipPath);
    expect(updated.single.sourceKey, 'replacement.jpg');
    expect(pages.length, 3);
    expect(await source.getPages(zipPath), same(updated));
    expect(await source.readPage(zipPath, 0), page2);
  });

  test('另一章版本变化不打断本章正在建立的压缩包索引', () async {
    var changes = 0;
    final updates = Timer.periodic(Duration.zero, (_) {
      ArchiveComicSource.invalidate('${tempDir.path}/other.cbz');
      changes++;
    });
    late List<PageEntry> pages;
    try {
      pages = await source.getPages(zipPath);
    } finally {
      updates.cancel();
    }
    expect(changes, greaterThan(0));
    expect(await source.getPages(zipPath), same(pages));
  });

  test('旧 SAF 物化在新来源之后返回时不覆盖新索引', () async {
    Future<String> archiveAt(String name) async {
      final file = File('${tempDir.path}/$name.cbz');
      final archive = Archive()
        ..addFile(ArchiveFile('$name.png', page1.length, page1));
      await file.writeAsBytes(ZipEncoder().encode(archive));
      await file.setLastModified(DateTime(2026, 1, 1));
      return file.path;
    }

    final oldFile = await archiveAt('old'), newFile = await archiveAt('new');
    expect(await File(oldFile).length(), await File(newFile).length());
    const uri = 'content://comics/book';
    final first = Completer<String>();
    var calls = 0;
    final saf = ArchiveComicSource(
      localize: (_) => ++calls == 1 ? first.future : Future.value(newFile),
    );
    final stale = saf.getPages(uri);
    ArchiveComicSource.invalidate(uri);
    final current = await saf.getPages(uri);
    expect(current.single.name, 'new.png');
    first.complete(oldFile);
    expect((await stale).single.name, 'old.png');
    expect(await saf.getPages(uri), same(current));
  });

  test('readPage：随机读取单 entry 字节（不解压整包）', () async {
    expect(await source.readPage(zipPath, 0), page1);
    expect(await source.readPage(zipPath, 2), page10);

    // 重复读取命中句柄缓存
    expect(await source.readPage(zipPath, 1), page2);
  });

  test('readPage：并行预取不同页与同页重复请求不携带会话 Future 进入 isolate', () async {
    await source.getPages(zipPath);
    const indices = [0, 1, 2, 0, 2, 1];
    final expected = [page1, page2, page10];
    final otherSource = ArchiveComicSource();

    final results = await Future.wait([
      for (final (request, index) in indices.indexed)
        (request.isEven ? source : otherSource).readPage(zipPath, index),
    ]);

    for (var i = 0; i < indices.length; i++) {
      expect(results[i], expected[indices[i]]);
    }
    // 跨实例的同页请求仍共享结果，保留预取/显示合并与热点缓存语义。
    expect(identical(results[0], results[3]), isTrue);
    expect(identical(results[2], results[4]), isTrue);
    expect(identical(await source.readPage(zipPath, 1), results[1]), isTrue);
  });

  test('readPage：冷索引并发读取及释放字节缓存后重新预取均成功', () async {
    final expected = [page1, page2, page10];
    for (var round = 0; round < 2; round++) {
      final results = await Future.wait([
        for (var index = 0; index < expected.length; index++)
          source.readPage(zipPath, index),
      ]);
      for (var index = 0; index < expected.length; index++) {
        expect(results[index], expected[index]);
      }
      ArchiveComicSource.clearByteCache();
    }
  });

  test('readPage：越界抛 RangeError', () async {
    expect(() => source.readPage(zipPath, 99), throwsA(isA<RangeError>()));
  });

  test('isSafeEntryName：拒绝路径穿越与绝对路径', () {
    expect(ArchiveComicSource.isSafeEntryName('folder/1.jpg'), isTrue);
    expect(ArchiveComicSource.isSafeEntryName('../evil.jpg'), isFalse);
    expect(ArchiveComicSource.isSafeEntryName('/abs/path.jpg'), isFalse);
    expect(ArchiveComicSource.isSafeEntryName('C:\\win.jpg'), isFalse);
  });

  test('空压缩包返回空页面列表', () async {
    final emptyPath = '${tempDir.path}/empty.cbz';
    final emptyBytes = ZipEncoder().encode(Archive());
    File(emptyPath).writeAsBytesSync(emptyBytes);
    final pages = await source.getPages(emptyPath);
    expect(pages, isEmpty);
  });

  test('PageEntry保持const兼容，来源标识可独立于显示名称', () {
    const folderPage = PageEntry(index: 0, name: '001.jpg');
    const archivePage = PageEntry(
      index: 0,
      name: '001.jpg',
      sourceKey: 'part/001.jpg',
    );
    expect(folderPage.sourceKey, '001.jpg');
    expect(archivePage.name, folderPage.name);
    expect(archivePage.sourceKey, 'part/001.jpg');
  });

  test('不同子目录同名图片保留不同来源标识，并对应正确字节', () async {
    final duplicateNamePath = '${tempDir.path}/nested.cbz';
    final archive = Archive()
      ..addFile(ArchiveFile('a/001.jpg', page1.length, page1))
      ..addFile(ArchiveFile('b/001.jpg', page2.length, page2));
    File(duplicateNamePath).writeAsBytesSync(ZipEncoder().encode(archive));

    final pages = await source.getPages(duplicateNamePath);
    expect(pages.map((page) => page.name), ['001.jpg', '001.jpg']);
    expect(pages.map((page) => page.sourceKey).toSet(), {
      'a/001.jpg',
      'b/001.jpg',
    });
    for (final page in pages) {
      expect(
        await source.readPage(duplicateNamePath, page.index),
        page.sourceKey == 'a/001.jpg' ? page1 : page2,
      );
    }
  });

  test('前方插入图片后原页面来源标识不随数字页码移动', () async {
    final beforePath = '${tempDir.path}/before.cbz';
    final afterPath = '${tempDir.path}/after.cbz';
    final original = Archive()
      ..addFile(ArchiveFile('a/001.jpg', page1.length, page1))
      ..addFile(ArchiveFile('b/001.jpg', page2.length, page2));
    final inserted = Archive()
      ..addFile(ArchiveFile('000.jpg', page10.length, page10))
      ..addFile(ArchiveFile('a/001.jpg', page1.length, page1))
      ..addFile(ArchiveFile('b/001.jpg', page2.length, page2));
    File(beforePath).writeAsBytesSync(ZipEncoder().encode(original));
    File(afterPath).writeAsBytesSync(ZipEncoder().encode(inserted));

    final before = await source.getPages(beforePath);
    final after = await source.getPages(afterPath);
    for (final page in before) {
      final relocated = after.singleWhere(
        (entry) => entry.sourceKey == page.sourceKey,
      );
      expect(relocated.index, greaterThan(page.index));
      expect(
        await source.readPage(afterPath, relocated.index),
        await source.readPage(beforePath, page.index),
      );
    }
    ArchiveComicSource.closeAll();
    final reopened = await ArchiveComicSource().getPages(afterPath);
    expect(
      reopened.map((page) => page.sourceKey),
      after.map((page) => page.sourceKey),
    );
  });
}
