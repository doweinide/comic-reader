import 'dart:math' as math;
import 'dart:typed_data';

/// Coordinates in the original, unrotated physical page, normalized to 0..1.
class CharacterBox {
  const CharacterBox({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;

  bool get isValid =>
      [left, top, width, height].every((value) => value.isFinite) &&
      left >= 0 &&
      top >= 0 &&
      width > 0 &&
      height > 0 &&
      left + width <= 1.000001 &&
      top + height <= 1.000001;

  double intersectionOverUnion(CharacterBox other) {
    final w = math.max(
      0.0,
      math.min(left + width, other.left + other.width) -
          math.max(left, other.left),
    );
    final h = math.max(
      0.0,
      math.min(top + height, other.top + other.height) -
          math.max(top, other.top),
    );
    final intersection = w * h;
    final union = width * height + other.width * other.height - intersection;
    return union > 0 ? intersection / union : 0;
  }
}

/// Display-only occurrence. Feature vectors are deliberately not exposed here.
class CharacterAppearance {
  const CharacterAppearance({
    required this.id,
    required this.comicId,
    required this.chapterId,
    required this.chapterTitle,
    required this.chapterPath,
    required this.page,
    required this.sourceKey,
    required this.sourceRevision,
    required this.modelVersion,
    required this.box,
    required this.confidence,
    required this.manuallyAssigned,
    this.groupId,
    this.thumbnail,
  });

  final int id;
  final int comicId;
  final int chapterId;
  final String chapterTitle;
  final String chapterPath;
  final int page;
  final String sourceKey;
  final String sourceRevision;
  final String modelVersion;
  final CharacterBox box;
  final double confidence;
  final bool manuallyAssigned;
  final int? groupId;
  final Uint8List? thumbnail;
}

class CharacterGroup {
  const CharacterGroup({
    required this.id,
    required this.comicId,
    required this.name,
    required this.appearanceCount,
    this.cover,
  });

  final int id;
  final int comicId;
  final String name;
  final int appearanceCount;
  final CharacterAppearance? cover;
}

/// A bounded selection of samples per group, used only by the analysis task.
class CharacterReference {
  const CharacterReference({
    required this.appearanceId,
    required this.groupId,
    required this.embedding,
    this.manuallyAssigned = false,
  });

  final int appearanceId;
  final int groupId;
  final Float32List embedding;
  final bool manuallyAssigned;
}

/// Exactly one of groupId and newGroupKey may be supplied. Neither means review.
/// Repeated newGroupKey values create one group in a single page transaction.
class CharacterDetectionAssignment {
  const CharacterDetectionAssignment({
    required this.box,
    required this.embedding,
    required this.confidence,
    this.groupId,
    this.newGroupKey,
    this.thumbnail,
  });

  final CharacterBox box;
  final Float32List embedding;
  final double confidence;
  final int? groupId;
  final String? newGroupKey;
  final Uint8List? thumbnail;
}

/// This accepts learned CCIP distances, not cosine distances between embeddings.
/// Nearby competing groups remain unassigned instead of silently merging them.
int? matchCharacterGroup(
  Map<int, double> groupDifferences, {
  required double threshold,
  double ambiguityMargin = 0.025,
}) {
  if (!threshold.isFinite ||
      threshold <= 0 ||
      !ambiguityMargin.isFinite ||
      ambiguityMargin < 0) {
    throw ArgumentError('Invalid character matching thresholds');
  }
  int? closestGroup;
  var closest = double.infinity;
  var secondClosest = double.infinity;
  for (final entry in groupDifferences.entries) {
    final distance = entry.value;
    if (!distance.isFinite || distance < 0) continue;
    if (distance < closest) {
      secondClosest = closest;
      closest = distance;
      closestGroup = entry.key;
    } else if (distance < secondClosest) {
      secondClosest = distance;
    }
  }
  if (closest > threshold || secondClosest - closest < ambiguityMargin) {
    return null;
  }
  return closestGroup;
}
