import 'dart:typed_data';

import '../domain/character_inference.dart';
import '../domain/character_models.dart';
import 'character_model_store.dart';
import 'inference/anime_character_engine.dart';

class LocalCharacterInferenceLoader implements CharacterInferenceLoader {
  LocalCharacterInferenceLoader(this.store);
  final CharacterModelStore store;

  @override
  String get modelVersion => CharacterModelStore.modelVersion;

  @override
  Future<CharacterInference> load({
    required CharacterCancellation cancellation,
    required void Function(int received, int total) onDownload,
  }) async {
    final paths = await store.prepare(
      cancellation: cancellation,
      onDownload: onDownload,
    );
    cancellation.check();
    final engine = await AnimeCharacterEngine.open(
      detectorPath: paths[0],
      embeddingPath: paths[1],
      metricPath: paths[2],
    );
    if (cancellation.isCancelled) {
      await engine.close();
      cancellation.check();
    }
    return _CharacterInference(engine, cancellation);
  }
}

class _CharacterInference implements CharacterInference {
  _CharacterInference(this.engine, this.cancellation);
  final AnimeCharacterEngine engine;
  final CharacterCancellation cancellation;
  @override
  double get matchThreshold => ccipMatchThreshold;
  @override
  Future<List<DetectedCharacter>> detect(Uint8List bytes) async => [
    for (final face in await engine.detect(bytes))
      DetectedCharacter(
        box: CharacterBox(
          left: face.left,
          top: face.top,
          width: face.width,
          height: face.height,
        ),
        confidence: face.confidence,
        embedding: face.embedding,
        thumbnail: face.thumbnail,
      ),
  ];
  @override
  Future<List<List<double>>> distanceRows(
    List<Float32List> queries,
    List<Float32List> references,
  ) => engine.distanceRows(
    queries,
    references,
    reuseImmutableReferences: true,
    cancellation: cancellation,
  );
  @override
  Future<void> close() => engine.close();
}
