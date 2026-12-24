import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../library/data/local/keys/library_storage_keys.dart';
import '../../library/domain/entities/reading_progress.dart';
import '../../library/domain/entities/bookmark_codec.dart';
import '../../reader/data/services/reader_engine_impl.dart';
import '../../reader/domain/entities/reader_config.dart';
import '../../sync/domain/sync_keys.dart';
import '../../sync/metadata/domain/sync_event_sink.dart';
import '../domain/library_backup.dart';

/// A consistent metadata snapshot and transactional merge into an existing library.
/// A backup never grants filesystem access and never creates fake source entries.
class LibraryBackupService {
  LibraryBackupService(this._db, {this.events});
  final AppDatabase _db;
  final SyncEventSink? events;

  Future<LibraryBackup> export() => _export(includePrivate: true);

  /// Exclude private rows before serializing so a damaged/large private note
  /// cannot prevent an explicitly public-only automatic snapshot.
  Future<LibraryBackup> exportPublic() => _export(includePrivate: false);

  Future<LibraryBackup> _export({
    required bool includePrivate,
  }) => _db.transaction(() async {
    final comicQuery = _db.select(_db.comics)
      ..orderBy([(comic) => OrderingTerm.asc(comic.id)]);
    if (!includePrivate) comicQuery.where((t) => t.isPrivate.equals(false));
    final comics = await comicQuery.get();
    final chapters = await _db.select(_db.chapters).get();
    final progress = await _db.select(_db.readingProgresses).get();
    final pages = await _db.select(_db.comicFavoritePages).get();
    final tags = await _db.select(_db.tags).get();
    final comicTags = await _db.select(_db.comicTags).get();
    final collections = await _db.select(_db.collections).get();
    final members = await _db.select(_db.collectionComics).get();
    final settings = {
      for (final row in await _db.select(_db.appSettings).get())
        row.key: row.value,
    };
    final chapterById = {for (final c in chapters) c.id: c};
    final tagById = {for (final t in tags) t.id: t.name};
    final collectionById = {for (final c in collections) c.id: c.name};
    final progressByComic = {for (final p in progress) p.comicId: p};
    final exportedIds = comics.map((c) => c.id).toSet();
    final bookmarksByComic = <int, List<Map<String, dynamic>>>{};
    for (final row in settings.entries) {
      final location = LibraryStorageKeys.parseBookmark(row.key);
      if (location == null || !exportedIds.contains(location.comicId)) continue;
      final chapter = chapterById[location.chapterId];
      if (chapter == null ||
          chapter.comicId != location.comicId ||
          !_validPage(chapter, location.page)) {
        continue;
      }
      final bookmark = BookmarkCodec.fromJson(
        jsonDecode(row.value) as Map<String, dynamic>,
        comicId: location.comicId,
        chapterId: chapter.id,
        page: location.page,
      );
      if (bookmark.entryId != location.entryId) {
        throw const FormatException('书签标识与存储记录不一致');
      }
      (bookmarksByComic[location.comicId] ??= []).add({
        ...BookmarkCodec.toJson(bookmark),
        'chapter': chapter.sortKey,
        'page': location.page,
      });
    }
    final result = <Map<String, dynamic>>[];
    for (final comic in comics) {
      final p = progressByComic[comic.id];
      final chapter = chapterById[p?.chapterId];
      final pairings = <Map<String, dynamic>>[];
      for (final c in chapters.where((c) => c.comicId == comic.id)) {
        final raw =
            settings[ReaderConfigLocalDataSource.pairingKey(comic.id, c.id)];
        if (raw == null) continue;
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final keys = (decoded['sourceKeys'] as List).cast<String>();
        pairings.add({'chapter': c.sortKey, 'sourceKeys': keys});
      }
      result.add({
        'key': SyncKeys.comicSyncKey(comic.sourcePath),
        'title': comic.title,
        'sortKey': comic.sortKey,
        'author': comic.author,
        'favorite': comic.favorite,
        'private': comic.isPrivate,
        'updatedAt': comic.updatedAt.toUtc().toIso8601String(),
        'lastReadAt': comic.lastReadAt?.toUtc().toIso8601String(),
        'tags': [
          for (final link in comicTags.where((t) => t.comicId == comic.id))
            if (tagById[link.tagId] case final String name) name,
        ],
        'collections': [
          for (final link in members.where((m) => m.comicId == comic.id))
            if (collectionById[link.collectionId] case final String name) name,
        ],
        'progress': p == null || chapter == null
            ? null
            : {
                'chapter': chapter.sortKey,
                'page': p.page,
                'part': p.pagePart,
                'pageFraction': p.pageFraction,
                'viewportFraction': p.viewportFraction,
                'updatedAt': p.updatedAt.toUtc().toIso8601String(),
              },
        'favoritePages': [
          for (final page in pages.where((p) => p.comicId == comic.id))
            if (chapterById[page.chapterId] case final ChapterRow c)
              {'chapter': c.sortKey, 'page': page.page},
        ],
        'readerConfig': _readConfig(
          settings[ReaderConfigLocalDataSource.configKey(comic.id)],
        ),
        'pairings': pairings,
        'bookmarks': bookmarksByComic[comic.id] ?? const [],
      });
    }
    return LibraryBackup.parse(
      jsonEncode({
        'format': LibraryBackup.format,
        'version': LibraryBackup.version,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'readerConfig': _readConfig(
          settings[ReaderConfigLocalDataSource.globalKey],
        ),
        'tags': tags.map((t) => t.name).toList(),
        'collections': collections.map((c) => c.name).toList(),
        'comics': result,
      }),
    );
  });

  /// Check every value before offering a restore. No database writes occur here.
  Future<BackupPreview> preview(LibraryBackup backup) =>
      previewMapped(backup, const {});

  Future<List<BackupMappingOption>> mappingOptions(LibraryBackup backup) async {
    final matches = await _matching(backup);
    return [
      for (final (index, item) in backup.comics.indexed)
        BackupMappingOption(
          index: index,
          title: item['title'] as String,
          key: item['key'] as String,
          automaticComicId: matches.matched[item]?.id,
        ),
    ];
  }

  Future<List<BackupLocalTarget>> localMappingTargets() async => [
    for (final comic in await _db.comicDao.getAll())
      if (!comic.isPrivate)
        BackupLocalTarget(id: comic.id, title: '${comic.title} · #${comic.id}'),
  ];

  /// Explicit choices are keyed by backup row, so duplicated historical keys can
  /// be resolved without silently assigning both rows to the same local comic.
  Future<BackupPreview> previewMapped(
    LibraryBackup backup,
    Map<int, int> mappings,
  ) async {
    _validateConfigs(backup);
    final map = await _matching(backup, mappings: mappings);
    var missingChapters = 0;
    for (final item in map.matched.entries) {
      final chapters = await _chapters(item.value.id);
      for (final location in _locations(item.key)) {
        final chapter = _chapter(chapters, location['chapter'] as String);
        if (chapter == null || !_validLocation(chapter, location)) {
          missingChapters++;
        }
      }
    }
    return BackupPreview(
      backup: backup,
      matched: map.matched.length,
      missing: map.missing,
      ambiguous: map.ambiguous,
      missingChapters: missingChapters,
      privateComics: backup.comics.where((c) => c['private'] == true).length,
    );
  }

  /// Recompute matches inside the transaction: a scan may have changed the library
  /// since the preview. Missing/ambiguous matches never overwrite another comic.
  Future<BackupRestoreResult> restore(LibraryBackup backup) =>
      restoreMapped(backup, const {});

  Future<BackupRestoreResult> restoreMapped(
    LibraryBackup backup,
    Map<int, int> mappings,
  ) async {
    _validateConfigs(backup);
    return _db.transaction(() async {
      final readerConfigs = ReaderConfigLocalDataSource(_db, events: events);
      final matches = await _matching(backup, mappings: mappings);
      var skippedLocations = 0;
      for (final name in backup.tags) {
        await _tag(name);
      }
      for (final name in backup.collections) {
        await _collection(name);
      }
      if (backup.readerConfig case final config?) {
        await readerConfigs.save(_config(config));
      }
      for (final entry in matches.matched.entries) {
        final item = entry.key;
        final comic = entry.value;
        final syncAllowed = !comic.isPrivate && item['private'] != true;
        final chapters = await _chapters(comic.id);
        final savedLastRead = item['lastReadAt'] == null
            ? null
            : DateTime.parse(item['lastReadAt'] as String);
        final lastRead =
            comic.lastReadAt == null ||
                (savedLastRead != null &&
                    savedLastRead.isAfter(comic.lastReadAt!))
            ? savedLastRead
            : comic.lastReadAt;
        await (_db.update(
          _db.comics,
        )..where((t) => t.id.equals(comic.id))).write(
          ComicsCompanion(
            title: Value(item['title'] as String),
            sortKey: Value(item['sortKey'] as String),
            author: Value(item['author'] as String?),
            favorite: Value(item['favorite'] as bool),
            // Restoring a public backup cannot reveal an existing private comic.
            isPrivate: Value(comic.isPrivate || item['private'] == true),
            lastReadAt: Value(lastRead),
            updatedAt: Value(DateTime.now()),
          ),
        );
        if (syncAllowed) {
          await events?.recordFavorite(
            comicId: comic.id,
            favorite: item['favorite'] as bool,
          );
        }
        for (final name in (item['tags'] as List).cast<String>()) {
          await _db
              .into(_db.comicTags)
              .insertOnConflictUpdate(
                ComicTagsCompanion.insert(
                  comicId: comic.id,
                  tagId: await _tag(name),
                ),
              );
          if (syncAllowed) {
            await events?.recordComicTag(
              comicId: comic.id,
              tagName: name,
              assigned: true,
            );
          }
        }
        for (final name in (item['collections'] as List).cast<String>()) {
          await _db.collectionDao.addComic(await _collection(name), comic.id);
          if (syncAllowed) {
            await events?.recordCollectionComic(
              collectionName: name,
              comicId: comic.id,
              member: true,
            );
          }
        }
        if (item['progress'] case final Map<String, dynamic> p) {
          final chapter = _chapter(chapters, p['chapter'] as String);
          if (chapter == null || !_validPage(chapter, p['page'] as int)) {
            skippedLocations++;
          } else {
            final local = await _db.readingProgressDao.getByComic(comic.id);
            final savedAt = DateTime.parse(p['updatedAt'] as String);
            if (local == null || !local.updatedAt.isAfter(savedAt)) {
              final fraction = (p['pageFraction'] as num?)?.toDouble();
              final viewport = fraction == null
                  ? 0.0
                  : (p['viewportFraction'] as num).toDouble();
              bool? accepted;
              if (syncAllowed) {
                accepted = await events?.recordProgress(
                  comicId: comic.id,
                  chapterId: chapter.id,
                  page: p['page'] as int,
                  pagePart: ReadingPagePart.values.byName(p['part'] as String),
                  scrollOffset: 0,
                  pageFraction: fraction,
                  viewportFraction: viewport,
                  updatedAt: savedAt,
                );
              }
              if (accepted == false) {
                await (_db.update(
                  _db.comics,
                )..where((row) => row.id.equals(comic.id))).write(
                  ComicsCompanion(lastReadAt: Value(comic.lastReadAt)),
                );
              } else {
                await _db
                    .into(_db.readingProgresses)
                    .insertOnConflictUpdate(
                      ReadingProgressesCompanion.insert(
                        id: local == null
                            ? const Value.absent()
                            : Value(local.id),
                        comicId: comic.id,
                        chapterId: Value(chapter.id),
                        page: Value(p['page'] as int),
                        pagePart: Value(p['part'] as String),
                        pageFraction: Value(fraction),
                        viewportFraction: Value(viewport),
                        updatedAt: Value(savedAt),
                      ),
                    );
              }
            }
          }
        }
        for (final p
            in (item['favoritePages'] as List).cast<Map<String, dynamic>>()) {
          final chapter = _chapter(chapters, p['chapter'] as String);
          if (chapter == null || !_validPage(chapter, p['page'] as int)) {
            skippedLocations++;
            continue;
          }
          await _db
              .into(_db.comicFavoritePages)
              .insert(
                ComicFavoritePagesCompanion.insert(
                  comicId: comic.id,
                  chapterId: Value(chapter.id),
                  page: p['page'] as int,
                ),
                mode: InsertMode.insertOrIgnore,
              );
          if (syncAllowed) {
            await events?.recordFavoritePage(
              comicId: comic.id,
              chapterId: chapter.id,
              page: p['page'] as int,
              favorite: true,
            );
          }
        }
        for (final item
            in (item['bookmarks'] as List? ?? const [])
                .cast<Map<String, dynamic>>()) {
          final chapter = _chapter(chapters, item['chapter'] as String);
          final page = item['page'] as int;
          if (chapter == null || !_validLocation(chapter, item)) {
            skippedLocations++;
            continue;
          }
          final key = LibraryStorageKeys.bookmark(
            comic.id,
            chapter.id,
            page,
            entryId: item['entryId'] as String?,
          );
          final existingRaw = await _db.appSettingDao.get(key);
          final local = existingRaw == null
              ? null
              : BookmarkCodec.fromJson(
                  jsonDecode(existingRaw) as Map<String, dynamic>,
                  comicId: comic.id,
                  chapterId: chapter.id,
                  page: page,
                );
          final bookmark = BookmarkCodec.fromJson(
            item,
            comicId: comic.id,
            chapterId: chapter.id,
            page: page,
            fallbackMetadata: local,
          );
          final localUpdatedAt = local?.updatedAt;
          if (localUpdatedAt != null &&
              (bookmark.updatedAt == null ||
                  localUpdatedAt.isAfter(bookmark.updatedAt!))) {
            continue;
          }
          final encoded = jsonEncode(BookmarkCodec.toJson(bookmark));
          if (encoded == existingRaw) continue;
          await _db.appSettingDao.set(key, encoded);
          if (syncAllowed) {
            await events?.recordBookmark(bookmark: bookmark, deleted: false);
          }
        }
        if (item['readerConfig'] case final Map<String, dynamic> config) {
          await readerConfigs.save(
            _config(config),
            comicId: comic.id,
            emitEvent: syncAllowed,
          );
        }
        for (final pairing
            in (item['pairings'] as List).cast<Map<String, dynamic>>()) {
          final chapter = _chapter(chapters, pairing['chapter'] as String);
          if (chapter == null) {
            skippedLocations++;
            continue;
          }
          await readerConfigs.savePairingStarts(comic.id, chapter.id, {
            ...await readerConfigs.loadPairingStarts(comic.id, chapter.id),
            ...(pairing['sourceKeys'] as List).cast<String>(),
          }, emitEvent: syncAllowed);
        }
      }
      return BackupRestoreResult(
        matches.matched.length,
        matches.missing + matches.ambiguous,
        skippedLocations,
      );
    });
  }

  Future<int> _tag(String name) async {
    final existing = await _db.tagDao.getByName(name);
    if (existing != null) return existing.id;
    final id = await _db.tagDao.insert(TagsCompanion.insert(name: name));
    await events?.recordTagChange(tagName: name, deleted: false);
    return id;
  }

  Future<int> _collection(String name) async {
    final existing = await _db.collectionDao.getByName(name);
    if (existing != null) return existing.id;
    final id = await _db.collectionDao.insert(
      CollectionsCompanion.insert(name: name),
    );
    await events?.recordCollectionChange(collectionName: name, deleted: false);
    return id;
  }

  Future<
    ({Map<Map<String, dynamic>, ComicRow> matched, int missing, int ambiguous})
  >
  _matching(LibraryBackup backup, {Map<int, int> mappings = const {}}) async {
    final byKey = <String, List<ComicRow>>{};
    final comics = await _db.select(_db.comics).get();
    final byId = {for (final comic in comics) comic.id: comic};
    if (mappings.keys.any(
          (index) => index < 0 || index >= backup.comics.length,
        ) ||
        mappings.values.any((id) => !byId.containsKey(id))) {
      throw const FormatException('重新关联的本地漫画已不存在，请重新预检');
    }
    if (mappings.values.toSet().length != mappings.length) {
      throw const FormatException('多条备份不能关联到同一本本地漫画');
    }
    for (final comic in comics) {
      byKey
          .putIfAbsent(SyncKeys.comicSyncKey(comic.sourcePath), () => [])
          .add(comic);
    }
    final counts = <String, int>{};
    for (final item in backup.comics) {
      final key = item['key'] as String;
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final matched = <Map<String, dynamic>, ComicRow>{};
    var missing = 0;
    var ambiguous = 0;
    for (final (index, item) in backup.comics.indexed) {
      final key = item['key'] as String;
      final explicit = mappings[index];
      if (explicit != null) {
        matched[item] = byId[explicit]!;
        continue;
      }
      final local = byKey[key] ?? [];
      if (local.isEmpty) {
        missing++;
      } else if (local.length != 1 || counts[key] != 1) {
        ambiguous++;
      } else {
        matched[item] = local.single;
      }
    }
    if (matched.values.map((comic) => comic.id).toSet().length !=
        matched.length) {
      throw const FormatException('关联与自动匹配指向同一本漫画，请重新选择');
    }
    return (matched: matched, missing: missing, ambiguous: ambiguous);
  }

  Future<Map<String, List<ChapterRow>>> _chapters(int comicId) async {
    final result = <String, List<ChapterRow>>{};
    for (final chapter in await _db.chapterDao.getByComic(comicId)) {
      result.putIfAbsent(chapter.sortKey, () => []).add(chapter);
    }
    return result;
  }

  ChapterRow? _chapter(Map<String, List<ChapterRow>> chapters, String key) {
    final items = chapters[key];
    return items?.length == 1 ? items!.single : null;
  }

  bool _validPage(ChapterRow chapter, int page) =>
      chapter.pageCount <= 0 || page < chapter.pageCount;

  bool _validLocation(ChapterRow chapter, Map<String, dynamic> location) {
    final page = location['page'];
    if (page is int && !_validPage(chapter, page)) return false;
    final crop = location['coverCrop'];
    if (crop is! Map) return true;
    // The backup parser has already validated the shape and ordering. Check
    // both ends against the mapped chapter without decoding snapshot bytes.
    return [
      crop['firstPage'],
      crop['lastPage'] ?? crop['secondPage'],
    ].whereType<int>().every((page) => _validPage(chapter, page));
  }

  Iterable<Map<String, dynamic>> _locations(Map<String, dynamic> comic) sync* {
    if (comic['progress'] case final Map<String, dynamic> p) yield p;
    yield* (comic['favoritePages'] as List).cast<Map<String, dynamic>>();
    yield* (comic['pairings'] as List).cast<Map<String, dynamic>>();
    yield* (comic['bookmarks'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  Map<String, dynamic>? _readConfig(String? raw) => raw == null
      ? null
      : _config(jsonDecode(raw) as Map<String, dynamic>).toJson();

  void _validateConfigs(LibraryBackup backup) {
    if (backup.readerConfig case final config?) _config(config);
    for (final comic in backup.comics) {
      if (comic['readerConfig'] case final Map<String, dynamic> config) {
        _config(config);
      }
    }
  }

  ReaderConfig _config(Map<String, dynamic> json) {
    try {
      final config = ReaderConfig.fromJson(json);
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
    } catch (_) {
      throw const FormatException('备份中的阅读设置无效');
    }
  }
}
