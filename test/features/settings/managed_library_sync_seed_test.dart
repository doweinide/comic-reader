import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/settings/data/managed_library_sync_seed.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';

void main() {
  test(
    'managed library activates only safe historical metadata events',
    () async {
      final oldWarning = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(
        () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = oldWarning,
      );
      final source = AppDatabase.forTesting(NativeDatabase.memory());
      final target = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(source.close);
      addTearDown(target.close);
      final originalEvents = SyncEventLocalDataSource(source);
      final newEvents = SyncEventLocalDataSource(target);
      final favoriteTime = DateTime.utc(2025, 11, 4, 1, 2, 3, 456, 789);
      final linkTime = favoriteTime.add(const Duration(microseconds: 1));
      final tagTime = favoriteTime.subtract(const Duration(days: 20));
      final localChange = favoriteTime.add(const Duration(days: 16));
      for (final (db, root) in [(source, '/legacy'), (target, '/bundle')]) {
        for (final (id, name, favorite, isPrivate) in const [
          (1, 'selected.cbz', true, false),
          (2, 'cleared.cbz', false, false),
          (3, 'default.cbz', false, false),
          (4, 'private.cbz', true, true),
          (5, 'historical.cbz', true, false),
          (6, 'ambiguous.cbz', true, false),
          (7, 'ambiguous.cbz', true, false),
          (8, 'already-edited.cbz', true, false),
        ]) {
          await db
              .into(db.comics)
              .insert(
                ComicsCompanion.insert(
                  id: Value(id),
                  title: name,
                  sortKey: name,
                  sourcePath: '$root/$id/$name',
                  favorite: Value(favorite),
                  isPrivate: Value(isPrivate),
                ),
              );
        }
        await db.tagDao.insert(
          TagsCompanion.insert(id: const Value(11), name: 'Shelf'),
        );
        await db.tagDao.setComicTags(1, [11]);
        await db.tagDao.setComicTags(4, [11]);
      }
      final association = SyncKeys.comicTagId('selected.cbz', 'Shelf');
      for (final (type, key, time, payload)
          in <(String, String, DateTime, Map<String, dynamic>)>[
            (
              'favorite',
              'selected.cbz',
              favoriteTime,
              {'favorite': true, 'token': 'secret'},
            ),
            ('favorite', 'cleared.cbz', favoriteTime, {'favorite': false}),
            ('tag', 'shelf', tagTime, {'name': 'Shelf'}),
            (
              'comic_tag',
              association,
              linkTime,
              {
                'comicSyncKey': 'selected.cbz',
                'tagName': 'Shelf',
                'assigned': true,
              },
            ),
            ('favorite', 'private.cbz', favoriteTime, {'favorite': true}),
            ('favorite', 'ambiguous.cbz', favoriteTime, {'favorite': true}),
          ]) {
        await originalEvents.insertEvent(
          SyncEvent(
            eventId: 'legacy-$type-$key',
            deviceId: 'old-peer-ID',
            entityType: type,
            entityId: key,
            operation: SyncOperation.update,
            timestamp: time,
            payload: payload,
          ),
        );
      }
      await source.appSettingDao.set('old-token', 'secret');
      await stageManagedLibrarySyncMetadata(
        source: source,
        destination: target,
      );
      expect(await newEvents.countAll(), 0);
      expect(await target.appSettingDao.get('old-token'), isNull);
      final staged = await target.select(target.appSettings).get();
      expect(staged, hasLength(6));
      expect(
        staged.map((row) => row.value),
        everyElement(isNot(contains('old-peer-ID'))),
      );

      await newEvents.insertEvent(
        SyncEvent(
          eventId: 'genuine-new-edit',
          deviceId: 'new-library-device',
          entityType: 'favorite',
          entityId: 'already-edited.cbz',
          operation: SyncOperation.update,
          timestamp: localChange,
          payload: const {'favorite': false},
        ),
      );
      await seedManagedLibrarySyncMetadata(
        database: target,
        deviceId: 'new-library-device',
      );
      final selected = (await newEvents.latestFor('favorite', 'selected.cbz'))!;
      expect(selected.changedAt, favoriteTime);
      expect(selected.payload['token'], isNull);
      expect(selected.eventId, isNot('legacy-favorite-selected.cbz'));
      expect(
        (await newEvents.latestFor(
          'favorite',
          'cleared.cbz',
        ))!.payload['favorite'],
        isFalse,
      );
      expect(
        (await newEvents.latestFor('favorite', 'historical.cbz'))!.changedAt,
        DateTime.utc(1970),
      );
      expect((await newEvents.latestFor('tag', 'shelf'))!.changedAt, tagTime);
      expect(
        (await newEvents.latestFor('comic_tag', association))!.changedAt,
        linkTime,
      );
      expect(await newEvents.latestFor('favorite', 'default.cbz'), isNull);
      expect(await newEvents.latestFor('favorite', 'private.cbz'), isNull);
      expect(await newEvents.latestFor('favorite', 'ambiguous.cbz'), isNull);
      expect(
        (await newEvents.latestFor('favorite', 'already-edited.cbz'))!.eventId,
        'genuine-new-edit',
      );
      expect(await target.select(target.appSettings).get(), isEmpty);
      expect(
        (await target.select(target.syncEvents).get()).map(
          (row) => row.deviceId,
        ),
        everyElement('new-library-device'),
      );

      final recorded = await newEvents.countAll();
      expect(recorded, 6);
      await seedManagedLibrarySyncMetadata(
        database: target,
        deviceId: 'new-library-device',
      );
      expect(await newEvents.countAll(), recorded);
    },
  );
}
