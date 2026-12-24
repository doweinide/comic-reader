import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/extensions/json1.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/uuid.dart';
import '../../../library/domain/entities/bookmark.dart';
import '../../../library/domain/entities/bookmark_codec.dart';
import '../../../library/domain/repositories/bookmark_repository.dart';
import '../../data/local/sync_archive_identities.dart';
import '../../data/local/sync_comic_index.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/sync_exception.dart';
import '../../domain/sync_keys.dart';
import '../../protocol/sync_protocol.dart';
import 'archive_event_address.dart';
import 'sync_event_local_data_source.dart';

/// 书签与旧页标记共用同一身份、内容版本和墓碑规则。
class PageAnnotationSync {
  PageAnnotationSync(
    this._db,
    this._eventStore,
    this._bookmarks,
    this._selfDeviceId,
  );
  final AppDatabase _db;
  final SyncEventLocalDataSource _eventStore;
  final BookmarkRepository? _bookmarks;
  final Future<String> Function() _selfDeviceId;

  SyncEvent metadataOnly(SyncEvent event) {
    if (SyncEvent.bookmarkTypes.contains(event.entityType) &&
        event.payload.containsKey('snapshotBase64')) {
      return SyncEvent(
        eventId: event.eventId,
        deviceId: event.deviceId,
        entityType: event.entityType,
        entityId: event.entityId,
        operation: event.operation,
        timestamp: event.timestamp,
        version: event.version,
        payload: SyncProtocol.metadataPayload(event.entityType, event.payload),
      );
    }
    return event;
  }

  void validate(SyncEvent event) {
    final key = event.payload['comicSyncKey'];
    final chapter = event.payload['chapterSortKey'];
    final page = event.payload['page'];
    final entryId = event.payload['entryId'];
    if (event.entityType == 'bookmark_entry'
        ? entryId is! String || !Bookmark.isValidEntryId(entryId)
        : entryId != null) {
      throw const FormatException('书签条目标识无效');
    }
    if (key is! String ||
        key.isEmpty ||
        chapter is! String ||
        chapter.isEmpty ||
        page is! int ||
        page < 0 ||
        page > 10000000 ||
        event.entityId !=
            SyncKeys.pageAnnotationId(
              key,
              chapter,
              page,
              entryId: entryId as String?,
            )) {
      throw const FormatException('页面标记身份无效');
    }
    final changedAt = event.payload['changedAt'];
    if (changedAt != null &&
        (changedAt is! String || DateTime.tryParse(changedAt) == null)) {
      throw const FormatException('页面标记时间无效');
    }
    if (event.entityType == 'favorite_page' &&
        event.operation != SyncOperation.delete &&
        event.payload['favorite'] is! bool) {
      throw const FormatException('喜欢页状态无效');
    }
    if (SyncEvent.bookmarkTypes.contains(event.entityType) &&
        event.operation != SyncOperation.delete) {
      BookmarkCodec.fromJson(
        event.payload,
        comicId: 0,
        chapterId: 0,
        page: page,
      );
    }
  }

  Future<bool> apply(SyncEvent event) async {
    event = metadataOnly(event);
    validate(event);
    if (!await _eventStore.archiveEventApplicable(event)) return false;
    if (!await _eventStore.remoteWinsLww(event)) return false;
    final key = event.payload['comicSyncKey'] as String;
    final comic = await SyncComicIndex.find(_db, key, unique: true);
    if (comic == null) return false;
    final chapter = await SyncComicIndex.chapter(
      _db,
      comic.id,
      event.payload['chapterSortKey'] as String,
      unique: true,
    );
    if (chapter == null) return false;
    final page = event.payload['page'] as int;
    if (chapter.pageCount > 0 && page >= chapter.pageCount) return false;
    if (event.entityType == 'favorite_page') {
      if (event.operation == SyncOperation.delete ||
          event.payload['favorite'] == false) {
        await _db.comicFavoritePageDao.removePage(
          comicId: comic.id,
          chapterId: chapter.id,
          page: page,
        );
      } else {
        await _db
            .into(_db.comicFavoritePages)
            .insert(
              ComicFavoritePagesCompanion.insert(
                comicId: comic.id,
                chapterId: Value(chapter.id),
                page: page,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
      return true;
    }
    final repository = _bookmarks;
    if (repository == null) return false;
    final entryId = event.payload['entryId'] as String?;
    if (event.operation == SyncOperation.delete) {
      final result = await repository.remove(
        comic.id,
        chapter.id,
        page,
        entryId: entryId,
        emitEvent: false,
      );
      if (result.isFailure) {
        throw SyncHttpException(result.failureOrNull!.displayMessage, 503);
      }
      return true;
    }
    final existing = await repository.getAt(
      comic.id,
      chapter.id,
      page,
      entryId: entryId,
    );
    if (existing.isFailure) {
      throw SyncHttpException(existing.failureOrNull!.displayMessage, 503);
    }
    final old = existing.dataOrNull;
    final bookmark = BookmarkCodec.fromJson(
      {
        ...event.payload,
        if (old != null) 'id': old.id,
        // Snapshots are local presentation data. A metadata-only remote edit
        // must neither import another device's image nor erase our own image.
        'snapshotBase64': old?.snapshot == null
            ? null
            : base64Encode(old!.snapshot!),
        'updatedAt':
            event.payload['updatedAt'] ??
            event.payload['changedAt'] ??
            event.timestamp.toUtc().toIso8601String(),
      },
      comicId: comic.id,
      chapterId: chapter.id,
      page: page,
      fallbackMetadata: old,
    );
    if (bookmark.coverCrop?.fitsChapter(chapter.pageCount) == false) {
      return false;
    }
    final result = await repository.save(bookmark, emitEvent: false);
    if (result.isFailure) {
      throw SyncHttpException(result.failureOrNull!.displayMessage, 503);
    }
    return true;
  }

  /// 升级前喜欢页没有事件。仅在该章页从未有事件时补首条，避免复活墓碑。
  Future<void> backfill({
    Set<String>? comicKeys,
    void Function()? check,
  }) => _db.transaction(() async {
    check?.call();
    final bookmarks = await _bookmarks?.getStoredIdentities() ?? [];
    final favorites = await _db.select(_db.comicFavoritePages).get();
    if (bookmarks.isEmpty && favorites.isEmpty) return;
    final markedBooks = {
      for (final bookmark in bookmarks) bookmark.$1,
      for (final row in favorites) row.comicId,
    };
    final addresses = <int, String>{};
    await SyncComicIndex.prepare(_db);
    final markedIds = markedBooks.toList();
    for (var start = 0; start < markedIds.length; start += 500) {
      check?.call();
      final batch = markedIds.skip(start).take(500);
      final rows = await _db.customSelect('''
        SELECT k.comic_id, k.sync_key FROM temp.sync_comic_keys k
        JOIN comics c ON c.id=k.comic_id
        WHERE k.comic_id IN (${List.filled(batch.length, '?').join(',')})
        AND c.is_private=0 AND NOT EXISTS (
          SELECT 1 FROM temp.sync_comic_keys other
          WHERE other.sync_key=k.sync_key AND other.comic_id!=k.comic_id
        )''', variables: batch.map(Variable.withInt).toList()).get();
      for (final row in rows) {
        final key = row.read<String>('sync_key');
        if (comicKeys == null || comicKeys.contains(key)) {
          addresses[row.read<int>('comic_id')] = key;
        }
      }
    }
    if (addresses.isEmpty) return;

    // This covering index contains both live events and tombstones. The idle
    // sync path reads identities, never the bookmark or event snapshot blobs.
    final eventTable = _db.syncEvents;
    final archives = await SyncArchiveIdentities.load(_db);
    final proof = eventTable.payload.jsonExtract<String>(r'$.archiveSha256');
    final eventRows =
        await (_db.selectOnly(eventTable, distinct: true)
              ..addColumns([eventTable.entityType, eventTable.entityId, proof])
              ..where(
                eventTable.entityType.isIn(SyncEvent.pageAnnotationTypes) &
                    _eventStore.notPendingArchiveRow(eventTable),
              ))
            .get();
    final known = {
      for (final row in eventRows)
        if (archiveProofMatchesEntity(
          row.read(eventTable.entityType)!,
          row.read(eventTable.entityId)!,
          row.read(proof),
          archives,
        ))
          (row.read(eventTable.entityType)!, row.read(eventTable.entityId)!),
    };
    final chapterKeys = <(int, int), String>{};
    final chapters = _db.chapters;
    final bookIds = addresses.keys.toList();
    for (var start = 0; start < bookIds.length; start += 500) {
      final batch = bookIds.skip(start).take(500);
      check?.call();
      final query = _db.selectOnly(chapters)
        ..addColumns([chapters.comicId, chapters.id, chapters.sortKey])
        ..where(chapters.comicId.isIn(batch))
        ..groupBy([
          chapters.comicId,
          chapters.sortKey,
        ], having: chapters.id.count().equals(1));
      for (final row in await query.get()) {
        chapterKeys[(row.read(chapters.comicId)!, row.read(chapters.id)!)] = row
            .read(chapters.sortKey)!;
      }
    }

    String? self;
    Future<void> add(BookmarkIdentity location, {DateTime? favoriteAt}) async {
      final (comicId, chapterId, page, entryId) = location;
      final comic = addresses[comicId];
      final chapter = chapterKeys[(comicId, chapterId)];
      if (comic == null || chapter == null || page < 0) return;
      final type = favoriteAt != null
          ? 'favorite_page'
          : entryId == null
          ? 'bookmark'
          : 'bookmark_entry';
      final id = SyncKeys.pageAnnotationId(
        comic,
        chapter,
        page,
        entryId: entryId,
      );
      if (!known.add((type, id))) return;
      check?.call();
      final Map<String, dynamic> metadata;
      final DateTime timestamp;
      if (favoriteAt != null) {
        metadata = {'favorite': true};
        timestamp = favoriteAt;
      } else {
        final result = await _bookmarks!.getAt(
          comicId,
          chapterId,
          page,
          entryId: entryId,
          includeLegacyFavorites: false,
        );
        if (result.isFailure) {
          throw SyncHttpException(result.failureOrNull!.displayMessage, 503);
        }
        final bookmark = result.dataOrNull;
        if (bookmark == null) return;
        metadata = SyncProtocol.metadataPayload(
          type,
          BookmarkCodec.toJson(bookmark),
        );
        timestamp =
            bookmark.updatedAt ??
            bookmark.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0);
      }
      await _eventStore.insertEvent(
        SyncEvent(
          eventId: generateUuidV4(),
          deviceId: self ??= await _selfDeviceId(),
          entityType: type,
          entityId: id,
          operation: favoriteAt == null
              ? SyncOperation.update
              : SyncOperation.create,
          timestamp: timestamp,
          payload: {
            'comicSyncKey': comic,
            'chapterSortKey': chapter,
            'page': page,
            if (archives.byComicKey[comic]?.chapterKey == chapter)
              archiveDigestField: ?archives.byComicKey[comic]?.digest,
            ...metadata,
            'changedAt': timestamp.toUtc().toIso8601String(),
          },
        ),
      );
    }

    for (final row in favorites) {
      if (row.chapterId case final chapter?) {
        await add((
          row.comicId,
          chapter,
          row.page,
          null,
        ), favoriteAt: row.createdAt);
      }
    }
    for (final bookmark in bookmarks) {
      await add(bookmark);
    }
    check?.call();
  });

  /// 重放已登记来源的页面标记。先按版本过滤，再取每条书签的最新事件。
  Future<void> restore(String comicSyncKey, {String? chapterSortKey}) async {
    // URI-encoded entity IDs contain only ASCII. Use the composite entity
    // index so receiving one chapter never loads other books' event payloads.
    final prefix = SyncKeys.pageAnnotationPrefix(
      comicSyncKey,
      chapterKey: chapterSortKey,
    );
    final rows =
        await (_db.select(_db.syncEvents)..where(
              (t) =>
                  t.entityType.isIn(SyncEvent.pageAnnotationTypes) &
                  t.entityId.isBetweenValues(prefix, '$prefix\u007f') &
                  _eventStore.notPendingArchiveRow(t),
            ))
            .get();
    final latestAnnotations = <String, SyncEvent>{};
    SyncArchiveIdentities? archives;
    for (final row in rows) {
      final payload = jsonDecode(row.payload) as Map<String, dynamic>;
      if (payload['comicSyncKey'] != comicSyncKey) continue;
      final event = SyncEvent(
        eventId: row.eventId,
        deviceId: row.deviceId,
        entityType: row.entityType,
        entityId: row.entityId,
        operation: SyncOperation.values.byName(row.operation),
        timestamp: row.timestamp,
        version: row.version,
        payload: payload,
      );
      if (payload.containsKey(archiveDigestField) &&
          !archiveEventMatches(
            event,
            archives ??= await SyncArchiveIdentities.load(_db),
          )) {
        continue;
      }
      final key = '${event.entityType}:${event.entityId}';
      final old = latestAnnotations[key];
      if (old == null || SyncEvent.comparePageAnnotations(old, event) < 0) {
        latestAnnotations[key] = event;
      }
    }
    for (final event in latestAnnotations.values) {
      if (!await _eventStore.targetsPrivateComic(event)) {
        if (await apply(event)) {
          await _eventStore.resolveConflict(event.entityType, event.entityId);
        }
      }
    }
  }
}
