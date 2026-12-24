import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';

SyncEvent _event(String id, String type, String comicKey) => SyncEvent(
  eventId: id,
  deviceId: 'source',
  entityType: type,
  entityId: switch (type) {
    'reading_progress' || 'favorite' => comicKey,
    _ => id,
  },
  operation: SyncOperation.update,
  timestamp: DateTime.utc(2026),
  payload: {'comicSyncKey': comicKey, 'page': 3, 'name': id},
);

void main() {
  late AppDatabase db;
  late SyncEventLocalDataSource store;
  final publicKey = SyncKeys.comicSyncKey('/public');

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = SyncEventLocalDataSource(db);
    await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Public',
            sourcePath: '/public',
            sortKey: 'public',
          ),
        );
    for (final (id, type) in [
      ('progress', 'reading_progress'),
      ('bookmark', 'bookmark'),
      ('collection', 'collection'),
      ('legacy-page', 'favorite_page'),
      ('favorite', 'favorite'),
      ('tag', 'tag'),
      ('comic-tag', 'comic_tag'),
      ('collection-comic', 'collection_comic'),
    ]) {
      await store.insertEvent(_event(id, type, publicKey));
    }
  });

  tearDown(() => db.close());

  test(
    'current cursors ignore old saved positions without deleting local data',
    () async {
      const peer = 'peer';
      final scope = SyncSelection.scopeForEntityTypes({
        'bookmark',
        'favorite_page',
      })!;
      final oldKeys = [
        'sync_event_page_pull_v1_$peer',
        'sync_event_page_push_v1_$peer',
        'sync_event_page_pull_v2_$peer:${Uri.encodeComponent(scope)}',
        'sync_event_page_push_v2_$peer:${Uri.encodeComponent(scope)}',
      ];
      for (final key in oldKeys) {
        await db.appSettingDao.set(key, 'old-position');
      }
      await store.ensureCursor(peer);
      await store.markSynced(
        peer,
        pullAt: DateTime.utc(2099),
        pushAt: DateTime.utc(2099),
      );
      for (final outgoing in [false, true]) {
        expect(await store.pageCursor(peer, outgoing: outgoing), isNull);
        expect(
          await store.pageCursor(peer, outgoing: outgoing, scope: scope),
          isNull,
        );
      }
      final page = await store.shareableEventPage(
        cursor: await store.pageCursor(peer, outgoing: true),
      );
      expect(page.events, hasLength(8));
      await store.savePageCursor(peer, page.nextCursor!, outgoing: true);
      expect(await store.pageCursor(peer, outgoing: true), page.nextCursor);
      for (final key in oldKeys) {
        expect(await db.appSettingDao.get(key), 'old-position');
      }
      expect(await store.countAll(), 8);
      expect(await db.select(db.comics).get(), hasLength(1));
    },
  );

  test(
    'category preferences preserve independent metadata and file choices',
    () {
      final selection = const SyncSelection().copyWith(
        readingProgress: false,
        readerSettings: false,
        bookmarks: false,
        tags: false,
        comicFiles: false,
      );
      expect(selection.entityTypes, {
        'favorite',
        'collection',
        'collection_comic',
        'privacy_placement',
      });
      expect(selection.allows('favorite_page'), isFalse);
      expect(selection.allows('unknown'), isFalse);
      expect(selection.hasMetadata, isTrue);
      expect(selection.isEmpty, isFalse);
      expect(SyncSelection.fromJson(selection.toJson()), selection);
      expect(SyncSelection.fromJson({}), SyncSelection.all);
      final originalTypes = SyncSelection.all
          .copyWith(readerSettings: false)
          .entityTypes;
      expect(SyncSelection.scopeForEntityTypes(originalTypes), isNull);
      expect(SyncSelection.all.metadataScope, isNotNull);
      expect(
        SyncSelection.scopeForEntityTypes({'bookmark', 'favorite_page'}),
        SyncSelection.scopeForEntityTypes({'favorite_page', 'bookmark'}),
      );
      const empty = SyncSelection(
        readerSettings: false,
        readingProgress: false,
        favorites: false,
        bookmarks: false,
        tags: false,
        collections: false,
        pageColorIndex: false,
        pageOcrIndex: false,
        comicFiles: false,
      );
      expect(empty.isEmpty, isTrue);
      expect(empty.metadataScope, '');
      expect(empty.copyWith(comicFiles: true).hasMetadata, isFalse);
      expect(empty.copyWith(comicFiles: true).isEmpty, isFalse);
      final indexOnly = empty.copyWith(pageColorIndex: true);
      expect(indexOnly.hasMetadata, isTrue);
      expect(indexOnly.isEmpty, isFalse);
      expect(indexOnly.entityTypes, isEmpty);
      expect(indexOnly.metadataScope, empty.metadataScope);
      expect(indexOnly, isNot(empty));
      expect(SyncSelection.fromJson(indexOnly.toJson()), indexOnly);
      expect(indexOnly.copyWith(pageColorIndex: false), empty);
      final dialogueOnly = empty.copyWith(pageOcrIndex: true);
      expect(dialogueOnly.hasMetadata, isTrue);
      expect(dialogueOnly.entityTypes, isEmpty);
      expect(dialogueOnly.metadataScope, empty.metadataScope);
      expect(SyncSelection.fromJson(dialogueOnly.toJson()), dialogueOnly);
      expect(dialogueOnly, isNot(indexOnly));
      final preferencesOnly = empty.copyWith(readerSettings: true);
      expect(preferencesOnly.hasMetadata, isTrue);
      expect(preferencesOnly.isEmpty, isFalse);
      expect(preferencesOnly.entityTypes, {'reader_config', 'reader_pairing'});
      expect(SyncSelection.fromJson(preferencesOnly.toJson()), preferencesOnly);
    },
  );

  test(
    'filtered pages advance, and enabling more categories replays omitted events',
    () async {
      const selected = {'bookmark', 'favorite_page'};
      final received = <String>[];
      String? cursor;
      var requests = 0;
      while (true) {
        final page = await store.shareableEventPage(
          cursor: cursor,
          entityTypes: selected,
          limit: 2,
        );
        requests++;
        expect(page.allowedEntityTypes, selected);
        received.addAll(page.events.map((event) => event.eventId));
        cursor = page.nextCursor;
        if (!page.hasMore) break;
        expect(requests, lessThan(8));
      }
      expect(received, ['bookmark', 'legacy-page']);
      final settled = await store.shareableEventPage(
        cursor: cursor,
        entityTypes: selected,
      );
      expect(settled.events, isEmpty);
      expect(settled.nextCursor, cursor);

      final enabled = await store.shareableEventPage(
        cursor: cursor,
        entityTypes: SyncSelection.all.entityTypes,
      );
      expect(enabled.events.map((event) => event.eventId), [
        'progress',
        'bookmark',
        'collection',
        'legacy-page',
        'favorite',
        'tag',
        'comic-tag',
        'collection-comic',
      ]);
      final progress = await store.shareableEventPage(
        cursor: enabled.nextCursor,
        entityTypes: const {'reading_progress'},
      );
      expect(progress.events.single.eventId, 'progress');
    },
  );

  test('all-content tokens cannot skip a new subset', () async {
    final legacy = SyncSelection.all.copyWith(readerSettings: false);
    final all = await store.shareableEventPage(
      limit: 2,
      entityTypes: legacy.negotiatedEntityTypes,
    );
    final value =
        jsonDecode(utf8.decode(base64Url.decode(all.nextCursor!))) as Map;
    expect(value.containsKey('scope'), isFalse);
    final next = await store.shareableEventPage(
      cursor: all.nextCursor,
      limit: 2,
      entityTypes: legacy.negotiatedEntityTypes,
    );
    expect(next.events.map((event) => event.eventId), [
      'collection',
      'legacy-page',
    ]);
    final upgraded = await store.shareableEventPage(
      cursor: all.nextCursor,
      limit: 2,
    );
    expect(upgraded.events.map((event) => event.eventId), [
      'progress',
      'bookmark',
    ]);
    final subset = await store.shareableEventPage(
      cursor: all.nextCursor,
      entityTypes: const {'reading_progress'},
    );
    expect(subset.events.single.eventId, 'progress');
  });

  test(
    'empty and unknown selections advance without leaking metadata',
    () async {
      final none = await store.shareableEventPage(entityTypes: const {});
      expect(none.events, isEmpty);
      expect(none.hasMore, isFalse);
      expect(none.allowedEntityTypes, isEmpty);
      final unknown = await store.shareableEventPage(
        cursor: none.nextCursor,
        entityTypes: const {'future-unknown'},
      );
      expect(unknown.events, isEmpty);
      expect(unknown.nextCursor, none.nextCursor);
      final all = await store.shareableEventPage(cursor: none.nextCursor);
      expect(all.events, hasLength(8));
    },
  );

  test(
    'selection-scoped persisted cursors survive disable, re-enable and selective reset',
    () async {
      final bookmarks = SyncSelection.scopeForEntityTypes({
        'bookmark',
        'favorite_page',
      });
      final progress = SyncSelection.scopeForEntityTypes({'reading_progress'});
      await store.savePageCursor('peer', 'all-pull', outgoing: false);
      await store.savePageCursor(
        'peer',
        'bookmarks-pull',
        outgoing: false,
        scope: bookmarks,
      );
      await store.savePageCursor(
        'peer',
        'bookmarks-push',
        outgoing: true,
        scope: bookmarks,
      );
      await store.savePageCursor(
        'peer',
        'progress-pull',
        outgoing: false,
        scope: progress,
      );
      await store.savePageCursor(
        'peer',
        'none-pull',
        outgoing: false,
        scope: '',
      );
      expect(await store.pageCursor('peer', outgoing: false), 'all-pull');
      expect(
        await store.pageCursor('peer', outgoing: false, scope: bookmarks),
        'bookmarks-pull',
      );
      expect(
        await store.pageCursor('peer', outgoing: false, scope: ''),
        'none-pull',
      );

      await store.resetCursor('peer', scope: bookmarks);
      expect(
        await store.pageCursor('peer', outgoing: false, scope: bookmarks),
        isNull,
      );
      expect(
        await store.pageCursor('peer', outgoing: true, scope: bookmarks),
        isNull,
      );
      expect(
        await store.pageCursor('peer', outgoing: false, scope: progress),
        'progress-pull',
      );
      expect(await store.pageCursor('peer', outgoing: false), 'all-pull');

      await store.clearEvents();
      expect(await store.pageCursor('peer', outgoing: false), isNull);
      expect(
        await store.pageCursor('peer', outgoing: false, scope: progress),
        isNull,
      );
      expect(
        await store.pageCursor('peer', outgoing: false, scope: ''),
        isNull,
      );
    },
  );

  test('local event queries retain entity filtering', () async {
    final raw = await store.eventsSince(
      null,
      entityTypes: const {'collection', 'collection_comic'},
      limit: 2,
    );
    expect(
      raw.map((event) => event.eventId),
      unorderedEquals(['collection', 'collection-comic']),
    );
  });

  test(
    'category selection keeps private events filtered without stopping later public pages',
    () async {
      await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: 'Private',
              sourcePath: '/private',
              sortKey: 'private',
              isPrivate: const Value(true),
            ),
          );
      await store.insertEvent(
        _event(
          'private-bookmark',
          'bookmark',
          SyncKeys.comicSyncKey('/private'),
        ),
      );
      await store.insertEvent(_event('public-bookmark', 'bookmark', publicKey));
      final page = await store.shareableEventPage(
        entityTypes: const {'bookmark'},
      );
      expect(page.events.map((event) => event.eventId), [
        'bookmark',
        'public-bookmark',
      ]);
      expect(page.hasMore, isFalse);
    },
  );
}
