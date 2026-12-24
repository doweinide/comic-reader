import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:flutter_starter/features/characters/data/inference/anime_image_processing.dart';
import 'package:flutter_starter/features/characters/domain/character_inference.dart';

void main() {
  final pageFailure = throwsA(isA<CharacterPageException>());
  final modelFailure = throwsA(
    allOf(isA<FormatException>(), isNot(isA<CharacterPageException>())),
  );
  test('long strips use overlapping bounded windows covering both ends', () {
    final vertical = animeAnalysisTiles(800, 8000);
    expect(vertical.first.y, 0);
    expect(vertical.last.y + vertical.last.height, 8000);
    expect(
      vertical.every((tile) => tile.width == 800 && tile.height == 1200),
      isTrue,
    );
    for (var index = 1; index < vertical.length; index++) {
      expect(vertical[index].y, lessThan(vertical[index - 1].y + 1200));
    }
    final horizontal = animeAnalysisTiles(8000, 800);
    expect(horizontal.last.x + horizontal.last.width, 8000);
    expect(animeAnalysisTiles(800, 1200), hasLength(1));
    expect(() => animeAnalysisTiles(1, 100000), pageFailure);
    expect(() => animeAnalysisTiles(0, 100), pageFailure);
  });
  test('decodes one real image and rejects corrupt image bytes', () {
    final source = img.Image(width: 32, height: 48);
    final decoded = decodeAnalysisImage(
      Uint8List.fromList(img.encodePng(source)),
    );
    expect((decoded.width, decoded.height), (32, 48));
    expect(() => decodeAnalysisImage(Uint8List(5)), pageFailure);
    expect(() => decodeAnalysisImage(Uint8List(32)), pageFailure);
  });

  test('corrupt PNG parser errors are page failures', () {
    final bytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 32, height: 48)),
    );
    // A recognizable PNG whose IHDR ends in the middle of its dimensions.
    expect(() => decodeAnalysisImage(bytes.sublist(0, 20)), pageFailure);
    // A complete PNG with an invalid header checksum also fails in the decoder.
    bytes[29] ^= 1;
    expect(() => decodeAnalysisImage(bytes), pageFailure);
  });

  test('page byte and pixel limits fail before allocating decoded pixels', () {
    expect(
      () => decodeAnalysisImage(Uint8List(48 * 1024 * 1024 + 1)),
      throwsA(
        isA<CharacterPageException>().having(
          (error) => error.message,
          'message',
          contains('48 MB'),
        ),
      ),
    );
    final bytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 1, height: 1)),
    );
    final header = ByteData.sublistView(bytes)
      ..setUint32(16, 8192)
      ..setUint32(20, 8192);
    header.setUint32(29, getCrc32(bytes.sublist(12, 29)));
    expect(
      () => decodeAnalysisImage(bytes),
      throwsA(
        isA<CharacterPageException>().having(
          (error) => error.message,
          'message',
          contains('像素过大'),
        ),
      ),
    );
  });

  test(
    'detector tensor is RGB CHW and CCIP uses its published normalization',
    () {
      final source = img.Image(width: 1, height: 1)
        ..setPixelRgb(0, 0, 255, 0, 128);
      final detector = animeImageTensor(source, ccip: false);
      final detectorPlane = animeDetectorSize * animeDetectorSize;
      expect(detector.length, detectorPlane * 3);
      expect(detector[0], 1);
      expect(detector[detectorPlane], 0);
      expect(detector[detectorPlane * 2], closeTo(128 / 255, 0.000001));
      final feature = animeImageTensor(source, ccip: true);
      final featurePlane = ccipInputSize * ccipInputSize;
      expect(feature[0], closeTo((1 - 0.48145466) / 0.26862954, 0.000001));
      expect(feature[featurePlane], closeTo(-0.4578275 / 0.26130258, 0.000001));
      expect(
        feature[featurePlane * 2],
        closeTo((128 / 255 - 0.40821073) / 0.27577711, 0.000001),
      );
    },
  );

  test(
    'face output rescales axes independently and suppresses duplicate boxes',
    () {
      final output = [
        [
          [320.0, 321.0, 64.0, 10.0, 20.0],
          [320.0, 321.0, 64.0, 10.0, 20.0],
          [128.0, 128.0, 64.0, 20.0, 20.0],
          [128.0, 128.0, 64.0, 20.0, 20.0],
          [0.9, 0.8, 0.7, 0.1, double.nan],
        ],
      ];
      final faces = decodeAnimeFaceBoxes(output, width: 1000, height: 2000);
      expect(faces, hasLength(2));
      expect(faces.first.left, 400);
      expect(faces.first.top, 800);
      expect(faces.first.width, 200);
      expect(faces.first.height, 400);
      expect(faces.first.score, 0.9);
    },
  );

  test(
    'tile tensor matches cropped linear resize on gray, RGB and RGBA edges',
    () {
      const tile = (x: 2, y: 3, width: 17, height: 21);
      for (final channels in [1, 2, 3, 4]) {
        final source = img.Image(width: 25, height: 27, numChannels: channels);
        for (final pixel in source) {
          final v = (pixel.x * 23 + pixel.y * 61) % 256;
          pixel.setRgba(v, 255 - v, v ~/ 2, 128);
        }
        final crop = img.copyCrop(
          source,
          x: tile.x,
          y: tile.y,
          width: tile.width,
          height: tile.height,
        );
        final expected = img.copyResize(
          crop.convert(numChannels: 3, alpha: 255),
          width: animeDetectorSize,
          height: animeDetectorSize,
          interpolation: img.Interpolation.linear,
        );
        const plane = animeDetectorSize * animeDetectorSize;
        final target = Float32List(3 * plane)
          ..fillRange(0, 3 * plane, double.nan);
        expect(
          animeImageTensor(source, ccip: false, tile: tile, target: target),
          same(target),
        );
        for (final pixel in expected) {
          final i = pixel.y * animeDetectorSize + pixel.x;
          if ((target[i] * 255).round() != pixel.r ||
              (target[i + plane] * 255).round() != pixel.g ||
              (target[i + 2 * plane] * 255).round() != pixel.b) {
            fail('tensor mismatch at $i');
          }
        }
      }
    },
  );

  test('expanded head keeps hair without producing an out-of-page crop', () {
    const face = AnimeFaceBox(0, 0, 50, 80, 0.9);
    final head = expandedAnimeHead(face, 60, 90);
    expect((head.left, head.top, head.right, head.bottom), (0, 0, 60, 90));
    final crop = cropAnimeHead(img.Image(width: 60, height: 90), head);
    expect((crop.width, crop.height), (60, 90));
  });

  test('invalid detector output fails rather than recording an empty page', () {
    expect(
      () => decodeAnimeFaceBoxes(
        [
          [1],
        ],
        width: 100,
        height: 100,
      ),
      modelFailure,
    );
  });

  test('CCIP feature and learned distance outputs are validated', () {
    final feature = decodeCcipEmbedding([List.filled(ccipFeatureSize, 0.1)]);
    expect(feature.length, ccipFeatureSize);
    expect(
      () => decodeCcipEmbedding([
        [1, 2],
      ]),
      modelFailure,
    );
    expect(
      decodeCcipDistanceRows(
        [
          [0.0, 0.16, 0.4],
          [0.16, 0, 0.4],
          [0.4, 0.4, 0],
        ],
        1,
        2,
      ).single,
      Float32List.fromList([0.16, 0.4]),
    );
    expect(
      () => decodeCcipDistanceRows(
        [
          [0, double.nan],
          [0, 0],
        ],
        1,
        1,
      ),
      modelFailure,
    );
  });
}
