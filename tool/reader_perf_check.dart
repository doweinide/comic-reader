import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';

Future<void> main() async {
  const pageCount = 240;
  const pageSizeBytes = 128 * 1024;
  final random = Random(42);
  final tempDir = await Directory.systemTemp.createTemp('reader_perf_');
  final archivePath = '${tempDir.path}/benchmark.cbz';
  final source = ArchiveComicSource();

  try {
    final archive = Archive();
    for (var i = 0; i < pageCount; i++) {
      final bytes = Uint8List.fromList(
        List<int>.generate(pageSizeBytes, (_) => random.nextInt(256)),
      );
      archive.addFile(
        ArchiveFile(
          '${(i + 1).toString().padLeft(4, '0')}.jpg',
          bytes.length,
          bytes,
        ),
      );
    }
    final encoded = ZipEncoder().encode(archive);
    await File(archivePath).writeAsBytes(encoded);

    final coldIndex = Stopwatch()..start();
    final pages = await source.getPages(archivePath);
    coldIndex.stop();

    final warmIndex = Stopwatch()..start();
    await source.getPages(archivePath);
    warmIndex.stop();

    final readSamples = <String, int>{};
    for (final sample in [0, pageCount ~/ 2, pageCount - 1]) {
      final watch = Stopwatch()..start();
      await source.readPage(archivePath, sample);
      watch.stop();
      readSamples['page_${sample + 1}'] = watch.elapsedMilliseconds;
    }

    stdout.writeln('archive_path=$archivePath');
    stdout.writeln('archive_size_bytes=${await File(archivePath).length()}');
    stdout.writeln('page_count=${pages.length}');
    stdout.writeln('cold_index_ms=${coldIndex.elapsedMilliseconds}');
    stdout.writeln('warm_index_ms=${warmIndex.elapsedMilliseconds}');
    for (final entry in readSamples.entries) {
      stdout.writeln('${entry.key}_read_ms=${entry.value}');
    }
  } finally {
    ArchiveComicSource.closeAll();
    await tempDir.delete(recursive: true);
  }
}
