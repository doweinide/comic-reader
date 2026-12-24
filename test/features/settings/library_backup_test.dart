import 'dart:convert';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/settings/data/library_backup_service.dart';
import 'package:flutter_starter/features/settings/domain/library_backup.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_event_sink.dart';

class _Events implements SyncEventSink {
  final calls = <Symbol>[];
  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add(invocation.memberName);
    if (invocation.memberName == #recordProgress) return Future.value(true);
    return Future<void>.value();
  }
}

Future<(int, int)> seed(
  AppDatabase db, {
  String path = '/old/root/Series',
  String title = 'Series',
  bool private = false,
}) async {
  final comic = await db
      .into(db.comics)
      .insert(
        ComicsCompanion.insert(
          title: title,
          sortKey: title,
          sourcePath: path,
          isPrivate: Value(private),
        ),
      );
  final chapter = await db
      .into(db.chapters)
      .insert(
        ChaptersCompanion.insert(
          comicId: comic,
          title: 'Chapter 1',
          path: '$path/01',
          sortKey: '01',
          pageCount: const Value(10),
        ),
      );
  return (comic, chapter);
}

void main() {
  final priorWarnings = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(
    () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = priorWarnings,
  );
  late AppDatabase source;
  late AppDatabase target;
  late LibraryBackupService exporter;
  late LibraryBackupService restorer;
  setUp(() {
    source = AppDatabase.forTesting(NativeDatabase.memory());
    target = AppDatabase.forTesting(NativeDatabase.memory());
    exporter = LibraryBackupService(source);
    restorer = LibraryBackupService(target);
  });
  tearDown(() async {
    await source.close();
    await target.close();
  });

  test(
    'portable snapshot remaps IDs and restores metadata, positions and settings',
    () async {
      final (comic, chapter) = await seed(source, private: true);
      await (source.update(
        source.comics,
      )..where((t) => t.id.equals(comic))).write(
        ComicsCompanion(
          author: const Value('Author'),
          favorite: const Value(true),
        ),
      );
      await source
          .into(source.readingProgresses)
          .insert(
            ReadingProgressesCompanion.insert(
              comicId: comic,
              chapterId: Value(chapter),
              page: const Value(4),
              pagePart: const Value('right'),
              pageFraction: const Value(.6),
              viewportFraction: const Value(.2),
              updatedAt: Value(DateTime.utc(2026, 1, 1)),
            ),
          );
      await source.comicFavoritePageDao.addPage(
        comicId: comic,
        chapterId: chapter,
        page: 3,
      );
      final tag = await source.tagDao.insert(
        TagsCompanion.insert(name: 'Adventure'),
      );
      await source.tagDao.setComicTags(comic, [tag]);
      final collection = await source.collectionDao.insert(
        CollectionsCompanion.insert(name: 'Read later'),
      );
      await source.collectionDao.addComic(collection, comic);
      await source.appSettingDao.set(
        'reader_config',
        '{"direction":"ltr","shortcutZoomScale":4}',
      );
      await source.appSettingDao.set(
        'reader_config_comic_$comic',
        '{"splitWidePages":true}',
      );
      await source.appSettingDao.set(
        'reader_pairing_v1_${comic}_$chapter',
        '{"sourceKeys":["folder/page1.png"]}',
      );
      await source.appSettingDao.set('trusted_token', 'secret');
      await source.appSettingDao.set('privacy_password', 'password');
      await source.appSettingDao.set(
        'reader_crop_v1_secretpath',
        'cached pixels',
      );
      final backup = await exporter.export();
      final encoded = backup.encode();
      expect(encoded, isNot(contains('/old/root')));
      expect(encoded, isNot(contains('secret')));
      expect(encoded, isNot(contains('password')));
      expect(encoded, isNot(contains('cached pixels')));

      await seed(
        target,
        path: '/new/unrelated',
      ); // Allocate different local IDs.
      final (newComic, newChapter) = await seed(
        target,
        path: '/new/authorized/Series',
        title: 'Local title',
      );
      final preview = await restorer.preview(LibraryBackup.parse(encoded));
      expect(preview.matched, 1);
      expect(preview.privateComics, 1);
      final result = await restorer.restore(backup);
      expect(result.restored, 1);
      expect(result.skipped, 0);
      final restored = await (target.select(
        target.comics,
      )..where((t) => t.id.equals(newComic))).getSingle();
      expect(restored.title, 'Series');
      expect(restored.author, 'Author');
      expect(restored.favorite, isTrue);
      expect(restored.isPrivate, isTrue);
      expect(restored.sourcePath, '/new/authorized/Series');
      final progress = await target.readingProgressDao.getByComic(newComic);
      expect(progress!.chapterId, newChapter);
      expect(progress.page, 4);
      expect(progress.pagePart, 'right');
      expect(progress.pageFraction, .6);
      expect(progress.viewportFraction, .2);
      expect(
        (await target.comicFavoritePageDao.getByComic(newComic)).single.page,
        3,
      );
      expect(
        (await target.tagDao.getByComic(newComic)).single.name,
        'Adventure',
      );
      final collections = await target.select(target.collections).get();
      expect(await target.collectionDao.getComicIds(collections.single.id), [
        newComic,
      ]);
      final preferences =
          jsonDecode((await target.appSettingDao.get('reader_config'))!)
              as Map<String, dynamic>;
      expect(preferences['direction'], 'ltr');
      expect(preferences['shortcutZoomScale'], 4);
      expect(
        await target.appSettingDao.get('reader_config_comic_$newComic'),
        contains('"splitWidePages":true'),
      );
      expect(
        await target.appSettingDao.get(
          'reader_pairing_v1_${newComic}_$newChapter',
        ),
        contains('folder/page1.png'),
      );
      expect(await target.appSettingDao.get('trusted_token'), isNull);
    },
  );

  test(
    'restore merges and remains idempotent without deleting local annotations',
    () async {
      final (comic, chapter) = await seed(source);
      await source.comicFavoritePageDao.addPage(
        comicId: comic,
        chapterId: chapter,
        page: 2,
      );
      await source.appSettingDao.set(
        'reader_pairing_v1_${comic}_$chapter',
        '{"sourceKeys":["p2"]}',
      );
      final backup = await exporter.export();
      final (localComic, localChapter) = await seed(target, private: true);
      await target.comicFavoritePageDao.addPage(
        comicId: localComic,
        chapterId: localChapter,
        page: 1,
      );
      await target.appSettingDao.set(
        'reader_pairing_v1_${localComic}_$localChapter',
        '{"sourceKeys":["p1"]}',
      );
      for (var i = 0; i < 2; i++) {
        await restorer.restore(backup);
      }
      final pages = await target.comicFavoritePageDao.getByComic(localComic);
      expect(pages.map((p) => p.page).toSet(), {1, 2});
      expect(
        (await target.select(target.comics).get()).single.isPrivate,
        isTrue,
      );
      expect(
        jsonDecode(
          (await target.appSettingDao.get(
            'reader_pairing_v1_${localComic}_$localChapter',
          ))!,
        ),
        {
          'sourceKeys': ['p1', 'p2'],
        },
      );
    },
  );

  test('newer local progress is preserved', () async {
    final (comic, chapter) = await seed(source);
    await source
        .into(source.readingProgresses)
        .insert(
          ReadingProgressesCompanion.insert(
            comicId: comic,
            chapterId: Value(chapter),
            page: const Value(1),
            updatedAt: Value(DateTime.utc(2020)),
          ),
        );
    final (localComic, localChapter) = await seed(target);
    await target
        .into(target.readingProgresses)
        .insert(
          ReadingProgressesCompanion.insert(
            comicId: localComic,
            chapterId: Value(localChapter),
            page: const Value(8),
            updatedAt: Value(DateTime.utc(2026)),
          ),
        );
    await restorer.restore(await exporter.export());
    expect((await target.readingProgressDao.getByComic(localComic))!.page, 8);
  });

  test(
    'missing and ambiguous source matches are previewed and skipped',
    () async {
      await seed(source);
      final backup = await exporter.export();
      expect((await restorer.preview(backup)).missing, 1);
      await seed(target, path: '/first/Series');
      await seed(target, path: '/second/Series');
      final preview = await restorer.preview(backup);
      expect(preview.ambiguous, 1);
      expect(preview.matched, 0);
      expect((await restorer.restore(backup)).restored, 0);
      expect((await target.select(target.comics).get()).length, 2);
    },
  );

  test(
    'duplicate source keys in backup can export but never overwrite a match',
    () async {
      await seed(source, path: '/first/Series');
      await seed(source, path: '/second/Series');
      await seed(target);
      final backup = await exporter.export();
      final preview = await restorer.preview(backup);
      expect(preview.ambiguous, 2);
      expect(preview.matched, 0);
    },
  );

  test(
    'missing chapters and out-of-range pages skip only invalid positions',
    () async {
      final (comic, chapter) = await seed(source);
      await source.comicFavoritePageDao.addPage(
        comicId: comic,
        chapterId: chapter,
        page: 50,
      );
      await source
          .into(source.readingProgresses)
          .insert(
            ReadingProgressesCompanion.insert(
              comicId: comic,
              chapterId: Value(chapter),
              page: const Value(3),
            ),
          );
      await seed(target);
      await (target.update(
        target.chapters,
      )).write(const ChaptersCompanion(sortKey: Value('02')));
      final backup = await exporter.export();
      expect((await restorer.preview(backup)).missingChapters, 2);
      final restored = await restorer.restore(backup);
      expect(restored.skippedLocations, 2);
      expect(await target.select(target.readingProgresses).get(), isEmpty);
      expect(await target.select(target.comicFavoritePages).get(), isEmpty);
      await target
          .update(target.chapters)
          .write(const ChaptersCompanion(sortKey: Value('01')));
      expect((await restorer.preview(backup)).missingChapters, 1);
      expect((await restorer.restore(backup)).skippedLocations, 1);
      expect(
        (await target.select(target.readingProgresses).get()).single.page,
        3,
      );
    },
  );

  test(
    'malformed versions, positions and settings are rejected before writing',
    () async {
      await seed(source);
      final backup = await exporter.export();
      final data = jsonDecode(backup.encode()) as Map<String, dynamic>;
      data['version'] = LibraryBackup.version + 1;
      expect(
        () => LibraryBackup.parse(jsonEncode(data)),
        throwsFormatException,
      );
      data['version'] = 1;
      data['comics'][0]['readerConfig'] = {
        'margins': {'l': 'invalid'},
      };
      final malformed = LibraryBackup.parse(jsonEncode(data));
      await expectLater(restorer.restore(malformed), throwsFormatException);
      expect(await target.select(target.comics).get(), isEmpty);
      expect(await target.select(target.appSettings).get(), isEmpty);
    },
  );

  test(
    'transaction rollback keeps the library intact after a failed write',
    () async {
      await seed(source, title: 'Saved title');
      await source.tagDao.insert(TagsCompanion.insert(name: 'New tag'));
      await seed(target, title: 'Original title');
      await target.customStatement(
        "CREATE TRIGGER deny_restore BEFORE UPDATE ON comics BEGIN SELECT RAISE(ABORT, 'injected failure'); END",
      );
      final backup = await exporter.export();
      await expectLater(restorer.restore(backup), throwsA(anything));
      expect(
        (await target.select(target.comics).get()).single.title,
        'Original title',
      );
      expect(await target.select(target.tags).get(), isEmpty);
    },
  );
  test(
    'restore records supported public changes but keeps private comic changes local',
    () async {
      final (comic, chapter) = await seed(source);
      await source
          .into(source.readingProgresses)
          .insert(
            ReadingProgressesCompanion.insert(
              comicId: comic,
              chapterId: Value(chapter),
              page: const Value(1),
            ),
          );
      await source.appSettingDao.set(
        'reader_config_comic_$comic',
        '{"fit":"width","shortcutZoomScale":3}',
      );
      await source.appSettingDao.set(
        'reader_pairing_v1_${comic}_$chapter',
        '{"sourceKeys":["01.png"]}',
      );
      final (localComic, localChapter) = await seed(target, private: true);
      final sink = _Events();
      final service = LibraryBackupService(target, events: sink);
      final backup = await exporter.export();
      await service.restore(backup);
      expect(sink.calls, isEmpty);
      await (target.update(target.comics)
            ..where((t) => t.id.equals(localComic)))
          .write(const ComicsCompanion(isPrivate: Value(false)));
      await target.appSettingDao.remove('reader_config_comic_$localComic');
      await target.appSettingDao.remove(
        'reader_pairing_v1_${localComic}_$localChapter',
      );
      await service.restore(backup);
      expect(
        sink.calls,
        containsAll([
          #recordFavorite,
          #recordProgress,
          #recordReaderConfig,
          #recordReaderPairing,
        ]),
      );
    },
  );
}
