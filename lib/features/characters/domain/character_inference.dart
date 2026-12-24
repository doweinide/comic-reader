import 'dart:async';
import 'dart:typed_data';

import 'character_models.dart';

class CharacterAnalysisCancelled implements Exception {
  const CharacterAnalysisCancelled();
}

/// A source page cannot be analyzed; later pages may still be processed.
/// Model, inference and worker failures must not use this exception.
class CharacterPageException extends FormatException {
  const CharacterPageException(super.message);
}

class CharacterCancellation {
  final _cancelled = Completer<void>();
  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;
  void cancel() {
    if (!isCancelled) _cancelled.complete();
  }

  void check() {
    if (isCancelled) throw const CharacterAnalysisCancelled();
  }
}

class DetectedCharacter {
  const DetectedCharacter({
    required this.box,
    required this.confidence,
    required this.embedding,
    required this.thumbnail,
  });
  final CharacterBox box;
  final double confidence;
  final Float32List embedding;
  final Uint8List? thumbnail;
}

const characterQueryBatchSize = 16;
const characterReferenceConfidence = 0.65;

/// Only grouping changed between these revisions. Detector and crops match.
List<String> compatibleDetectionVersions(String featureVersion) => [
  featureVersion,
  '$featureVersion/groups-2',
];

abstract class CharacterInference {
  double get matchThreshold;
  Future<List<DetectedCharacter>> detect(Uint8List bytes);
  Future<List<List<double>>> distanceRows(
    List<Float32List> queries,
    List<Float32List> references,
  );
  Future<void> close();
}

abstract class CharacterInferenceLoader {
  String get modelVersion;
  Future<CharacterInference> load({
    required CharacterCancellation cancellation,
    required void Function(int received, int total) onDownload,
  });
}
