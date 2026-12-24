import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/extensions/json1.dart';
import 'package:crypto/crypto.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/entities/sync_event_page.dart';
import '../../domain/entities/sync_selection.dart';
import '../../../../core/utils/uuid.dart';
import '../../domain/sync_keys.dart';
import 'privacy_placement_store.dart';
import '../../data/local/keys/sync_storage_keys.dart';
import '../../data/local/sync_archive_identities.dart';
import '../../data/local/sync_comic_index.dart';
import '../../protocol/sync_protocol.dart';
import 'archive_event_address.dart';
import 'manifest_builder.dart';

/// Sync 本地数据源：事件日志 / 游标 / 冲突（Phase 9）
///
/// 事件日志（sync_events）同时充当：
/// - Outbox：本地变更待推送（离线队列）
/// - 去重记录：收到重复 eventId 直接跳过
/// - LWW 比较依据：实体最新事件时间戳
class SyncEventLocalDataSource {
  static const _generationKey = SyncStorageKeys.eventPageGeneration;
  static String _pageCursorKey(String peerId, bool outgoing, String? scope) =>
      SyncStorageKeys.eventPageCursor(peerId, outgoing: outgoing, scope: scope);

  Future<String> _pageGeneration(
    Set<String> publicKeys, {
    Set<String>? settingKeys,
  }) => _db.transaction(() async {
    final sorted = publicKeys.toList()..sort();
    final visibility = settingKeys == null
        ? sorted
        : [sorted, settingKeys.toList()..sort()];
    final fingerprint = sha256
        .convert(utf8.encode(jsonEncode(visibility)))
        .toString();
    final suffix = settingKeys == null ? '' : '.reader-settings';
    final generationKey = '$_generationKey$suffix';
    final publicKeysKey = '${SyncStorageKeys.eventPagePublicKeys}$suffix';
    final saved = await _db.appSettingDao.get(generationKey);
    final priorKeys = await _db.appSettingDao.get(publicKeysKey);
    if (saved != null && priorKeys == fingerprint) return saved;
    final created = generateUuidV4();
    await _db.appSettingDao.set(generationKey, created);
    await _db.appSettingDao.set(publicKeysKey, fingerprint);
    return created;
  });

  Future<String?> pageCursor(
    String peerId, {
    required bool outgoing,
    String? scope,
  }) => _db.appSettingDao.get(_pageCursorKey(peerId, outgoing, scope));
  Future<void> savePageCursor(
    String peerId,
    String cursor, {
    required bool outgoing,
    String? scope,
  }) => _db.appSettingDao.set(_pageCursorKey(peerId, outgoing, scope), cursor);
  Future<void> resetPageCursors(String peerId, {String? scope}) async {
    await _db.appSettingDao.remove(_pageCursorKey(peerId, false, scope));
    await _db.appSettingDao.remove(_pageCursorKey(peerId, true, scope));
  }

  /// 清日志必须旋转 generation，禁止旧游标将复用的 SQLite rowid 误当已读。
  Future<void> clearEvents() async {
    await _db.transaction(() async {
      // Placement decisions remain authoritative when offline peers reconnect.
      await (_db.delete(_db.syncEvents)..where(
            (row) => row.entityType.equals(PrivacyPlacementStore.type).not(),
          ))
          .go();
      await (_db.delete(_db.appSettings)..where(
            (t) => FunctionCallExpression<String>('substr', [
              t.key,
              const Constant(1),
              const Constant(16),
            ]).equals('sync_event_page_'),
          ))
          .go();
      await _db.appSettingDao.set(_generationKey, generateUuidV4());
      await _db.appSettingDao.remove('$_generationKey.reader-settings');
    });
  }

  /// SQLite rowid 是本库接收顺序，不受事件来源时钟或秒级时间精度影响。
  /// 过滤前推进原始行号，整页隐私/未知事件也不会饿死后面的公开项。
  Future<SyncEventPage> shareableEventPage({
    String? cursor,
    String? excludeDeviceId,
    int limit = 200,
    Set<String>? entityTypes,
  }) async {
    final selected = entityTypes == null
        ? SyncSelection.all.negotiatedEntityTypes
        : Set<String>.of(
            entityTypes.intersection(SyncSelection.supportedContent),
          );
    final scope = SyncSelection.negotiatedScope(selected);
    final (publicKeys, settingKeys) = await _publicComicKeys(
      readerSettings: selected.any(SyncSelection.readerSettingTypes.contains),
    );
    final generation = await _pageGeneration(
      publicKeys,
      settingKeys: settingKeys,
    );
    var after = 0;
    if (cursor != null && cursor.isNotEmpty) {
      if (cursor.length > 1024) throw const FormatException('同步游标无效');
      final value = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(cursor))),
      );
      if (value is! Map ||
          value['generation'] is! String ||
          value['sequence'] is! int ||
          (value['sequence'] as int) < 0 ||
          (value['scope'] != null && value['scope'] is! String)) {
        throw const FormatException('同步游标无效');
      }
      if (value['generation'] == generation && value['scope'] == scope) {
        after = value['sequence'] as int;
      }
    }
    final size = limit.clamp(1, 1000);
    final events = <SyncEvent>[];
    SyncArchiveIdentities? archives;
    Set<String>? pendingArchives;
    var encodedBytes = 4096;
    var byteLimitReached = false;
    var exhausted = false;
    var scanned = 0;
    // 小批次读取，避免 LIMIT 200 先把两百张截图 JSON 全部物化到内存。
    while (scanned < size && !byteLimitReached) {
      final batchSize = (size - scanned).clamp(1, 16);
      final rows = await _db
          .customSelect(
            'SELECT rowid AS event_sequence, * FROM sync_events WHERE rowid > ? ORDER BY rowid ASC LIMIT ?',
            variables: [Variable.withInt(after), Variable.withInt(batchSize)],
            readsFrom: {_db.syncEvents},
          )
          .get();
      for (final row in rows) {
        var event = _toEntity(_db.syncEvents.map(row.data));
        if (event.deviceId != excludeDeviceId &&
            event.acceptedBy(selected) &&
            _shareable(event, publicKeys, settingKeys)) {
          if (archiveEventTypes.contains(event.entityType)) {
            pendingArchives ??= await pendingArchiveEventIds();
            archives ??= await SyncArchiveIdentities.load(_db);
            final verified = pendingArchives.contains(event.eventId)
                ? null
                : verifiedArchiveEvent(event, archives);
            if (verified == null) {
              after = row.read<int>('event_sequence');
              scanned++;
              continue;
            }
            event = verified;
          }
          final bytes =
              utf8.encode(jsonEncode(SyncProtocol.eventToJson(event))).length +
              1;
          if (bytes + 4096 > SyncEventPage.maxEncodedBytes) {
            throw const FormatException('单条同步事件超过 8 MiB');
          }
          // Leave the next event's rowid unacknowledged when the page is full.
          // A single legal large event must still advance instead of producing
          // an empty page forever.
          if (events.isNotEmpty &&
              encodedBytes + bytes > SyncEventPage.targetEncodedBytes) {
            byteLimitReached = true;
            break;
          }
          events.add(event);
          encodedBytes += bytes;
        }
        after = row.read<int>('event_sequence');
        scanned++;
      }
      if (rows.length < batchSize) {
        exhausted = true;
        break;
      }
    }
    final hasMore =
        byteLimitReached ||
        (!exhausted &&
            (await _db
                    .customSelect(
                      'SELECT 1 FROM sync_events WHERE rowid > ? LIMIT 1',
                      variables: [Variable.withInt(after)],
                      readsFrom: {_db.syncEvents},
                    )
                    .get())
                .isNotEmpty);
    return SyncEventPage(
      events: events,
      hasMore: hasMore,
      allowedEntityTypes: Set.unmodifiable(selected),
      nextCursor: base64Url.encode(
        utf8.encode(
          jsonEncode({
            'generation': generation,
            'sequence': after,
            'scope': ?scope,
          }),
        ),
      ),
    );
  }

  SyncEventLocalDataSource(this._db);

  final AppDatabase _db;

  SyncEventDao get _eventDao => _db.syncEventDao;
  SyncCursorDao get _cursorDao => _db.syncCursorDao;
  SyncConflictDao get _conflictDao => _db.syncConflictDao;

  // ---------------- 事件（Row ↔ Entity） ----------------

  SyncEvent _toEntity(SyncEventRow row) {
    final payload = SyncProtocol.decodeJson(row.payload);
    final progressTime = row.entityType == 'reading_progress'
        ? payload['changedAt']
        : null;
    return SyncEvent(
      eventId: row.eventId,
      deviceId: row.deviceId,
      entityType: row.entityType,
      entityId: row.entityId,
      operation: _operationOf(row.operation),
      timestamp:
          (progressTime is String ? DateTime.tryParse(progressTime) : null) ??
          row.timestamp,
      version: row.version,
      payload: payload,
    );
  }

  static SyncOperation _operationOf(String name) {
    for (final op in SyncOperation.values) {
      if (op.name == name) return op;
    }
    return SyncOperation.update;
  }

  /// 幂等写入事件（eventId 已存在时忽略）
  ///
  /// 返回是否真正写入（false = 重复事件被去重）。
  Future<bool> insertEvent(SyncEvent event) async {
    if (await _eventDao.exists(event.eventId)) return false;
    if (utf8.encode(jsonEncode(SyncProtocol.eventToJson(event))).length + 4096 >
        SyncEventPage.maxEncodedBytes) {
      throw const FormatException('单条同步事件超过 8 MiB');
    }
    // Drift dates have second precision. Keep the original operation time in
    // the payload when this device forwards an event from the stored log.
    final precise = const {
      'reading_progress',
      'favorite',
      'tag',
      'comic_tag',
    }.contains(event.entityType);
    final changedAt = precise ? event.changedAt : event.timestamp;
    final payload = precise
        ? {...event.payload, 'changedAt': changedAt.toUtc().toIso8601String()}
        : event.payload;
    await _eventDao.insertIgnore(
      SyncEventsCompanion.insert(
        eventId: event.eventId,
        deviceId: event.deviceId,
        entityType: event.entityType,
        entityId: event.entityId,
        operation: event.operation.name,
        timestamp: changedAt,
        version: Value(event.version),
        payload: Value(SyncProtocol.encodeJson(payload)),
      ),
    );
    return true;
  }

  Future<bool> remoteWinsLww(SyncEvent event) async {
    final latest = await latestFor(
      event.entityType,
      event.entityId,
      excludeEventId: event.eventId, // 排除事件自身（已先落库去重）
      archiveIdentityKnown: event.payload[archiveDigestField] is String,
      localArchiveDigest: event.payload[archiveDigestField] is String
          ? event.payload[archiveDigestField] as String
          : null,
    );
    return latest == null || SyncEvent.compareChanges(event, latest) > 0;
  }

  Future<void> logEventConflict(
    SyncEvent event,
    String resolution,
    String detail,
  ) => logConflict(
    entityType: event.entityType,
    entityId: event.entityId,
    resolution: resolution,
    detail: detail,
  );

  Future<bool> exists(String eventId) => _eventDao.exists(eventId);

  /// Publish collection history once beyond the previous sequence. Old peers
  /// may have acknowledged it without materializing the folder or its links.
  /// Keep event IDs, timestamps and relative order, including deletions.
  Future<void> republishCollections() async {
    if (await _db.appSettingDao.get(SyncStorageKeys.collectionReplay) != null) {
      return;
    }
    await _db.customUpdate(
      'UPDATE sync_events SET rowid = rowid + (SELECT MAX(rowid) FROM sync_events) '
      "WHERE entity_type IN ('collection', 'collection_comic')",
      updates: {_db.syncEvents},
    );
    await _db.appSettingDao.set(SyncStorageKeys.collectionReplay, '1');
  }

  /// Existing peer cursors may already have acknowledged progress under the
  /// source filename. Move only the latest local position/tombstone for each
  /// indexed archive past those cursors, preserving its mutation identity.
  Future<void> republishArchiveProgress(
    String deviceId, {
    void Function()? check,
  }) async {
    final key = SyncStorageKeys.archiveProgressReplay;
    if (await _db.appSettingDao.get(key) != null) return;
    final events = _db.syncEvents;
    final query = _db.selectOnly(events, distinct: true)
      ..addColumns([events.entityId])
      ..where(
        events.entityType.equals('reading_progress') &
            events.deviceId.equals(deviceId),
      );
    final keys = await query.map((row) => row.read(events.entityId)!).get();
    final archives = keys.isEmpty
        ? null
        : await SyncArchiveIdentities.load(_db);
    for (final comicKey in keys) {
      if (archives == null || !archives.byComicKey.containsKey(comicKey)) {
        continue;
      }
      check?.call();
      final latest = await latestFor(
        'reading_progress',
        comicKey,
        archiveIdentityKnown: true,
        localArchiveDigest: archives.byComicKey[comicKey]?.digest,
      );
      if (latest == null || latest.deviceId != deviceId) continue;
      final enriched = verifiedArchiveEvent(latest, archives);
      if (enriched?.payload[archiveDigestField] == null) continue;
      await _db.customUpdate(
        'UPDATE sync_events SET rowid=(SELECT MAX(rowid)+1 FROM sync_events), payload=? WHERE event_id=?',
        variables: [
          Variable.withString(jsonEncode(enriched!.payload)),
          Variable.withString(latest.eventId),
        ],
        updates: {_db.syncEvents},
      );
    }
    await _db.appSettingDao.set(key, '1');
  }

  Future<SyncEvent?> collectionEventForReplay(SyncEvent received) async {
    final stored = await (_db.select(
      _db.syncEvents,
    )..where((row) => row.eventId.equals(received.eventId))).getSingleOrNull();
    if (stored == null ||
        stored.entityType != received.entityType ||
        stored.entityId != received.entityId ||
        stored.deviceId != received.deviceId ||
        stored.operation != received.operation.name ||
        stored.version != received.version) {
      return null;
    }
    return _toEntity(stored);
  }

  Future<Map<String, SyncEvent>> latestCollectionMemberships() async {
    final rows =
        await (_db.select(_db.syncEvents)..where(
              (row) =>
                  row.entityType.equals('collection_comic') &
                  notPendingArchiveRow(row),
            ))
            .get();
    final latest = <String, SyncEvent>{};
    SyncArchiveIdentities? archives;
    for (final row in rows) {
      final event = _toEntity(row);
      if (event.payload.containsKey(archiveDigestField) &&
          !archiveEventMatches(
            event,
            archives ??= await SyncArchiveIdentities.load(_db),
          )) {
        continue;
      }
      final previous = latest[event.entityId];
      if (previous == null || SyncEvent.compareChanges(previous, event) < 0) {
        latest[event.entityId] = event;
      }
    }
    return latest;
  }

  static final _sha256 = RegExp(r'^[0-9a-f]{64}$');
  String _pendingArchivePrefix(String digest) =>
      '${SyncStorageKeys.pendingArchiveEvent}$digest:';

  SimpleSelectStatement<$AppSettingsTable, AppSettingRow>
  _pendingArchiveRows() {
    final settings = _db.appSettings;
    const prefix = SyncStorageKeys.pendingArchiveEvent;
    return _db.select(settings)
      ..where((row) => row.key.isBetweenValues(prefix, '$prefix\u{10ffff}'));
  }

  Future<Set<String>> pendingArchiveEventIds() async => {
    for (final row in await _pendingArchiveRows().get()) row.value,
  };

  /// Pending mutations cannot win against a local edition by timestamp.
  /// Project only IDs from the existing indexed pending range, not payloads.
  Expression<bool> notPendingArchiveRow($SyncEventsTable row) {
    final settings = _db.appSettings;
    const prefix = SyncStorageKeys.pendingArchiveEvent;
    final pending = _db.selectOnly(settings)
      ..addColumns([settings.value])
      ..where(settings.key.isBetweenValues(prefix, '$prefix\u{10ffff}'));
    return row.eventId.isInQuery(pending).not();
  }

  Future<bool> archiveEventApplicable(
    SyncEvent event, {
    SyncArchiveIdentities? archives,
  }) async {
    if (!event.payload.containsKey(archiveDigestField)) return true;
    final proof = event.payload[archiveDigestField];
    if (proof is! String ||
        !_sha256.hasMatch(proof) ||
        await isPendingArchiveEvent(event)) {
      return false;
    }
    return archiveEventMatches(
      event,
      archives ??
          await SyncArchiveIdentities.load(
            _db,
            digest: proof,
            originalKey: archiveComicKeyOf(event),
          ),
    );
  }

  Future<bool> isPendingArchiveEvent(SyncEvent event) async {
    final digest = event.payload[archiveDigestField];
    return digest is String &&
        await _db.appSettingDao.get(
              '${_pendingArchivePrefix(digest)}${event.eventId}',
            ) !=
            null;
  }

  Future<bool> hasPendingArchiveEvents([String? digest]) async {
    final prefix = digest == null
        ? SyncStorageKeys.pendingArchiveEvent
        : _pendingArchivePrefix(digest);
    final settings = _db.appSettings;
    final pending = _db.selectOnly(settings)
      ..addColumns([settings.key])
      ..where(settings.key.isBetweenValues(prefix, '$prefix\u{10ffff}'))
      ..limit(1);
    return await pending.getSingleOrNull() != null;
  }

  Future<void> _updateAddress(SyncEvent event, {bool republish = false}) async {
    if (republish) {
      // Peers may have advanced past a quarantined row. Publish the same
      // mutation beyond their cursor once it has a verified local address.
      await _db.customUpdate(
        'UPDATE sync_events SET rowid=(SELECT MAX(rowid)+1 FROM sync_events), '
        'entity_id=?, payload=? WHERE event_id=?',
        variables: [
          Variable.withString(event.entityId),
          Variable.withString(jsonEncode(event.payload)),
          Variable.withString(event.eventId),
        ],
        updates: {_db.syncEvents},
      );
      return;
    }
    await (_db.update(
      _db.syncEvents,
    )..where((row) => row.eventId.equals(event.eventId))).write(
      SyncEventsCompanion(
        entityId: Value(event.entityId),
        payload: Value(jsonEncode(event.payload)),
      ),
    );
  }

  /// Bind a verified archive to the receiving device's log and business rows
  /// in the same transaction. Keep the original mutation and its ordering.
  Future<SyncEvent?> recordArchiveEvent(SyncEvent wire) async {
    final digest = wire.payload[archiveDigestField];
    if (digest is! String || !_sha256.hasMatch(digest)) {
      if (wire.payload.containsKey(archiveDigestField) ||
          wire.entityType == 'collection_comic') {
        return null;
      }
      return await insertEvent(wire) ? wire : null;
    }
    final old = await (_db.select(
      _db.syncEvents,
    )..where((row) => row.eventId.equals(wire.eventId))).getSingleOrNull();
    if (old != null &&
        (old.entityType != wire.entityType ||
            old.deviceId != wire.deviceId ||
            old.operation != wire.operation.name ||
            old.version != wire.version)) {
      return null;
    }
    // A repeated pre-upgrade event may already have been acknowledged under
    // a missing archive name. Only borrow its hint; retain the stored mutation.
    final stored = old == null ? null : _toEntity(old);
    final storedDigest = stored?.payload[archiveDigestField];
    if (storedDigest != null && storedDigest != digest) return null;
    final membership = wire.entityType == 'collection_comic';
    if (stored != null && stored.entityId != wire.entityId) {
      // A sender may consolidate its two copies after the old address was
      // acknowledged. Keep the stored mutation and its original ordering.
      final sameItem = membership
          ? stored.payload['collectionName'] == wire.payload['collectionName']
          : stored.payload['page'] == wire.payload['page'] &&
                stored.payload['entryId'] == wire.payload['entryId'];
      if (!sameItem || await targetsPrivateComic(stored)) return null;
    }
    var event = stored == null ? wire : withArchiveDigest(stored, digest);
    final original = event.entityType == 'reading_progress'
        ? event.entityId
        : event.payload['comicSyncKey'];
    if (original is! String) return null;
    final index = await SyncArchiveIdentities.load(
      _db,
      digest: digest,
      originalKey: original,
    );
    if (stored != null &&
        stored.entityId != wire.entityId &&
        storedDigest == null &&
        index.allComicKeys.contains(original) &&
        index.byComicKey[original]?.digest != digest) {
      return null;
    }
    final alias = index.byDigest[digest];
    final pendingKey = '${_pendingArchivePrefix(digest)}${event.eventId}';
    final wasPending = old != null && await isPendingArchiveEvent(event);
    if (alias != null) {
      event = readdressArchiveEvent(
        event,
        comicKey: alias.comicKey,
        chapterKey: alias.chapterKey,
      );
      if (wasPending) {
        await _db.appSettingDao.remove(pendingKey);
      }
    } else {
      if (!wasPending) {
        await _db.appSettingDao.set(pendingKey, event.eventId);
      }
      if (old == null) {
        await insertEvent(event);
      } else if (storedDigest == null) {
        await _updateAddress(event);
      }
      if (!wasPending && index.allComicKeys.contains(original)) {
        await logConflict(
          entityType: event.entityType,
          entityId: event.entityId,
          resolution: 'skipped',
          detail: '漫画内容摘要尚未唯一匹配，阅读数据已暂存',
        );
      }
      // Applies equally to creates, updates, deletes and legacy page marks.
      return null;
    }
    if (old == null) {
      return await insertEvent(event) ? event : null;
    }
    if (old.entityId == event.entityId) {
      if (event.entityType == 'reading_progress' &&
          stored?.payload['chapterSortKey'] !=
              event.payload['chapterSortKey']) {
        await _updateAddress(event, republish: wasPending);
        return event;
      }
      if (storedDigest != digest || wasPending) {
        await _updateAddress(event, republish: wasPending);
      }
      return membership || wasPending ? event : null;
    }
    await _updateAddress(event, republish: wasPending);
    await _clearObsoleteSkippedAddress(old.entityId, event);
    return event;
  }

  Future<void> _clearObsoleteSkippedAddress(
    String previous,
    SyncEvent event,
  ) async {
    if (previous == event.entityId) return;
    final history = _db.syncEvents;
    final stillUsed =
        await (_db.selectOnly(history)
              ..addColumns([history.eventId])
              ..where(
                history.entityType.equals(event.entityType) &
                    history.entityId.equals(previous),
              )
              ..limit(1))
            .getSingleOrNull();
    if (stillUsed != null) return;
    await (_db.delete(_db.syncConflicts)..where(
          (c) =>
              c.entityType.equals(event.entityType) &
              c.entityId.equals(previous) &
              c.resolution.equals('skipped'),
        ))
        .go();
  }

  /// Old peers may already have acknowledged these event IDs before they
  /// carried archive proofs. Append only the enriched rows past their cursors.
  /// Keep the event ID, change time and tombstone intact, even if the row being
  /// enriched was the last row in the log.
  Future<void> enrichCollectionArchiveEvents({void Function()? check}) async {
    final rows = await _db.customSelect(r"""
      SELECT * FROM sync_events WHERE entity_type = 'collection_comic'
        AND json_extract(payload, '$.archiveSha256') IS NULL
    """).get();
    if (rows.isEmpty) return;
    final index = await SyncArchiveIdentities.load(_db);
    for (final row in rows) {
      final event = _toEntity(_db.syncEvents.map(row.data));
      final archive = index.byComicKey[event.payload['comicSyncKey']];
      if (archive == null || event.payload['collectionName'] is! String) {
        continue;
      }
      check?.call();
      final payload = withArchiveDigest(event, archive.digest).payload;
      await _db.customUpdate(
        'UPDATE sync_events SET rowid=(SELECT MAX(rowid)+1 FROM sync_events), '
        'payload=? WHERE event_id=?',
        variables: [
          Variable.withString(jsonEncode(payload)),
          Variable.withString(event.eventId),
        ],
        updates: {_db.syncEvents},
      );
    }
  }

  /// Source registration may follow metadata arrival. The pending index only
  /// references unresolved events, avoiding a JSON scan of all bookmark blobs.
  Future<List<SyncEvent>> bindPendingArchiveEvents(
    String comicKey, {
    String? chapterKey,
  }) async {
    if (!await hasPendingArchiveEvents()) return const [];
    final settings = _db.appSettings;
    final index = await SyncArchiveIdentities.load(_db);
    final archive = index.byComicKey[comicKey];
    if (archive == null ||
        (chapterKey != null && archive.chapterKey != chapterKey)) {
      return const [];
    }
    final start = _pendingArchivePrefix(archive.digest);
    final events = _db.syncEvents;
    final entries = await (_db.select(settings).join([
      innerJoin(events, events.eventId.equalsExp(settings.value)),
    ])..where(settings.key.isBetweenValues(start, '$start\u{10ffff}'))).get();
    final members = <SyncEvent>[];
    for (final entry in entries) {
      final event = _toEntity(entry.readTable(events));
      final original = event.entityType == 'reading_progress'
          ? event.entityId
          : event.payload['comicSyncKey'];
      final membership = event.entityType == 'collection_comic';
      if (original != comicKey && await targetsPrivateComic(event)) {
        continue;
      }
      final bound = readdressArchiveEvent(
        event,
        comicKey: comicKey,
        chapterKey: archive.chapterKey,
      );
      await _updateAddress(bound, republish: true);
      await _clearObsoleteSkippedAddress(event.entityId, bound);
      if (membership) members.add(bound);
      await _db.appSettingDao.remove(entry.readTable(settings).key);
    }
    return members;
  }

  /// 增量读取（Push 选择 / Pull 响应共用）
  Future<List<SyncEvent>> eventsSince(
    DateTime? since, {
    String? excludeDeviceId,
    int limit = 200,
    Set<String>? entityTypes,
  }) async {
    if (entityTypes == null) {
      return (await _eventDao.eventsSince(
        since,
        excludeDeviceId: excludeDeviceId,
        limit: limit,
      )).map(_toEntity).toList();
    }
    final selected = entityTypes.intersection(SyncSelection.allEntityTypes);
    if (selected.isEmpty) return const [];
    final query = _db.select(_db.syncEvents)
      ..where((t) {
        var predicate = t.entityType.isIn(selected);
        if (since != null) {
          predicate = predicate & t.timestamp.isBiggerThanValue(since);
        }
        if (excludeDeviceId != null) {
          predicate = predicate & t.deviceId.equals(excludeDeviceId).not();
        }
        return predicate;
      })
      ..orderBy([(t) => OrderingTerm.asc(t.timestamp)])
      ..limit(limit);
    return (await query.get()).map(_toEntity).toList();
  }

  /// Public metadata only. Unknown and removed comics are deliberately not
  /// forwarded: their historical events may refer to formerly private content.
  /// The raw log remains available locally for deduplication and LWW.
  Future<(Set<String>, Set<String>?)> _publicComicKeys({
    required bool readerSettings,
  }) async {
    final comics = await _db.comicDao.getAll();
    final privateKeys = {
      for (final comic in comics)
        if (comic.isPrivate) SyncKeys.comicSyncKey(comic.sourcePath),
    };
    return (
      {
        for (final comic in comics)
          if (!comic.isPrivate &&
              !privateKeys.contains(SyncKeys.comicSyncKey(comic.sourcePath)))
            SyncKeys.comicSyncKey(comic.sourcePath),
      },
      readerSettings ? ManifestLibraryIndex(comics).visible : null,
    );
  }

  static bool _shareable(
    SyncEvent event,
    Set<String> publicKeys,
    Set<String>? settingKeys,
  ) {
    switch (event.entityType) {
      case 'reader_config':
        return event.entityId == 'global' ||
            settingKeys?.contains(event.payload['comicSyncKey']) == true;
      case 'reader_pairing':
        return settingKeys?.contains(event.payload['comicSyncKey']) == true;
      case 'privacy_placement':
        return PrivacyPlacementStore.valid(event);
      case 'reading_progress':
      case 'favorite':
        return publicKeys.contains(event.entityId);
      case 'bookmark':
      case 'bookmark_entry':
      case 'favorite_page':
        return publicKeys.contains(event.payload['comicSyncKey']);
      case 'comic_tag':
      case 'collection_comic':
        final key = event.payload['comicSyncKey'];
        if (key is String) return publicKeys.contains(key);
        // Legacy events can omit the duplicated comic key in the payload.
        final parts = event.entityId.split('\x1F');
        if (parts.length != 2) return false;
        return publicKeys.contains(
          event.entityType == 'comic_tag' ? parts.first : parts.last,
        );
      case 'tag':
      case 'collection':
        return true;
      default:
        return false;
    }
  }

  Future<List<SyncEvent>> filterShareable(
    List<SyncEvent> events, {
    Set<String>? entityTypes,
  }) async {
    final (publicKeys, settingKeys) = await _publicComicKeys(
      readerSettings: events.any(
        (event) => SyncSelection.readerSettingTypes.contains(event.entityType),
      ),
    );
    SyncArchiveIdentities? archives;
    Set<String>? pendingArchives;
    final result = <SyncEvent>[];
    for (final event in events) {
      if ((entityTypes != null && !event.acceptedBy(entityTypes)) ||
          !_shareable(event, publicKeys, settingKeys)) {
        continue;
      }
      if (archiveEventTypes.contains(event.entityType)) {
        pendingArchives ??= await pendingArchiveEventIds();
        if (pendingArchives.contains(event.eventId)) continue;
        archives ??= await SyncArchiveIdentities.load(_db);
        final verified = verifiedArchiveEvent(event, archives);
        if (verified != null) result.add(verified);
      } else {
        result.add(event);
      }
    }
    return result;
  }

  /// An ordinary paired peer cannot mutate this device's private reading data.
  Future<bool> targetsPrivateComic(SyncEvent event) async {
    String? key;
    switch (event.entityType) {
      case 'reading_progress':
      case 'favorite':
        key = event.entityId;
      case 'bookmark':
      case 'bookmark_entry':
      case 'favorite_page':
        key = event.payload['comicSyncKey'] as String?;
      case 'comic_tag':
      case 'collection_comic':
        final payloadKey = event.payload['comicSyncKey'];
        if (payloadKey is String) {
          key = payloadKey;
        } else {
          final parts = event.entityId.split('\x1F');
          if (parts.length == 2) {
            key = event.entityType == 'comic_tag' ? parts.first : parts.last;
          }
        }
      default:
        return false;
    }
    if (key == null) return false;
    return SyncComicIndex.hasPrivate(_db, key);
  }

  /// 改名同时占用新名、释放旧名；同一秒内按本机保留的精确变更时间排序。
  Future<List<SyncEvent>> collectionChanges(
    String name, {
    String? excludeEventId,
  }) async {
    final rows = await _db
        .customSelect(
          r'''
      SELECT * FROM sync_events
      WHERE entity_type = 'collection'
        AND (entity_id = ? OR json_extract(payload, '$.previousName') = ?)
      ''',
          variables: [
            Variable.withString(SyncKeys.normalizeName(name)),
            Variable.withString(name),
          ],
        )
        .get();
    return rows
        .map((row) => _toEntity(_db.syncEvents.map(row.data)))
        .where(
          (event) =>
              event.eventId != excludeEventId &&
              ((event.payload['name'] ?? event.entityId) == name ||
                  event.payload['previousName'] == name),
        )
        .toList()
      ..sort(SyncEvent.compareChanges);
  }

  /// 实体最新事件（LWW 比较；[excludeEventId] 排除事件自身）
  Future<SyncEvent?> latestFor(
    String entityType,
    String entityId, {
    String? excludeEventId,
    bool archiveIdentityKnown = false,
    String? localArchiveDigest,
  }) async {
    final archiveScoped = archiveEventTypes.contains(entityType);
    final events = _db.syncEvents;
    // If the caller knows the physical comic (local mutations), no library
    // scan is necessary. For replay/legacy callers resolve a proof only when
    // there is a proof-bearing candidate for this indexed entity.
    var proof = localArchiveDigest;
    if (archiveScoped && !archiveIdentityKnown) {
      final candidate = _db.selectOnly(events)
        ..addColumns([events.eventId])
        ..where(
          events.entityType.equals(entityType) &
              events.entityId.equals(entityId) &
              notPendingArchiveRow(events) &
              events.payload
                  .jsonExtract<String>(r'$.archiveSha256')
                  .isNotNull(),
        )
        ..limit(1);
      if (await candidate.getSingleOrNull() != null) {
        final archives = await SyncArchiveIdentities.load(_db);
        proof = archives
            .byComicKey[archiveComicKeyFromEntity(entityType, entityId)]
            ?.digest;
      }
    }
    Expression<bool> archiveScope($SyncEventsTable row) {
      if (!archiveScoped) return const Constant(true);
      final recorded = row.payload.jsonExtract<String>(r'$.archiveSha256');
      return notPendingArchiveRow(row) &
          (recorded.isNull() |
              (proof == null ? const Constant(false) : recorded.equals(proof)));
    }

    if (entityType == 'reading_progress' ||
        SyncSelection.readerSettingTypes.contains(entityType)) {
      // The stored second is normalized to the operation time on insert.
      // Only rows in the newest second can win, even on a long reading log.
      Expression<bool> belongs($SyncEventsTable row) =>
          row.entityType.equals(entityType) &
          row.entityId.equals(entityId) &
          archiveScope(row) &
          (excludeEventId == null
              ? const Constant(true)
              : row.eventId.equals(excludeEventId).not());
      final maxTimestamp = _db.selectOnly(events)
        ..addColumns([events.timestamp.max()])
        ..where(belongs(events));
      final rows =
          await (_db.select(events)..where(
                (row) =>
                    belongs(row) &
                    row.timestamp.equalsExp(subqueryExpression(maxTimestamp)),
              ))
              .get();
      final candidates = rows.map(_toEntity).toList()
        ..sort(SyncEvent.compareChanges);
      return candidates.lastOrNull;
    }
    if (SyncEvent.pageAnnotationTypes.contains(entityType) ||
        entityType == PrivacyPlacementStore.type ||
        const {
          'collection',
          'collection_comic',
          'favorite',
          'tag',
          'comic_tag',
        }.contains(entityType)) {
      final rows =
          await (_db.select(_db.syncEvents)..where(
                (t) =>
                    t.entityType.equals(entityType) &
                    t.entityId.equals(entityId) &
                    archiveScope(t),
              ))
              .get();
      final events =
          rows.where((r) => r.eventId != excludeEventId).map(_toEntity).toList()
            ..sort(SyncEvent.compareChanges);
      return events.lastOrNull;
    }
    final row = await _eventDao.latestFor(
      entityType,
      entityId,
      excludeEventId: excludeEventId,
    );
    return row == null ? null : _toEntity(row);
  }

  Future<({SyncEvent? latest, SyncEvent? deletion})> tagDefinition(
    String tagKey,
  ) async {
    final rows =
        await (_db.select(_db.syncEvents)..where(
              (t) => t.entityType.equals('tag') & t.entityId.equals(tagKey),
            ))
            .get();
    SyncEvent? latest;
    SyncEvent? deletion;
    for (final row in rows) {
      final event = _toEntity(row);
      if (latest == null || SyncEvent.compareChanges(event, latest) > 0) {
        latest = event;
      }
      if (event.operation == SyncOperation.delete &&
          (deletion == null || SyncEvent.compareChanges(event, deletion) > 0)) {
        deletion = event;
      }
    }
    return (latest: latest, deletion: deletion);
  }

  Future<Iterable<SyncEvent>> comicTagChanges(String tagKey) async {
    final suffix = SyncKeys.comicTagId('', tagKey);
    final rows =
        await (_db.select(_db.syncEvents)..where(
              (t) =>
                  t.entityType.equals('comic_tag') &
                  FunctionCallExpression<String>('substr', [
                    t.entityId,
                    Constant(-suffix.runes.length),
                  ]).equals(suffix),
            ))
            .get();
    final latest = <String, SyncEvent>{};
    for (final row in rows) {
      final event = _toEntity(row);
      final other = latest[event.entityId];
      if (other == null || SyncEvent.compareChanges(event, other) > 0) {
        latest[event.entityId] = event;
      }
    }
    return latest.values;
  }

  /// 事件总数（Outbox 积压展示）
  Future<int> countAll() => _eventDao.pendingCount('');

  // ---------------- 游标 ----------------

  Stream<List<SyncCursorRow>> watchCursors() => _cursorDao.watchAll();

  Future<SyncCursorRow?> cursorOf(String deviceId) =>
      _cursorDao.getByDeviceId(deviceId);

  /// 确保游标行存在（首次同步前调用）
  Future<void> ensureCursor(String deviceId) async {
    final existing = await _cursorDao.getByDeviceId(deviceId);
    if (existing == null) {
      await _cursorDao.upsert(SyncCursorsCompanion.insert(deviceId: deviceId));
    }
  }

  Future<void> markSynced(
    String deviceId, {
    DateTime? pullAt,
    DateTime? pushAt,
  }) async {
    final existing = await _cursorDao.getByDeviceId(deviceId);
    await _cursorDao.upsert(
      SyncCursorsCompanion.insert(
        deviceId: deviceId,
        lastPullAt: Value(pullAt ?? existing?.lastPullAt),
        lastPushAt: Value(pushAt ?? existing?.lastPushAt),
        lastSyncAt: Value(DateTime.now()),
        lastError: const Value(null),
      ),
    );
  }

  Future<void> markError(String deviceId, String error) async {
    await ensureCursor(deviceId);
    await _cursorDao.markError(deviceId, error);
  }

  /// 清除游标上的错误文案（连接测试成功 / 鉴权恢复后）
  Future<void> clearError(String deviceId) async {
    final existing = await _cursorDao.getByDeviceId(deviceId);
    if (existing == null) return;
    await _cursorDao.clearError(deviceId);
  }

  /// 重置游标（Full Sync 前调用，使下次增量从头比对）
  Future<void> resetCursor(String deviceId, {String? scope}) async {
    await resetPageCursors(deviceId, scope: scope);
    await _cursorDao.upsert(
      SyncCursorsCompanion.insert(
        deviceId: deviceId,
        lastPullAt: const Value(null),
        lastPushAt: const Value(null),
      ),
    );
  }

  // ---------------- 冲突日志 ----------------

  Future<void> logConflict({
    required String entityType,
    required String entityId,
    required String resolution,
    String detail = '',
  }) => _conflictDao.log(
    SyncConflictsCompanion.insert(
      entityType: entityType,
      entityId: entityId,
      resolution: resolution,
      detail: Value(detail),
    ),
  );

  Stream<List<SyncConflictRow>> watchConflicts() => _conflictDao.watchAll();

  Future<List<SyncConflictRow>> conflicts() => _conflictDao.getAll();

  /// 冲突已解决（远端事件成功应用）时删除该实体对应的冲突记录
  Future<void> resolveConflict(String entityType, String entityId) =>
      _conflictDao.resolve(entityType, entityId);

  Future<void> clearConflicts() => _conflictDao.removeAll();

  /// Preserve the original ordering, event IDs and tombstones as their local
  /// addresses converge. The visible key change also invalidates peer cursors.
  Future<void> rebindComicEvents(
    String from,
    String to,
    Map<String, String> chapters,
  ) async {
    final prefix = SyncKeys.pageAnnotationPrefix(from);
    final rows =
        await (_db.select(_db.syncEvents)..where(
              (r) =>
                  notPendingArchiveRow(r) &
                  ((r.entityType.isIn(SyncEvent.pageAnnotationTypes) &
                          r.entityId.isBetweenValues(prefix, '$prefix\u007f')) |
                      (r.entityType.isIn(['favorite', 'reading_progress']) &
                          r.entityId.equals(from)) |
                      (r.entityType.isIn(['comic_tag', 'collection_comic']) &
                          r.payload
                              .jsonExtract<String>(r'$.comicSyncKey')
                              .equals(from))),
            ))
            .get();
    final renamed = <(String, String), String>{};
    for (final row in rows) {
      final source = _toEntity(row);
      final payload = {...source.payload};
      final chapter = chapters[payload['chapterSortKey']];
      var entityId = to;
      if (SyncEvent.pageAnnotationTypes.contains(row.entityType)) {
        if (chapter == null || payload['comicSyncKey'] != from) continue;
        final event = readdressArchiveEvent(
          source,
          comicKey: to,
          chapterKey: chapter,
        );
        entityId = event.entityId;
        payload.addAll(event.payload);
      } else if (row.entityType == 'comic_tag') {
        entityId = SyncKeys.comicTagId(to, payload['tagName'] as String);
        payload['comicSyncKey'] = to;
      } else if (row.entityType == 'collection_comic') {
        entityId = SyncKeys.collectionComicId(
          payload['collectionName'] as String,
          to,
        );
        payload['comicSyncKey'] = to;
      } else if (row.entityType == 'reading_progress' && chapter != null) {
        payload['chapterSortKey'] = chapter;
      }
      await (_db.update(
        _db.syncEvents,
      )..where((r) => r.eventId.equals(row.eventId))).write(
        SyncEventsCompanion(
          entityId: Value(entityId),
          payload: Value(jsonEncode(payload)),
        ),
      );
      if (entityId != row.entityId) {
        renamed[(row.entityType, row.entityId)] = entityId;
      }
    }
    for (final entry in renamed.entries) {
      await (_db.update(_db.syncConflicts)..where(
            (r) =>
                r.entityType.equals(entry.key.$1) &
                r.entityId.equals(entry.key.$2),
          ))
          .write(SyncConflictsCompanion(entityId: Value(entry.value)));
    }
    if (rows.isNotEmpty) {
      // The book key can be unchanged while previously exchanged chapter keys
      // change. Peers must reconsider those rows even on the same public shelf.
      await _db.appSettingDao.remove(_generationKey);
    }
  }
}
