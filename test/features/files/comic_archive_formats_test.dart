import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/files/data/archive/comic_archive.dart';
import 'package:flutter_starter/features/files/data/services/archive_import_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/library/data/services/comic_info_reader.dart';
import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';

void main() {
  late Directory dir;
  const metadata =
      '<ComicInfo><Title>漫 &amp; 画</Title><Series>故事</Series><Number>1.5</Number><Writer>作者</Writer><Summary>简介</Summary><Volume>-1</Volume></ComicInfo>';
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('comic-formats-');
  });
  tearDown(() async {
    ArchiveComicSource.closeAll();
    await dir.delete(recursive: true);
  });
  Archive sample() => Archive()
    ..addFile(ArchiveFile('10.png', 3, [10, 2, 3]))
    ..addFile(ArchiveFile('2.png', 3, [2, 2, 3]))
    ..addFile(
      ArchiveFile(
        'ComicInfo.xml',
        utf8.encode(metadata).length,
        utf8.encode(metadata),
      ),
    )
    ..addFile(ArchiveFile('../unsafe.png', 1, [1]))
    ..addFile(ArchiveFile('__MACOSX/ignored.png', 1, [1]));

  for (final extension in ['cbz', 'cbt']) {
    test('$extension normal reading, import and XML', () async {
      final file = File('${dir.path}/book.$extension');
      final bytes = extension == 'cbz'
          ? ZipEncoder().encode(sample())
          : TarEncoder().encode(sample());
      await file.writeAsBytes(bytes);
      expect(await validateComicArchive(file.path, verifyContents: true), 2);
      final source = ArchiveComicSource();
      expect((await source.getPages(file.path)).map((p) => p.name), [
        '2.png',
        '10.png',
      ]);
      final pages = await Future.wait([
        source.readPage(file.path, 0),
        source.readPage(file.path, 1),
      ]);
      expect(pages, [
        [2, 2, 3],
        [10, 2, 3],
      ]);
      final imported = await ArchiveImportServiceImpl(
        fileSystem: const FileSystemServiceImpl(),
        storageDirectory: Directory('${dir.path}/imports'),
      ).importArchive(file.path);
      expect(imported.path, endsWith('.$extension'));
      expect(imported.pageCount, 2);
      final info = await const ComicInfoReader(
        FileSystemServiceImpl(),
      ).read(imported.path);
      expect(info?['Title'], '漫 & 画');
      expect(info?['Number'], '1.5');
      expect(info?['Volume'], isNull);
    });
  }

  test('metadata is optional, bounded and not an image page', () async {
    final file = File('${dir.path}/ComicInfo.xml');
    await file.writeAsString(metadata);
    expect(
      (await const ComicInfoReader(
        FileSystemServiceImpl(),
      ).read(dir.path))?['Writer'],
      '作者',
    );
    expect(
      parseComicInfo(
        utf8.encode(
          '<!DOCTYPE ComicInfo [<!ENTITY x "value">]><ComicInfo><Title>&x;</Title></ComicInfo>',
        ),
      ),
      isNull,
    );
    expect(parseComicInfo(utf8.encode('<ComicInfo>')), isNull);
    expect(parseComicInfo(List.filled(maxComicInfoBytes + 1, 65)), isNull);
  });

  test('reject truncated TAR rather than index an incomplete page', () async {
    final bytes = TarEncoder().encode(sample());
    final file = File('${dir.path}/truncated.cbt');
    await file.writeAsBytes(bytes.sublist(0, 513));
    expect(() => indexComicArchive(file.path), throwsFormatException);
  });
}
