import 'dart:typed_data';

import 'character_inference.dart';
import 'character_models.dart';

abstract class CharacterRepository {
  Stream<List<CharacterGroup>> watchGroups(int comicId);
  Stream<List<CharacterAppearance>> watchAppearances(
    int comicId, {
    int? groupId,
    bool unassignedOnly = false,
    int limit = 200,
    int offset = 0,
    bool includeThumbnails = true,
  });

  /// Fetch one batch of image bytes for the currently visible comic.
  Future<Map<int, Uint8List>> readAppearanceThumbnails(
    int comicId,
    List<int> appearanceIds,
  );

  Stream<int> watchUnassignedCount(int comicId);

  /// Remove unnamed groups left empty by chapter deletion and preserve named
  /// cover identities before an upgrade changes the automatic selection.
  Future<void> prepareAnalysis(int comicId, String modelVersion);

  /// Rank current references in the database. A scan can reuse the immutable
  /// vectors from its last result while assignments and rankings stay live.
  Future<List<CharacterReference>> getReferences(
    int comicId,
    String modelVersion, {
    int maxPerGroup = 3,
    String? compatibleFeatureVersion,
    List<CharacterReference> previous = const [],
  });

  /// Current page fingerprint must match before reusing any previous results.
  Future<String?> analyzedVersion({
    required int comicId,
    required int chapterId,
    required int page,
    required String sourceKey,
    required String sourceRevision,
  });

  /// Reuse the same detector and embeddings when only the grouping rule changed.
  Future<List<DetectedCharacter>?> readDetections({
    required int comicId,
    required int chapterId,
    required int page,
    required String sourceKey,
    required String sourceRevision,
    required String modelVersion,
  });

  /// Atomic page checkpoint, including zero detections. Unchanged page/model
  /// results are immutable on repeat, preserving the user's corrections.
  Future<List<CharacterReference>> savePage({
    required int comicId,
    required int chapterId,
    required int page,
    required String sourceKey,
    required String sourceRevision,
    required String modelVersion,
    required List<CharacterDetectionAssignment> detections,
  });

  /// Remove appearances/checkpoints whose physical source no longer exists.
  Future<void> reconcileChapter({
    required int comicId,
    required int chapterId,
    required Map<String, int> pagesBySourceKey,
  });

  Future<int> createGroup(int comicId, {String? name});
  Future<void> renameGroup(int comicId, int groupId, String name);
  Future<void> mergeGroups(int comicId, int sourceGroupId, int targetGroupId);
  Future<void> moveAppearance(int comicId, int appearanceId, int? groupId);

  /// Atomically assign the selected appearances in this comic. A null group
  /// moves them to review, and all assignments are recorded as manual.
  Future<void> moveAppearances(
    int comicId,
    Iterable<int> appearanceIds,
    int? groupId,
  );

  /// Create a named group and assign the selected appearances atomically.
  Future<void> createGroupWithAppearances(
    int comicId,
    String name,
    Iterable<int> appearanceIds,
  );

  Future<void> clearComic(int comicId);
}
