import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../domain/character_models.dart';
import '../domain/character_inference.dart';
import '../domain/character_repository.dart';

class CharacterRepositoryImpl implements CharacterRepository {
  CharacterRepositoryImpl(this.db, {this.allowPrivate = false});

  final AppDatabase db;
  final bool allowPrivate;

  String get _visibility => allowPrivate ? '1 = 1' : 'c.is_private = 0';

  static const _groupCoverId = '''
    SELECT x.id FROM character_appearances x WHERE x.group_id = g.id
    ORDER BY x.manually_assigned DESC, x.confidence DESC, x.id LIMIT 1
  ''';

  static const _appearanceColumns = '''
    a.id AS appearance_id, a.comic_id AS appearance_comic_id,
    a.chapter_id, ch.title AS chapter_title, ch.path AS chapter_path,
    a.page, a.source_key, a.source_revision, a.model_version,
    a."left" AS box_left, a."top" AS box_top, a.width, a.height,
    a.confidence, a.manually_assigned, a.group_id AS appearance_group_id
  ''';

  @override
  Stream<List<CharacterGroup>> watchGroups(int comicId) {
    // Crops are immutable per appearance. Keep only current covers for this
    // subscription so each page commit reads bytes only for new cover IDs.
    final covers = <int, Uint8List?>{};
    return db
        .customSelect(
          '''
    SELECT g.id AS group_id, g.comic_id, g.name, g.local_number,
      (SELECT COUNT(*) FROM character_appearances n WHERE n.group_id = g.id)
        AS appearance_count,
      $_appearanceColumns
    FROM character_groups g
    JOIN comics c ON c.id = g.comic_id
    LEFT JOIN character_appearances a ON a.id = ($_groupCoverId)
    LEFT JOIN chapters ch ON ch.id = a.chapter_id
    WHERE g.comic_id = ? AND $_visibility
      AND (g.name <> '' OR EXISTS (
        SELECT 1 FROM character_appearances present WHERE present.group_id = g.id
      ))
    ORDER BY appearance_count DESC, g.id
  ''',
          variables: [Variable(comicId)],
          readsFrom: {
            db.characterGroups,
            db.characterAppearances,
            db.comics,
            db.chapters,
          },
        )
        .watch()
        .asyncMap((rows) async {
          final ids = rows
              .map((row) => row.readNullable<int>('appearance_id'))
              .whereType<int>()
              .toSet();
          covers.removeWhere((id, _) => !ids.contains(id));
          final missing = ids.where((id) => !covers.containsKey(id)).toList();
          for (var start = 0; start < missing.length; start += 998) {
            final batch = missing.sublist(
              start,
              math.min(start + 998, missing.length),
            );
            final bytes = await readAppearanceThumbnails(comicId, batch);
            for (final id in batch) {
              covers[id] = bytes[id];
            }
          }
          return [
            for (final row in rows)
              CharacterGroup(
                id: row.read<int>('group_id'),
                comicId: row.read<int>('comic_id'),
                name: row.read<String>('name').isEmpty
                    ? '角色 ${row.read<int>('local_number')}'
                    : row.read<String>('name'),
                appearanceCount: row.read<int>('appearance_count'),
                cover: row.readNullable<int>('appearance_id') == null
                    ? null
                    : _appearance(row, covers[row.read<int>('appearance_id')]),
              ),
          ];
        });
  }

  @override
  Stream<List<CharacterAppearance>> watchAppearances(
    int comicId, {
    int? groupId,
    bool unassignedOnly = false,
    int limit = 200,
    int offset = 0,
    bool includeThumbnails = true,
  }) {
    if (limit < 1 || limit > 1000 || offset < 0) {
      throw ArgumentError('Invalid appearance page');
    }
    if (groupId != null && unassignedOnly) {
      throw ArgumentError(
        'Cannot select a group and unassigned items together',
      );
    }
    return db
        .customSelect(
          '''
      SELECT $_appearanceColumns, ${includeThumbnails ? 'a.thumbnail' : 'NULL'} AS thumbnail
      FROM (
        SELECT a.id FROM character_appearances a
        JOIN comics c ON c.id = a.comic_id
        JOIN chapters ch ON ch.id = a.chapter_id
        WHERE a.comic_id = ? AND $_visibility
        ${groupId != null ? 'AND a.group_id = ?' : ''}
        ${unassignedOnly ? 'AND a.group_id IS NULL' : ''}
        ORDER BY ch.sort_key, ch.id, a.page, a.id
        LIMIT ? OFFSET ?
      ) AS batch
      JOIN character_appearances a ON a.id = batch.id
      JOIN chapters ch ON ch.id = a.chapter_id
      ORDER BY ch.sort_key, ch.id, a.page, a.id
    ''',
          variables: [
            Variable(comicId),
            if (groupId != null) Variable(groupId),
            Variable(limit),
            Variable(offset),
          ],
          readsFrom: {db.characterAppearances, db.comics, db.chapters},
        )
        .watch()
        .map(
          (rows) => [
            for (final row in rows)
              _appearance(row, row.readNullable<Uint8List>('thumbnail')),
          ],
        );
  }

  @override
  Future<Map<int, Uint8List>> readAppearanceThumbnails(
    int comicId,
    List<int> appearanceIds,
  ) async {
    if (appearanceIds.isEmpty) return const {};
    if (appearanceIds.length > 998) {
      throw ArgumentError('Too many appearance IDs');
    }
    final rows = await db
        .customSelect(
          '''
      SELECT a.id, a.thumbnail FROM character_appearances a
      JOIN comics c ON c.id = a.comic_id
      WHERE a.comic_id = ? AND $_visibility AND a.thumbnail IS NOT NULL
        AND a.id IN (${List.filled(appearanceIds.length, '?').join(',')})
      ''',
          variables: [
            Variable(comicId),
            for (final id in appearanceIds) Variable(id),
          ],
        )
        .get();
    return {
      for (final row in rows)
        row.read<int>('id'): row.read<Uint8List>('thumbnail'),
    };
  }

  @override
  Stream<int> watchUnassignedCount(int comicId) => db
      .customSelect(
        '''
    SELECT COUNT(*) AS amount FROM character_appearances a
    JOIN comics c ON c.id = a.comic_id
    WHERE a.comic_id = ? AND a.group_id IS NULL AND $_visibility
  ''',
        variables: [Variable(comicId)],
        readsFrom: {db.characterAppearances, db.comics},
      )
      .watchSingle()
      .map((row) => row.read<int>('amount'));

  @override
  Future<void> prepareAnalysis(
    int comicId,
    String modelVersion,
  ) => db.transaction(() async {
    await _requireComic(comicId);
    await _removeEmptyUnnamedGroups(comicId);
    // Naming an automatic group gives its displayed face an identity. Anchor
    // just that face before page order or an interrupted run can change it.
    await db.customUpdate(
      '''
      UPDATE character_appearances SET manually_assigned = 1
      WHERE id IN (
        SELECT ($_groupCoverId) FROM character_groups g
        JOIN comics c ON c.id = g.comic_id
        WHERE g.comic_id = ? AND g.name <> '' AND $_visibility
      ) AND manually_assigned = 0 AND model_version <> ?
      ''',
      variables: [Variable(comicId), Variable(modelVersion)],
      updates: {db.characterAppearances},
    );
  });

  @override
  Future<List<CharacterReference>> getReferences(
    int comicId,
    String modelVersion, {
    int maxPerGroup = 3,
    String? compatibleFeatureVersion,
    List<CharacterReference> previous = const [],
  }) async {
    if (maxPerGroup < 1 || maxPerGroup > 16) {
      throw ArgumentError.value(maxPerGroup, 'maxPerGroup');
    }
    return db.transaction(() async {
      final compatible = compatibleFeatureVersion == null
          ? [modelVersion]
          : compatibleDetectionVersions(compatibleFeatureVersion);
      // Drive the lookup from the book's groups. Each ordered index seek ends
      // as soon as the group's quota is filled, even for frequent characters.
      final rows = await db
          .customSelect(
            '''
        SELECT a.id, g.id AS group_id, a.manually_assigned
        FROM character_groups g
        JOIN comics c ON c.id = g.comic_id
        CROSS JOIN character_appearances a ON a.id IN (
          SELECT s.id FROM character_appearances s
          WHERE s.group_id = g.id AND s.comic_id = g.comic_id
            AND (s.manually_assigned = 1 OR s.confidence >= ?)
            AND (s.model_version = ? OR (s.model_version IN (${List.filled(compatible.length, '?').join(',')})
              AND (s.manually_assigned = 1 OR g.name <> '')))
          ORDER BY s.manually_assigned DESC, s.confidence DESC, s.id LIMIT ?
        )
        WHERE g.comic_id = ? AND $_visibility
        ORDER BY g.id, a.manually_assigned DESC, a.confidence DESC, a.id
        ''',
            variables: [
              Variable(characterReferenceConfidence),
              Variable(modelVersion),
              for (final version in compatible) Variable(version),
              Variable(maxPerGroup),
              Variable(comicId),
            ],
          )
          .get();
      final embeddings = {
        for (final reference in previous)
          reference.appearanceId: reference.embedding,
      };
      final missingIds = rows
          .map((row) => row.read<int>('id'))
          .where((id) => !embeddings.containsKey(id))
          .toList();
      const batchSize = 256;
      final appearances = db.characterAppearances;
      for (var offset = 0; offset < missingIds.length; offset += batchSize) {
        final batch = missingIds.sublist(
          offset,
          math.min(offset + batchSize, missingIds.length),
        );
        final missing =
            await (db.selectOnly(appearances)
                  ..addColumns([appearances.id, appearances.embedding])
                  ..where(appearances.id.isIn(batch)))
                .get();
        for (final row in missing) {
          embeddings[row.read(appearances.id)!] = _decodeEmbedding(
            row.read(appearances.embedding)!,
          );
        }
      }
      return [
        for (final row in rows)
          CharacterReference(
            appearanceId: row.read<int>('id'),
            groupId: row.read<int>('group_id'),
            embedding: embeddings[row.read<int>('id')]!,
            manuallyAssigned: row.read<bool>('manually_assigned'),
          ),
      ];
    });
  }

  @override
  Future<String?> analyzedVersion({
    required int comicId,
    required int chapterId,
    required int page,
    required String sourceKey,
    required String sourceRevision,
  }) async {
    final row = await db
        .customSelect(
          '''
      SELECT p.model_version FROM character_analyzed_pages p
      JOIN comics c ON c.id = p.comic_id
      WHERE p.comic_id = ? AND p.chapter_id = ? AND p.page = ?
        AND p.source_key = ? AND p.source_revision = ?
        AND $_visibility
    ''',
          variables: [
            Variable(comicId),
            Variable(chapterId),
            Variable(page),
            Variable(sourceKey),
            Variable(sourceRevision),
          ],
        )
        .getSingleOrNull();
    return row?.read<String>('model_version');
  }

  @override
  Future<List<DetectedCharacter>?> readDetections({
    required int comicId,
    required int chapterId,
    required int page,
    required String sourceKey,
    required String sourceRevision,
    required String modelVersion,
  }) => db.transaction(() async {
    final version = await analyzedVersion(
      comicId: comicId,
      chapterId: chapterId,
      page: page,
      sourceKey: sourceKey,
      sourceRevision: sourceRevision,
    );
    if (version != modelVersion) return null;
    final rows =
        await (db.select(db.characterAppearances)
              ..where(
                (a) =>
                    a.comicId.equals(comicId) &
                    a.chapterId.equals(chapterId) &
                    a.sourceKey.equals(sourceKey) &
                    a.sourceRevision.equals(sourceRevision) &
                    a.modelVersion.equals(modelVersion),
              )
              ..orderBy([(a) => OrderingTerm.asc(a.id)]))
            .get();
    return [
      for (final row in rows)
        DetectedCharacter(
          box: _rowBox(row),
          confidence: row.confidence,
          embedding: _decodeEmbedding(row.embedding),
          thumbnail: row.thumbnail,
        ),
    ];
  });

  @override
  Future<List<CharacterReference>> savePage({
    required int comicId,
    required int chapterId,
    required int page,
    required String sourceKey,
    required String sourceRevision,
    required String modelVersion,
    required List<CharacterDetectionAssignment> detections,
  }) async {
    _validatePage(page, sourceKey, sourceRevision, modelVersion, detections);
    return db.transaction(() async {
      await _requireChapter(comicId, chapterId);
      final previous =
          await (db.select(db.characterAnalyzedPages)..where(
                (p) =>
                    p.chapterId.equals(chapterId) &
                    p.sourceKey.equals(sourceKey),
              ))
              .getSingleOrNull();
      final sameContent = previous?.sourceRevision == sourceRevision;
      if (sameContent && previous!.modelVersion == modelVersion) {
        await _updatePageNumber(chapterId, sourceKey, page);
        return _pageReferences(chapterId, sourceKey);
      }

      for (final groupId
          in detections.map((d) => d.groupId).whereType<int>().toSet()) {
        await _requireGroup(comicId, groupId);
      }
      // Model upgrades retain human decisions when the physical content and
      // location still agree. A changed image never inherits stale identities.
      final corrections = sameContent
          ? await (db.select(db.characterAppearances)..where(
                  (a) =>
                      a.chapterId.equals(chapterId) &
                      a.sourceKey.equals(sourceKey) &
                      a.manuallyAssigned.equals(true),
                ))
                .get()
          : <CharacterAppearanceRow>[];
      final removed =
          await (db.delete(db.characterAppearances)..where(
                (a) =>
                    a.chapterId.equals(chapterId) &
                    a.sourceKey.equals(sourceKey),
              ))
              .go();

      final newGroups = <String, int>{};
      final consumedCorrections = <int>{};
      final saved = <CharacterReference>[];
      for (final detection in detections) {
        int? groupId = detection.groupId;
        var manual = false;
        CharacterAppearanceRow? correction;
        var overlap = 0.6;
        for (final candidate in corrections) {
          if (consumedCorrections.contains(candidate.id)) continue;
          final candidateOverlap = detection.box.intersectionOverUnion(
            _rowBox(candidate),
          );
          if (candidateOverlap > overlap) {
            overlap = candidateOverlap;
            correction = candidate;
          }
        }
        if (correction != null) {
          groupId = correction.groupId;
          manual = true;
          consumedCorrections.add(correction.id);
        } else if (detection.newGroupKey case final key?) {
          groupId = newGroups[key] ??= await _insertGroup(comicId);
        }
        final id = await db
            .into(db.characterAppearances)
            .insert(
              CharacterAppearancesCompanion.insert(
                comicId: comicId,
                chapterId: chapterId,
                groupId: Value(groupId),
                page: page,
                sourceKey: sourceKey,
                sourceRevision: sourceRevision,
                modelVersion: modelVersion,
                left: detection.box.left,
                top: detection.box.top,
                width: detection.box.width,
                height: detection.box.height,
                confidence: detection.confidence,
                embedding: _encodeEmbedding(detection.embedding),
                thumbnail: Value(detection.thumbnail),
                manuallyAssigned: Value(manual),
              ),
            );
        if (groupId != null) {
          saved.add(
            CharacterReference(
              appearanceId: id,
              groupId: groupId,
              embedding: Float32List.fromList(detection.embedding),
              manuallyAssigned: manual,
            ),
          );
        }
      }
      await db
          .into(db.characterAnalyzedPages)
          .insertOnConflictUpdate(
            CharacterAnalyzedPagesCompanion.insert(
              comicId: comicId,
              chapterId: chapterId,
              sourceKey: sourceKey,
              page: page,
              sourceRevision: sourceRevision,
              modelVersion: modelVersion,
              analyzedAt: Value(DateTime.now()),
            ),
          );
      if (removed > 0) await _removeEmptyUnnamedGroups(comicId);
      return saved;
    });
  }

  @override
  Future<void> reconcileChapter({
    required int comicId,
    required int chapterId,
    required Map<String, int> pagesBySourceKey,
  }) => db.transaction(() async {
    await _requireChapter(comicId, chapterId);
    if (pagesBySourceKey.values.any((page) => page < 0) ||
        pagesBySourceKey.values.toSet().length != pagesBySourceKey.length) {
      throw ArgumentError('Invalid physical page mapping');
    }
    final pages = await (db.select(
      db.characterAnalyzedPages,
    )..where((p) => p.chapterId.equals(chapterId))).get();
    var removedAppearances = 0;
    for (final old in pages) {
      final page = pagesBySourceKey[old.sourceKey];
      if (page == null) {
        removedAppearances +=
            await (db.delete(db.characterAppearances)..where(
                  (a) =>
                      a.chapterId.equals(chapterId) &
                      a.sourceKey.equals(old.sourceKey),
                ))
                .go();
        await (db.delete(db.characterAnalyzedPages)..where(
              (p) =>
                  p.chapterId.equals(chapterId) &
                  p.sourceKey.equals(old.sourceKey),
            ))
            .go();
      } else if (page != old.page) {
        await _updatePageNumber(chapterId, old.sourceKey, page);
      }
    }
    if (removedAppearances > 0) await _removeEmptyUnnamedGroups(comicId);
  });

  @override
  Future<int> createGroup(int comicId, {String? name}) =>
      db.transaction(() async {
        await _requireComic(comicId);
        return _insertGroup(
          comicId,
          name: name == null ? '' : _validateName(name),
        );
      });

  @override
  Future<void> renameGroup(int comicId, int groupId, String name) =>
      db.transaction(() async {
        final validName = _validateName(name);
        await _requireGroup(comicId, groupId);
        await (db.update(db.characterGroups)
              ..where((g) => g.id.equals(groupId)))
            .write(CharacterGroupsCompanion(name: Value(validName)));
      });

  @override
  Future<void> mergeGroups(int comicId, int sourceGroupId, int targetGroupId) =>
      db.transaction(() async {
        await _requireGroup(comicId, sourceGroupId);
        await _requireGroup(comicId, targetGroupId);
        if (sourceGroupId == targetGroupId) return;
        await (db.update(
          db.characterAppearances,
        )..where((a) => a.groupId.isIn([sourceGroupId, targetGroupId]))).write(
          CharacterAppearancesCompanion(
            groupId: Value(targetGroupId),
            manuallyAssigned: const Value(true),
          ),
        );
        await (db.delete(
          db.characterGroups,
        )..where((g) => g.id.equals(sourceGroupId))).go();
      });

  @override
  Future<void> moveAppearance(int comicId, int appearanceId, int? groupId) =>
      moveAppearances(comicId, [appearanceId], groupId);

  @override
  Future<void> moveAppearances(
    int comicId,
    Iterable<int> appearanceIds,
    int? groupId,
  ) async {
    final ids = appearanceIds.toSet().toList();
    if (ids.isEmpty) return;
    await db.transaction(() async {
      if (groupId == null) {
        await _requireComic(comicId);
      } else {
        await _requireGroup(comicId, groupId);
      }
      await _assignAppearances(comicId, ids, groupId);
    });
  }

  @override
  Future<void> createGroupWithAppearances(
    int comicId,
    String name,
    Iterable<int> appearanceIds,
  ) async {
    final ids = appearanceIds.toSet().toList();
    if (ids.isEmpty) return;
    await db.transaction(() async {
      await _requireComic(comicId);
      final groupId = await _insertGroup(comicId, name: _validateName(name));
      await _assignAppearances(comicId, ids, groupId);
    });
  }

  Future<void> _assignAppearances(
    int comicId,
    List<int> ids,
    int? groupId,
  ) async {
    final assignment = CharacterAppearancesCompanion(
      groupId: Value(groupId),
      manuallyAssigned: const Value(true),
    );
    // Stay below SQLite's variable limit, including the assignment and comic.
    const chunkSize = 900;
    for (var offset = 0; offset < ids.length; offset += chunkSize) {
      final chunk = ids.sublist(
        offset,
        math.min(offset + chunkSize, ids.length),
      );
      final updated =
          await (db.update(db.characterAppearances)
                ..where((a) => a.comicId.equals(comicId) & a.id.isIn(chunk)))
              .write(assignment);
      if (updated != chunk.length) throw StateError('角色画面已不存在');
    }
    await _removeEmptyUnnamedGroups(comicId);
  }

  @override
  Future<void> clearComic(int comicId) => db.transaction(() async {
    await _requireComic(comicId);
    await (db.delete(
      db.characterAppearances,
    )..where((a) => a.comicId.equals(comicId))).go();
    await (db.delete(
      db.characterAnalyzedPages,
    )..where((p) => p.comicId.equals(comicId))).go();
    await (db.delete(
      db.characterGroups,
    )..where((g) => g.comicId.equals(comicId))).go();
  });

  Future<void> _requireComic(int comicId) async {
    final comic = await db.comicDao.getById(comicId);
    if (comic == null || (comic.isPrivate && !allowPrivate)) {
      throw StateError('漫画不存在或隐私内容尚未解锁');
    }
  }

  Future<void> _requireChapter(int comicId, int chapterId) async {
    await _requireComic(comicId);
    final chapter =
        await (db.select(
              db.chapters,
            )..where((c) => c.id.equals(chapterId) & c.comicId.equals(comicId)))
            .getSingleOrNull();
    if (chapter == null) throw StateError('章节不属于当前漫画或已被移除');
  }

  Future<void> _requireGroup(int comicId, int groupId) async {
    await _requireComic(comicId);
    final group =
        await (db.select(db.characterGroups)
              ..where((g) => g.id.equals(groupId) & g.comicId.equals(comicId)))
            .getSingleOrNull();
    if (group == null) throw StateError('角色不属于当前漫画或已被移除');
  }

  Future<int> _insertGroup(int comicId, {String name = ''}) => db.customInsert(
    '''
    INSERT INTO character_groups (comic_id, name, local_number)
    SELECT ?, ?, COALESCE(MAX(local_number), 0) + 1
    FROM character_groups WHERE comic_id = ?
    ''',
    variables: [Variable(comicId), Variable(name), Variable(comicId)],
    updates: {db.characterGroups},
  );

  Future<void> _removeEmptyUnnamedGroups(int comicId) => db.customUpdate(
    '''
    DELETE FROM character_groups WHERE comic_id = ? AND name = ''
      AND NOT EXISTS (SELECT 1 FROM character_appearances a
        WHERE a.group_id = character_groups.id)
  ''',
    variables: [Variable(comicId)],
    updates: {db.characterGroups},
  );

  Future<void> _updatePageNumber(
    int chapterId,
    String sourceKey,
    int page,
  ) async {
    await (db.update(db.characterAppearances)..where(
          (a) => a.chapterId.equals(chapterId) & a.sourceKey.equals(sourceKey),
        ))
        .write(CharacterAppearancesCompanion(page: Value(page)));
    await (db.update(db.characterAnalyzedPages)..where(
          (p) => p.chapterId.equals(chapterId) & p.sourceKey.equals(sourceKey),
        ))
        .write(CharacterAnalyzedPagesCompanion(page: Value(page)));
  }

  Future<List<CharacterReference>> _pageReferences(
    int chapterId,
    String sourceKey,
  ) async {
    final rows =
        await (db.select(db.characterAppearances)..where(
              (a) =>
                  a.chapterId.equals(chapterId) &
                  a.sourceKey.equals(sourceKey) &
                  a.groupId.isNotNull(),
            ))
            .get();
    return [
      for (final row in rows)
        CharacterReference(
          appearanceId: row.id,
          groupId: row.groupId!,
          embedding: _decodeEmbedding(row.embedding),
          manuallyAssigned: row.manuallyAssigned,
        ),
    ];
  }

  static CharacterAppearance _appearance(QueryRow row, Uint8List? thumbnail) =>
      CharacterAppearance(
        id: row.read<int>('appearance_id'),
        comicId: row.read<int>('appearance_comic_id'),
        chapterId: row.read<int>('chapter_id'),
        chapterTitle: row.read<String>('chapter_title'),
        chapterPath: row.read<String>('chapter_path'),
        page: row.read<int>('page'),
        sourceKey: row.read<String>('source_key'),
        sourceRevision: row.read<String>('source_revision'),
        modelVersion: row.read<String>('model_version'),
        box: CharacterBox(
          left: row.read<double>('box_left'),
          top: row.read<double>('box_top'),
          width: row.read<double>('width'),
          height: row.read<double>('height'),
        ),
        confidence: row.read<double>('confidence'),
        manuallyAssigned: row.read<bool>('manually_assigned'),
        groupId: row.readNullable<int>('appearance_group_id'),
        thumbnail: thumbnail,
      );

  static CharacterBox _rowBox(CharacterAppearanceRow row) => CharacterBox(
    left: row.left,
    top: row.top,
    width: row.width,
    height: row.height,
  );

  static Uint8List _encodeEmbedding(Float32List embedding) {
    final bytes = ByteData(embedding.length * 4);
    for (var i = 0; i < embedding.length; i++) {
      bytes.setFloat32(i * 4, embedding[i], Endian.little);
    }
    return bytes.buffer.asUint8List();
  }

  static Float32List _decodeEmbedding(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length % 4 != 0) throw StateError('角色特征数据损坏');
    final data = ByteData.sublistView(bytes);
    final embedding = Float32List(bytes.length ~/ 4);
    for (var index = 0; index < embedding.length; index++) {
      embedding[index] = data.getFloat32(index * 4, Endian.little);
    }
    return embedding;
  }

  static String _validateName(String name) {
    final result = name.trim();
    if (result.isEmpty || result.runes.length > 64) {
      throw ArgumentError('角色名称需要 1–64 个字符');
    }
    return result;
  }

  static void _validatePage(
    int page,
    String sourceKey,
    String sourceRevision,
    String modelVersion,
    List<CharacterDetectionAssignment> detections,
  ) {
    if (page < 0 ||
        sourceKey.isEmpty ||
        sourceKey.length > 8192 ||
        sourceRevision.isEmpty ||
        sourceRevision.length > 256 ||
        modelVersion.isEmpty ||
        modelVersion.length > 256 ||
        detections.length > 256) {
      throw ArgumentError('Invalid character analysis page');
    }
    for (final detection in detections) {
      if (!detection.box.isValid ||
          !detection.confidence.isFinite ||
          detection.confidence < 0 ||
          detection.confidence > 1 ||
          detection.embedding.isEmpty ||
          detection.embedding.length > 4096 ||
          detection.embedding.any((value) => !value.isFinite) ||
          (detection.thumbnail?.length ?? 0) > 320 * 1024 ||
          (detection.groupId != null && detection.newGroupKey != null) ||
          detection.newGroupKey == '') {
        throw ArgumentError('Invalid detected character');
      }
    }
  }
}
