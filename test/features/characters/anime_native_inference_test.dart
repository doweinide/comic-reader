import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:onnxruntime_plus/onnxruntime_plus.dart';

import 'package:flutter_starter/features/characters/data/inference/anime_character_engine.dart';
import 'package:flutter_starter/features/characters/data/inference/anime_image_processing.dart';
import 'package:flutter_starter/features/characters/domain/character_inference.dart';

/// Opt-in native smoke test: provide verified, pinned models in this directory.
/// This checks actual graph execution and IO, not recognition accuracy.
void main() {
  final directory = Platform.environment['CHARACTER_MODEL_DIR'];
  final sample = Platform.environment['CHARACTER_SAMPLE_PATH'];
  test(
    'anime sample produces faces, crops and identity features',
    () async {
      final engine = await AnimeCharacterEngine.open(
        detectorPath: '$directory/face.onnx',
        embeddingPath: '$directory/features.onnx',
        metricPath: '$directory/metric.onnx',
      );
      try {
        final faces = await engine.detect(await File(sample!).readAsBytes());
        expect(faces, isNotEmpty);
        for (final face in faces) {
          expect(face.embedding.length, ccipFeatureSize);
          expect(img.decodeJpg(face.thumbnail), isNotNull);
          expect(face.left, inInclusiveRange(0, 1));
          expect(face.top, inInclusiveRange(0, 1));
          expect(face.left + face.width, lessThanOrEqualTo(1.000001));
          expect(face.top + face.height, lessThanOrEqualTo(1.000001));
          final distances = await engine.distances(face.embedding, [
            face.embedding,
          ]);
          expect(distances.single, closeTo(0, 0.00001));
        }
      } finally {
        await engine.close();
      }
    },
    skip: directory == null || sample == null
        ? 'Set CHARACTER_MODEL_DIR and CHARACTER_SAMPLE_PATH for an anime sample'
        : false,
  );
  test(
    'pinned detector, CCIP feature and metric execute with native ONNX',
    () async {
      OrtEnv.instance.init();
      final options = OrtSessionOptions()..setIntraOpNumThreads(1);
      OrtSession? session;
      Float32List? feature;
      try {
        session = OrtSession.fromFile(
          File('$directory/features.onnx'),
          options,
        );
        final input = OrtValueTensor.createTensorWithDataList(
          animeImageTensor(img.Image(width: 128, height: 128), ccip: true),
          [1, 3, ccipInputSize, ccipInputSize],
        );
        final runOptions = OrtRunOptions();
        List<OrtValue?>? output;
        try {
          output = session.run(runOptions, {session.inputNames.single: input});
          feature = decodeCcipEmbedding(output.single!.value);
          expect(feature.length, ccipFeatureSize);
          expect(feature.every((value) => value.isFinite), isTrue);
        } finally {
          for (final value in output ?? <OrtValue?>[]) {
            value?.release();
          }
          input.release();
          runOptions.release();
        }
      } finally {
        session?.release();
        options.release();
        OrtEnv.instance.release();
      }

      final engine = await AnimeCharacterEngine.open(
        detectorPath: '$directory/face.onnx',
        embeddingPath: '$directory/features.onnx',
        metricPath: '$directory/metric.onnx',
      );
      try {
        await expectLater(
          engine.detect(Uint8List(32)),
          throwsA(
            isA<CharacterPageException>().having(
              (error) => error.message,
              'message',
              '无法读取此页图片',
            ),
          ),
        );
        // A page failure must retain its type across the worker boundary and
        // leave the worker available for subsequent valid pages.
        final blank = img.Image(width: 400, height: 800);
        final faces = await engine.detect(
          Uint8List.fromList(img.encodePng(blank)),
        );
        expect(faces, isEmpty);
        final same = await engine.distances(feature, [feature]);
        expect(same.single, closeTo(0, 0.00001));
        final other = Float32List.fromList([for (final v in feature) -v]);
        final different = (await engine.distances(feature, [other])).single;
        expect(different, greaterThan(0.1));
        final references = List.filled(70, other, growable: true)
          ..[0] = feature
          ..[32] = feature
          ..[69] = feature;
        for (var run = 0; run < 3; run++) {
          final batch = await engine.distances(
            feature,
            references,
            reuseImmutableReferences: true,
          );
          expect(batch, hasLength(references.length));
          for (var i = 0; i < references.length; i++) {
            expect(
              batch[i],
              closeTo(
                identical(references[i], feature) ? 0 : different,
                0.00001,
              ),
            );
          }
          // Reorder two cached blocks, then shrink the final block.
          if (run == 0) {
            references[0] = other;
            references[63] = feature;
          } else if (run == 1) {
            references.removeRange(65, references.length);
          }
        }
        // Compare all query rows to independent runs, including a short tail.
        final queries = [feature, other, feature];
        final rows = await engine.distanceRows(
          queries,
          references,
          reuseImmutableReferences: true,
        );
        for (var i = 0; i < queries.length; i++) {
          final independent = await engine.distances(queries[i], references);
          expect(rows[i], hasLength(independent.length));
          for (var j = 0; j < independent.length; j++) {
            expect(rows[i][j], closeTo(independent[j], 0.00001));
          }
        }
        // Stop after dispatching the first batch. A malformed vector in a
        // later batch would fail validation if processing continued.
        final token = CharacterCancellation();
        final pending = engine.distances(feature, [
          ...List.filled(32, feature),
          Float32List(1),
        ], cancellation: token);
        token.cancel();
        await expectLater(pending, throwsA(isA<CharacterAnalysisCancelled>()));
      } finally {
        await engine.close();
      }
    },
    skip: directory == null
        ? 'Set CHARACTER_MODEL_DIR to run native models'
        : false,
  );
  test(
    'native graph failures remain task failures across the worker boundary',
    () async {
      final engine = await AnimeCharacterEngine.open(
        // Deliberately supply a feature graph as detector: its fixed input
        // shape rejects a detector tensor inside the native worker.
        detectorPath: '$directory/features.onnx',
        embeddingPath: '$directory/features.onnx',
        metricPath: '$directory/metric.onnx',
      );
      try {
        await expectLater(
          engine.detect(
            Uint8List.fromList(img.encodePng(img.Image(width: 32, height: 32))),
          ),
          throwsA(
            allOf(isA<StateError>(), isNot(isA<CharacterPageException>())),
          ),
        );
      } finally {
        await engine.close();
      }
    },
    skip: directory == null
        ? 'Set CHARACTER_MODEL_DIR to run native models'
        : false,
  );
}
