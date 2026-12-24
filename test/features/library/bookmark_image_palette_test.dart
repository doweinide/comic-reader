import 'dart:typed_data';

import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_test/flutter_test.dart';

BookmarkImagePalette _sample(Map<int, int> colors) {
  final rgba = <int>[];
  for (final e in colors.entries) {
    for (var i = 0; i < e.value; i++) {
      rgba.addAll([e.key >> 16, (e.key >> 8) & 255, e.key & 255, 255]);
    }
  }
  return BookmarkImagePalette.fromRgba(Uint8List.fromList(rgba));
}

void main() {
  test('相邻色跨量化边界合并，零星像素不成为主色', () {
    final p = _sample({0x005fce: 40, 0x0060d0: 39, 0xe54920: 20, 0: 1});
    expect(p.swatches, hasLength(2));
    expect(p.swatches.first.fraction, closeTo(.79, 1e-8));
    expect(p.swatches.last.rgb, 0xe54920);
    expect(p.matchScore(0x0060cf, accuracy: 1), isNotNull);
    expect(p.matchScore(0, accuracy: 0), isNull);
  });

  test('黑白线稿可分别匹配纸白和墨黑，透明边距不产生色块', () {
    final p = BookmarkImagePalette.fromRgba(
      Uint8List.fromList([0, 0, 0, 255, 255, 255, 255, 128, 255, 0, 0, 0]),
    );
    expect(p.swatches.map((s) => s.rgb), [0, 0xffffff]);
    expect(p.swatches.first.fraction, closeTo(255 / 383, 1e-8));
    expect(p.matchScore(0xff0000), isNull);
    expect(p.matchScore(0xffffff, accuracy: 1), isNotNull);
    expect(p.matchScore(0, accuracy: 1), isNotNull);
    expect(BookmarkImagePalette.fromRgba(Uint8List(4)).matchScore(0), isNull);
  });

  test('提高准确度缩小色差范围，同色覆盖更多的图优先', () {
    final sky = _sample({0x63a7db: 100});
    final accent = _sample({0x63a7db: 20, 0xffd000: 80});
    expect(
      sky.matchScore(0x63a7db)!,
      greaterThan(accent.matchScore(0x63a7db)!),
    );
    expect(sky.matchScore(0x408ccb, accuracy: 0.2), isNotNull);
    expect(sky.matchScore(0x408ccb, accuracy: 1), isNull);
    expect(sky.matchScore(0xde3030, accuracy: 0), isNull);
  });
}
