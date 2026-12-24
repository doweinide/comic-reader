import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/public_chapter_query.dart';
import '../../../../core/utils/uuid.dart';
import '../../../reader/data/services/reader_engine_impl.dart';
import '../../../reader/domain/entities/reader_config.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/sync_keys.dart';
import 'manifest_builder.dart';
import 'sync_event_local_data_source.dart';

typedef _ReaderSettingScope = ({
  String? comicKey,
  String? chapterKey,
  String? revision,
});

/// Synchronizes reader settings without sharing database IDs or viewport pixels.
class ReaderSettingsSync {
  ReaderSettingsSync(this._db, this._events)
    : _settings = ReaderConfigLocalDataSource(_db);

  static const configType = 'reader_config';
  static const pairingType = 'reader_pairing';
  static final _baseline = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  static final _revisionFormat = RegExp(r'^sha256-(file|pages):[a-f0-9]{64}$');

  final AppDatabase _db;
  final SyncEventLocalDataSource _events;
  final ReaderConfigLocalDataSource _settings;

  static String _entityId(_ReaderSettingScope scope) => scope.comicKey == null
      ? 'global'
      : Uri(
          queryParameters: {
            'comic': scope.comicKey,
            'chapter': ?scope.chapterKey,
            'revision': ?scope.revision,
          },
        ).query;

  static _ReaderSettingScope _configScope(String? comicKey) =>
      (comicKey: comicKey, chapterKey: null, revision: null);

  Future<bool> recordConfig(
    String deviceId, {
    int? comicId,
    required ReaderConfig? config,
  }) async {
    final comic = comicId == null ? null : await _db.comicDao.getById(comicId);
    if (comicId != null && (comic == null || comic.isPrivate)) return false;
    final key = comic == null ? null : SyncKeys.comicSyncKey(comic.sourcePath);
    if (key != null && !await _hasUniquePublicBook(key)) return false;
    return _record(
      deviceId,
      configType,
      _configScope(key),
      value: config?.toJson(),
    );
  }

  Future<bool> recordPairing(
    String deviceId, {
    required int comicId,
    required int chapterId,
    required Set<String> sourceKeys,
  }) async {
    final comic = await _db.comicDao.getById(comicId);
    if (comic == null || comic.isPrivate) return false;
    if (!await _hasUniquePublicBook(SyncKeys.comicSyncKey(comic.sourcePath))) {
      return false;
    }
    final scope = await _pairingScope(comic, chapterId);
    if (scope == null) return false;
    return _record(
      deviceId,
      pairingType,
      scope,
      value: _sortedKeys(sourceKeys),
    );
  }

  Future<bool> _hasUniquePublicBook(String key) async =>
      ManifestLibraryIndex(await _db.comicDao.getAll()).visible.contains(key);

  static List<String>? _sortedKeys(Set<String> keys) =>
      keys.isEmpty ? null : (keys.toList()..sort());

  Future<bool> _record(
    String deviceId,
    String type,
    _ReaderSettingScope scope, {
    required Object? value,
    bool baseline = false,
  }) async {
    final entityId = _entityId(scope);
    final previous = await _events.latestFor(type, entityId);
    if (baseline && previous != null) return false;
    final now = baseline ? _baseline : DateTime.now();
    final changedAt = previous != null && !now.isAfter(previous.changedAt)
        ? previous.changedAt.add(const Duration(microseconds: 1))
        : now;
    return _events.insertEvent(
      SyncEvent(
        eventId: generateUuidV4(),
        deviceId: deviceId,
        entityType: type,
        entityId: entityId,
        operation: value == null ? SyncOperation.delete : SyncOperation.update,
        timestamp: changedAt,
        version: (previous?.version ?? -1) + 1,
        payload: {
          'comicSyncKey': ?scope.comicKey,
          'chapterSortKey': ?scope.chapterKey,
          'chapterRevision': ?scope.revision,
          (type == configType ? 'config' : 'sourceKeys'): ?value,
          'changedAt': changedAt.toUtc().toIso8601String(),
        },
      ),
    );
  }

  /// Historic KV settings have no saved timestamp. Publish only stored values
  /// and give them an epoch time, so they never overwrite a later edit or reset.
  Future<void> backfill(String deviceId, {void Function()? check}) =>
      _db.transaction(() async {
        final rows =
            await (_db.select(_db.appSettings)..where(
                  (row) =>
                      row.key.equals(ReaderConfigLocalDataSource.globalKey) |
                      row.key.isBetweenValues(
                        ReaderConfigLocalDataSource.comicKeyPrefix,
                        '${ReaderConfigLocalDataSource.comicKeyPrefix}\u007f',
                      ) |
                      row.key.isBetweenValues(
                        ReaderConfigLocalDataSource.pairingKeyPrefix,
                        '${ReaderConfigLocalDataSource.pairingKeyPrefix}\u007f',
                      ),
                ))
                .get();
        if (rows.isEmpty) return;
        final visible = ManifestLibraryIndex(await _db.comicDao.getAll());
        final books = {
          for (final key in visible.visible)
            visible.entries[key]!.id: visible.entries[key]!,
        };
        for (final row in rows) {
          check?.call();
          if (row.key == ReaderConfigLocalDataSource.globalKey) {
            await _backfillConfig(deviceId, _configScope(null), row.value);
          } else if (row.key.startsWith(
            ReaderConfigLocalDataSource.comicKeyPrefix,
          )) {
            final book =
                books[int.tryParse(
                  row.key.substring(
                    ReaderConfigLocalDataSource.comicKeyPrefix.length,
                  ),
                )];
            if (book == null) continue;
            await _backfillConfig(
              deviceId,
              _configScope(SyncKeys.comicSyncKey(book.sourcePath)),
              row.value,
            );
          } else {
            final ids = row.key
                .substring(ReaderConfigLocalDataSource.pairingKeyPrefix.length)
                .split('_');
            if (ids.length != 2) continue;
            final book = books[int.tryParse(ids[0])];
            final chapter = int.tryParse(ids[1]);
            if (book == null || chapter == null) continue;
            final scope = await _pairingScope(book, chapter);
            if (scope != null) {
              await _backfillPairing(deviceId, scope, row.value);
            }
          }
        }
        check?.call();
      });

  Future<void> _backfillConfig(
    String deviceId,
    _ReaderSettingScope scope,
    String? raw,
  ) async {
    final config = ReaderConfigLocalDataSource.decodeConfig(raw);
    if (config != null) {
      await _record(
        deviceId,
        configType,
        scope,
        value: config.toJson(),
        baseline: true,
      );
    }
  }

  Future<void> _backfillPairing(
    String deviceId,
    _ReaderSettingScope scope,
    String? raw,
  ) async {
    final keys = _sortedKeys(
      ReaderConfigLocalDataSource.decodePairingStarts(raw),
    );
    if (keys != null) {
      await _record(deviceId, pairingType, scope, value: keys, baseline: true);
    }
  }

  /// Materialization is transactional with the authenticated incoming event.
  /// Unavailable public sources are replayed by the normal source-registration path.
  Future<bool> apply(SyncEvent event, String localDeviceId) async {
    final scope = _parseScope(event);
    if (scope == null) return false;
    final value = _parseValue(event);
    if (event.operation != SyncOperation.delete && value == null) return false;
    if (event.payload['changedAt'] case final String raw
        when DateTime.tryParse(raw) == null) {
      return false;
    }

    final index = scope.comicKey == null
        ? null
        : ManifestLibraryIndex(await _db.comicDao.getAll());
    if (index?.hidden.contains(scope.comicKey) == true) return false;
    final comic = index?.visible.contains(scope.comicKey) == true
        ? index!.entries[scope.comicKey]
        : null;
    final chapter = comic == null || scope.chapterKey == null
        ? null
        : await _matchingChapter(comic, scope);
    final available =
        scope.comicKey == null ||
        (comic != null && (scope.chapterKey == null || chapter != null));
    if (available) {
      if (chapter != null) {
        await _backfillPairing(
          localDeviceId,
          scope,
          await _db.appSettingDao.get(
            ReaderConfigLocalDataSource.pairingKey(comic!.id, chapter),
          ),
        );
      } else {
        await _backfillConfig(
          localDeviceId,
          scope,
          await _db.appSettingDao.get(
            ReaderConfigLocalDataSource.configKey(comic?.id),
          ),
        );
      }
    }
    final sanitized = SyncEvent(
      eventId: event.eventId,
      deviceId: event.deviceId,
      entityType: event.entityType,
      entityId: event.entityId,
      operation: event.operation,
      timestamp: event.changedAt,
      version: event.version,
      payload: {
        'comicSyncKey': ?scope.comicKey,
        'chapterSortKey': ?scope.chapterKey,
        'chapterRevision': ?scope.revision,
        if (value is ReaderConfig) 'config': value.toJson(),
        if (value is Set<String>)
          'sourceKeys': _sortedKeys(value) ?? const <String>[],
        'changedAt': event.changedAt.toUtc().toIso8601String(),
      },
    );
    final latest = await _events.latestFor(event.entityType, event.entityId);
    if (!await _events.insertEvent(sanitized) ||
        !available ||
        (latest != null && SyncEvent.compareChanges(sanitized, latest) <= 0)) {
      return false;
    }
    await _write(event.entityType, value, comic?.id, chapter);
    return true;
  }

  Future<void> restore(String comicKey, {String? chapterKey}) async {
    final configId = _entityId(_configScope(comicKey));
    final config = await _events.latestFor(configType, configId);
    // The URI-encoded IDs are ASCII. Do not load the source catalog or chapter
    // revisions while scanning ordinary books with no reader-settings history.
    final chapterPrefix = _entityId((
      comicKey: comicKey,
      chapterKey: chapterKey,
      revision: null,
    ));
    final prefix =
        '$chapterPrefix&${chapterKey == null ? 'chapter' : 'revision'}=';
    final events = _db.syncEvents;
    final pairingQuery = _db.selectOnly(events)
      ..addColumns([events.eventId])
      ..where(
        events.entityType.equals(pairingType) &
            events.entityId.isBetweenValues(prefix, '$prefix\u007f'),
      )
      ..limit(1);
    final hasPairings = await pairingQuery.getSingleOrNull() != null;
    if (config == null && !hasPairings) return;
    final index = ManifestLibraryIndex(await _db.comicDao.getAll());
    if (!index.visible.contains(comicKey)) return;
    final comic = index.entries[comicKey]!;
    if (config != null) {
      await _write(configType, _parseValue(config), comic.id, null);
    }
    if (!hasPairings) return;
    final chapters = await _db.chapterDao.getByComic(comic.id);
    final unique = <String, List<ChapterRow>>{};
    for (final chapter in chapters) {
      if (chapterKey == null || chapter.sortKey == chapterKey) {
        (unique[chapter.sortKey] ??= []).add(chapter);
      }
    }
    for (final matches in unique.values.where(
      (chapters) => chapters.length == 1,
    )) {
      final chapter = matches.single;
      final scope = await _pairingScope(comic, chapter.id);
      if (scope == null) continue;
      final correction = await _events.latestFor(pairingType, _entityId(scope));
      if (correction != null) {
        await _write(
          pairingType,
          _parseValue(correction),
          comic.id,
          chapter.id,
        );
      }
    }
  }

  Future<void> _write(
    String type,
    Object? value,
    int? comicId,
    int? chapterId,
  ) async {
    if (type == pairingType) {
      await _settings.savePairingStarts(
        comicId!,
        chapterId!,
        value as Set<String>? ?? const {},
      );
    } else if (value is ReaderConfig) {
      await _settings.save(value, comicId: comicId);
    } else {
      await _db.appSettingDao.remove(
        ReaderConfigLocalDataSource.configKey(comicId),
      );
    }
  }

  Future<_ReaderSettingScope?> _pairingScope(
    ComicRow comic,
    int chapterId,
  ) async {
    final row = await _db
        .customSelect(
          'SELECT sort_key, revision FROM (${PublicChapterQuery.sql}) WHERE id=? AND comic_id=?',
          variables: [Variable.withInt(chapterId), Variable.withInt(comic.id)],
        )
        .getSingleOrNull();
    final revision = row?.readNullable<String>('revision');
    if (row == null ||
        revision == null ||
        !_revisionFormat.hasMatch(revision)) {
      return null;
    }
    return (
      comicKey: SyncKeys.comicSyncKey(comic.sourcePath),
      chapterKey: row.read<String>('sort_key'),
      revision: revision,
    );
  }

  Future<int?> _matchingChapter(
    ComicRow comic,
    _ReaderSettingScope scope,
  ) async {
    final chapters = (await _db.chapterDao.getByComic(
      comic.id,
    )).where((chapter) => chapter.sortKey == scope.chapterKey).toList();
    if (chapters.length != 1) return null;
    final chapter = chapters.single;
    return (await _pairingScope(comic, chapter.id))?.revision == scope.revision
        ? chapter.id
        : null;
  }

  static _ReaderSettingScope? _parseScope(SyncEvent event) {
    final comic = event.payload['comicSyncKey'];
    final chapter = event.payload['chapterSortKey'];
    final revision = event.payload['chapterRevision'];
    if (comic != null && (comic is! String || comic.isEmpty)) return null;
    if (event.entityType == pairingType) {
      if (comic == null ||
          chapter is! String ||
          chapter.isEmpty ||
          revision is! String ||
          !_revisionFormat.hasMatch(revision)) {
        return null;
      }
    } else if (chapter != null || revision != null) {
      return null;
    }
    final scope = (
      comicKey: comic as String?,
      chapterKey: chapter as String?,
      revision: revision as String?,
    );
    return _entityId(scope) == event.entityId ? scope : null;
  }

  static Object? _parseValue(SyncEvent event) {
    if (event.operation == SyncOperation.delete) return null;
    if (event.entityType == pairingType) {
      final keys = event.payload['sourceKeys'];
      if (keys is! List ||
          keys.length > 4096 ||
          keys.any(
            (key) => key is! String || key.isEmpty || key.length > 1024,
          )) {
        return null;
      }
      return keys.cast<String>().toSet();
    }
    final raw = event.payload['config'];
    if (raw is! Map<String, dynamic> || jsonEncode(raw).length > 32768) {
      return null;
    }
    try {
      final config = ReaderConfig.fromJson(raw);
      double margin(double value) => value.isFinite ? value.clamp(0, .25) : 0;
      return config.copyWith(
        rotateQuarterTurns: config.rotateQuarterTurns % 4,
        pageTurnAnimMs: config.pageTurnAnimMs.clamp(0, 5000),
        margins: CropMargins(
          left: margin(config.margins.left),
          top: margin(config.margins.top),
          right: margin(config.margins.right),
          bottom: margin(config.margins.bottom),
        ),
      );
    } on TypeError {
      return null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}
