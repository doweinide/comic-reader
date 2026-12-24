import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/uuid.dart';
import '../../data/local/sync_archive_identities.dart';
import '../../data/local/sync_comic_index.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/sync_keys.dart';
import 'archive_event_address.dart';
import 'manifest_builder.dart';
import 'sync_event_local_data_source.dart';

/// 收藏夹改名、删除及成员关系在同一时间线上解释。由调用方在事件事务内应用。
class CollectionSync {
  CollectionSync(this._db, this._eventStore, this._selfDeviceId);

  final AppDatabase _db;
  final SyncEventLocalDataSource _eventStore;
  final Future<String> Function() _selfDeviceId;

  /// Complete legacy history and restore links lost when a local book row
  /// disappeared. An acknowledged event can outlive its projected link.
  Future<void> backfill({void Function()? check}) => _db.transaction(() async {
    check?.call();
    await _eventStore.republishCollections();
    final folders = await _db.select(_db.collections).get();
    // Include tombstones for deleted folders and former members.
    await _eventStore.enrichCollectionArchiveEvents(check: check);
    if (folders.isEmpty) return;
    final table = _db.syncEvents;
    final history =
        await (_db.selectOnly(table, distinct: true)
              ..addColumns([table.entityId])
              ..where(table.entityType.equals('collection')))
            .get();
    final membershipHistory = await _eventStore.latestCollectionMemberships();
    final known = {
      for (final row in history) ('collection', row.read(table.entityId)!),
      for (final id in membershipHistory.keys) ('collection_comic', id),
    };
    String? self;
    Future<void> baseline(
      String type,
      String id,
      Map<String, dynamic> payload,
      DateTime time,
    ) async {
      if (!known.add((type, id))) return;
      check?.call();
      await _eventStore.insertEvent(
        SyncEvent(
          eventId: generateUuidV4(),
          deviceId: self ??= await _selfDeviceId(),
          entityType: type,
          entityId: id,
          timestamp: time,
          operation: SyncOperation.create,
          payload: {...payload, 'changedAt': time.toUtc().toIso8601String()},
        ),
      );
    }

    final names = <int, String>{};
    for (final folder in folders) {
      names[folder.id] = folder.name;
      await baseline('collection', SyncKeys.normalizeName(folder.name), {
        'name': folder.name,
      }, folder.createdAt);
    }
    final members = await _db.select(_db.collectionComics).get();
    if (members.isEmpty && membershipHistory.isEmpty) return;
    final all = await _db.comicDao.getAll();
    final books = ManifestLibraryIndex(all);
    final publicKeys = {
      for (final key in books.visible) books.entries[key]!.id: key,
    };
    SyncArchiveIdentities? archives;
    final time = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final projected = <String>{};
    for (final member in members) {
      final key = publicKeys[member.comicId];
      final name = names[member.collectionId];
      if (name == null || key == null) continue;
      final id = SyncKeys.collectionComicId(name, key);
      projected.add(id);
      if (known.contains(('collection_comic', id))) continue;
      archives ??= await SyncArchiveIdentities.load(_db);
      await baseline('collection_comic', id, {
        'collectionName': name,
        'comicSyncKey': key,
        'member': true,
        archiveDigestField: ?archives.byComicKey[key]?.digest,
      }, time);
    }
    // Work from the current winners, including legacy filename-only events.
    // Reuse normal application for renames, removals and generation checks.
    for (final event in membershipHistory.values) {
      if (event.operation == SyncOperation.delete ||
          event.payload['member'] == false ||
          projected.contains(event.entityId)) {
        continue;
      }
      final key =
          event.payload['comicSyncKey'] ?? event.entityId.split('\x1f').last;
      if (!books.visible.contains(key)) continue;
      final proof = event.payload[archiveDigestField];
      if (proof != null) {
        archives ??= await SyncArchiveIdentities.load(_db);
        if (archives.byComicKey[key]?.digest != proof) continue;
      }
      check?.call();
      final restored = await applyMembership(
        event,
        matchedBook: books.entries[key]!,
        reportConflicts: false,
      );
      if (restored) {
        await _eventStore.resolveConflict(event.entityType, event.entityId);
      }
    }
  });

  // ---- collection：创建 Merge / 删除 Tombstone ----

  Future<Set<String>> aliasesFor(String name) async {
    final aliases = {name};
    final remaining = [name];
    while (remaining.isNotEmpty) {
      final current = remaining.removeLast();
      for (final event in await _eventStore.collectionChanges(current)) {
        if (event.operation != SyncOperation.update) continue;
        final previous = event.payload['previousName'];
        final next = event.payload['name'];
        final other = previous == current ? next : previous;
        if (other is String && aliases.add(other)) remaining.add(other);
      }
    }
    return aliases;
  }

  // 从事件产生时使用的名称沿之后的改名找到现名。删除会终止这一代
  // 收藏夹；随后重用相同名字的新夹不能接收旧夹的成员。
  Future<String?> _liveCollectionName(
    String name,
    SyncEvent change, {
    List<SyncEvent>? firstHistory,
  }) async {
    while (true) {
      final history = firstHistory ?? await _eventStore.collectionChanges(name);
      firstHistory = null;
      SyncEvent? departure;
      for (final later in history) {
        if (SyncEvent.compareChanges(later, change) <= 0) continue;
        if (later.payload['previousName'] == name) {
          departure = later;
        } else if (departure != null) {
          // 源名已释放；后续对该名字的操作属于另一代。
          break;
        } else if (later.operation == SyncOperation.delete) {
          return null;
        }
      }
      if (departure == null) return name;
      name = departure.payload['name'] as String;
      change = departure;
    }
  }

  Future<bool> applyCollection(SyncEvent event) async {
    final name = event.payload['name'] as String? ?? event.entityId;
    final previousName = event.payload['previousName'];
    final targetHistory = await _eventStore.collectionChanges(
      name,
      excludeEventId: event.eventId,
    );
    final latestTarget = targetHistory.lastOrNull;
    if (event.operation == SyncOperation.delete) {
      if (latestTarget != null &&
          SyncEvent.compareChanges(latestTarget, event) > 0) {
        await _eventStore.logEventConflict(
          event,
          'local_wins',
          '集合删除被更新的本地操作覆盖',
        );
        return false;
      }
      var collection = await _db.collectionDao.getByName(name);
      // A later deletion of the old name also wins against a concurrent
      // rename already projected on this device, unless that name was reused.
      if (collection == null && latestTarget?.payload['previousName'] == name) {
        final renamed = latestTarget!.payload['name'] as String;
        final current = await _liveCollectionName(renamed, latestTarget);
        if (current != null) {
          final latest = (await _eventStore.collectionChanges(
            current,
          )).lastOrNull;
          if (latest == null || SyncEvent.compareChanges(latest, event) <= 0) {
            collection = await _db.collectionDao.getByName(current);
          }
        }
      }
      if (collection == null) return false;
      await _db.collectionDao.remove(collection.id);
      return true;
    }

    final currentName = await _liveCollectionName(name, event);
    if (currentName == null) {
      await _eventStore.logEventConflict(event, 'local_wins', '保留较新的收藏夹删除');
      return false;
    }
    final existing = await _db.collectionDao.getByName(currentName);
    if (event.operation != SyncOperation.update ||
        previousName is! String ||
        previousName == name) {
      if (currentName != name || existing != null) return false;
      await _db.collectionDao.insert(
        CollectionsCompanion.insert(
          name: name,
          createdAt: Value(event.changedAt),
        ),
      );
      return true;
    }
    final sourceHistory = await _eventStore.collectionChanges(
      previousName,
      excludeEventId: event.eventId,
    );
    final latestSource = sourceHistory.lastOrNull;
    final sourceHasChanged =
        latestSource != null &&
        SyncEvent.compareChanges(latestSource, event) > 0;
    final targetWasCreatedLater =
        latestTarget?.operation == SyncOperation.create &&
        SyncEvent.compareChanges(latestTarget!, event) > 0;
    if (sourceHasChanged || targetWasCreatedLater) {
      await _eventStore.logEventConflict(
        event,
        'local_wins',
        '旧名或目标名称已有更新的变更，保留当前收藏夹',
      );
      return false;
    }

    var source = await _db.collectionDao.getByName(previousName);
    // 两端从同一个旧名各自改名，获胜事件接管较早的名字，保留当地独有归属。
    if (source == null &&
        latestSource?.payload['previousName'] == previousName) {
      final other = latestSource!;
      final otherName = other.payload['name'] as String;
      final last = (await _eventStore.collectionChanges(otherName)).lastOrNull;
      if (last?.eventId == other.eventId) {
        source = await _db.collectionDao.getByName(otherName);
      }
    }
    if (source == null) {
      if (existing != null) return false;
      await _db.collectionDao.insert(
        CollectionsCompanion.insert(
          name: currentName,
          createdAt: Value(event.changedAt),
        ),
      );
    } else if (existing == null) {
      await _db.collectionDao.rename(source.id, currentName);
    } else if (source.id != existing.id) {
      // 两端已分别创建同名收藏夹，合并各自在本机的归属，再清理旧名。
      await _db.customUpdate(
        'INSERT OR IGNORE INTO collection_comics(collection_id, comic_id) '
        'SELECT ?, comic_id FROM collection_comics WHERE collection_id = ?',
        variables: [Variable.withInt(existing.id), Variable.withInt(source.id)],
        updates: {_db.collectionComics},
      );
      await _db.collectionDao.remove(source.id);
    }
    return true;
  }

  // ---- collection_comic：成员 Merge / 移除 Tombstone ----

  Future<String?> _memberCollectionName(String name, SyncEvent member) async {
    final history = await _eventStore.collectionChanges(name);
    final current = await _liveCollectionName(
      name,
      member,
      firstHistory: history,
    );
    if (current != name) return current;
    for (final preceding in history.reversed) {
      if (SyncEvent.compareChanges(preceding, member) > 0) continue;
      if (preceding.operation == SyncOperation.delete) return null;
      final renamed = preceding.payload['name'];
      if (preceding.payload['previousName'] == name &&
          renamed is String &&
          renamed != name) {
        // An offline peer may still use the old name after a rename. A
        // subsequent collection reusing that name has a different history.
        return _liveCollectionName(renamed, preceding);
      }
      break;
    }
    return current;
  }

  Future<bool> applyMembership(
    SyncEvent event, {
    ComicRow? matchedBook,
    bool reportConflicts = true,
  }) async {
    final member =
        event.payload['member'] as bool? ??
        event.operation != SyncOperation.delete;
    final parts = event.entityId.split('\x1f');
    final collectionName =
        event.payload['collectionName'] as String? ??
        (parts.length == 2 ? parts.first : event.entityId);
    final current = await _memberCollectionName(collectionName, event);
    if (current == null) {
      await _eventStore.resolveConflict(event.entityType, event.entityId);
      return false;
    }
    var collection = await _db.collectionDao.getByName(current);
    if (collection == null && current == collectionName) {
      // 并发改名中，较早名字的成员记录可能晚于胜出的改名才送达。
      final rename = (await _eventStore.collectionChanges(
        collectionName,
      )).lastOrNull;
      if (rename?.payload['previousName'] case final String oldName) {
        final startName = oldName == collectionName
            ? rename!.payload['name'] as String
            : oldName;
        final winner = await _liveCollectionName(startName, rename!);
        if (winner != null && winner != collectionName && winner != oldName) {
          collection = await _db.collectionDao.getByName(winner);
        }
      }
    }
    if (collection == null) {
      if (reportConflicts) {
        await _eventStore.logEventConflict(event, 'skipped', '本地无此集合');
      }
      return false;
    }
    final key =
        event.payload['comicSyncKey'] as String? ??
        (parts.length == 2 ? parts.last : event.entityId);
    final comic =
        matchedBook ?? await SyncComicIndex.find(_db, key, unique: true);
    if (comic == null ||
        comic.isPrivate ||
        !await _eventStore.archiveEventApplicable(event)) {
      if (reportConflicts) {
        await _eventStore.logEventConflict(event, 'skipped', '漫画来源尚未唯一匹配');
      }
      return false;
    }

    final localComicKey = SyncKeys.comicSyncKey(comic.sourcePath);
    final identities = {
      event.entityId,
      for (final alias in await aliasesFor(collection.name))
        SyncKeys.collectionComicId(alias, localComicKey),
    };
    for (final key in identities) {
      final latest = await _eventStore.latestFor(
        'collection_comic',
        key,
        excludeEventId: event.eventId,
        archiveIdentityKnown: event.payload[archiveDigestField] is String,
        localArchiveDigest: event.payload[archiveDigestField] as String?,
      );
      if (latest != null && SyncEvent.compareChanges(latest, event) > 0) {
        final latestName =
            latest.payload['collectionName'] as String? ??
            key.split('\x1f').first;
        if (key == event.entityId ||
            await _memberCollectionName(latestName, latest) ==
                collection.name) {
          if (reportConflicts) {
            await _eventStore.logEventConflict(
              event,
              'local_wins',
              '保留较新的收藏夹成员关系',
            );
          }
          return false;
        }
      }
    }
    final table = _db.collectionComics;
    final exists =
        await (_db.selectOnly(table)
              ..addColumns([table.comicId])
              ..where(
                table.collectionId.equals(collection.id) &
                    table.comicId.equals(comic.id),
              ))
            .getSingleOrNull() !=
        null;
    if (member == exists) return false;
    if (member) {
      await _db.collectionDao.addComic(collection.id, comic.id);
      return true;
    }
    await _db.collectionDao.removeComic(collection.id, comic.id);
    return true;
  }
}
