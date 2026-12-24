import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/shared/utils/image_header_size.dart';

void main() {
  group('readImageHeaderSize', () {
    test('PNG IHDR', () {
      // 8-byte signature + IHDR length/type + 13-byte payload
      final bytes = Uint8List(24);
      bytes.setAll(0, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      // width 800 (0x00000320), height 1200 (0x000004B0) big-endian @16
      bytes[16] = 0;
      bytes[17] = 0;
      bytes[18] = 0x03;
      bytes[19] = 0x20;
      bytes[20] = 0;
      bytes[21] = 0;
      bytes[22] = 0x04;
      bytes[23] = 0xB0;

      final size = readImageHeaderSize(bytes);
      expect(size, isNotNull);
      expect(size!.width, 800);
      expect(size.height, 1200);
    });

    test('JPEG SOF0', () {
      // SOI + APP0 dummy + SOF0 with 800x1200
      final bytes = Uint8List.fromList([
        0xFF,
        0xD8, // SOI
        0xFF,
        0xE0, // APP0
        0x00,
        0x04, // length 4 (2 + 2 payload)
        0x00,
        0x00, // dummy payload
        0xFF,
        0xC0, // SOF0
        0x00,
        0x11, // length
        0x08, // precision
        0x04,
        0xB0, // height 1200
        0x03,
        0x20, // width 800
        // pad remainder of declared length (0x11 = 17 including length bytes)
        ...List.filled(11, 0),
      ]);

      final size = readImageHeaderSize(bytes);
      expect(size, isNotNull);
      expect(size!.width, 800);
      expect(size.height, 1200);
    });

    test('GIF89a', () {
      final bytes = Uint8List.fromList([
        0x47,
        0x49,
        0x46,
        0x38,
        0x39,
        0x61,
        0x20,
        0x03, // width 800 LE
        0xB0,
        0x04, // height 1200 LE
        0,
        0,
      ]);
      final size = readImageHeaderSize(bytes);
      expect(size, isNotNull);
      expect(size!.width, 800);
      expect(size.height, 1200);
    });

    test('未知格式返回 null', () {
      expect(
        readImageHeaderSize(
          Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]),
        ),
        isNull,
      );
    });
  });
}
