import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

void main() {
  group('readerDecodeSizeFor', () {
    test('小窗口 fitWidth 不应低于最小解码物理像素', () {
      final result = readerDecodeSizeFor(
        layoutSize: const Size(400, 600),
        devicePixelRatio: 1.0,
        fit: BoxFit.fitWidth,
        quality: PageDecodeQuality.normal,
      );

      expect(result, isNotNull);
      expect(
        result!.cacheWidth,
        greaterThanOrEqualTo(kReaderMinDecodePhysicalPx),
        reason: '窗口缩小不应把线稿解码压到视口逻辑像素级',
      );
      expect(result.cacheHeight, isNull, reason: 'fitWidth 只给宽度，保持宽高比');
    });

    test('大窗口 contain 给出上限盒子，且经 ResizeImagePolicy.fit 保宽高比', () {
      // 横屏桌面窗口 + 竖图漫画：若 cacheWidth/Height 都等于视口
      // 且走 exact，竖图会被压扁。这里验证目标盒子是「上限」语义，
      // 真正保宽高比由 readerImageProvider 的 fit 策略完成。
      final result = readerDecodeSizeFor(
        layoutSize: const Size(1600, 900),
        devicePixelRatio: 1.0,
        fit: BoxFit.contain,
        quality: PageDecodeQuality.normal,
      );

      expect(result, isNotNull);
      // 视口 1600×900，contain 两侧都抬到 min 1280：
      // 宽 1600（已超 min），高 900→1280。作为上限盒子使用。
      expect(result!.cacheWidth, 1600);
      expect(result.cacheHeight, kReaderMinDecodePhysicalPx);

      final provider = readerImageProvider(
        Uint8List.fromList(const [0]),
        cacheWidth: result.cacheWidth,
        cacheHeight: result.cacheHeight,
      );
      expect(provider, isA<ResizeImage>());
      expect((provider as ResizeImage).policy, ResizeImagePolicy.fit);
    });

    test('高像素密度屏幕按 dpr 提升解码分辨率', () {
      // 视口够大时：300 * dpr3 = 900，仍被抬到 min 1280；
      // 用 500 验证 dpr 乘数本身生效（1500 > 1280）。
      final result = readerDecodeSizeFor(
        layoutSize: const Size(500, 800),
        devicePixelRatio: 3.0,
        fit: BoxFit.fitWidth,
        quality: PageDecodeQuality.normal,
      );

      expect(result!.cacheWidth, 1500);
    });

    test('original 质量 / original fit 返回 null（按原图解码）', () {
      expect(
        readerDecodeSizeFor(
          layoutSize: const Size(400, 600),
          devicePixelRatio: 2.0,
          fit: BoxFit.none,
          quality: PageDecodeQuality.normal,
        ),
        isNull,
      );
      expect(
        readerDecodeSizeFor(
          layoutSize: const Size(400, 600),
          devicePixelRatio: 2.0,
          fit: BoxFit.fitWidth,
          quality: PageDecodeQuality.original,
        ),
        isNull,
      );
    });

    test('裁切路径按 crop 原图坐标系解码，而不是 viewport', () {
      // 原图 2000×3000，裁掉 10% 边 → cropSize 1800×2700
      // 小视口 400×600：若仍按 viewport 解码会得到 ~400px，线稿糊掉。
      final result = readerDecodeSizeFor(
        layoutSize: const Size(400, 600),
        devicePixelRatio: 1.0,
        fit: BoxFit.contain,
        quality: PageDecodeQuality.normal,
        imageSize: const Size(2000, 3000),
        crop: const RectNorm(0.05, 0.05, 0.95, 0.95),
      );

      expect(result, isNotNull);
      expect(
        result!.cacheWidth,
        greaterThanOrEqualTo(1800),
        reason: '裁切解码必须按 crop 原图像素供给，而不是视口宽度',
      );
      expect(result.cacheHeight, greaterThanOrEqualTo(2700));
      // 不超过原图
      expect(result.cacheWidth, lessThanOrEqualTo(2000));
      expect(result.cacheHeight, lessThanOrEqualTo(3000));
    });

    test('high 质量（缩放态）相对 normal 有更高分辨率预算', () {
      Size box = const Size(1600, 2400);
      final normal = readerDecodeSizeFor(
        layoutSize: box,
        devicePixelRatio: 1.0,
        fit: BoxFit.fitWidth,
        quality: PageDecodeQuality.normal,
      );
      final high = readerDecodeSizeFor(
        layoutSize: box,
        devicePixelRatio: 1.0,
        fit: BoxFit.fitWidth,
        quality: PageDecodeQuality.high,
      );

      expect(high!.cacheWidth! / normal!.cacheWidth!, closeTo(1.6, 0.01));
    });
  });
}
