import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/error/exceptions.dart';
import '../../../sync/metadata/domain/sync_event_sink.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../services/alternate_comic_sources.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/entities/comic.dart';
import '../../domain/entities/comic_collection.dart';
import '../../domain/entities/comic_list_item.dart';
import '../../domain/entities/library_root.dart';
import '../../domain/entities/reading_progress.dart';
import '../../domain/entities/tag.dart';
import '../../domain/repositories/comic_repository.dart';
import '../local/bookmark_local_store.dart';
import '../local/chapter_row_mapping.dart';
import '../local/comic_row_mapping.dart';
import '../local/comic_shelf_query.dart';
import '../repositories/bookmark_repository_impl.dart';

/// Library 本地数据源：封装 Drift DAO 与 Row ↔ Entity 转换
///
/// 纯粹的转换 + 读写通道，不做业务判断；
/// 契约见 domain/repositories/，Repository 实现组合本类。
///
/// Phase 9：注入 [syncSink] 后，进度 / 收藏 / 标签 / 集合写入
/// 会同步产生 SyncEvent 进 Outbox（离线队列）；null = 不同步（测试）。
class LibraryLocalDataSource {
  /// [syncSink] 可选：注入后写入会产生同步事件（Phase 9）
  LibraryLocalDataSource(this._db, [this._syncSink, this._onChapterIndexed]);

  final AppDatabase _db;
  final SyncEventSink? _syncSink;
  final Future<void> Function(String sourcePath, String sortKey)?
  _onChapterIndexed;

  LibraryRootDao get _rootDao => _db.libraryRootDao;
  ComicDao get _comicDao => _db.comicDao;
  ChapterDao get _chapterDao => _db.chapterDao;
  ReadingProgressDao get _progressDao => _db.readingProgressDao;
  FileReferenceDao get _fileRefDao => _db.fileReferenceDao;
  TagDao get _tagDao => _db.tagDao;
  CollectionDao get _collectionDao => _db.collectionDao;

  // ---------------- LibraryRoot ----------------

  List<LibraryRoot> mapRoots(List<LibraryRootRow> rows) =>
      rows.map(_toRootEntity).toList();

  LibraryRoot _toRootEntity(LibraryRootRow row) => LibraryRoot(
    id: row.id,
    path: row.path,
    name: row.name,
    enabled: row.enabled,
    createdAt: row.createdAt,
    lastScanAt: row.lastScanAt,
  );

  Future<List<LibraryRoot>> getRoots() async =>
      mapRoots(await _rootDao.getAll());

  Stream<List<LibraryRoot>> watchRoots() => _rootDao.watchAll().map(mapRoots);

  Future<LibraryRoot?> getRoot(int id) async {
    final row = await _rootDao.getById(id);
    return row == null ? null : _toRootEntity(row);
  }

  Future<bool> hasRootWithPath(String path) async {
    final roots = await _rootDao.getAll();
    return roots.any((r) => r.path == path);
  }

  Future<LibraryRoot> insertRoot(String path, String name) async {
    final id = await _rootDao.insert(
      LibraryRootsCompanion.insert(path: path, name: name),
    );
    return LibraryRoot(id: id, path: path, name: name, enabled: true);
  }

  Future<void> updateRoot(LibraryRoot root) =>
      (_db.update(_db.libraryRoots)..where((t) => t.id.equals(root.id))).write(
        LibraryRootsCompanion(
          name: Value(root.name),
          enabled: Value(root.enabled),
          lastScanAt: Value(root.lastScanAt),
        ),
      );

  Future<void> markScanned(int id) =>
      (_db.update(_db.libraryRoots)..where((t) => t.id.equals(id))).write(
        LibraryRootsCompanion(lastScanAt: Value(DateTime.now())),
      );

  /// 删除根目录；[deleteIndex] 为 true 时同时删除其下漫画索引
  Future<void> deleteRoot(
    int id, {
    required bool deleteIndex,
    FileSystemService? files,
    AlternateSourceRebound? onRebound,
  }) => _db.transaction(() async {
    final root = await _rootDao.getById(id);
    final removed = <int>{};
    if (deleteIndex) {
      for (final comic in await _comicDao.getByLibraryRoot(id)) {
        if (files != null &&
            await promoteAlternateComicSource(
              _db,
              files,
              comic.id,
              excluded: (path) =>
                  path == root?.path || path == comic.sourcePath,
              onRebound: onRebound,
            )) {
          continue;
        }
        await BookmarkLocalStore(_db).removeComic(comic.id);
        await _comicDao.remove(comic.id);
        removed.add(comic.id);
      }
    }
    await forgetAlternateComicSources(
      _db,
      removedRootIds: {id},
      removedComicIds: removed,
    );
    await _rootDao.remove(id);
  });

  // ---------------- Comic ----------------

  List<Comic> mapComics(List<ComicRow> rows) =>
      rows.map((row) => row.toComic()).toList();

  Future<List<Comic>> getComics({String? search}) async =>
      mapComics(await _comicDao.getAll(search: search));

  Stream<List<Comic>> watchComics({String? search}) async* {
    // Drift watchAll 暂不支持条件，搜索在流内过滤（Phase 3 优化为 SQL 层）
    await for (final rows in _comicDao.watchAll()) {
      if (search == null || search.isEmpty) {
        yield mapComics(rows);
      } else {
        final pattern = search.toLowerCase();
        yield mapComics(
          rows.where((r) => r.title.toLowerCase().contains(pattern)).toList(),
        );
      }
    }
  }

  Future<List<Comic>> getComicsByRoot(int rootId) async =>
      mapComics(await _comicDao.getByLibraryRoot(rootId));

  Future<Comic?> getComic(int id) async {
    final row = await _comicDao.getById(id);
    return row?.toComic();
  }

  Stream<int> watchPublicCount() => _comicDao.watchPublicCount();

  Stream<List<ComicListItem>> watchPublicSearch(
    String query,
    int recentLimit, {
    int? resultLimit,
  }) => _comicDao
      .watchPublicSearch(query.trim(), recentLimit, resultLimit: resultLimit)
      .map(_toComicListItems);

  /// 响应式监听单本漫画（详情页使用）
  Stream<Comic?> watchComic(int id) =>
      _comicDao.watchById(id).map((row) => row?.toComic());

  /// 插入漫画（id 自增），返回带 id 的实体
  Future<Comic> insertComic(Comic comic) async {
    final row = await _db
        .into(_db.comics)
        .insertReturning(
          ComicsCompanion.insert(
            title: comic.title,
            sortKey: comic.sortKey,
            sourcePath: comic.sourcePath,
            author: Value(comic.author),
            coverPath: Value(comic.coverPath),
            libraryRootId: Value(comic.libraryRootId),
            isPrivate: Value(comic.isPrivate),
          ),
        );
    return row.toComic();
  }

  /// 漫画列表（SQL 层筛选 / 排序 + 章节数聚合，响应式）
  ///
  /// [excludePrivate] 为 true（默认）时隐藏隐私漫画；
  /// 已解锁的书架可传 false 以包含隐私内容。
  Stream<List<ComicListItem>> watchComicList({
    String? search,
    ComicFilter filter = ComicFilter.all,
    ComicSort sort = ComicSort.title,
    bool descending = false,
    bool excludePrivate = true,
  }) {
    Selectable<(ComicRow, int, double?)> query([Iterable<int>? ids]) =>
        _comicDao.selectComicList(
          onlyIds: ids,
          search: search,
          filter: filter.name,
          sort: sort.name,
          descending: descending,
          excludePrivate: excludePrivate,
        );
    if (filter == ComicFilter.read ||
        filter == ComicFilter.unread ||
        sort == ComicSort.lastRead) {
      return query().watch().map(_toComicListItems);
    }
    return watchStableShelf(_db, query);
  }

  Stream<Map<int, int>> watchPublicCountsByRoot() =>
      _comicDao.watchPublicCountsByRoot();

  Stream<List<ComicListItem>> watchPublicComicsByRoot(int rootId) =>
      _comicDao.watchPublicComicsByRoot(rootId).map(_toComicListItems);

  Stream<List<ComicListItem>> watchPrivateComics() =>
      _comicDao.watchPrivateComics().map(_toComicListItems);

  List<ComicListItem> _toComicListItems(List<(ComicRow, int, double?)> rows) =>
      rows.map(toComicListItem).toList();

  Future<void> updateComic(Comic comic) => _comicDao.upsert(
    ComicsCompanion(
      id: Value(comic.id),
      title: Value(comic.title),
      sortKey: Value(comic.sortKey),
      sourcePath: Value(comic.sourcePath),
      author: Value(comic.author),
      coverPath: Value(comic.coverPath),
      libraryRootId: Value(comic.libraryRootId),
      favorite: Value(comic.favorite),
      isPrivate: Value(comic.isPrivate),
      // 注意：lastReadAt 由进度保存单独维护，此处不覆盖
      updatedAt: Value(comic.updatedAt ?? DateTime.now()),
    ),
  );

  Future<void> deleteComic(int id) => _db.transaction(() async {
    await forgetAlternateComicSources(_db, removedComicIds: {id});
    await BookmarkLocalStore(_db).removeComic(id);
    await _comicDao.remove(id);
  });

  /// 设置 / 取消隐私（隐私文件夹成员）
  Future<void> setComicPrivate(int id, bool isPrivate) async {
    await (_db.update(_db.comics)..where((t) => t.id.equals(id))).write(
      ComicsCompanion(isPrivate: Value(isPrivate)),
    );
  }

  Future<void> setFavorite(int id, bool favorite) => _db.transaction(() async {
    await (_db.update(_db.comics)..where((t) => t.id.equals(id))).write(
      ComicsCompanion(favorite: Value(favorite)),
    );
    await _syncSink?.recordFavorite(comicId: id, favorite: favorite);
  });

  // ---------------- 喜欢页（以书为单位） ----------------

  /// Legacy API names are retained for stored gesture and external contracts.
  Stream<Set<(int, int)>> watchFavoritePages(int comicId) =>
      BookmarkLocalStore(_db).watchUnifiedLocations(comicId);

  Future<Set<(int, int)>> getFavoritePages(int comicId) async {
    return BookmarkLocalStore(_db).getUnifiedLocations(comicId);
  }

  Future<bool> toggleFavoritePage(int comicId, int chapterId, int page) =>
      _db.transaction(() async {
        final exists = (await BookmarkLocalStore(
          _db,
        ).getAllAt(comicId, chapterId, page)).isNotEmpty;
        await setFavoritePage(comicId, chapterId, page, !exists);
        return !exists;
      });

  /// 幂等设置喜欢页状态（撤销 / 双向操作用），返回是否发生变更
  Future<bool> setFavoritePage(
    int comicId,
    int chapterId,
    int page,
    bool favorite, {
    Bookmark? bookmark,
  }) => _db.transaction(() async {
    if (bookmark != null &&
        (bookmark.comicId != comicId ||
            bookmark.chapterId != chapterId ||
            bookmark.page != page)) {
      throw const FormatException('书签位置与目标页面不一致');
    }
    final store = BookmarkLocalStore(_db);
    await store.validateLocation(comicId, chapterId, page);
    String? entryId = bookmark?.entryId;
    if (bookmark != null) {
      final existing = await store.getAt(
        comicId,
        chapterId,
        page,
        entryId: entryId,
      );
      if ((existing != null) == favorite) return false;
    } else {
      final pageBookmarks = await store.getAllAt(comicId, chapterId, page);
      if (pageBookmarks.isNotEmpty == favorite) return false;
      if (pageBookmarks.length > 1) {
        throw StateError('此页有多个书签，请选择要移除的书签');
      }
      entryId = pageBookmarks.firstOrNull?.entryId;
    }
    final repository = BookmarkRepositoryImpl(store, _syncSink);
    final now = DateTime.now();
    final result = favorite
        ? await repository.save(
            bookmark ??
                Bookmark(
                  id: now.microsecondsSinceEpoch,
                  comicId: comicId,
                  chapterId: chapterId,
                  page: page,
                  createdAt: now,
                  updatedAt: now,
                ),
          )
        : await repository.remove(comicId, chapterId, page, entryId: entryId);
    if (result.isFailure) {
      throw StateError(result.failureOrNull!.displayMessage);
    }
    return true;
  });

  // ---------------- Chapter + FileReference ----------------

  List<Chapter> mapChapters(List<ChapterRow> rows) =>
      rows.map((row) => row.toChapter()).toList();

  Future<List<Chapter>> getChapters(int comicId) async =>
      mapChapters(await _chapterDao.getByComic(comicId));

  Stream<List<Chapter>> watchChapters(int comicId) =>
      _chapterDao.watchByComic(comicId).map(mapChapters);

  Future<Chapter?> getChapterByPath(String path) async {
    final rows = await (_db.select(
      _db.chapters,
    )..where((t) => t.path.equals(path))).get();
    return rows.firstOrNull?.toChapter();
  }

  /// 插入章节并同步 file_references 索引（事务保证一致性），
  /// 返回带自增主键回填的章节实体列表
  Future<List<Chapter>> insertChapters(int comicId, List<Chapter> chapters) =>
      _db.transaction(() async {
        final inserted = <Chapter>[];
        for (final chapter in chapters) {
          final row = await _db
              .into(_db.chapters)
              .insertReturning(
                ChaptersCompanion.insert(
                  comicId: comicId,
                  title: chapter.title,
                  path: chapter.path,
                  sortKey: chapter.sortKey,
                  pageCount: Value(chapter.pageCount),
                  fileSize: Value(chapter.fileSize),
                  fileModifiedAt: Value(chapter.fileModifiedAt),
                ),
              );
          await _fileRefDao.upsert(
            FileReferencesCompanion.insert(
              chapterId: row.id,
              path: chapter.path,
              fileSize: Value(chapter.fileSize),
              modifiedAt: Value(chapter.fileModifiedAt),
            ),
          );
          inserted.add(row.toChapter());
        }
        final restore = _onChapterIndexed;
        if (restore != null && inserted.isNotEmpty) {
          final comic = await _comicDao.getById(comicId);
          if (comic != null && !comic.isPrivate) {
            for (final chapter in inserted) {
              await restore(comic.sourcePath, chapter.sortKey);
            }
          }
        }
        return inserted;
      });

  Future<void> updateChapter(Chapter chapter) => _chapterDao.upsert(
    ChaptersCompanion(
      id: Value(chapter.id),
      comicId: Value(chapter.comicId),
      title: Value(chapter.title),
      // path 是必填列：insertOnConflictUpdate 按 INSERT 形状校验，
      // 缺失会抛 InvalidDataException，重扫的章节更新被静默吞掉
      path: Value(chapter.path),
      sortKey: Value(chapter.sortKey),
      pageCount: Value(chapter.pageCount),
      fileSize: Value(chapter.fileSize),
      fileModifiedAt: Value(chapter.fileModifiedAt),
    ),
  );

  Future<void> upsertFileReference(int chapterId, Chapter chapter) =>
      _fileRefDao.upsert(
        FileReferencesCompanion.insert(
          chapterId: chapterId,
          path: chapter.path,
          fileSize: Value(chapter.fileSize),
          modifiedAt: Value(chapter.fileModifiedAt),
        ),
      );

  Future<void> deleteChaptersByComic(int comicId) =>
      _chapterDao.removeByComic(comicId);

  Future<void> deleteChapterById(int id) =>
      (_db.delete(_db.chapters)..where((t) => t.id.equals(id))).go();

  // ---------------- ReadingProgress ----------------

  ReadingProgress _toProgressEntity(ReadingProgressRow row) => ReadingProgress(
    comicId: row.comicId,
    chapterId: row.chapterId ?? 0,
    page: row.page,
    pagePart: ReadingPagePart.fromName(row.pagePart),
    scrollOffset: row.scrollOffset,
    pageFraction: row.pageFraction,
    viewportFraction: row.viewportFraction,
    updatedAt: row.updatedAt,
  );

  Future<ReadingProgress?> getProgress(int comicId) async {
    final row = await _progressDao.getByComic(comicId);
    return row == null ? null : _toProgressEntity(row);
  }

  /// 保存进度（同一事务内同步更新 comics.lastReadAt）
  Future<void> saveProgress(ReadingProgress progress) async {
    final pageFraction = ReadingProgress.normalizeFraction(
      progress.pageFraction,
    );
    final viewportFraction = pageFraction == null
        ? 0.0
        : ReadingProgress.normalizeFraction(progress.viewportFraction) ?? 0.0;
    final updatedAt = progress.updatedAt ?? DateTime.now();
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.readingProgresses,
      )..where((t) => t.comicId.equals(progress.comicId))).getSingleOrNull();
      final accepted = await _syncSink?.recordProgress(
        comicId: progress.comicId,
        chapterId: progress.chapterId == 0 ? null : progress.chapterId,
        page: progress.page,
        pagePart: progress.pagePart,
        scrollOffset: progress.scrollOffset,
        pageFraction: pageFraction,
        viewportFraction: viewportFraction,
        updatedAt: updatedAt,
      );
      if (accepted == false || existing?.updatedAt.isAfter(updatedAt) == true) {
        return;
      }

      await _progressDao.savePosition(
        comicId: progress.comicId,
        chapterId: progress.chapterId == 0 ? null : progress.chapterId,
        page: progress.page,
        pagePart: progress.pagePart.name,
        scrollOffset: progress.scrollOffset,
        pageFraction: pageFraction,
        viewportFraction: viewportFraction,
        updatedAt: updatedAt,
      );
    });
  }

  Future<void> clearProgress(int comicId) => _db.transaction(() async {
    final sink = _syncSink;
    if (sink != null) {
      final progress = await _progressDao.getByComic(comicId);
      await sink.recordProgressCleared(
        comicId: comicId,
        previouslyReadAt: progress?.updatedAt,
      );
    }
    await _progressDao.clearPosition(comicId);
  });

  /// 阅读历史（已读漫画按最近阅读倒序，带章节数）
  Stream<List<ComicListItem>> watchHistory({
    int limit = 100,
    bool excludePrivate = true,
  }) => _comicDao
      .watchHistory(limit: limit, excludePrivate: excludePrivate)
      .map(_toComicListItems);

  /// 清空阅读历史（全部进度 + lastReadAt）
  Future<void> clearAllHistory() async {
    await _db.transaction(() async {
      final sink = _syncSink;
      if (sink != null) {
        final progressRows = await _db.select(_db.readingProgresses).get();
        for (final row in progressRows) {
          await sink.recordProgressCleared(
            comicId: row.comicId,
            previouslyReadAt: row.updatedAt,
          );
        }
      }
      await _db.delete(_db.readingProgresses).go();
      await (_db.update(
        _db.comics,
      )).write(const ComicsCompanion(lastReadAt: Value(null)));
    });
  }

  // ---------------- Tag ----------------

  Tag _toTagEntity(TagRow row) => Tag(id: row.id, name: row.name);

  Stream<List<TagWithCount>> watchTags() => _tagDao.watchAllWithCount().map(
    (rows) => rows
        .map(
          (row) => TagWithCount(tag: _toTagEntity(row.$1), comicCount: row.$2),
        )
        .toList(),
  );

  Future<bool> hasTagWithName(String name) async =>
      await _tagDao.getByName(name) != null;

  Future<Tag> insertTag(String name) => _db.transaction(() async {
    final id = await _tagDao.insert(TagsCompanion.insert(name: name));
    await _syncSink?.recordTagChange(tagName: name, deleted: false);
    return Tag(id: id, name: name);
  });

  Future<void> deleteTag(int id) => _db.transaction(() async {
    final tag = await (_db.select(
      _db.tags,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (tag == null) return;
    await _tagDao.remove(id);
    await _syncSink?.recordTagChange(tagName: tag.name, deleted: true);
  });

  Stream<List<Tag>> watchComicTags(int comicId) => _tagDao
      .watchByComic(comicId)
      .map((rows) => rows.map(_toTagEntity).toList());

  Future<List<Tag>> getComicTags(int comicId) async =>
      (await _tagDao.getByComic(comicId)).map(_toTagEntity).toList();

  /// 设置漫画标签并记录本次新增和移除的关系。
  Future<void> setComicTags(int comicId, List<int> tagIds) =>
      _db.transaction(() async {
        final oldTags = await _tagDao.getByComic(comicId);
        final oldIds = oldTags.map((t) => t.id).toSet();
        final newIds = tagIds.toSet();

        await _tagDao.setComicTags(comicId, tagIds);

        final sink = _syncSink;
        if (sink == null) return;
        for (final tag in oldTags) {
          if (!newIds.contains(tag.id)) {
            await sink.recordComicTag(
              comicId: comicId,
              tagName: tag.name,
              assigned: false,
            );
          }
        }
        for (final tagId in newIds.difference(oldIds)) {
          final rows = await (_db.select(
            _db.tags,
          )..where((t) => t.id.equals(tagId))).get();
          if (rows.isNotEmpty) {
            await sink.recordComicTag(
              comicId: comicId,
              tagName: rows.first.name,
              assigned: true,
            );
          }
        }
      });

  /// 标签下的漫画（自然排序，带章节数聚合）
  Stream<List<ComicListItem>> watchComicsByTag(int tagId) => _watchMemberComics(
    innerJoin(
      _db.comicTags,
      _db.comicTags.comicId.equalsExp(_db.comics.id) &
          _db.comicTags.tagId.equals(tagId),
      useColumns: false,
    ),
  );

  Stream<List<ComicListItem>> _watchMemberComics(Join membership) =>
      _comicDao.watchMemberComics(membership).map(_toComicListItems);

  // ---------------- Collection ----------------

  Stream<List<CollectionWithCount>> watchCollections({
    bool excludePrivate = false,
    Map<int, List<int>> memberOrders = const {},
  }) => _db
      .customSelect(
        '''
    WITH preferred AS (
      SELECT CAST(f.key AS INTEGER) AS collection_id, CAST(b.value AS INTEGER) AS comic_id,
             MIN(b.key) AS priority
      FROM json_each(?) f, json_each(f.value) b
      GROUP BY collection_id, comic_id
    ), members AS (
      SELECT m.collection_id, c.id, c.cover_path, c.is_private,
             COUNT(*) OVER (PARTITION BY m.collection_id) AS comic_count,
             ROW_NUMBER() OVER (
               PARTITION BY m.collection_id
               ORDER BY p.priority IS NULL, p.priority, c.sort_key, c.id
             ) AS position
      FROM collection_comics m JOIN comics c ON c.id = m.comic_id
      LEFT JOIN preferred p ON p.collection_id = m.collection_id AND p.comic_id = c.id
      ${excludePrivate ? 'WHERE c.is_private = 0' : ''}
    )
    SELECT f.id, f.name, COALESCE(m.comic_count, 0) AS comic_count,
           m.id AS cover_comic_id, m.cover_path, m.is_private
    FROM collections f
    LEFT JOIN members m ON m.collection_id = f.id AND m.position = 1
    ORDER BY f.name
    ''',
        variables: [
          Variable.withString(
            jsonEncode({
              for (final entry in memberOrders.entries)
                entry.key.toString(): entry.value,
            }),
          ),
        ],
        readsFrom: {_db.collections, _db.collectionComics, _db.comics},
      )
      .map((row) {
        final comicId = row.readNullable<int>('cover_comic_id');
        return CollectionWithCount(
          collection: ComicCollection(
            id: row.read<int>('id'),
            name: row.read<String>('name'),
          ),
          comicCount: row.read<int>('comic_count'),
          cover: comicId == null
              ? null
              : (
                  comicId: comicId,
                  path: row.readNullable<String>('cover_path'),
                  isPrivate: row.read<bool>('is_private'),
                ),
        );
      })
      .watch();

  Stream<Map<int, Set<int>>> watchCollectionMemberships() =>
      _db.select(_db.collectionComics).watch().map((rows) {
        final memberships = <int, Set<int>>{};
        for (final row in rows) {
          (memberships[row.comicId] ??= <int>{}).add(row.collectionId);
        }
        return Map.unmodifiable({
          for (final entry in memberships.entries)
            entry.key: Set<int>.unmodifiable(entry.value),
        });
      });

  Future<void> moveComicBetweenCollections({
    required int comicId,
    int? fromCollectionId,
    int? toCollectionId,
  }) => _db.transaction(() async {
    if (await _comicDao.getById(comicId) == null) {
      throw const CacheException(message: '漫画已不存在，请刷新书架后重试');
    }
    final collections = <int, CollectionRow>{};
    for (final id in {fromCollectionId, toCollectionId}.nonNulls) {
      final row = await (_db.select(
        _db.collections,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (row == null) {
        throw const CacheException(message: '分组已不存在，请刷新书架后重试');
      }
      collections[id] = row;
    }
    if (toCollectionId != null && fromCollectionId == toCollectionId) return;

    final memberships = await (_db.select(
      _db.collectionComics,
    )..where((t) => t.comicId.equals(comicId))).get();
    final current = memberships.map((row) => row.collectionId).toSet();
    if (toCollectionId != null && !current.contains(toCollectionId)) {
      await _collectionDao.addComic(toCollectionId, comicId);
      await _syncSink?.recordCollectionComic(
        collectionName: collections[toCollectionId]!.name,
        comicId: comicId,
        member: true,
      );
    }

    final removed = toCollectionId == null
        ? current
        : current.where((id) => id == fromCollectionId).toSet();
    for (final id in removed) {
      final collection =
          collections[id] ??
          await (_db.select(
            _db.collections,
          )..where((t) => t.id.equals(id))).getSingleOrNull();
      await _collectionDao.removeComic(id, comicId);
      if (collection != null) {
        await _syncSink?.recordCollectionComic(
          collectionName: collection.name,
          comicId: comicId,
          member: false,
        );
      }
    }
  });

  Future<bool> hasCollectionWithName(String name) async =>
      await _collectionDao.getByName(name) != null;

  Future<ComicCollection> insertCollection(String name) =>
      _db.transaction(() async {
        final id = await _collectionDao.insert(
          CollectionsCompanion.insert(name: name),
        );
        await _syncSink?.recordCollectionChange(
          collectionName: name,
          deleted: false,
        );
        return ComicCollection(id: id, name: name);
      });

  Future<void> renameCollection(int id, String name) =>
      _db.transaction(() async {
        final folder = await (_db.select(
          _db.collections,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
        if (folder == null) throw const CacheException(message: '收藏夹已不存在');
        if (folder.name == name) return;
        if (await hasCollectionWithName(name)) {
          throw CacheException(message: '收藏夹「$name」已存在');
        }
        await _collectionDao.rename(id, name);
        await _syncSink?.recordCollectionRename(
          previousName: folder.name,
          name: name,
        );
      });

  Future<void> deleteCollection(int id) => _db.transaction(() async {
    // Phase 9：删除前取名称，产生墓碑事件
    final rows = await (_db.select(
      _db.collections,
    )..where((t) => t.id.equals(id))).get();
    await _collectionDao.remove(id);
    final name = rows.isEmpty ? null : rows.first.name;
    if (name != null) {
      await _syncSink?.recordCollectionChange(
        collectionName: name,
        deleted: true,
      );
    }
  });

  /// 集合内漫画（按 id 集合过滤自然排序，带章节数）
  Stream<List<ComicListItem>> watchComicsInCollection(int collectionId) =>
      _watchMemberComics(
        innerJoin(
          _db.collectionComics,
          _db.collectionComics.comicId.equalsExp(_db.comics.id) &
              _db.collectionComics.collectionId.equals(collectionId),
          useColumns: false,
        ),
      );

  Future<void> addComicToCollection(int collectionId, int comicId) =>
      _db.transaction(() async {
        await _collectionDao.addComic(collectionId, comicId);
        // Phase 9：成员关系事件
        final rows = await (_db.select(
          _db.collections,
        )..where((t) => t.id.equals(collectionId))).get();
        if (rows.isNotEmpty) {
          await _syncSink?.recordCollectionComic(
            collectionName: rows.first.name,
            comicId: comicId,
            member: true,
          );
        }
      });

  Future<void> removeComicFromCollection(int collectionId, int comicId) =>
      _db.transaction(() async {
        await _collectionDao.removeComic(collectionId, comicId);
        final rows = await (_db.select(
          _db.collections,
        )..where((t) => t.id.equals(collectionId))).get();
        if (rows.isNotEmpty) {
          await _syncSink?.recordCollectionComic(
            collectionName: rows.first.name,
            comicId: comicId,
            member: false,
          );
        }
      });
}
