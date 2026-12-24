import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/characters/data/character_repository_impl.dart';
import 'package:flutter_starter/features/settings/data/managed_library_character_copy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'moves analyzed pages and manual labels to matching copied pages only',
    () async {
      final temp = await Directory.systemTemp.createTemp('character_copy_test');
      addTearDown(() => temp.delete(recursive: true));
      final source = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(source.close);
      final destination = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(destination.close);

      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
      );
      final folder = await Directory('${temp.path}/book').create();
      for (final name in ['1.png', '2.png', '3.png']) {
        await File('${folder.path}/$name').writeAsBytes(png);
      }
      final zipContent = Archive()
        ..addFile(ArchiveFile('vol/1.png', png.length, png));
      final archive = await File(
        '${temp.path}/vol.cbz',
      ).writeAsBytes(ZipEncoder().encode(zipContent));

      final timestamp = DateTime.utc(2026, 10, 17);
      final imageRevision = sha256.convert(png).toString();
      const version = 'features/grouping';
      const staleRevision = 'different image';
      await _seedComic(
        source,
        id: 1,
        chapters: {30: '/old/folder', 31: '/old/vol.cbz'},
      );
      await _seedComic(
        source,
        id: 2,
        chapters: {46: '/old/private'},
        isPrivate: true,
      );
      await _seedComic(
        source,
        id: 3,
        chapters: {47: '/old/retained-private'},
        isPrivate: true,
      );
      await _seedComic(
        destination,
        id: 1,
        chapters: {30: folder.path, 31: archive.path},
      );
      await _seedComic(destination, id: 2, chapters: {46: folder.path});
      await _seedComic(
        destination,
        id: 3,
        chapters: {47: folder.path},
        isPrivate: true,
      );

      Future<void> addGroup(int id, int comicId, String name) => source
          .into(source.characterGroups)
          .insert(
            CharacterGroupsCompanion.insert(
              id: Value(id),
              comicId: comicId,
              localNumber: Value(id + 10),
              name: Value(name),
              createdAt: Value(timestamp),
            ),
          );
      await addGroup(9, 1, '已命名');
      await addGroup(10, 1, '保留手动名称');
      await addGroup(11, 2, '隐私角色');
      await addGroup(12, 3, '已迁移的隐私角色');

      Future<void> checkpoint(
        int chapterId,
        String key,
        String revision, {
        int comicId = 1,
      }) => source
          .into(source.characterAnalyzedPages)
          .insert(
            CharacterAnalyzedPagesCompanion.insert(
              comicId: comicId,
              chapterId: chapterId,
              sourceKey: key,
              page: 9,
              sourceRevision: revision,
              modelVersion: version,
              analyzedAt: Value(timestamp),
            ),
          );
      await checkpoint(30, '1.png', staleRevision);
      await checkpoint(30, '2.png', imageRevision);
      await checkpoint(30, '3.png', imageRevision);
      await checkpoint(31, 'vol/1.png', imageRevision);
      await checkpoint(46, '1.png', imageRevision, comicId: 2);
      await checkpoint(47, '1.png', imageRevision, comicId: 3);

      final embedding = Uint8List.fromList([0, 0, 128, 63]);
      Future<void> detection(int id, String key, int group, String revision) =>
          source
              .into(source.characterAppearances)
              .insert(
                CharacterAppearancesCompanion.insert(
                  id: Value(id),
                  comicId: 1,
                  chapterId: 30,
                  groupId: Value(group),
                  page: 9,
                  sourceKey: key,
                  sourceRevision: revision,
                  modelVersion: version,
                  left: 0.1,
                  top: 0.2,
                  width: 0.3,
                  height: 0.4,
                  confidence: 0.99,
                  embedding: embedding,
                  thumbnail: Value(png),
                  manuallyAssigned: const Value(true),
                ),
              );
      await detection(501, '2.png', 9, imageRevision);
      await detection(502, '1.png', 10, staleRevision);

      await copyManagedLibraryCharacters(
        source: source,
        destination: destination,
        chapters: {
          30: (digest: 'verified-folder', pageCount: 3),
          31: (digest: 'verified-archive', pageCount: 1),
          46: (digest: 'private-guard', pageCount: 3),
          47: (digest: 'private-retained', pageCount: 3),
        },
      );

      final groups = await destination
          .select(destination.characterGroups)
          .get();
      expect(groups.map((group) => group.name).toSet(), {
        '已命名',
        '保留手动名称',
        '已迁移的隐私角色',
      });
      expect(groups.firstWhere((group) => group.id == 9).localNumber, 19);
      expect(
        groups.firstWhere((group) => group.id == 9).createdAt.toUtc(),
        timestamp,
      );
      final rows = await destination
          .select(destination.characterAppearances)
          .get();
      final face = rows.single;
      expect(face.id, 501);
      expect(face.page, 1);
      expect(face.groupId, 9);
      expect(face.manuallyAssigned, isTrue);
      expect(face.embedding, embedding);
      expect(face.thumbnail, png);

      final checkpoints = await destination
          .select(destination.characterAnalyzedPages)
          .get();
      expect(
        checkpoints
            .map((row) => (row.chapterId, row.sourceKey, row.page))
            .toSet(),
        {
          (30, '2.png', 1),
          (30, '3.png', 2),
          (31, 'vol/1.png', 0),
          (47, '1.png', 0),
        },
      );
      expect(
        checkpoints.every((row) => row.analyzedAt.toUtc() == timestamp),
        isTrue,
      );
      final repository = CharacterRepositoryImpl(destination);
      expect(
        await repository.analyzedVersion(
          comicId: 1,
          chapterId: 31,
          page: 0,
          sourceKey: 'vol/1.png',
          sourceRevision: imageRevision,
        ),
        version,
      );
      expect(await repository.watchGroups(3).first, isEmpty);
      expect(
        (await CharacterRepositoryImpl(
          destination,
          allowPrivate: true,
        ).watchGroups(3).first).single.id,
        12,
      );
    },
  );
}

Future<void> _seedComic(
  AppDatabase db, {
  required int id,
  required Map<int, String> chapters,
  bool isPrivate = false,
}) async {
  await db
      .into(db.comics)
      .insert(
        ComicsCompanion.insert(
          id: Value(id),
          title: '漫画 $id',
          sortKey: '$id',
          sourcePath: '/comic-$id',
          isPrivate: Value(isPrivate),
        ),
      );
  for (final MapEntry(key: chapter, value: path) in chapters.entries) {
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            id: Value(chapter),
            comicId: id,
            title: '章节 $chapter',
            path: path,
            sortKey: '$chapter',
          ),
        );
  }
}
