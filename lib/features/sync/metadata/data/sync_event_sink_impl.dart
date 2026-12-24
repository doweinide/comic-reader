import 'dart:async';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/uuid.dart';
import '../../../library/domain/entities/reading_progress.dart';
import '../../../library/domain/entities/bookmark.dart';
import '../../../library/domain/entities/bookmark_codec.dart';
import '../../../reader/domain/entities/reader_config.dart';
import '../domain/sync_event_sink.dart';
import '../../domain/entities/sync_event.dart';
import 'sync_event_local_data_source.dart';
import 'privacy_placement_store.dart';
import 'reader_settings_sync.dart';
import 'archive_event_address.dart';
import '../../data/local/sync_archive_identities.dart';
import '../../identity/data/device_identity_store.dart';
import '../../domain/sync_keys.dart';

/// [SyncEventSink] 实现（Phase 9）
///
/// Library 数据层写入后调用：本地 id → 跨设备 syncKey 解析 →
/// 生成 [SyncEvent] 写入事件日志（Outbox）。
///
/// 本地元数据和 Outbox 在同一事务记录，写入失败时回滚本地修改。
class SyncEventSinkImpl implements SyncEventSink {
  SyncEventSinkImpl(this._db, this._eventStore, this._identityStore);

  final AppDatabase _db;
  final SyncEventLocalDataSource _eventStore;
  final DeviceIdentityStore _identityStore;

  final StreamController<void> _activity = StreamController<void>.broadcast();

  String? _cachedDeviceId;

  @override
  Stream<void> get onOutboxActivity => _activity.stream;

  Future<String> _deviceId() async =>
      _cachedDeviceId ??= (await _identityStore.load()).deviceId;

  @override
  Future<void> recordReaderConfig({
    int? comicId,
    required ReaderConfig? config,
  }) async {
    final recorded = await ReaderSettingsSync(
      _db,
      _eventStore,
    ).recordConfig(await _deviceId(), comicId: comicId, config: config);
    if (recorded && !_activity.isClosed) _activity.add(null);
  }

  @override
  Future<void> recordReaderPairing({
    required int comicId,
    required int chapterId,
    required Set<String> sourceKeys,
  }) async {
    final recorded = await ReaderSettingsSync(_db, _eventStore).recordPairing(
      await _deviceId(),
      comicId: comicId,
      chapterId: chapterId,
      sourceKeys: sourceKeys,
    );
    if (recorded && !_activity.isClosed) _activity.add(null);
  }

  Future<bool> _add({
    required String entityType,
    required String entityId,
    required SyncOperation operation,
    required Map<String, dynamic> payload,
    DateTime? timestamp,
    DateTime? observedUntil,
    int? archiveComicId,
    int? archiveChapterId,
  }) async {
    final proof = archiveComicId == null
        ? null
        : await SyncArchiveIdentities.digestForComic(
            _db,
            archiveComicId,
            chapterId: archiveChapterId,
          );
    final latest = await _eventStore.latestFor(
      entityType,
      entityId,
      archiveIdentityKnown: archiveComicId != null,
      localArchiveDigest: proof,
    );
    var changedAt = timestamp ?? DateTime.now();
    // An edit or deletion observes the version already on this device, even
    // when that version came from a peer whose wall clock runs ahead. Regular
    // progress saves keep the time of the reading activity, including delayed writes.
    if (entityType != 'reading_progress' || operation == SyncOperation.delete) {
      for (final observed in [latest?.changedAt, observedUntil].nonNulls) {
        if (!changedAt.isAfter(observed)) {
          changedAt = observed.add(const Duration(microseconds: 1));
        }
      }
    }
    final event = SyncEvent(
      eventId: generateUuidV4(),
      deviceId: await _deviceId(),
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      timestamp: changedAt,
      version: (latest?.version ?? -1) + 1,
      payload: {
        ...payload,
        archiveDigestField: ?proof,
        'changedAt': changedAt.toUtc().toIso8601String(),
      },
    );
    final inserted = await _eventStore.insertEvent(event);
    if (inserted && !_activity.isClosed) {
      _activity.add(null);
    }
    return latest == null || SyncEvent.compareChanges(event, latest) > 0;
  }

  @override
  Future<void> recordPrivacyPlacement(int comicId, bool isPrivate) async {
    await PrivacyPlacementStore(
      _db,
      _eventStore,
    ).recordLocal(comicId, isPrivate, await _deviceId());
    if (!_activity.isClosed) _activity.add(null);
  }

  Future<void> dispose() async {
    await _activity.close();
  }

  Future<ComicRow?> _comic(int comicId) async {
    final comic = await _db.comicDao.getById(comicId);
    // Private reading activity stays on this device. File authorization does
    // not authorize broadcasting metadata to every paired peer.
    return comic == null || comic.isPrivate ? null : comic;
  }

  Future<ChapterRow?> _chapter(int chapterId) async {
    final rows = await (_db.select(
      _db.chapters,
    )..where((t) => t.id.equals(chapterId))).get();
    return rows.isEmpty ? null : rows.first;
  }

  @override
  Future<bool> recordProgress({
    required int comicId,
    int? chapterId,
    required int page,
    ReadingPagePart pagePart = ReadingPagePart.full,
    required double scrollOffset,
    double? pageFraction,
    double viewportFraction = 0.0,
    DateTime? updatedAt,
  }) async {
    final comic = await _comic(comicId);
    if (comic == null) return true;
    final chapter = chapterId == null || chapterId == 0
        ? null
        : await _chapter(chapterId);
    final fraction = ReadingProgress.normalizeFraction(pageFraction);
    return _add(
      entityType: 'reading_progress',
      archiveComicId: chapter == null ? null : comic.id,
      archiveChapterId: chapter?.id,
      entityId: SyncKeys.comicSyncKey(comic.sourcePath),
      operation: SyncOperation.update,
      timestamp: updatedAt ?? DateTime.now(),
      payload: {
        'chapterSortKey': chapter?.sortKey ?? '',
        'page': page,
        'pagePart': pagePart.name,
        'scrollOffset': scrollOffset,
        'pageFraction': fraction,
        'viewportFraction': fraction == null
            ? 0.0
            : ReadingProgress.normalizeFraction(viewportFraction) ?? 0.0,
      },
    );
  }

  @override
  Future<void> recordProgressCleared({
    required int comicId,
    DateTime? previouslyReadAt,
  }) async {
    final comic = await _comic(comicId);
    if (comic == null) return;
    await _add(
      entityType: 'reading_progress',
      archiveComicId: comic.id,
      entityId: SyncKeys.comicSyncKey(comic.sourcePath),
      operation: SyncOperation.delete,
      observedUntil: previouslyReadAt,
      payload: const {},
    );
  }

  @override
  Future<void> recordFavorite({
    required int comicId,
    required bool favorite,
  }) async {
    final comic = await _comic(comicId);
    if (comic == null) return;
    await _add(
      entityType: 'favorite',
      entityId: SyncKeys.comicSyncKey(comic.sourcePath),
      operation: SyncOperation.update,
      payload: {'favorite': favorite},
    );
  }

  @override
  Future<void> recordFavoritePage({
    required int comicId,
    required int chapterId,
    required int page,
    required bool favorite,
  }) async {
    final comic = await _comic(comicId);
    final chapter = await _chapter(chapterId);
    if (comic == null ||
        chapter == null ||
        chapter.comicId != comicId ||
        page < 0) {
      return;
    }
    final key = SyncKeys.comicSyncKey(comic.sourcePath);
    await _add(
      entityType: 'favorite_page',
      archiveComicId: comic.id,
      archiveChapterId: chapter.id,
      entityId: SyncKeys.pageAnnotationId(key, chapter.sortKey, page),
      operation: favorite ? SyncOperation.create : SyncOperation.delete,
      payload: {
        'comicSyncKey': key,
        'chapterSortKey': chapter.sortKey,
        'page': page,
        'favorite': favorite,
      },
    );
  }

  @override
  Future<void> recordBookmark({
    required Bookmark bookmark,
    required bool deleted,
  }) async {
    final comic = await _comic(bookmark.comicId);
    final chapter = await _chapter(bookmark.chapterId);
    if (comic == null || chapter == null || chapter.comicId != comic.id) return;
    final key = SyncKeys.comicSyncKey(comic.sourcePath);
    await _add(
      entityType: bookmark.entryId == null ? 'bookmark' : 'bookmark_entry',
      archiveComicId: comic.id,
      archiveChapterId: chapter.id,
      entityId: SyncKeys.pageAnnotationId(
        key,
        chapter.sortKey,
        bookmark.page,
        entryId: bookmark.entryId,
      ),
      operation: deleted ? SyncOperation.delete : SyncOperation.update,
      payload: {
        'comicSyncKey': key,
        'chapterSortKey': chapter.sortKey,
        'page': bookmark.page,
        if (deleted) 'entryId': ?bookmark.entryId,
        if (!deleted) ...BookmarkCodec.toJson(bookmark),
      },
    );
  }

  @override
  Future<void> recordTagChange({
    required String tagName,
    required bool deleted,
  }) async {
    final key = SyncKeys.normalizeName(tagName);
    DateTime? observedUntil;
    if (deleted) {
      for (final link in await _eventStore.comicTagChanges(key)) {
        if (observedUntil == null || link.changedAt.isAfter(observedUntil)) {
          observedUntil = link.changedAt;
        }
      }
    }
    await _add(
      entityType: 'tag',
      entityId: key,
      operation: deleted ? SyncOperation.delete : SyncOperation.create,
      payload: {'name': tagName},
      observedUntil: observedUntil,
    );
  }

  @override
  Future<bool> recordTitleTag(int comicId, String tagName) async {
    final comic = await _comic(comicId);
    if (comic == null) return false;
    final key = SyncKeys.comicSyncKey(comic.sourcePath);
    final id = SyncKeys.comicTagId(key, tagName);
    final definition = await _eventStore.tagDefinition(
      SyncKeys.normalizeName(tagName),
    );
    if (definition.latest?.operation == SyncOperation.delete) return false;
    final link = await _eventStore.latestFor('comic_tag', id);
    final deletion = definition.deletion;
    if (link != null) {
      return link.operation != SyncOperation.delete &&
          link.payload['assigned'] != false &&
          (deletion == null || SyncEvent.compareChanges(link, deletion) > 0);
    }
    if (deletion != null) return false;
    // A newly installed peer can discover the title after another device
    // removed its tag. Every explicit edit must win over this derived default.
    // A comic_tag create also materializes the tag on the receiving peer.
    return _add(
      entityType: 'comic_tag',
      entityId: id,
      operation: SyncOperation.create,
      timestamp: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      payload: {'comicSyncKey': key, 'tagName': tagName, 'assigned': true},
    );
  }

  @override
  Future<void> recordComicTag({
    required int comicId,
    required String tagName,
    required bool assigned,
  }) async {
    final comic = await _comic(comicId);
    if (comic == null) return;
    final syncKey = SyncKeys.comicSyncKey(comic.sourcePath);
    final tag = await _eventStore.latestFor(
      'tag',
      SyncKeys.normalizeName(tagName),
    );
    await _add(
      entityType: 'comic_tag',
      entityId: SyncKeys.comicTagId(syncKey, tagName),
      operation: assigned ? SyncOperation.create : SyncOperation.delete,
      payload: {
        'comicSyncKey': syncKey,
        'tagName': tagName,
        'assigned': assigned,
      },
      observedUntil: tag?.changedAt,
    );
  }

  @override
  Future<void> recordCollectionChange({
    required String collectionName,
    required bool deleted,
  }) async => _add(
    entityType: 'collection',
    entityId: SyncKeys.normalizeName(collectionName),
    operation: deleted ? SyncOperation.delete : SyncOperation.create,
    payload: {'name': collectionName},
    observedUntil: await _latestCollectionTime({collectionName}),
  );

  @override
  Future<void> recordCollectionRename({
    required String previousName,
    required String name,
  }) async => _add(
    entityType: 'collection',
    entityId: SyncKeys.normalizeName(name),
    operation: SyncOperation.update,
    payload: {'name': name, 'previousName': previousName},
    observedUntil: await _latestCollectionTime({previousName, name}),
  );

  Future<DateTime?> _latestCollectionTime(Set<String> names) async {
    DateTime? latest;
    for (final name in names) {
      final event = (await _eventStore.collectionChanges(name)).lastOrNull;
      if (event != null &&
          (latest == null || event.changedAt.isAfter(latest))) {
        latest = event.changedAt;
      }
    }
    return latest;
  }

  @override
  Future<void> recordCollectionComic({
    required String collectionName,
    required int comicId,
    required bool member,
  }) async {
    final comic = await _comic(comicId);
    if (comic == null) return;
    final syncKey = SyncKeys.comicSyncKey(comic.sourcePath);
    await _add(
      entityType: 'collection_comic',
      archiveComicId: comic.id,
      entityId: SyncKeys.collectionComicId(collectionName, syncKey),
      operation: member ? SyncOperation.create : SyncOperation.delete,
      observedUntil: await _latestCollectionTime({collectionName}),
      payload: {
        'collectionName': collectionName,
        'comicSyncKey': syncKey,
        'member': member,
      },
    );
  }
}
