import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/data/services/archive_import_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/library/application/usecases/open_comic_file.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/reading_progress_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/settings/data/library_backup_service.dart';
import 'package:flutter_starter/features/settings/domain/library_backup.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final priorWarnings = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(
    () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = priorWarnings,
  );

  test(
    'production archive imports keep distinct portable identities across renames and backup restore',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'archive_backup_integration_',
      );
      addTearDown(() => temp.delete(recursive: true));
      final source = AppDatabase.forTesting(NativeDatabase.memory());
      final target = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(source.close);
      addTearDown(target.close);
      final sourceLocal = LibraryLocalDataSource(source);
      final targetLocal = LibraryLocalDataSource(target);

      OpenComicFile open(
        AppDatabase db,
        LibraryLocalDataSource local,
        String base,
      ) => OpenComicFile(
        imports: ArchiveImportServiceImpl(
          fileSystem: const FileSystemServiceImpl(),
          storageDirectory: Directory('${temp.path}/$base/managed/imports'),
        ),
        comics: ComicRepositoryImpl(local),
        chapters: ChapterRepositoryImpl(local),
      );
      final sourceOpen = open(source, sourceLocal, 'source');
      final targetOpen = open(target, targetLocal, 'target');
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
      );
      Future<File> archive(String folder, int pages) async {
        final dir = await Directory(
          '${temp.path}/input/$folder',
        ).create(recursive: true);
        final zip = Archive();
        for (var index = 0; index < pages; index++) {
          zip.addFile(ArchiveFile('$index.png', png.length, png));
        }
        return File(
          '${dir.path}/book.cbz',
        ).writeAsBytes(ZipEncoder().encode(zip));
      }

      // Same display filename, different real contents: neither identity may collide.
      final firstFile = await archive('first', 2);
      final secondFile = await archive('second', 3);
      final first = (await sourceOpen(firstFile.path)).dataOrNull!;
      final second = (await sourceOpen(secondFile.path)).dataOrNull!;
      final firstDigest = sha256
          .convert(await firstFile.readAsBytes())
          .toString();
      final secondDigest = sha256
          .convert(await secondFile.readAsBytes())
          .toString();
      final firstKey = SyncKeys.comicSyncKey(first.sourcePath);
      final secondKey = SyncKeys.comicSyncKey(second.sourcePath);
      expect(firstKey, '$firstDigest.cbz');
      expect(secondKey, '$secondDigest.cbz');
      expect(firstKey, isNot(secondKey));
      final firstChapter = (await source.chapterDao.getByComic(
        first.id,
      )).single;
      final secondChapter = (await source.chapterDao.getByComic(
        second.id,
      )).single;
      final sourceProgress = ReadingProgressRepositoryImpl(sourceLocal);
      await sourceProgress.saveProgress(
        ReadingProgress(
          comicId: first.id,
          chapterId: firstChapter.id,
          page: 1,
          pageFraction: .6,
          viewportFraction: .2,
        ),
      );
      await sourceProgress.saveProgress(
        ReadingProgress(
          comicId: second.id,
          chapterId: secondChapter.id,
          page: 2,
          pageFraction: .25,
          viewportFraction: .1,
        ),
      );
      await ComicRepositoryImpl(sourceLocal).setFavorite(first.id, true);
      await (source.update(source.comics)..where((c) => c.id.equals(first.id)))
          .write(const ComicsCompanion(author: Value('First author')));
      await (source.update(source.comics)..where((c) => c.id.equals(second.id)))
          .write(const ComicsCompanion(author: Value('Second author')));
      await source.comicFavoritePageDao.addPage(
        comicId: first.id,
        chapterId: firstChapter.id,
        page: 0,
      );
      await source.comicFavoritePageDao.addPage(
        comicId: second.id,
        chapterId: secondChapter.id,
        page: 2,
      );
      await source.appSettingDao.set(
        'reader_pairing_v1_${first.id}_${firstChapter.id}',
        '{"sourceKeys":["1.png"]}',
      );
      final backup = LibraryBackup.parse(
        (await LibraryBackupService(source).export()).encode(),
      );
      expect(backup.comics.map((c) => c['key']).toSet(), {firstKey, secondKey});

      // A new device imports in the reverse order under unrelated source names.
      final renamedFirst = await firstFile.copy(
        '${temp.path}/renamed-first.zip',
      );
      final renamedSecond = await secondFile.copy(
        '${temp.path}/renamed-second.cbz',
      );
      final targetSecond = (await targetOpen(renamedSecond.path)).dataOrNull!;
      final targetFirst = (await targetOpen(renamedFirst.path)).dataOrNull!;
      expect(targetFirst.id, isNot(first.id));
      expect(targetSecond.id, isNot(second.id));
      final sameContentAgain = await renamedFirst.copy(
        '${temp.path}/third-name.cbz',
      );
      final duplicate = (await targetOpen(sameContentAgain.path)).dataOrNull!;
      expect(duplicate.id, targetFirst.id);
      expect(await target.select(target.comics).get(), hasLength(2));
      final newFirstChapter = (await target.chapterDao.getByComic(
        targetFirst.id,
      )).single;
      final newSecondChapter = (await target.chapterDao.getByComic(
        targetSecond.id,
      )).single;
      expect(newFirstChapter.sortKey, firstChapter.sortKey);
      expect(newSecondChapter.sortKey, secondChapter.sortKey);

      final restorer = LibraryBackupService(target);
      final preview = await restorer.preview(backup);
      expect(preview.matched, 2);
      expect(preview.ambiguous, 0);
      expect(preview.missingChapters, 0);
      final restored = await restorer.restore(backup);
      expect(restored.restored, 2);
      expect(restored.skippedLocations, 0);
      final restoredFirst = await target.comicDao.getById(targetFirst.id);
      final restoredSecond = await target.comicDao.getById(targetSecond.id);
      expect(restoredFirst!.author, 'First author');
      expect(restoredSecond!.author, 'Second author');
      expect(restoredFirst.favorite, isTrue);
      expect(restoredSecond.favorite, isFalse);
      final firstPosition = await target.readingProgressDao.getByComic(
        targetFirst.id,
      );
      final secondPosition = await target.readingProgressDao.getByComic(
        targetSecond.id,
      );
      expect(firstPosition!.chapterId, newFirstChapter.id);
      expect(firstPosition.page, 1);
      expect(firstPosition.pageFraction, .6);
      expect(secondPosition!.chapterId, newSecondChapter.id);
      expect(secondPosition.page, 2);
      expect(secondPosition.pageFraction, .25);
      expect(
        (await target.comicFavoritePageDao.getByComic(
          targetFirst.id,
        )).single.page,
        0,
      );
      expect(
        (await target.comicFavoritePageDao.getByComic(
          targetSecond.id,
        )).single.page,
        2,
      );
      expect(
        await target.appSettingDao.get(
          'reader_pairing_v1_${targetFirst.id}_${newFirstChapter.id}',
        ),
        contains('1.png'),
      );

      // S04's production manifest/hash lookup uses these same stable keys and
      // chapter keys without changing the anchors that a backup needs.
      final manifests = ManifestBuilder(target);
      for (final (key, chapter, digest) in [
        (firstKey, newFirstChapter, firstDigest),
        (secondKey, newSecondChapter, secondDigest),
      ]) {
        final manifest = await manifests.localManifest(key);
        expect(manifest!.syncKey, key);
        expect(manifest.chapters.single.sortKey, chapter.sortKey);
        expect(manifest.chapters.single.files.single.name, key);
        expect(await manifests.chapterFileHashes(key, chapter.sortKey, {key}), {
          key: digest,
        });
      }
    },
  );
}
