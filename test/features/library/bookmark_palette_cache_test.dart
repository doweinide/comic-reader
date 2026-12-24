import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_starter/features/library/data/local/bookmark_palette_cache.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_test/flutter_test.dart';

BookmarkOverviewEntry _entry({
  String? revision,
  Uint8List? snapshot,
  BookmarkCoverCrop? crop,
  int page = 1,
  String? note,
}) => BookmarkOverviewEntry(
  bookmark: Bookmark(
    id: 1,
    comicId: 1,
    chapterId: 2,
    page: page,
    note: note,
    coverCrop: crop,
    snapshot: snapshot,
  ),
  comicTitle: 'private title',
  chapter: const Chapter(
    id: 2,
    comicId: 1,
    title: 'chapter',
    path: '/private/location',
    sortKey: '1',
  ),
  sourceRevision: revision,
);

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('bookmark-colors-test');
    file = File('${dir.path}/palette.cache');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'stable keys cover source, page order, selected region and snapshot bytes',
    () async {
      final revision = 'sha256-file:${'a' * 64}';
      const crop = BookmarkCoverCrop(
        left: 0,
        top: 0,
        width: 1,
        height: 1,
        firstPage: 0,
        secondPage: 1,
      );
      const reversed = BookmarkCoverCrop(
        left: 0,
        top: 0,
        width: 1,
        height: 1,
        firstPage: 1,
        secondPage: 0,
      );
      final keys = await bookmarkPaletteCacheKeys([
        _entry(revision: revision),
        _entry(revision: revision, note: 'another note'),
        _entry(revision: revision, page: 2),
        _entry(revision: revision, crop: crop),
        _entry(revision: revision, crop: reversed),
        _entry(revision: 'sha256-file:${'b' * 64}'),
        _entry(revision: 'arbitrary'),
        _entry(snapshot: Uint8List.fromList([1]), crop: crop),
        _entry(snapshot: Uint8List.fromList([2])),
        _entry(snapshot: Uint8List.fromList([2]), revision: revision),
        _entry(snapshot: Uint8List.fromList([3])),
        _entry(
          revision: revision,
          crop: crop,
          snapshot: Uint8List.fromList([2]),
        ),
      ]);
      expect(keys[0], keys[1]);
      expect(keys[3], keys[11]);
      expect(keys[8], keys[9]);
      expect(keys.sublist(6, 8), [null, null]);
      expect({keys[0], ...keys.sublist(2, 6), keys[8], keys[10]}.length, 7);
    },
  );

  test(
    'persists only colors and keys, ignores malformed records and fences old writes after clearing',
    () async {
      final keys = await bookmarkPaletteCacheKeys([
        _entry(snapshot: Uint8List.fromList([1])),
        _entry(snapshot: Uint8List.fromList([2])),
      ]);
      final first = keys[0]!, second = keys[1]!;
      final palette = BookmarkImagePalette([
        const BookmarkImageSwatch(rgb: 0x63a7db, fraction: .618),
      ]);
      final store = BookmarkPaletteCache(file);
      await store.writeMany({first: palette, second: BookmarkImagePalette([])});
      expect(await file.readAsString(), isNot(contains('private')));
      // Simulate a torn append for the second record, leaving the first usable.
      await file.writeAsString('\n$second [}', mode: FileMode.append);
      final reopened = BookmarkPaletteCache(file);
      final found = await reopened.readMany([first, second]);
      expect(found.keys, [first]);
      expect(found[first]!.swatches.single.rgb, 0x63a7db);
      expect(found[first]!.swatches.single.fraction, .618);
      final epoch = reopened.generation;
      final clear = reopened.clear();
      final stale = reopened.writeMany({first: palette}, generation: epoch);
      await Future.wait([clear, stale]);
      expect(await file.exists(), isFalse);
      await reopened.writeMany({
        second: palette,
      }, generation: reopened.generation);
      expect(
        (await BookmarkPaletteCache(file).readMany([first, second])).keys,
        [second],
      );
    },
  );

  test(
    'oversized disk files are ignored and replaced by a valid compact cache',
    () async {
      final cache = BookmarkPaletteCache(file);
      file.writeAsBytesSync(Uint8List((4 << 20) + 1));
      final key = 'c' * 64;
      expect(await cache.readMany([key]), isEmpty);
      await cache.writeMany({key: BookmarkImagePalette([])});
      expect(await file.length(), lessThan(256));
      expect(
        (await BookmarkPaletteCache(file).readMany([key]))[key]!.swatches,
        isEmpty,
      );
    },
  );
}
