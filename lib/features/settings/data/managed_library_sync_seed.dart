import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/uuid.dart';
import '../../sync/domain/entities/sync_event.dart';
import '../../sync/domain/sync_keys.dart';
import '../../sync/metadata/data/manifest_builder.dart';
import '../../sync/metadata/data/sync_event_local_data_source.dart';

const _seedPrefix = 'managed_library_sync_seed_v1_';
const _seedEnd = 'managed_library_sync_seed_v1`';
const _batchSize = 64;
final _unknownTime = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

/// Save only the operation time of metadata represented in the copied catalog.
/// No event, device identifier, cursor, or transport setting is transferred.
/// The export also retains its own local tags and favorites when sync is off.
Future<void> stageManagedLibrarySyncMetadata({
  required AppDatabase source,
  required AppDatabase destination,
}) => source.transaction(() {
  final sourceZone = Zone.current;
  return destination.transaction(() async {
    final originalBooks = await sourceZone.run(() => _publicBooks(source));
    final exportedBooks = await _publicBooks(destination);
    final originalTags = await sourceZone.run(() => _unambiguousTags(source));
    final exportedTags = await _unambiguousTags(destination);
    final originalEvents = SyncEventLocalDataSource(source);
    final pending = <AppSettingsCompanion>[];

    Future<void> flush() async {
      if (pending.isEmpty) return;
      await destination.batch((batch) {
        batch.insertAll(destination.appSettings, pending);
      });
      pending.clear();
    }

    Future<void> save(String key, DateTime changedAt) async {
      pending.add(
        AppSettingsCompanion.insert(
          key: '$_seedPrefix$key',
          value: changedAt.toUtc().toIso8601String(),
        ),
      );
      if (pending.length >= _batchSize) await flush();
    }

    for (final target in exportedTags.values) {
      final original = originalTags[target.id];
      if (original == null) continue;
      final originalKey = SyncKeys.normalizeName(original.name);
      final event = await sourceZone.run(
        () => originalEvents.latestFor('tag', originalKey),
      );
      final time = event != null && event.operation != SyncOperation.delete
          ? event.changedAt
          : original.createdAt;
      await save('tag_${target.id}', time);
    }

    for (final entry in exportedBooks.entries) {
      final target = entry.value;
      final original = originalBooks[entry.key];
      if (original == null) continue;
      final event = await sourceZone.run(
        () => originalEvents.latestFor('favorite', original.key),
      );
      final value = event == null ? null : _favoriteValue(event);
      // Older versions may only have a default false value. Publishing it would
      // clear a favorite explicitly set on a paired device after the export.
      if (!target.row.favorite && value != false) continue;
      await save(
        'favorite_${entry.key}',
        value == target.row.favorite ? event!.changedAt : _unknownTime,
      );
    }

    final links = await destination.select(destination.comicTags).get();
    for (final link in links) {
      final oldBook = originalBooks[link.comicId];
      final oldTag = originalTags[link.tagId];
      if (oldBook == null ||
          oldTag == null ||
          !exportedBooks.containsKey(link.comicId) ||
          !exportedTags.containsKey(link.tagId)) {
        continue;
      }
      final event = await sourceZone.run(
        () => originalEvents.latestFor(
          'comic_tag',
          SyncKeys.comicTagId(oldBook.key, oldTag.name),
        ),
      );
      final time =
          event != null &&
              event.operation != SyncOperation.delete &&
              event.payload['assigned'] != false
          ? event.changedAt
          : _unknownTime;
      await save('comic-tag_${link.comicId}_${link.tagId}', time);
    }
    await flush();
  });
});

/// Seed an activated library after it has obtained its own device identity.
/// A retry keeps edits already in the destination log and never republishes a
/// seed whose staged row was consumed in a committed transaction.
Future<void> seedManagedLibrarySyncMetadata({
  required AppDatabase database,
  required String deviceId,
}) => database.transaction(() async {
  final settings = database.appSettings;
  final pending = database.select(settings)
    ..where(
      (table) =>
          table.key.isBiggerOrEqualValue(_seedPrefix) &
          table.key.isSmallerThanValue(_seedEnd),
    )
    ..orderBy([(table) => OrderingTerm.asc(table.key)])
    ..limit(_batchSize);
  var rows = await pending.get();
  if (rows.isEmpty) return;

  final books = await _publicBooks(database);
  final tags = await _unambiguousTags(database);
  final links = {
    for (final link in await database.select(database.comicTags).get())
      (link.comicId, link.tagId),
  };
  final events = SyncEventLocalDataSource(database);
  while (rows.isNotEmpty) {
    for (final row in rows) {
      final changedAt = DateTime.tryParse(row.value);
      final entity = _currentEntity(
        row.key.substring(_seedPrefix.length),
        books,
        tags,
        links,
      );
      if (changedAt != null &&
          entity != null &&
          await events.latestFor(entity.type, entity.id) == null) {
        await events.insertEvent(
          SyncEvent(
            eventId: generateUuidV4(),
            deviceId: deviceId,
            entityType: entity.type,
            entityId: entity.id,
            operation: entity.type == 'favorite'
                ? SyncOperation.update
                : SyncOperation.create,
            timestamp: changedAt,
            payload: entity.payload,
          ),
        );
      }
    }
    await (database.delete(
      settings,
    )..where((table) => table.key.isIn(rows.map((row) => row.key)))).go();
    rows = await pending.get();
  }
});

typedef _PublicBook = ({String key, ComicRow row});
typedef _Entity = ({String type, String id, Map<String, dynamic> payload});

Future<Map<int, _PublicBook>> _publicBooks(AppDatabase database) async {
  final catalog = ManifestLibraryIndex(await database.comicDao.getAll());
  return {
    for (final key in catalog.visible)
      if (key.isNotEmpty && !key.contains('\x1f'))
        catalog.entries[key]!.id: (key: key, row: catalog.entries[key]!),
  };
}

Future<Map<int, TagRow>> _unambiguousTags(AppDatabase database) async {
  final byKey = <String, TagRow>{};
  final duplicates = <String>{};
  for (final tag in await database.select(database.tags).get()) {
    final key = SyncKeys.normalizeName(tag.name);
    if (key.isEmpty || key.contains('\x1f')) continue;
    if (byKey.containsKey(key)) duplicates.add(key);
    byKey[key] = tag;
  }
  return {
    for (final entry in byKey.entries)
      if (!duplicates.contains(entry.key)) entry.value.id: entry.value,
  };
}

bool? _favoriteValue(SyncEvent event) {
  if (event.operation == SyncOperation.delete) return false;
  final value = event.payload['favorite'];
  return value is bool ? value : null;
}

_Entity? _currentEntity(
  String key,
  Map<int, _PublicBook> books,
  Map<int, TagRow> tags,
  Set<(int, int)> links,
) {
  switch (key.split('_')) {
    case ['favorite', final comicId]:
      final book = books[int.tryParse(comicId)];
      if (book == null) return null;
      return (
        type: 'favorite',
        id: book.key,
        payload: {'favorite': book.row.favorite},
      );
    case ['tag', final tagId]:
      final tag = tags[int.tryParse(tagId)];
      if (tag == null) return null;
      return (
        type: 'tag',
        id: SyncKeys.normalizeName(tag.name),
        payload: {'name': tag.name},
      );
    case ['comic-tag', final comicId, final tagId]:
      final book = books[int.tryParse(comicId)];
      final tag = tags[int.tryParse(tagId)];
      if (book == null ||
          tag == null ||
          !links.contains((book.row.id, tag.id))) {
        return null;
      }
      return (
        type: 'comic_tag',
        id: SyncKeys.comicTagId(book.key, tag.name),
        payload: {
          'comicSyncKey': book.key,
          'tagName': tag.name,
          'assigned': true,
        },
      );
    default:
      return null;
  }
}
