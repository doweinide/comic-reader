import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/files/data/services/archive_import_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/domain/utils/comic_file_rules.dart';
import 'package:flutter_starter/features/library/application/services/comic_directory_discovery.dart';
import 'package:flutter_starter/features/library/data/services/comic_info_reader.dart';
import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:image/image.dart' as img;

// Two generated, one-pixel PNGs (red channels 255 and 30), physically 10 before 2.
// RAR4/5 use stored entries. The other fixtures use bsdtar compression.
const _fixtures = <String, String>{
  'four.rar':
      'UmFyIRoHAM+QcwAADQAAAAAAAABR9HQAgCYARQAAAEUAAAACzwgGDQAAAAAUMAYAIAAAADEwLnBu'
      'Z4lQTkcNChoKAAAADUlIRFIAAAABAAAAAQgCAAAAkHdT3gAAAAxJREFUeJxj+F+RAgAEVQHcVxNF'
      'PAAAAABJRU5ErkJgghfzdACAJQBFAAAARQAAAAItGc7yAAAAABQwBQAgAAAAMi5wbmeJUE5HDQoa'
      'CgAAAA1JSERSAAAAAQAAAAEIAgAAAJB3U94AAAAMSURBVHicY5CrSAEAAbIA+1Qk+jUAAAAASUVO'
      'RK5CYIIEsHsAAAcA',
  'five.cbr':
      'UmFyIRoHAQDFGjMyAwEAAH5lqGgTAgJFBEUgzwgGDQAABjEwLnBuZ4lQTkcNChoKAAAADUlIRFIA'
      'AAABAAAAAQgCAAAAkHdT3gAAAAxJREFUeJxj+F+RAgAEVQHcVxNFPAAAAABJRU5ErkJggroe4v4S'
      'AgJFBEUgLRnO8gAABTIucG5niVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElE'
      'QVR4nGOQq0gBAAGyAPtUJPo1AAAAAElFTkSuQmCCGbI6NQMFAAA=',
  'comic.cb7':
      'N3q8ryccAAMak83A0AAAAAAAAAAhAAAAAAAAAF3WzLIARJQFxHon9vfuiY5QkIizqtVQIJYzd/L5'
      'Gy/Sixp8YD8/O5mGScNRcBj+IajFVjJjeEWavInhhff0W1NOFM5ytCsJOeegbKxuUT1etaBOHsc6'
      '039fR9f7mRIAAACBMweuD9NPX71AwJDTQ8Th+eiq9M4Q7lPR7PmJ4/UAdBgVz3WKzXzPSyY0mUIp'
      'mG7pJ81WNXdHv2JX6SIFF3ZFME7hSlaUNETKitBDvJjzdfByv7G3Pp+xfCD82Oz9GqIHNiau97OW'
      'zQ9nUzjeX//3iMQAFwZbAQl1AAcLAQABIwMBAQVdAACAAAyAlQoB/1bH9gAA',
  'comic.tbz2':
      'QlpoOTFBWSZTWej2CMAAAHp/+vRWCJBEAX+ENuFemOrF3vAQIGAEBAkQRAAFAFgwAPjSOYExNBhM'
      'mTJkYTBNNMjEwBDAJUCjTIAAAAAGgAAAaNAqqaTRDTTR6jTRtTQNGgHohoADJgylu15sKRgbiVS+'
      'YEL7XaW01kSygRRJI4xNNXHokRGaC/CLttscoksLqZUdKCeBKlLiC8kXkiexatIxVgFZyoGHDGkI'
      'KzoaiRcgIg9bFjENEZD2FtYlsaHB9IoYgUKIIsUh10+mdyPBPURtMbA3XGrsTMsMifyTUV1MHqxM'
      'rOoZGR/LLSqLrOytRjRvxoaGdQvMTZaqqpW1FFIscrnRYl8afYhH8XckU4UJDo9gjAA=',
  'comic.txz':
      '/Td6WFoAAATm1rRGAgAhARYAAAB0L+Wj4Av/ALxdABiMAgLozoBoW0LnmwUB592Zk7qEiqpOxsS/'
      'brzElFf98exNxkavx2noJlOwXmwASqIDm22ff56hDSSt7g4x8fck5geSibSYf5urgcxa4vSGN0l1'
      'Tua99HMyjmZ4POMb2nXV+IUQLyRVMXPba+XSOG4yKtNP66BOXEM4Ggo3KJ7nR+VP16RwkOLjHAiW'
      'em0NXb29FpBuh3Di7P5r6qCndQTpZovP9NiICCmQeRDTKms7Dnfxb1mgQLRgdjQAAMGXx4wpNrpe'
      'AAHYAYAYAADcJzT/scRn+wIAAAAABFla',
  '2.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOQq0gBAAGyAPtUJPo1'
      'AAAAAElFTkSuQmCC',
  '10.png':
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4X5ECAARVAdxXE0U8'
      'AAAAAElFTkSuQmCC',
};

void main() {
  late Directory dir;
  late ArchiveImportServiceImpl imports;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('extended-comic-');
    imports = ArchiveImportServiceImpl(
      fileSystem: const FileSystemServiceImpl(),
      storageDirectory: Directory('${dir.path}/imports'),
    );
  });
  tearDown(() async {
    ArchiveComicSource.closeAll();
    await dir.delete(recursive: true);
  });

  for (final (extension, canonical, key) in [
    ('rar', 'cbr', 'four.rar'),
    ('CBR', 'cbr', 'five.cbr'),
    ('7z', 'cb7', 'comic.cb7'),
    ('CB7', 'cb7', 'comic.cb7'),
    ('tar.bz2', 'tbz2', 'comic.tbz2'),
    ('TAR.XZ', 'txz', 'comic.txz'),
  ]) {
    test(
      '$extension imports without rewriting, verifies and reads physical entries in natural order',
      () async {
        final data = base64Decode(_fixtures[key]!);
        final file = await File(
          '${dir.path}/第 1 卷.$extension',
        ).writeAsBytes(data);
        final book = await imports.importArchive(file.path);
        expect(book.title, '第 1 卷');
        expect(book.path, endsWith('.$canonical'));
        expect(book.pageCount, 2);
        expect(await File(book.path).readAsBytes(), data);
        expect(await validateComicArchive(book.path, verifyContents: true), 2);
        final source = ArchiveComicSource();
        expect((await source.getPages(book.path)).map((e) => e.name), [
          '2.png',
          '10.png',
        ]);
        final images = await Future.wait([
          source.readPage(book.path, 1),
          source.readPage(book.path, 0),
        ]);
        expect(images.map((png) => img.decodePng(png)!.getPixel(0, 0).r), [
          255,
          30,
        ]);
      },
    );
  }

  test(
    'compressed TAR metadata, path filtering and ordinary gzip exclusion',
    () async {
      final tar = Archive()
        ..addFile(ArchiveFile.bytes('1.png', base64Decode(_fixtures['2.png']!)))
        ..addFile(ArchiveFile.bytes('../bad.png', [1]))
        ..addFile(ArchiveFile.bytes('a/.hidden.jpg', [2]))
        ..addFile(
          ArchiveFile.string(
            'ComicInfo.xml',
            '<ComicInfo><Title>卷一</Title></ComicInfo>',
          ),
        );
      final file = await File(
        '${dir.path}/卷一.TAR.GZ',
      ).writeAsBytes(gzip.encode(TarEncoder().encode(tar)));
      final book = await imports.importArchive(file.path);
      expect(book.title, '卷一');
      expect(book.path, endsWith('.tgz'));
      expect(book.pageCount, 1);
      expect(
        (await const ComicInfoReader(
          FileSystemServiceImpl(),
        ).read(book.path))?['Title'],
        '卷一',
      );
      for (final name in ['普通.gz', '普通.bz2', '普通.xz', '伪装.tar.gz.part']) {
        expect(ComicFileRules.isArchivePath(name), isFalse);
      }
      for (final ext in ComicFileRules.archiveExtensions) {
        expect(ManifestBuilder.isArchivePath('p.$ext'), isTrue);
        expect(ComicDirectoryDiscovery.directoryTitle('p.$ext'), 'p');
      }
    },
  );

  test('corrupt native archives do not leave a managed copy', () async {
    final file = await File(
      '${dir.path}/bad.rar',
    ).writeAsBytes(base64Decode(_fixtures['four.rar']!).sublist(0, 85));
    await expectLater(imports.importArchive(file.path), throwsFormatException);
    expect(await Directory('${dir.path}/imports').list().toList(), isEmpty);
    expect(await file.exists(), isTrue);
  });

  Future<File> epub({
    String src = '../Images/10%20a.png#panel',
    bool encrypted = false,
    bool textOnly = false,
  }) {
    final archive = Archive()
      ..addFile(ArchiveFile.string('mimetype', 'application/epub+zip'))
      ..addFile(
        ArchiveFile.string(
          'META-INF/container.xml',
          '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'OPS/book.opf',
          '''<package xmlns="http://www.idpf.org/2007/opf"><manifest>
      <item id="two" href="Images/2.png" media-type="image/png"/>
      <item id="first" href="Text/first.xhtml" media-type="application/xhtml+xml"/>
      <item id="ad" href="Images/ad.png" media-type="image/png"/>
      </manifest><spine><itemref idref="first"/><itemref idref="ad" linear="no"/>
      ${textOnly ? '' : '<itemref idref="two"/>'}</spine></package>''',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'OPS/Text/first.xhtml',
          textOnly
              ? '<html><body>小说</body></html>'
              : '''<!DOCTYPE html><html xmlns:xlink="http://www.w3.org/1999/xlink"><body>
          <svg><image xlink:href="$src"/></svg><img src="../Images/3.png"/></body></html>''',
        ),
      )
      ..addFile(
        ArchiveFile.bytes(
          'OPS/Images/10 a.png',
          base64Decode(_fixtures['10.png']!),
        ),
      )
      ..addFile(
        ArchiveFile.bytes(
          'OPS/Images/2.png',
          base64Decode(_fixtures['2.png']!),
        ),
      )
      ..addFile(
        ArchiveFile.bytes(
          'OPS/Images/3.png',
          base64Decode(_fixtures['2.png']!),
        ),
      )
      ..addFile(ArchiveFile.bytes('OPS/Images/ad.png', [0]));
    if (encrypted) {
      archive.addFile(
        ArchiveFile.string(
          'META-INF/encryption.xml',
          '<encryption><CipherReference URI="OPS/Images/2.png"/></encryption>',
        ),
      );
    }
    return File(
      '${dir.path}/单行本.EPUB',
    ).writeAsBytes(ZipEncoder().encode(archive));
  }

  test(
    'EPUB uses spine, SVG and XHTML order, ignores unreferenced artwork and handles extensionless staging',
    () async {
      final file = await epub();
      final staged = await file.copy('${dir.path}/payload');
      expect(
        await validateComicArchive(
          staged.path,
          sourceName: file.path,
          verifyContents: true,
        ),
        3,
      );
      final book = await imports.importArchive(file.path);
      expect(book.path, endsWith('.epub'));
      expect(book.title, '单行本');
      final source = ArchiveComicSource();
      expect((await source.getPages(book.path)).map((p) => p.name), [
        '10 a.png',
        '3.png',
        '2.png',
      ]);
      expect(
        await source.readPage(book.path, 0),
        base64Decode(_fixtures['10.png']!),
      );
    },
  );

  test(
    'EPUB rejects unsafe references, protected images, missing pages and prose-only books',
    () async {
      for (final src in [
        'https://example.org/no.png',
        '../../../escape.png',
        '../Images/missing.png',
        '%2fetc.png',
      ]) {
        final file = await epub(src: src);
        await expectLater(
          imports.importArchive(file.path),
          throwsFormatException,
        );
      }
      await expectLater(
        imports.importArchive((await epub(encrypted: true)).path),
        throwsFormatException,
      );
      await expectLater(
        imports.importArchive((await epub(textOnly: true)).path),
        throwsFormatException,
      );
    },
  );
}
