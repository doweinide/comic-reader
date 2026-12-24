import 'package:drift/drift.dart';
import 'package:drift/extensions/json1.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/uuid.dart';
import '../../../library/domain/entities/reading_progress.dart';
import '../../data/local/sync_archive_identities.dart';
import '../../data/local/sync_comic_index.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/sync_keys.dart';
import 'archive_event_address.dart';
import 'manifest_builder.dart';
import 'sync_event_local_data_source.dart';

/// 进度快照、历史补录与入站合并。入站日志及业务写入由外层事务共同提交。
class ReadingProgressSync {
  ReadingProgressSync(this._db, this._eventStore);
  final AppDatabase _db;
  final SyncEventLocalDataSource _eventStore;

  Future<void> backfill(String self, {void Function()? check}) async {
    final books = _db.comics;
    final positions = _db.readingProgresses;
    final chapters = _db.chapters;
    await _db.transaction(() async {
      final currentBooks = await _db.comicDao.getAll();
      if (currentBooks.isEmpty) return;
      await _eventStore.republishArchiveProgress(self, check: check);
      final visible = ManifestLibraryIndex(currentBooks).visible;
      final rows = await (_db.select(positions).join([
        innerJoin(books, books.id.equalsExp(positions.comicId)),
        innerJoin(
          chapters,
          chapters.id.equalsExp(positions.chapterId) &
              chapters.comicId.equalsExp(books.id),
          useColumns: false,
        ),
      ])..addColumns([chapters.sortKey])).get();
      if (rows.isEmpty) return;
      final archives = await SyncArchiveIdentities.load(_db);
      final latest = await _latestProgressTimes(archives);
      for (final row in rows) {
        check?.call();
        final key = SyncKeys.comicSyncKey(row.readTable(books).sourcePath);
        if (!visible.contains(key)) continue;
        final progress = row.readTable(positions);
        final recordedAt = latest[key];
        if (recordedAt != null && !progress.updatedAt.isAfter(recordedAt)) {
          continue;
        }
        await _eventStore.insertEvent(
          SyncEvent(
            eventId: generateUuidV4(),
            deviceId: self,
            entityType: 'reading_progress',
            entityId: key,
            operation: SyncOperation.update,
            timestamp: progress.updatedAt,
            payload: {
              ..._progressPayload(progress, row.read(chapters.sortKey)),
              if (archives.byComicKey[key]?.chapterKey ==
                  row.read(chapters.sortKey))
                archiveDigestField: ?archives.byComicKey[key]?.digest,
            },
          ),
        );
      }
      check?.call();
    });
  }

  Future<Map<String, DateTime>> _latestProgressTimes(
    SyncArchiveIdentities archives,
  ) async {
    final events = _db.syncEvents;
    final lastTime = events.timestamp.max();
    final proof = events.payload.jsonExtract<String>(r'$.archiveSha256');
    final rows =
        await (_db.selectOnly(events)
              ..addColumns([events.entityId, lastTime, proof])
              ..where(
                events.entityType.equals('reading_progress') &
                    _eventStore.notPendingArchiveRow(events),
              )
              ..groupBy([events.entityId, proof]))
            .get();
    final latest = <String, DateTime>{};
    for (final row in rows) {
      final key = row.read(events.entityId)!;
      if (!archiveProofMatchesEntity(
        'reading_progress',
        key,
        row.read(proof),
        archives,
      )) {
        continue;
      }
      final date = row.read(lastTime);
      if (date != null && (latest[key] == null || date.isAfter(latest[key]!))) {
        latest[key] = date;
      }
    }
    return latest;
  }

  static Map<String, dynamic> _progressPayload(
    ReadingProgressRow? progress,
    String? chapterKey,
  ) => {
    'chapterSortKey': chapterKey ?? '',
    'page': progress?.page ?? 0,
    'pagePart': ReadingPagePart.fromName(progress?.pagePart).name,
    'scrollOffset': progress?.scrollOffset ?? 0,
    'pageFraction': progress?.pageFraction,
    'viewportFraction': progress?.viewportFraction ?? 0.0,
  };

  Future<List<SyncEvent>> snapshot(String self, void Function() check) async {
    final books = _db.comics;
    final progressTable = _db.readingProgresses;
    final chapters = _db.chapters;
    return _db.transaction(() async {
      // The legacy snapshot represents unread books as well.
      final rows = await (_db.select(books).join([
        leftOuterJoin(progressTable, progressTable.comicId.equalsExp(books.id)),
        leftOuterJoin(
          chapters,
          chapters.id.equalsExp(progressTable.chapterId) &
              chapters.comicId.equalsExp(books.id),
          useColumns: false,
        ),
      ])..addColumns([chapters.sortKey])).get();
      final visible = ManifestLibraryIndex(
        rows.map((r) => r.readTable(books)),
      ).visible;
      final archives = await SyncArchiveIdentities.load(_db);
      final latest = await _latestProgressTimes(archives);
      final result = <SyncEvent>[];
      for (final row in rows) {
        check();
        final comic = row.readTable(books);
        final key = SyncKeys.comicSyncKey(comic.sourcePath);
        if (!visible.contains(key)) continue;
        final progress = row.readTableOrNull(progressTable);
        result.add(
          SyncEvent(
            eventId: generateUuidV4(),
            deviceId: self,
            entityType: 'reading_progress',
            entityId: key,
            operation: progress == null
                ? SyncOperation.delete
                : SyncOperation.update,
            timestamp:
                latest[key] ??
                progress?.updatedAt ??
                DateTime.fromMillisecondsSinceEpoch(0),
            payload: {
              ..._progressPayload(progress, row.read(chapters.sortKey)),
              if (progress == null ||
                  archives.byComicKey[key]?.chapterKey ==
                      row.read(chapters.sortKey))
                archiveDigestField: ?archives.byComicKey[key]?.digest,
            },
          ),
        );
      }
      return result;
    });
  }

  Future<bool> apply(SyncEvent event) async {
    if (!await _eventStore.archiveEventApplicable(event)) return false;
    if (!await _eventStore.remoteWinsLww(event)) {
      await _eventStore.logEventConflict(event, 'local_wins', '远端进度较旧，保留较新变更');
      return false;
    }
    final comic = await SyncComicIndex.find(_db, event.entityId);
    if (comic == null) {
      await _eventStore.logEventConflict(event, 'skipped', '本地无此漫画，进度暂存事件不应用');
      return false;
    }
    final changedAt = event.changedAt;
    final existing = await _db.readingProgressDao.getByComic(comic.id);
    // Before backfill, a restored or historical row can be newer than every
    // recorded event. A push should not erase it while awaiting the next pull.
    if (existing != null && existing.updatedAt.isAfter(changedAt)) {
      await _eventStore.logEventConflict(event, 'local_wins', '远端进度较旧，保留本地进度');
      return false;
    }
    if (event.operation == SyncOperation.delete) {
      await _db.readingProgressDao.clearPosition(comic.id);
      return true;
    }

    final chapterSortKey = event.payload['chapterSortKey'] as String? ?? '';
    ChapterRow? chapter;
    if (chapterSortKey.isNotEmpty) {
      chapter = await SyncComicIndex.chapter(_db, comic.id, chapterSortKey);
    }
    if (chapter == null) {
      await _eventStore.logEventConflict(event, 'skipped', '本地无此章节');
      return false;
    }

    final page = (event.payload['page'] as num?)?.toInt() ?? 0;
    final pagePart = ReadingPagePart.fromName(event.payload['pagePart']);
    final scrollOffset =
        (event.payload['scrollOffset'] as num?)?.toDouble() ?? 0;
    final pageFraction = ReadingProgress.normalizeFraction(
      event.payload['pageFraction'],
    );
    final viewportFraction = pageFraction == null
        ? 0.0
        : ReadingProgress.normalizeFraction(
                event.payload['viewportFraction'],
              ) ??
              0.0;
    // 只复用进度写入，不生成出站事件。
    await _db.readingProgressDao.savePosition(
      comicId: comic.id,
      chapterId: chapter.id,
      page: page,
      pagePart: pagePart.name,
      scrollOffset: scrollOffset,
      pageFraction: pageFraction,
      viewportFraction: viewportFraction,
      updatedAt: changedAt,
    );
    return true;
  }

  /// 只重放当前章节或整书进度删除，不生成出站事件。
  Future<void> restore(String comicSyncKey, {String? chapterSortKey}) async {
    final latest = await _eventStore.latestFor(
      'reading_progress',
      comicSyncKey,
    );
    if (latest != null &&
        (chapterSortKey == null ||
            latest.operation == SyncOperation.delete ||
            latest.payload['chapterSortKey'] == chapterSortKey) &&
        !await _eventStore.targetsPrivateComic(latest) &&
        await apply(latest)) {
      await _eventStore.resolveConflict('reading_progress', comicSyncKey);
    }
  }
}
