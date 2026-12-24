import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/library/presentation/page_image_palette.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('长条整页采样能保留透明背景上两块颜色的面积比例', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint()..color = const ui.Color(0xffff0000);
    canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 30, 1024), paint);
    paint.color = const ui.Color(0xff0000ff);
    canvas.drawRect(const ui.Rect.fromLTWH(30, 0, 10, 1024), paint);
    final picture = recorder.endRecording();
    final image = await picture.toImage(48, 1024);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final palette = await extractPageImagePalette(
        Uint8List.sublistView(data!),
      );
      expect(palette.swatches.map((color) => color.rgb), [0xff0000, 0x0000ff]);
      expect(palette.swatches.first.fraction, closeTo(.75, .02));
      expect(palette.swatches.last.fraction, closeTo(.25, .02));
    } finally {
      image.dispose();
      picture.dispose();
    }
  });

  test('提前取消不尝试解码文件', () async {
    final palette = await extractPageImagePalette(
      Uint8List(0),
      isCancelled: () => true,
    );
    expect(palette.swatches, isEmpty);
  });
}
