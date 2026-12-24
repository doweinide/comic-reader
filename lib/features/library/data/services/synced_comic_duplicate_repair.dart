import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/entities/bookmark_codec.dart';
import '../local/keys/library_storage_keys.dart';
import 'alternate_comic_sources.dart';

/// Older scans of the incoming root could catalogue files already owned by a
/// registered comic. Only fold a scan row if every chapter has one exact
/// physical owner. An unrelated user directory named sync_incoming is ignored.
Future<int> repairSyncedComicDuplicates(
  AppDatabase db,
  String incomingRoot, {
  required String Function(String sourcePath) comicKey,
  required String Function(int chapterId) chapterOriginKey,
  String Function(int comicId)? pendingPrivacyKey,
  Future<void> Function(
    ComicRow from,
    ComicRow to,
    Map<String, String> chapterKeys,
  )?
  onMerged,
}) => db.transaction(() async {
  final candidates = await db
      .customSelect(
        '''
SELECT DISTINCT shadow.id AS duplicate, owner.id AS keeper
FROM library_roots root
JOIN comics shadow ON shadow.library_root_id = root.id
JOIN chapters sc ON sc.comic_id = shadow.id
JOIN chapters oc ON oc.path = sc.path AND oc.comic_id != sc.comic_id
JOIN comics owner ON owner.id = oc.comic_id
WHERE root.path = ? AND (owner.library_root_id IS NOT root.id OR
  (owner.source_path = shadow.source_path AND owner.id < shadow.id))
''',
        variables: [Variable.withString(incomingRoot)],
      )
      .get();
  final owners = <int, Set<int>>{};
  for (final row in candidates) {
    owners
        .putIfAbsent(row.read<int>('duplicate'), () => {})
        .add(row.read<int>('keeper'));
  }
  if (owners.isEmpty) return 0;
  final idsByKey = <String, Set<int>>{};
  for (final row in await db.comicDao.getAll()) {
    idsByKey.putIfAbsent(comicKey(row.sourcePath), () => {}).add(row.id);
  }
  var repaired = 0;
  final root = incomingRoot.replaceAll('\\', '/');
  for (final entry in owners.entries) {
    if (entry.value.length != 1) continue;
    final keepId = entry.value.single;
    final duplicate = await db.comicDao.getById(entry.key);
    final owner = await db.comicDao.getById(keepId);
    if (duplicate == null || owner == null) continue;
    final allowed = {duplicate.id, owner.id};
    final aliases = {
      comicKey(duplicate.sourcePath),
      comicKey(owner.sourcePath),
    };
    if (aliases.any((key) => !allowed.containsAll(idsByKey[key]!))) continue;
    final path = duplicate.sourcePath.replaceAll('\\', '/');
    if (!path.startsWith('$root/') ||
        path.substring(root.length + 1).contains('/')) {
      continue;
    }
    final keep = await db.chapterDao.getByComic(keepId);
    final byPath = <String, ChapterRow?>{};
    final sortKeys = <String>{};
    final ambiguousKeys = <String>{};
    for (final chapter in keep) {
      byPath.update(chapter.path, (_) => null, ifAbsent: () => chapter);
      if (!sortKeys.add(chapter.sortKey)) ambiguousKeys.add(chapter.sortKey);
    }
    final copies = await db.chapterDao.getByComic(duplicate.id);
    final mapping = <int, int>{};
    final chapterKeys = <String, String>{};
    for (final copy in copies) {
      if (!copy.path.replaceAll('\\', '/').startsWith('$path/')) break;
      final destination = byPath[copy.path];
      if (destination == null ||
          chapterKeys.containsKey(copy.sortKey) ||
          ambiguousKeys.contains(destination.sortKey)) {
        break;
      }
      mapping[copy.id] = destination.id;
      chapterKeys[copy.sortKey] = destination.sortKey;
    }
    if (copies.isNotEmpty &&
        copies.length == mapping.length &&
        await mergeVerifiedComicDuplicate(
          db,
          keepId: keepId,
          duplicateId: duplicate.id,
          chapterIds: mapping,
          chapterOriginKey: chapterOriginKey,
          pendingPrivacyKey: pendingPrivacyKey,
          afterMerge: () async => onMerged?.call(duplicate, owner, chapterKeys),
        )) {
      repaired++;
    }
  }
  return repaired;
});

/// Moves local user data once the caller has verified the two editions and
/// mapped every duplicate chapter to its original. No source files are moved
/// or unlinked. Independently curated character albums leave both rows intact. Page indexes are derived from the surviving file.
Future<bool> mergeVerifiedComicDuplicate(
  AppDatabase db, {
  required int keepId,
  required int duplicateId,
  required Map<int, int> chapterIds,
  required String Function(int chapterId) chapterOriginKey,
  String Function(int comicId)? pendingPrivacyKey,
  Future<void> Function()? afterMerge,
}) => db.transaction(() async {
  final keep = await db.comicDao.getById(keepId);
  final copy = await db.comicDao.getById(duplicateId);
  if (keep == null ||
      copy == null ||
      keepId == duplicateId ||
      keep.isPrivate ||
      copy.isPrivate ||
      (copy.author != null &&
          keep.author != null &&
          keep.author != copy.author)) {
    return false;
  }
  final duplicateChapters = await db.chapterDao.getByComic(duplicateId);
  final keepChapters = await db.chapterDao.getByComic(keepId);
  final destinationIds = chapterIds.values.toSet();
  if (chapterIds.isEmpty ||
      duplicateChapters.length != chapterIds.length ||
      duplicateChapters.any((row) => !chapterIds.containsKey(row.id)) ||
      destinationIds.length != chapterIds.length ||
      !keepChapters
          .map((chapter) => chapter.id)
          .toSet()
          .containsAll(destinationIds)) {
    return false;
  }
  // An external source stored on the copy is needed to restore it after the
  // user clears downloaded files. Keep its owning index in place.
  final protectedKeys = [
    ...chapterIds.keys.map(chapterOriginKey),
    if (pendingPrivacyKey != null) ...[
      pendingPrivacyKey(duplicateId),
      pendingPrivacyKey(keepId),
    ],
  ];
  final protected =
      await (db.selectOnly(db.appSettings)
            ..addColumns([db.appSettings.key])
            ..where(db.appSettings.key.isIn(protectedKeys))
            ..limit(1))
          .get();
  if (protected.isNotEmpty) return false;
  // Preserve an existing album with its group IDs and manual assignments.
  // Two independent albums can disagree on both grouping and detections.
  final moveAlbum = await _hasAlbum(db, duplicateId);
  if (moveAlbum && await _hasAlbum(db, keepId)) return false;

  // Keep local snapshots and any legacy fields verbatim. These keys carry the
  // comic/chapter IDs outside the JSON. Plan every move before the first write.
  final settingKeys = <String, String>{
    'reader_config_comic_$duplicateId': 'reader_config_comic_$keepId',
    for (final chapter in chapterIds.entries)
      'reader_pairing_v1_${duplicateId}_${chapter.key}':
          'reader_pairing_v1_${keepId}_${chapter.value}',
  };
  final prefix = '${LibraryStorageKeys.bookmarkPrefix}${duplicateId}_';
  final annotations =
      await (db.selectOnly(db.appSettings)
            ..addColumns([db.appSettings.key])
            ..where(
              db.appSettings.key.isBiggerOrEqualValue(prefix) &
                  db.appSettings.key.isSmallerThanValue(
                    '${LibraryStorageKeys.bookmarkPrefix}$duplicateId`',
                  ),
            ))
          .map((row) => row.read(db.appSettings.key)!)
          .get();
  for (final oldKey in annotations) {
    final slot = LibraryStorageKeys.parseBookmark(oldKey);
    final target = chapterIds[slot?.chapterId];
    if (slot == null || target == null) return false;
    settingKeys[oldKey] = LibraryStorageKeys.bookmark(
      keepId,
      target,
      slot.page,
      entryId: slot.entryId,
    );
  }
  final collisions = <String, (Map<String, dynamic>, Map<String, dynamic>)>{};
  final overrides = <String, String>{};
  for (final pair in settingKeys.entries) {
    final old = await db.appSettingDao.get(pair.key);
    if (old == null) continue;
    final existing = await db.appSettingDao.get(pair.value);
    if (existing == null || existing == old) continue;
    final slot = LibraryStorageKeys.parseBookmark(pair.value);
    if (slot == null) return false;
    final source = jsonDecode(old) as Map<String, dynamic>;
    final target = jsonDecode(existing) as Map<String, dynamic>;
    if (slot.entryId == null) {
      collisions[pair.value] = (target, source);
      overrides[pair.key] = existing;
    } else {
      // The same explicit entry ID denotes two revisions of one bookmark.
      DateTime changed(Map<String, dynamic> value) =>
          DateTime.tryParse('${value['updatedAt'] ?? value['createdAt']}') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final useSource = changed(source).isAfter(changed(target));
      final newer = useSource ? source : target,
          older = useSource ? target : source;
      overrides[pair.key] = jsonEncode({
        ...newer,
        if (newer['snapshotBase64'] == null && older['snapshotBase64'] != null)
          'snapshotBase64': older['snapshotBase64'],
      });
    }
  }

  final favoritePages = await db.comicFavoritePageDao.getByComic(duplicateId);
  if (favoritePages.any(
    (row) => row.chapterId != null && !chapterIds.containsKey(row.chapterId),
  )) {
    return false;
  }
  final progress = await db.readingProgressDao.getByComic(duplicateId);
  final mappedChapter = chapterIds[progress?.chapterId];
  if (progress?.chapterId != null && mappedChapter == null) return false;

  for (final pair in settingKeys.entries) {
    final old = await db.appSettingDao.get(pair.key);
    if (old == null) continue;
    await db.appSettingDao.set(pair.value, overrides[pair.key] ?? old);
    await db.appSettingDao.remove(pair.key);
  }
  for (final page in favoritePages) {
    await db
        .into(db.comicFavoritePages)
        .insert(
          ComicFavoritePagesCompanion.insert(
            comicId: keepId,
            chapterId: Value(chapterIds[page.chapterId]),
            page: page.page,
            createdAt: Value(page.createdAt),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }
  final previous = await db.readingProgressDao.getByComic(keepId);
  if (progress != null &&
      (previous == null || progress.updatedAt.isAfter(previous.updatedAt))) {
    await db.readingProgressDao.removeByComic(keepId);
    await (db.update(
      db.readingProgresses,
    )..where((r) => r.id.equals(progress.id))).write(
      ReadingProgressesCompanion(
        comicId: Value(keepId),
        chapterId: Value(mappedChapter),
      ),
    );
  }
  final memberships = await (db.select(
    db.collectionComics,
  )..where((m) => m.comicId.equals(duplicateId))).get();
  for (final membership in memberships) {
    await db.collectionDao.addComic(membership.collectionId, keepId);
  }
  final tags = await db.tagDao.getByComic(duplicateId);
  for (final tag in tags) {
    await db
        .into(db.comicTags)
        .insert(
          ComicTagsCompanion.insert(comicId: keepId, tagId: tag.id),
          mode: InsertMode.insertOrIgnore,
        );
  }
  if (moveAlbum) {
    await (db.update(db.characterGroups)
          ..where((c) => c.comicId.equals(duplicateId)))
        .write(CharacterGroupsCompanion(comicId: Value(keepId)));
    for (final chapter in chapterIds.entries) {
      await (db.update(db.characterAppearances)..where(
            (a) =>
                a.comicId.equals(duplicateId) & a.chapterId.equals(chapter.key),
          ))
          .write(
            CharacterAppearancesCompanion(
              comicId: Value(keepId),
              chapterId: Value(chapter.value),
            ),
          );
      await (db.update(db.characterAnalyzedPages)..where(
            (p) =>
                p.comicId.equals(duplicateId) & p.chapterId.equals(chapter.key),
          ))
          .write(
            CharacterAnalyzedPagesCompanion(
              comicId: Value(keepId),
              chapterId: Value(chapter.value),
            ),
          );
    }
  }
  final lastRead = copy.lastReadAt;
  await (db.update(db.comics)..where((r) => r.id.equals(keepId))).write(
    ComicsCompanion(
      favorite: Value(keep.favorite || copy.favorite),
      author: Value(keep.author ?? copy.author),
      lastReadAt: Value(
        lastRead != null &&
                (keep.lastReadAt == null || lastRead.isAfter(keep.lastReadAt!))
            ? lastRead
            : keep.lastReadAt,
      ),
    ),
  );
  await transferAlternateComicSources(
    db,
    from: duplicateId,
    to: keepId,
    activePath: keep.sourcePath,
    chapterIds: chapterIds,
  );
  for (final chapter in chapterIds.keys) {
    await db.appSettingDao.remove(
      LibraryStorageKeys.chapterContentIdentity(chapter),
    );
    await db.appSettingDao.remove(
      '${LibraryStorageKeys.missingChapterSourcePrefix}$chapter',
    );
  }
  await db.appSettingDao.remove(
    '${LibraryStorageKeys.missingComicSourcePrefix}$duplicateId',
  );
  await db.appSettingDao.remove(
    LibraryStorageKeys.coverContentIdentity(duplicateId),
  );
  await db.comicDao.remove(duplicateId);
  await afterMerge?.call();
  // Old single-mark-per-page databases have no independent entry IDs. Keep
  // the winning event in its old slot. Give any distinct local selection its
  // own portable ID so replay cannot overwrite a panel from the other copy.
  for (final conflict in collisions.entries) {
    final key = conflict.key;
    final slot = LibraryStorageKeys.parseBookmark(key)!;
    final live = await db.appSettingDao.get(key);
    final current = live == null
        ? null
        : _selection(jsonDecode(live) as Map<String, dynamic>);
    final (target, source) = conflict.value;
    for (final record in [if (live != null) target, source]) {
      final content = _selection(record);
      if (content == current) continue;
      final entryId = sha256
          .convert(utf8.encode(content))
          .toString()
          .substring(0, 32);
      final independent = LibraryStorageKeys.bookmark(
        keepId,
        slot.chapterId,
        slot.page,
        entryId: entryId,
      );
      if (await db.appSettingDao.get(independent) == null) {
        await db.appSettingDao.set(
          independent,
          jsonEncode({...record, 'entryId': entryId}),
        );
      }
    }
  }
  return true;
});

String _selection(Map<String, dynamic> raw) {
  // Canonicalize legacy defaults and remote metadata. A device-local snapshot,
  // internal numeric ID, or an edit time alone does not create another panel.
  final bookmark = BookmarkCodec.fromJson(
    {...raw, 'snapshotBase64': null},
    comicId: 0,
    chapterId: 0,
    page: 0,
  );
  return jsonEncode(
    BookmarkCodec.toJson(bookmark)
      ..remove('id')
      ..remove('createdAt')
      ..remove('updatedAt')
      ..remove('snapshotBase64'),
  );
}

Future<bool> _hasAlbum(AppDatabase db, int comicId) async =>
    await db
        .customSelect(
          '''SELECT 1 WHERE EXISTS (SELECT 1 FROM character_groups WHERE comic_id = ?1)
         OR EXISTS (SELECT 1 FROM character_appearances WHERE comic_id = ?1)
         OR EXISTS (SELECT 1 FROM character_analyzed_pages WHERE comic_id = ?1)''',
          variables: [Variable.withInt(comicId)],
        )
        .getSingleOrNull() !=
    null;
