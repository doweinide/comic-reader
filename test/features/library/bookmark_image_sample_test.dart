import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/presentation/bookmark_cover_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _page({bool split = false, int blue = 0}) {
  final image = img.Image(width: 128, height: 128);
  for (final pixel in image) {
    final red = split && pixel.x < 64;
    pixel.setRgb(red ? 255 : 0, red ? 0 : 255 - blue, red ? 0 : blue);
  }
  return img.encodePng(image);
}

Bookmark _bookmark({BookmarkCoverCrop? crop, Uint8List? snapshot}) => Bookmark(
  id: 1,
  comicId: 2,
  chapterId: 3,
  page: 4,
  coverCrop: crop,
  snapshot: snapshot,
);

const _rightHalf = BookmarkCoverCrop(left: .5, top: 0, width: .5, height: 1);

void main() {
  testWidgets('导出 PNG 应用单页选区，原页缺失时裁剪该页快照', (tester) async {
    await tester.runAsync(() async {
      final page = _page(split: true);
      for (final sourceMissing in [false, true]) {
        final png = await encodeBookmarkCover(
          _bookmark(crop: _rightHalf, snapshot: sourceMissing ? page : null),
          readPage: (pageNumber) async {
            expect(pageNumber, 4);
            if (sourceMissing) throw StateError('源文件已移除');
            return page;
          },
        );
        final image = img.decodePng(png!)!;
        expect((image.width, image.height), (64, 128));
        final pixel = image.getPixel(1, 1);
        expect([pixel.r, pixel.g, pixel.b, pixel.a], [0, 255, 0, 255]);
      }
    });
  });

  testWidgets('导出按保存的顺序拼接所有跨页，缺页时不会导出单页快照', (tester) async {
    await tester.runAsync(() async {
      final pages = {4: _page(blue: 255), 5: _page(), 6: _page(blue: 128)};
      final bookmark = _bookmark(
        crop: const BookmarkCoverCrop(
          firstPage: 6,
          secondPage: 4,
          layout: BookmarkCoverLayout.horizontal,
          left: 1 / 6,
          top: 0,
          width: 2 / 3,
          height: 1,
        ),
        snapshot: pages[4],
      );
      final png = await encodeBookmarkCover(
        bookmark,
        readPage: (page) async => pages[page]!,
      );
      final image = img.decodePng(png!)!;
      expect((image.width, image.height), (256, 128));
      expect(
        [
          for (final x in [1, 128, 254]) image.getPixel(x, 64).b,
        ],
        [128, 0, 255],
      );
      expect(
        await encodeBookmarkCover(
          bookmark,
          readPage: (page) async {
            if (page == 5) throw StateError('缺少中间页');
            return pages[page]!;
          },
        ),
        isNull,
      );
    });
  });

  testWidgets('single-page palette samples the saved rectangle on the source', (
    tester,
  ) async {
    final bytes = await tester.runAsync(
      () => loadBookmarkImageSample(
        _bookmark(crop: _rightHalf, snapshot: _page(blue: 255)),
        readPage: (page) async {
          expect(page, 4);
          return _page(split: true);
        },
      ),
    );
    expect(bytes, hasLength(32 * 64 * 4));
    expect(bytes!.sublist(0, 4), [0, 255, 0, 255]);
  });

  testWidgets('joined cover respects page order and the saved join axis', (
    tester,
  ) async {
    for (final layout in BookmarkCoverLayout.values) {
      final vertical = layout == BookmarkCoverLayout.vertical;
      final reads = <int>[];
      final bytes = await tester.runAsync(
        () => loadBookmarkImageSample(
          _bookmark(
            crop: BookmarkCoverCrop(
              firstPage: 5,
              secondPage: 4,
              layout: layout,
              left: vertical ? 0 : .5,
              top: vertical ? .5 : 0,
              width: vertical ? 1 : .5,
              height: vertical ? .5 : 1,
            ),
          ),
          readPage: (page) async {
            reads.add(page);
            return _page(blue: page == 4 ? 255 : 0);
          },
        ),
      );
      expect(reads, [5, 4]);
      expect(bytes, hasLength(64 * 64 * 4));
      expect(bytes!.sublist(0, 4), [0, 0, 255, 255]);
      expect(bytes.sublist(bytes.length - 4), [0, 0, 255, 255]);
    }
  });

  testWidgets('三页封面按实际顺序取色，中间缺页时使用起始书签快照', (tester) async {
    final pages = {4: _page(blue: 255), 5: _page(), 6: _page(blue: 128)};
    for (final first in [4, 6]) {
      final bookmark = _bookmark(
        crop: BookmarkCoverCrop(
          firstPage: first,
          secondPage: first == 4 ? 6 : 4,
          top: 0,
          left: 0,
          width: 1,
          height: 1,
        ),
        snapshot: pages[4],
      );
      final rgba = (await tester.runAsync(
        () =>
            loadBookmarkImageSample(bookmark, readPage: (p) async => pages[p]!),
      ))!;
      expect(
        rgba.sublist(0, 4),
        first == 4 ? [0, 0, 255, 255] : [0, 127, 128, 255],
      );
      expect(rgba.sublist(rgba.length ~/ 2, rgba.length ~/ 2 + 4), [
        0,
        255,
        0,
        255,
      ]);
      expect(
        rgba.sublist(rgba.length - 4),
        first == 4 ? [0, 127, 128, 255] : [0, 0, 255, 255],
      );
      var usedSnapshot = false;
      final fallback = (await tester.runAsync(
        () => loadBookmarkImageSample(
          bookmark,
          readPage: (p) async {
            if (p == 5) throw StateError('缺少中间页');
            return pages[p]!;
          },
          onSnapshotFallback: () => usedSnapshot = true,
        ),
      ))!;
      expect(usedSnapshot, isTrue);
      expect(fallback.sublist(0, 4), [0, 0, 255, 255]);
    }
  });

  testWidgets(
    'snapshot is used directly or cropped when its source is missing',
    (tester) async {
      final snapshot = _page(split: true);
      var reads = 0;
      Future<Uint8List> missing(int _) async {
        reads++;
        throw StateError('source unavailable');
      }

      final full = await tester.runAsync(
        () => loadBookmarkImageSample(
          _bookmark(snapshot: snapshot),
          readPage: missing,
        ),
      );
      expect(reads, 0);
      expect(full!.sublist(0, 4), [255, 0, 0, 255]);
      final crop = await tester.runAsync(
        () => loadBookmarkImageSample(
          _bookmark(crop: _rightHalf, snapshot: snapshot),
          readPage: missing,
        ),
      );
      expect(reads, 1);
      expect(crop!.sublist(0, 4), [0, 255, 0, 255]);
    },
  );

  testWidgets('全页按取色尺寸解码，小选区保留独立色块并限制位图像素', (tester) async {
    await tester.runAsync(() async {
      final page = img.Image(width: 2048, height: 1024);
      page.clear(img.ColorRgb8(220, 50, 40));
      img.fillRect(
        page,
        x1: 971,
        y1: 498,
        x2: 1012,
        y2: 535,
        color: img.ColorRgb8(20, 210, 200),
      );
      final png = img.encodePng(page);
      final jpeg = img.encodeJpg(page);
      final previous = ui.Image.onCreate;
      final created = <ui.Image>[];
      ui.Image.onCreate = (image) {
        previous?.call(image);
        created.add(image);
      };
      try {
        final full = await loadBookmarkImageSample(
          _bookmark(snapshot: jpeg),
          readPage: (_) => throw StateError('unexpected source read'),
        );
        expect(full, hasLength(64 * 32 * 4));
        expect(created, isNotEmpty);
        expect(created.every((i) => i.width <= 324 && i.height <= 162), isTrue);
        expect(created.every((i) => i.debugDisposed), isTrue);
        created.clear();

        final sample = await loadBookmarkImageSample(
          _bookmark(
            crop: const BookmarkCoverCrop(
              left: 976 / 2048,
              top: 503 / 1024,
              width: 32 / 2048,
              height: 28 / 1024,
            ),
          ),
          readPage: (_) async => png,
        );
        expect(sample, hasLength(32 * 28 * 4));
        for (var i = 0; i < sample!.length; i += 4) {
          expect(sample.sublist(i, i + 4), [20, 210, 200, 255]);
        }
        expect(created.every((i) => i.width * i.height <= 1024 * 1024), isTrue);
        expect(created.every((i) => i.debugDisposed), isTrue);
      } finally {
        ui.Image.onCreate = previous;
      }
    });
  });

  testWidgets('PNG 网点在整页取色后保留网点覆盖率', (tester) async {
    await tester.runAsync(() async {
      final page = img.Image(width: 1284, height: 1926, numChannels: 1);
      for (final pixel in page) {
        pixel.r = pixel.x % 6 < 2 && pixel.y % 6 < 2 ? 0 : 255;
      }
      final sample = await loadBookmarkImageSample(
        _bookmark(snapshot: img.encodePng(page)),
        readPage: (_) => throw StateError('unexpected source read'),
      );
      final palette = BookmarkImagePalette.fromRgba(sample!);
      // 4 of every 36 pixels are black. A single-point codec reduction can
      // sample only the white gaps when its sampling period matches the dots.
      expect(palette.swatches.first.rgb & 255, closeTo(255 * 8 / 9, 4));
      expect(palette.swatches.first.fraction, greaterThan(.95));
    });
  });

  testWidgets('异形双页跨接缝的选区保留两侧面积比例', (tester) async {
    await tester.runAsync(() async {
      Uint8List solid(int w, int h, img.Color color) =>
          img.encodePng(img.Image(width: w, height: h)..clear(color));
      final pages = [
        solid(256, 128, img.ColorRgb8(255, 0, 0)),
        solid(384, 768, img.ColorRgb8(0, 0, 255)),
      ];
      // At a common height of 128, the pages have widths 256 and 64.
      // The right half of the joined canvas contains 96 red and 64 blue units.
      final bytes = await loadBookmarkImageSample(
        _bookmark(
          crop: const BookmarkCoverCrop(
            firstPage: 0,
            secondPage: 1,
            left: .5,
            top: 0,
            width: .5,
            height: 1,
            layout: BookmarkCoverLayout.horizontal,
          ),
        ),
        readPage: (i) async => pages[i],
      );
      expect(bytes, hasLength(64 * 51 * 4));
      var red = 0;
      var blue = 0;
      for (var i = 0; i < bytes!.length; i += 4) {
        if (bytes[i] == 255 && bytes[i + 3] == 255) red++;
        if (bytes[i + 2] == 255 && bytes[i + 3] == 255) blue++;
      }
      expect(red, 38 * 51);
      expect(blue, 26 * 51);
    });
  });

  test('unavailable pages and cancellation produce no sample', () async {
    expect(
      await loadBookmarkImageSample(
        _bookmark(),
        readPage: (_) async => throw StateError('missing'),
      ),
      isNull,
    );
    final reads = <int>[];
    final pair = _bookmark(
      crop: const BookmarkCoverCrop(
        left: 0,
        top: 0,
        width: 1,
        height: 1,
        secondPage: 5,
      ),
    );
    expect(
      await loadBookmarkImageSample(
        pair,
        readPage: (page) async {
          reads.add(page);
          return Uint8List(0);
        },
        isCancelled: () => reads.isNotEmpty,
      ),
      isNull,
    );
    expect(reads, [4]);
  });
}
