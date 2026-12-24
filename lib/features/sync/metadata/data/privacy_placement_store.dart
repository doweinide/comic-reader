import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/logger.dart';
import '../../../../core/utils/uuid.dart';
import '../../../files/data/services/file_system_service_impl.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../library/application/services/library_directory_service.dart';
import '../../../library/application/services/library_source_revisions.dart';
import '../../../library/domain/contracts/library_index_identity.dart';
import '../../data/local/keys/sync_storage_keys.dart';
import '../../data/local/private_transfer_registry.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/sync_keys.dart';
import '../../protocol/sync_protocol.dart';
import 'sync_event_local_data_source.dart';

/// Explicit archive/release decisions for paired devices. The wire identity
/// carries neither a title nor a filesystem path.
class PrivacyPlacementStore {
  PrivacyPlacementStore(this._db, this._events, {FileSystemService? fileSystem})
    : _sources = LibrarySourceRevisions(
        _db,
        fileSystem ?? const FileSystemServiceImpl(),
      );
  final LibrarySourceRevisions _sources;

  final AppDatabase _db;
  final SyncEventLocalDataSource _events;
  static const type = 'privacy_placement';
  static const _baselineKey = 'sync_privacy_placement_baseline_v2';
  static final _identity = RegExp(r'^(archive|book):[a-f0-9]{64}$');

  static bool valid(SyncEvent event) =>
      event.entityType == type &&
      event.operation == SyncOperation.update &&
      _identity.hasMatch(event.entityId) &&
      event.payload['private'] is bool &&
      event.payload['changedAt'] is String &&
      DateTime.tryParse(event.payload['changedAt'] as String) != null &&
      event.payload.keys.every((key) => key == 'private' || key == 'changedAt');

  // Only a complete, ordered set of content revisions identifies a book.
  // Local filenames, roots and cross-device chapter sort keys can all differ.
  static String? _identityOf(List<IndexedChapter> chapters) {
    if (chapters.isEmpty) return null;
    final sortedKeys = <String>{};
    final revisions = <String>[];
    for (final entry in chapters) {
      final revision = entry.fingerprint;
      if (revision == null || !sortedKeys.add(entry.chapter.sortKey)) {
        return null;
      }
      revisions.add(revision);
    }
    const filePrefix = 'sha256-file:';
    if (revisions.length == 1 && revisions.first.startsWith(filePrefix)) {
      final name = SyncKeys.comicSyncKey(chapters.single.chapter.path);
      if (ComicFileRules.isArchivePath(name)) {
        return 'archive:${revisions.first.substring(filePrefix.length)}';
      }
    }
    return 'book:${sha256.convert(utf8.encode(jsonEncode(revisions)))}';
  }

  Future<Map<int, String>> _identities({int? comicId}) async {
    final chapters = await _sources.availableChapters(comicId: comicId);
    if (chapters.isEmpty) return {};
    final identities = <int, String>{
      for (final book in chapters.entries)
        if (_identityOf(book.value) case final String key) book.key: key,
    };
    // An incoming multi-chapter book can briefly contain just its first
    // archive. Withhold that partial identity while more chapters are known.
    final tasks = _db.transferTasks;
    final planned =
        await (_db.selectOnly(tasks, distinct: true)
              ..addColumns([tasks.comicSyncKey, tasks.chapterSortKey])
              ..where(
                tasks.direction.equals('download') &
                    tasks.state.isNotIn(['completed', 'canceled']),
              ))
            .get();
    if (planned.isEmpty || identities.isEmpty) return identities;
    final needed = <String, Set<String>>{};
    for (final task in planned) {
      needed
          .putIfAbsent(task.read(tasks.comicSyncKey)!, () => {})
          .add(task.read(tasks.chapterSortKey)!);
    }
    final books =
        await (_db.select(_db.comics)..where(
              (book) => comicId == null
                  ? const Constant(true)
                  : book.id.equals(comicId),
            ))
            .get();
    for (final book in books) {
      final expected = needed[SyncKeys.comicSyncKey(book.sourcePath)];
      if (expected != null &&
          !{
            for (final chapter in chapters[book.id] ?? <IndexedChapter>[])
              chapter.chapter.sortKey,
          }.containsAll(expected)) {
        identities.remove(book.id);
      }
    }
    return identities;
  }

  Future<SyncEvent?> _pending(int id) async {
    final json = await _db.appSettingDao.get(
      SyncStorageKeys.privacyPending(id),
    );
    return json == null
        ? null
        : SyncProtocol.eventFromJson(jsonDecode(json) as Map<String, dynamic>);
  }

  Future<void> recordLocal(int comicId, bool hidden, String deviceId) =>
      _db.transaction(() async {
        final identities = await _identities();
        final key = identities[comicId];
        final previous = key == null
            ? null
            : await _events.latestFor(type, key);
        final pending = await _pending(comicId);
        var time = DateTime.now().toUtc();
        for (final known in [previous, pending].nonNulls) {
          if (!time.isAfter(known.changedAt)) {
            time = known.changedAt.add(const Duration(microseconds: 1));
          }
        }
        final decision = _decision(hidden, deviceId, time);
        await _save(comicId, decision, identities, excludeSource: true);
      });

  SyncEvent _decision(bool hidden, String deviceId, DateTime time) => SyncEvent(
    eventId: generateUuidV4(),
    entityType: type,
    entityId: '',
    deviceId: deviceId,
    operation: SyncOperation.update,
    timestamp: time,
    payload: {'private': hidden, 'changedAt': time.toUtc().toIso8601String()},
  );

  Future<void> _save(
    int id,
    SyncEvent decision,
    Map<int, String> identities, {
    bool excludeSource = false,
  }) async {
    final key = identities[id];
    final pendingKey = SyncStorageKeys.privacyPending(id);
    if (key == null) {
      await _db.appSettingDao.set(
        pendingKey,
        jsonEncode(SyncProtocol.eventToJson(decision)),
      );
      return;
    }
    final event = SyncProtocol.eventFromJson({
      ...SyncProtocol.eventToJson(decision),
      'entityId': key,
    });
    await _events.insertEvent(event);
    await _db.appSettingDao.remove(pendingKey);
    await _applyCopies(key, identities, except: excludeSource ? id : null);
    if (excludeSource && event.payload['private'] == false) {
      final book = await _db.comicDao.getById(id);
      if (book != null) await _releaseRegistry(book);
    }
  }

  Future<void> backfill(String deviceId) async {
    final unresolved = await _db.transaction(() async {
      final needsBaseline = await _db.appSettingDao.get(_baselineKey) == null;
      const prefix = SyncStorageKeys.privacyPendingPrefix;
      final pending =
          await (_db.select(_db.appSettings)..where(
                (row) => row.key.isBetweenValues(prefix, '${prefix}9\u007f'),
              ))
              .get();
      if (!needsBaseline && pending.isEmpty) return <int>[];
      final identities = await _identities();
      final books = {
        for (final book in await _db.comicDao.getAll()) book.id: book,
      };
      final pendingIds = <int>{};
      final unresolved = <int>[];
      for (final row in pending) {
        final id = int.parse(row.key.substring(prefix.length));
        pendingIds.add(id);
        if (!books.containsKey(id)) {
          await _db.appSettingDao.remove(row.key);
        } else if (identities.containsKey(id)) {
          await _save(
            id,
            SyncProtocol.eventFromJson(
              jsonDecode(row.value) as Map<String, dynamic>,
            ),
            identities,
          );
        } else {
          unresolved.add(id);
        }
      }
      if (needsBaseline) {
        for (final book in books.values) {
          if (!book.isPrivate || pendingIds.contains(book.id)) continue;
          final key = identities[book.id];
          if (key != null && await _events.latestFor(type, key) != null) {
            continue;
          }
          await _save(
            book.id,
            _decision(true, deviceId, DateTime.utc(1970)),
            identities,
          );
          if (key == null) unresolved.add(book.id);
        }
        await _db.appSettingDao.set(_baselineKey, '1');
      }
      return unresolved;
    });
    if (unresolved.isEmpty) return;
    // Older private sources do not enter the public background indexer.
    // Keep file I/O outside the transaction. Large archives can finish after
    // this network request; the persisted event is sent on the next exchange.
    final work = _recovery[_db] ??= _recoverFingerprints(unresolved)
        .whenComplete(() {
          _recovery[_db] = null;
        });
    await work.timeout(const Duration(milliseconds: 250), onTimeout: () {});
  }

  static final _recovery = Expando<Future<void>>();

  Future<void> _recoverFingerprints(List<int> ids) async {
    for (final id in ids) {
      try {
        await _sources.recoverMissing(id);
        await restoreIndexedBook(id);
      } catch (error, stack) {
        AppLogger.w('隐私归档未取得完整内容摘要，保留待同步决定', error, stack);
      }
    }
  }

  Future<bool> apply(SyncEvent event) async =>
      _applyCopies(event.entityId, await _identities());

  Future<bool> _applyCopies(
    String key,
    Map<int, String> identities, {
    int? except,
  }) async {
    final ids = identities.entries
        .where((book) => book.value == key && book.key != except)
        .map((book) => book.key)
        .toList();
    if (ids.isEmpty) return false;
    final winner = await _events.latestFor(type, key);
    if (winner == null) return false;
    final books = await (_db.select(
      _db.comics,
    )..where((book) => book.id.isIn(ids))).get();
    var changed = false;
    for (final book in books) {
      changed = await _project(book, winner) || changed;
    }
    return changed;
  }

  Future<bool> _hasDecisions() async {
    final table = _db.syncEvents;
    return await (_db.selectOnly(table)
              ..addColumns([table.eventId])
              ..where(table.entityType.equals(type))
              ..limit(1))
            .getSingleOrNull() !=
        null;
  }

  Future<void> restoreIndexedBook(int comicId) => _db.transaction(() async {
    final pending = await _pending(comicId);
    if (pending != null) {
      final identities = await _identities();
      if (identities.containsKey(comicId)) {
        await _save(comicId, pending, identities);
      }
      return;
    }
    if (!await _hasDecisions()) return;
    final key = (await _identities(comicId: comicId))[comicId];
    if (key == null) return;
    final winner = await _events.latestFor(type, key);
    if (winner == null) return;
    final book = await _db.comicDao.getById(comicId);
    if (book != null) await _project(book, winner);
  });

  Future<void> restore(String comicKey) async {
    for (final book in await _db.comicDao.getAll()) {
      if (SyncKeys.comicSyncKey(book.sourcePath) == comicKey) {
        await restoreIndexedBook(book.id);
      }
    }
  }

  Future<bool> _project(ComicRow book, SyncEvent winner) async {
    final hidden = winner.payload['private'] as bool;
    if (!hidden) await _releaseRegistry(book);
    return LibraryDirectoryService(_db).applyRemotePrivacy(book, hidden);
  }

  Future<void> _releaseRegistry(ComicRow book) async {
    final key = SyncKeys.comicSyncKey(book.sourcePath);
    final others =
        await (_db.select(_db.comics)..where(
              (c) => c.isPrivate.equals(true) & c.id.equals(book.id).not(),
            ))
            .get();
    if (!others.any(
      (other) => SyncKeys.comicSyncKey(other.sourcePath) == key,
    )) {
      await PrivateTransferRegistry(_db).forget(key);
    }
  }
}
