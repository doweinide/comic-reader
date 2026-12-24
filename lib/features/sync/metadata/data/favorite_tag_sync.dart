import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../data/local/sync_comic_index.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/sync_keys.dart';
import 'sync_event_local_data_source.dart';

/// 合并收藏、标签及标签归属。迟到的删除只终止当时那一代标签的关联。
class FavoriteTagSync {
  FavoriteTagSync(this._db, this._eventStore);

  final AppDatabase _db;
  final SyncEventLocalDataSource _eventStore;

  Future<bool> applyFavorite(SyncEvent event) async {
    final comic = await SyncComicIndex.find(_db, event.entityId);
    if (comic == null) {
      await _eventStore.logEventConflict(event, 'skipped', '本地无此漫画');
      return false;
    }
    if (!await _eventStore.remoteWinsLww(event)) {
      await _eventStore.logEventConflict(event, 'local_wins', '远端收藏较旧，保留本地状态');
      return false;
    }
    final favorite =
        event.operation != SyncOperation.delete &&
        event.payload['favorite'] == true;
    await (_db.update(_db.comics)..where((t) => t.id.equals(comic.id))).write(
      ComicsCompanion(favorite: Value(favorite)),
    );
    return true;
  }

  Future<bool> applyTag(SyncEvent event) async {
    final definition = await _eventStore.tagDefinition(event.entityId);
    final latest = definition.latest!;
    if (event.eventId != latest.eventId &&
        (latest.operation == SyncOperation.delete ||
            event.operation != SyncOperation.delete)) {
      await _eventStore.logEventConflict(
        event,
        'local_wins',
        '远端标签变更较旧，保留本地状态',
      );
      return false;
    }
    final name = latest.payload['name'] as String? ?? latest.entityId;
    var tag = await _db.tagDao.getByName(name);
    if (latest.operation == SyncOperation.delete) {
      return tag != null && await _db.tagDao.remove(tag.id) > 0;
    }

    var changed = tag == null;
    tag ??= await _db
        .into(_db.tags)
        .insertReturning(TagsCompanion.insert(name: name));
    if (definition.deletion case final deletion?) {
      // A late deletion may fall between two known creates. It still ends
      // the older tag's memberships, while the newer tag stays visible.
      for (final link in await _eventStore.comicTagChanges(event.entityId)) {
        if (await _eventStore.targetsPrivateComic(link)) continue;
        final comic = await _comicForTagChange(link);
        if (comic != null && await _writeComicTag(link, comic, tag, deletion)) {
          await _eventStore.resolveConflict(link.entityType, link.entityId);
          changed = true;
        }
      }
    }
    return changed;
  }

  Future<bool> applyComicTag(SyncEvent event) async {
    final comic = await _comicForTagChange(event);
    if (comic == null) {
      await _eventStore.logEventConflict(event, 'skipped', '本地无此漫画');
      return false;
    }
    if (!await _eventStore.remoteWinsLww(event)) {
      await _eventStore.logEventConflict(
        event,
        'local_wins',
        '远端标签归属较旧，保留本地状态',
      );
      return false;
    }
    final tagName =
        event.payload['tagName'] as String? ??
        event.entityId.split('\x1f').last;
    final definition = await _eventStore.tagDefinition(
      SyncKeys.normalizeName(tagName),
    );
    if (definition.latest?.operation == SyncOperation.delete) return false;
    final name = definition.latest?.payload['name'] as String? ?? tagName;
    var tag = await _db.tagDao.getByName(name);
    if (tag == null && !_tagAssigned(event, definition.deletion)) return false;
    tag ??= await _db
        .into(_db.tags)
        .insertReturning(TagsCompanion.insert(name: name));
    return _writeComicTag(event, comic, tag, definition.deletion);
  }

  Future<ComicRow?> _comicForTagChange(SyncEvent event) => SyncComicIndex.find(
    _db,
    event.payload['comicSyncKey'] as String? ??
        event.entityId.split('\x1f').first,
  );

  bool _tagAssigned(SyncEvent event, SyncEvent? deletion) =>
      event.operation != SyncOperation.delete &&
      event.payload['assigned'] != false &&
      (deletion == null || SyncEvent.compareChanges(event, deletion) > 0);

  Future<bool> _writeComicTag(
    SyncEvent event,
    ComicRow comic,
    TagRow tag,
    SyncEvent? deletion,
  ) async {
    if (_tagAssigned(event, deletion)) {
      final inserted = await _db
          .into(_db.comicTags)
          .insertReturningOrNull(
            ComicTagsCompanion.insert(comicId: comic.id, tagId: tag.id),
            mode: InsertMode.insertOrIgnore,
          );
      return inserted != null;
    }
    final removed = await (_db.delete(
      _db.comicTags,
    )..where((t) => t.comicId.equals(comic.id) & t.tagId.equals(tag.id))).go();
    return removed > 0;
  }
}
