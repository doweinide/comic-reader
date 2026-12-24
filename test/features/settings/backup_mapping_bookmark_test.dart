import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/data/repositories/bookmark_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_codec.dart';
import 'package:flutter_starter/features/settings/data/library_backup_service.dart';
import 'package:flutter_starter/features/settings/domain/library_backup.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/protocol/sync_protocol.dart';

import 'library_backup_test.dart' show seed;
import '../sync/privacy_sync_test.dart' show MemoryTokenStore;

void main() {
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

  test('同页分镜备份保留独立身份，重复恢复及 v1 旧书签互不覆盖', () async {
    final (comic, chapter) = await seed(source);
    final (localComic, localChapter) = await seed(target);
    final from = BookmarkLocalStore(source);
    final to = BookmarkLocalStore(target);
    final firstId = Bookmark.newEntryId();
    final secondId = Bookmark.newEntryId();
    final savedAt = DateTime.utc(2026, 1, 2);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
    );
    final first = Bookmark(
      id: 1,
      comicId: comic,
      chapterId: chapter,
      page: 3,
      entryId: firstId,
      note: '上半格',
      updatedAt: savedAt,
    );
    const crossPage = BookmarkCoverCrop(
      left: 0,
      top: .3,
      width: 1,
      height: .6,
      firstPage: 3,
      secondPage: 6,
    );
    final second = Bookmark(
      id: 2,
      comicId: comic,
      chapterId: chapter,
      page: 3,
      entryId: secondId,
      note: '跨页',
      updatedAt: savedAt,
      coverCrop: crossPage,
      snapshot: png,
    );
    await from.save(first);
    await from.save(second);
    final backup = await exporter.export();
    expect(backup.data['version'], 2);
    final portable = (backup.comics.single['bookmarks'] as List).cast<Map>();
    final savedRange = portable.singleWhere(
      (item) => item['entryId'] == secondId,
    )['coverCrop'];
    expect(savedRange['lastPage'], 6);
    expect(
      portable.map((b) => b['entryId']),
      unorderedEquals([firstId, secondId]),
    );
    await restorer.restore(backup);
    await to.save(
      Bookmark(
        id: 1,
        comicId: localComic,
        chapterId: localChapter,
        page: 3,
        entryId: firstId,
        note: '本地新注释',
        updatedAt: savedAt.add(const Duration(days: 1)),
      ),
    );
    await restorer.restore(backup);
    // A pre-multi-bookmark backup has one legacy record at this location.
    final legacy = jsonDecode(backup.encode()) as Map<String, dynamic>;
    legacy['version'] = 1;
    legacy['comics'][0]['bookmarks'] = [
      {
        'id': 3,
        'chapter': '01',
        'page': 3,
        'note': '旧书签',
        'updatedAt': savedAt.toIso8601String(),
      },
    ];
    final oldBackup = LibraryBackup.parse(jsonEncode(legacy));
    await restorer.restore(oldBackup);
    await restorer.restore(oldBackup);
    final rows = await to.getByComic(localComic);
    expect(rows, hasLength(3));
    expect(rows.singleWhere((b) => b.entryId == null).note, '旧书签');
    expect(rows.singleWhere((b) => b.entryId == firstId).note, '本地新注释');
    final restored = rows.singleWhere((b) => b.entryId == secondId);
    expect(restored.note, '跨页');
    expect(restored.coverCrop, crossPage);
    expect(restored.snapshot, png);
  });

  test(
    'legacy quick marks and detailed bookmarks restore as one list without losing notes',
    () async {
      final (oldComic, oldChapter) = await seed(source);
      for (final page in [2, 4]) {
        await source.comicFavoritePageDao.addPage(
          comicId: oldComic,
          chapterId: oldChapter,
          page: page,
        );
      }
      await source.appSettingDao.set(
        'library_bookmark_v1_${oldComic}_${oldChapter}_2',
        jsonEncode({
          'id': 23,
          'note': '同页笔记保留',
          'pagePart': 'right',
          'pageFraction': .8,
          'viewportFraction': .2,
          'updatedAt': '2026-01-02T00:00:00Z',
        }),
      );
      final backup = await exporter.export();
      final (comic, chapter) = await seed(target);
      await restorer.restore(backup);
      final bookmarks = BookmarkRepositoryImpl(BookmarkLocalStore(target));
      final list = (await bookmarks.getByComic(comic)).dataOrNull!;
      expect(list, hasLength(2));
      final detailed = list.singleWhere((bookmark) => bookmark.page == 2);
      expect(detailed.note, '同页笔记保留');
      expect(detailed.pageFraction, .8);
      expect(detailed.viewportFraction, .2);
      expect(detailed.coverCrop, isNull);
      expect(list.singleWhere((bookmark) => bookmark.page == 4).note, isNull);
      expect(
        (await bookmarks.getByComic(
          comic,
          includeLegacyFavorites: false,
        )).dataOrNull,
        hasLength(1),
      );

      // Keep the portable backup compatible with both existing entity types;
      // the UI union must not synthesize a duplicate persisted bookmark.
      final roundTrip = await restorer.export();
      expect(roundTrip.comics.single['favoritePages'], hasLength(2));
      expect(roundTrip.comics.single['bookmarks'], hasLength(1));
      expect((await bookmarks.remove(comic, chapter, 2)).isSuccess, isTrue);
      final afterRemoval = await restorer.export();
      expect(afterRemoval.comics.single['bookmarks'], isEmpty);
      expect(afterRemoval.comics.single['favoritePages'], [
        {'chapter': '01', 'page': 4},
      ]);
    },
  );

  test(
    'explicit missing-source mapping restores notes, snapshot, anchor and joined cover',
    () async {
      final (oldComic, oldChapter) = await seed(source, path: '/old/Original');
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
      );
      const crop = {
        'left': .5,
        'top': .25,
        'width': .5,
        'height': .5,
        'firstPage': 1,
        'secondPage': 2,
        'layout': 'vertical',
        'aspectRatio': .6,
      };
      final value = {
        'id': 23,
        'note': 'Important panel',
        'category': 'Dialogue',
        'color': 'purple',
        'createdAt': '2026-01-01T00:00:00Z',
        'updatedAt': '2026-01-02T00:00:00Z',
        'pagePart': 'right',
        'pageFraction': .8,
        'viewportFraction': .2,
        'snapshotBase64': base64Encode(png),
        'coverCrop': crop,
      };
      await source.appSettingDao.set(
        'library_bookmark_v1_${oldComic}_${oldChapter}_2',
        jsonEncode(value),
      );
      final backup = await exporter.export();
      expect(backup.comics.single['bookmarks'], hasLength(1));
      final (localComic, localChapter) = await seed(
        target,
        path: '/authorized/Renamed',
        title: 'Renamed',
      );
      expect((await restorer.preview(backup)).missing, 1);
      expect(
        (await restorer.previewMapped(backup, {0: localComic})).matched,
        1,
      );
      await restorer.restoreMapped(backup, {0: localComic});
      final raw = await target.appSettingDao.get(
        'library_bookmark_v1_${localComic}_${localChapter}_2',
      );
      final restored = BookmarkCodec.fromJson(
        jsonDecode(raw!) as Map<String, dynamic>,
        comicId: localComic,
        chapterId: localChapter,
        page: 2,
      );
      expect(restored.note, 'Important panel');
      expect(restored.category, 'Dialogue');
      expect(restored.color, BookmarkColor.purple);
      expect(restored.snapshot, png);
      expect(restored.pageFraction, .8);
      expect(restored.viewportFraction, .2);
      expect(
        restored.coverCrop,
        const BookmarkCoverCrop(
          left: .5,
          top: .25,
          width: .5,
          height: .5,
          firstPage: 1,
          secondPage: 2,
          aspectRatio: .6,
        ),
      );
      expect(BookmarkCodec.toJson(restored)['coverCrop'], crop);
      expect(
        (await target.comicDao.getById(localComic))!.sourcePath,
        '/authorized/Renamed',
      );
    },
  );

  test(
    'same-second remote bookmark replay retains precision so an older backup cannot overwrite it',
    () async {
      final (oldComic, oldChapter) = await seed(source);
      final oldTime = DateTime.utc(
        2026,
        1,
        1,
      ).add(const Duration(microseconds: 50000));
      final newTime = DateTime.utc(
        2026,
        1,
        1,
      ).add(const Duration(microseconds: 100000));
      await source.appSettingDao.set(
        'library_bookmark_v1_${oldComic}_${oldChapter}_1',
        jsonEncode({
          'id': 1,
          'note': 'Older backup',
          'createdAt': oldTime.toIso8601String(),
          'updatedAt': oldTime.toIso8601String(),
        }),
      );
      final backup = await exporter.export();
      final (comic, chapter) = await seed(target);
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorage(await SharedPreferences.getInstance());
      final bookmarks = BookmarkRepositoryImpl(BookmarkLocalStore(target));
      final receiver = MetadataSyncServiceImpl(
        target,
        SyncEventLocalDataSource(target),
        MemoryTokenStore(),
        DeviceRepositoryImpl(DeviceLocalDataSource(target)),
        DeviceIdentityStore(storage),
        SyncClient(),
        200,
        null,
        bookmarks,
      );
      addTearDown(receiver.dispose);
      final event = SyncEvent(
        eventId: 'precise-bookmark',
        deviceId: 'remote',
        entityType: 'bookmark',
        entityId: SyncKeys.pageAnnotationId('series', '01', 1),
        operation: SyncOperation.update,
        timestamp: newTime,
        payload: {
          'comicSyncKey': 'series',
          'chapterSortKey': '01',
          'page': 1,
          'id': 7,
          'note': 'New remote note',
          'createdAt': oldTime.toIso8601String(),
          'updatedAt': newTime.toIso8601String(),
          'changedAt': newTime.toIso8601String(),
        },
      );
      expect(
        await receiver.applyRemoteEvent(
          SyncProtocol.eventFromJson(SyncProtocol.eventToJson(event)),
        ),
        isTrue,
      );
      // Replay reads the actual SQLite event timestamp (second precision), whereas
      // the portable bookmark must retain its precise payload timestamp.
      await receiver.restoreProgress('series');
      expect(
        (await bookmarks.getByComic(comic)).dataOrNull!.single.updatedAt,
        newTime,
      );
      await restorer.restore(backup);
      final restored = (await bookmarks.getByComic(comic)).dataOrNull!.single;
      expect(restored.note, 'New remote note');
      expect(restored.updatedAt, newTime);
      expect(restored.chapterId, chapter);
    },
  );

  test(
    'newer local bookmark survives restore and old v1 without bookmarks remains valid',
    () async {
      final (comic, chapter) = await seed(source);
      await source.appSettingDao.set(
        'library_bookmark_v1_${comic}_${chapter}_1',
        jsonEncode({
          'id': 1,
          'note': 'old',
          'updatedAt': '2025-01-01T00:00:00Z',
        }),
      );
      final backup = await exporter.export();
      final (localComic, localChapter) = await seed(target);
      final key = 'library_bookmark_v1_${localComic}_${localChapter}_1';
      await target.appSettingDao.set(
        key,
        jsonEncode({
          'id': 2,
          'note': 'new',
          'updatedAt': '2026-01-01T00:00:00Z',
        }),
      );
      await restorer.restore(backup);
      expect(jsonDecode((await target.appSettingDao.get(key))!)['note'], 'new');
      final oldData = jsonDecode(backup.encode()) as Map<String, dynamic>;
      oldData['version'] = 1;
      (oldData['comics'] as List).single.remove('bookmarks');
      await restorer.restore(LibraryBackup.parse(jsonEncode(oldData)));
      expect(jsonDecode((await target.appSettingDao.get(key))!)['note'], 'new');
    },
  );

  test(
    'ambiguous names can be resolved but duplicate/nonexistent target choices fail before writes',
    () async {
      await seed(source, path: '/a/Same', title: 'A');
      await seed(source, path: '/b/Same', title: 'B');
      final backup = await exporter.export();
      final (first, _) = await seed(
        target,
        path: '/local/First',
        title: 'First',
      );
      final (second, _) = await seed(
        target,
        path: '/local/Second',
        title: 'Second',
      );
      await expectLater(
        restorer.restoreMapped(backup, {0: first, 1: first}),
        throwsFormatException,
      );
      await expectLater(
        restorer.previewMapped(backup, {0: -1}),
        throwsFormatException,
      );
      expect((await target.comicDao.getById(first))!.title, 'First');
      expect(
        (await restorer.previewMapped(backup, {0: first, 1: second})).matched,
        2,
      );
      await restorer.restoreMapped(backup, {0: first, 1: second});
      expect((await target.comicDao.getById(first))!.title, 'A');
      expect((await target.comicDao.getById(second))!.title, 'B');
    },
  );

  test(
    'invalid bookmark is rejected during preflight and private local targets are not listed',
    () async {
      await seed(source);
      final backup = await exporter.export();
      final data = jsonDecode(backup.encode()) as Map<String, dynamic>;
      (data['comics'] as List).single['bookmarks'] = [
        {'chapter': '01', 'page': 1, 'note': 'x' * 8193},
      ];
      expect(
        () => LibraryBackup.parse(jsonEncode(data)),
        throwsFormatException,
      );
      await seed(target, path: '/local/Hidden', private: true);
      await seed(target, path: '/local/Public');
      expect(await restorer.localMappingTargets(), hasLength(1));
      expect(
        (await target.select(target.comics).get()).any(
          (row) => row.author != null,
        ),
        isFalse,
      );
    },
  );
}
