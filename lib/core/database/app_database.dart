import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../constants/app_constants.dart';
import 'page_color_schema.dart';
import 'page_ocr_schema.dart';

part 'app_database.g.dart';

// ============================================================
// 表定义（Phase 1 第一批 Schema）
//
// 实体与表的关系：
//   Domain Entity（features/*/domain/entities）←→ Drift Row（*Row）
//   Data 层负责 Row ↔ Entity 转换（Phase 2 起实现）。
//
// TODO(架构重构): 表定义应按 feature 拆分到各自 data/local/tables/：
//   - Library 表 → features/library/data/local/tables/
//   - Sync 表   → features/sync/*/data/local/tables/
//   - core/database/ 仅保留连接、迁移、AppDatabase 组合
//   拆分需重新运行 build_runner，暂缓执行。
// ============================================================

/// 漫画库根目录表
///
/// 用户添加的本地漫画目录（支持多根目录）。
@DataClassName('LibraryRootRow')
class LibraryRoots extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get path => text().unique()();
  TextColumn get name => text()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastScanAt => dateTime().nullable()();
}

/// 漫画表（逻辑实体，与物理文件分离：Comic ≠ File）
@DataClassName('ComicRow')
@TableIndex(name: 'idx_comics_library_root_id', columns: {#libraryRootId})
@TableIndex(name: 'idx_comics_source_path', columns: {#sourcePath})
class Comics extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get sortKey => text()();

  /// 物理锚点：漫画文件夹 / 压缩包路径（增量扫描以此匹配既有漫画）
  TextColumn get sourcePath => text()();
  TextColumn get author => text().nullable()();
  TextColumn get coverPath => text().nullable()();

  /// 所属根目录（根目录被删除时置空，漫画保留）
  IntColumn get libraryRootId => integer().nullable().references(
    LibraryRoots,
    #id,
    onDelete: KeyAction.setNull,
  )();
  BoolColumn get favorite => boolean().withDefault(const Constant(false))();

  /// 是否属于隐私文件夹（仅密码验证通过后可见）
  BoolColumn get isPrivate => boolean().withDefault(const Constant(false))();

  /// 最近阅读时间（保存进度时同步更新；null = 未读）
  DateTimeColumn get lastReadAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

/// 章节表（物理单元：文件夹 / CBZ / ZIP）
@DataClassName('ChapterRow')
@TableIndex(name: 'idx_chapters_comic_id', columns: {#comicId})
class Chapters extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 所属漫画（漫画被删除时级联删除章节索引）
  IntColumn get comicId =>
      integer().references(Comics, #id, onDelete: KeyAction.cascade)();
  TextColumn get title => text()();
  TextColumn get path => text()();
  TextColumn get sortKey => text()();
  IntColumn get pageCount => integer().withDefault(const Constant(0))();
  IntColumn get fileSize => integer().withDefault(const Constant(0))();
  DateTimeColumn get fileModifiedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 阅读进度表（每本漫画一条当前进度）
@DataClassName('ReadingProgressRow')
class ReadingProgresses extends Table {
  @override
  String get tableName => 'reading_progress';

  IntColumn get id => integer().autoIncrement()();

  /// 每本漫画唯一一条进度
  IntColumn get comicId =>
      integer().unique().references(Comics, #id, onDelete: KeyAction.cascade)();

  /// 当前章节（章节索引被清理时置空）
  IntColumn get chapterId => integer().nullable().references(
    Chapters,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get page => integer().withDefault(const Constant(0))();
  TextColumn get pagePart => text().withDefault(const Constant('full'))();
  RealColumn get scrollOffset => real().withDefault(const Constant(0))();
  RealColumn get pageFraction => real().nullable()();
  RealColumn get viewportFraction => real().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

/// 应用设置表（KV 结构）
@DataClassName('AppSettingRow')
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Local-only character albums. Names and corrections never enter sync events.
@DataClassName('CharacterGroupRow')
@TableIndex(name: 'idx_character_groups_comic', columns: {#comicId})
@TableIndex(
  name: 'idx_character_groups_number',
  columns: {#comicId, #localNumber},
  unique: true,
)
class CharacterGroups extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get comicId =>
      integer().references(Comics, #id, onDelete: KeyAction.cascade)();
  IntColumn get localNumber => integer().withDefault(const Constant(1))();
  TextColumn get name => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// A single detected head/face on an original physical page.
@DataClassName('CharacterAppearanceRow')
@TableIndex(name: 'idx_character_appearances_comic', columns: {#comicId})
@TableIndex(name: 'idx_character_appearances_group', columns: {#groupId})
@TableIndex.sql(
  'CREATE INDEX idx_character_group_samples ON character_appearances '
  '(group_id, manually_assigned DESC, confidence DESC, id)',
)
@TableIndex(
  name: 'idx_character_appearances_source',
  columns: {#chapterId, #sourceKey},
)
class CharacterAppearances extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get comicId =>
      integer().references(Comics, #id, onDelete: KeyAction.cascade)();
  IntColumn get chapterId =>
      integer().references(Chapters, #id, onDelete: KeyAction.cascade)();
  IntColumn get groupId => integer().nullable().references(
    CharacterGroups,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get page => integer()();
  TextColumn get sourceKey => text()();
  TextColumn get sourceRevision => text()();
  TextColumn get modelVersion => text()();
  RealColumn get left => real()();
  RealColumn get top => real()();
  RealColumn get width => real()();
  RealColumn get height => real()();
  RealColumn get confidence => real()();
  BlobColumn get embedding => blob()();
  BlobColumn get thumbnail => blob().nullable()();
  BoolColumn get manuallyAssigned =>
      boolean().withDefault(const Constant(false))();
}

/// Records empty detections too, so interrupted analysis can resume per page.
@DataClassName('CharacterAnalyzedPageRow')
@TableIndex(name: 'idx_character_pages_comic', columns: {#comicId})
class CharacterAnalyzedPages extends Table {
  IntColumn get comicId =>
      integer().references(Comics, #id, onDelete: KeyAction.cascade)();
  IntColumn get chapterId =>
      integer().references(Chapters, #id, onDelete: KeyAction.cascade)();
  TextColumn get sourceKey => text()();
  IntColumn get page => integer()();
  TextColumn get sourceRevision => text()();
  TextColumn get modelVersion => text()();
  DateTimeColumn get analyzedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {chapterId, sourceKey};
}

/// 已配对设备表（Phase 8）
///
/// 持久化「受信任设备」：配对状态 + 最近地址 + 最近在线时间。
/// Device Token 属敏感凭证，存 SecureStorage 而非本表。
/// 附近未配对设备是 mDNS 实时数据，不落库。
@DataClassName('DeviceRow')
class Devices extends Table {
  /// 设备唯一标识（对端首次启动生成，配对时上报）
  TextColumn get deviceId => text()();

  /// 设备名称（如 "Lan 的 MacBook Pro"）
  TextColumn get name => text()();

  /// 平台（DevicePlatform.name：windows / macOS / iOS / android / linux）
  TextColumn get platform => text()();

  /// 应用版本
  TextColumn get appVersion => text().nullable()();

  /// 最近已知网络地址（ip:port）
  TextColumn get address => text().nullable()();

  /// 配对状态（PairStatus.name；本表只存 pairing / paired / blocked）
  TextColumn get pairStatus => text()();

  /// 配对完成时间
  DateTimeColumn get pairedAt => dateTime().nullable()();

  /// 最近一次在线时间（发现 / ping 更新）
  DateTimeColumn get lastSeenAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {deviceId};
}

/// 物理文件引用表（Phase 2）
///
/// 记录章节对应的物理单元（文件夹 / 压缩包）信息，
/// 用于增量扫描比对与后续 Phase 10 同步 Manifest / Phase 11 去重。
@DataClassName('FileReferenceRow')
@TableIndex(name: 'idx_file_refs_chapter_id', columns: {#chapterId})
class FileReferences extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 关联章节（章节被删除时级联删除）
  IntColumn get chapterId =>
      integer().references(Chapters, #id, onDelete: KeyAction.cascade)();

  /// 物理路径（文件夹或压缩包）
  TextColumn get path => text()();
  IntColumn get fileSize => integer().withDefault(const Constant(0))();

  /// 内容 Hash（惰性计算，Phase 6 Hash 缓存 / Phase 11 去重时填充）
  TextColumn get fileHash => text().nullable()();
  DateTimeColumn get modifiedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 标签表（Phase 3）
@DataClassName('TagRow')
class Tags extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 漫画-标签关联表（多对多）
@DataClassName('ComicTagRow')
@TableIndex(name: 'idx_comic_tags_comic_id', columns: {#comicId})
class ComicTags extends Table {
  IntColumn get comicId =>
      integer().references(Comics, #id, onDelete: KeyAction.cascade)();
  IntColumn get tagId =>
      integer().references(Tags, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {comicId, tagId};
}

/// 自定义集合表（Phase 3）
@DataClassName('CollectionRow')
class Collections extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 集合-漫画关联表（多对多）
@DataClassName('CollectionComicRow')
@TableIndex(
  name: 'idx_collection_comics_collection_id',
  columns: {#collectionId},
)
class CollectionComics extends Table {
  IntColumn get collectionId =>
      integer().references(Collections, #id, onDelete: KeyAction.cascade)();
  IntColumn get comicId =>
      integer().references(Comics, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {collectionId, comicId};
}

/// 漫画喜欢页表（以书为单位保存喜欢的页码）
@DataClassName('ComicFavoritePageRow')
@TableIndex(
  name: 'idx_comic_favorite_pages_unique',
  columns: {#comicId, #chapterId, #page},
  unique: true,
)
@TableIndex(name: 'idx_comic_favorite_pages_comic_id', columns: {#comicId})
class ComicFavoritePages extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get comicId =>
      integer().references(Comics, #id, onDelete: KeyAction.cascade)();
  IntColumn get chapterId => integer().nullable().references(
    Chapters,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get page => integer()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 同步事件表（Phase 9）
///
/// 事件日志（Outbox + Inbox 合一）：
/// - 本地变更产生的事件（待推送，deviceId = 本机）
/// - 从对端收到的事件（落库即去重记录，也是 LWW 比较依据）
/// 同一 eventId 幂等插入，Gossip 式全量复制。
@DataClassName('SyncEventRow')
@TableIndex(name: 'idx_sync_events_timestamp', columns: {#timestamp})
@TableIndex(name: 'idx_sync_events_entity', columns: {#entityType, #entityId})
class SyncEvents extends Table {
  /// 事件唯一标识（UUID，来源设备生成）
  TextColumn get eventId => text()();

  /// 来源设备（事件的生产者）
  TextColumn get deviceId => text()();

  /// 实体类型：reading_progress / favorite / tag / comic_tag /
  /// collection / collection_comic
  TextColumn get entityType => text()();

  /// 实体跨设备标识（漫画用 sourcePath 基名、标签/集合用名称）
  TextColumn get entityId => text()();

  /// 操作：create / update / delete（delete = 墓碑）
  TextColumn get operation => text()();

  /// 事件时间戳（LWW 冲突解决依据）
  DateTimeColumn get timestamp => dateTime()();

  IntColumn get version => integer().withDefault(const Constant(0))();

  /// 变更内容（JSON）
  TextColumn get payload => text().withDefault(const Constant('{}'))();

  /// 本机收到 / 产生该事件的时间
  DateTimeColumn get receivedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {eventId};
}

/// 同步游标表（Phase 9）：每台已配对设备的增量同步进度
@DataClassName('SyncCursorRow')
class SyncCursors extends Table {
  TextColumn get deviceId => text()();

  /// 上次从对端拉取到的事件时间戳（增量 Pull 游标）
  DateTimeColumn get lastPullAt => dateTime().nullable()();

  /// 上次推送给对端的事件时间戳（增量 Push 游标）
  DateTimeColumn get lastPushAt => dateTime().nullable()();

  /// 最近一次成功同步时间（UI 展示 Last Sync Time）
  DateTimeColumn get lastSyncAt => dateTime().nullable()();

  /// 最近一次失败原因（UI 展示 Error / Retry）
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column> get primaryKey => {deviceId};
}

/// 同步冲突日志表（Phase 9）：LWW 落败方 / 墓碑覆盖记录
@DataClassName('SyncConflictRow')
class SyncConflicts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();

  /// 解决方式：local_wins / remote_wins / merged / skipped
  TextColumn get resolution => text()();

  /// 冲突详情（本地值 / 远程值摘要）
  TextColumn get detail => text().withDefault(const Constant(''))();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 文件传输任务表（Phase 10）
///
/// 断点续传的持久化依据：App 重启后按 state + transferredBytes 恢复。
@DataClassName('TransferTaskRow')
@TableIndex(name: 'idx_transfer_tasks_state', columns: {#state})
class TransferTasks extends Table {
  /// 任务唯一标识（UUID）
  TextColumn get id => text()();

  /// 对端设备（下载 = 来源设备）
  TextColumn get deviceId => text()();

  /// 传输方向：download / upload
  TextColumn get direction => text().withDefault(const Constant('download'))();

  /// 漫画跨设备标识（sourcePath 基名）
  TextColumn get comicSyncKey => text()();
  TextColumn get comicTitle => text().withDefault(const Constant(''))();

  /// 章节排序键（本地目录名）+ 标题
  TextColumn get chapterSortKey => text().withDefault(const Constant(''))();
  TextColumn get chapterTitle => text().withDefault(const Constant(''))();

  /// 服务端文件引用（base64url("chapterId\0fileName")，下载用）
  TextColumn get remoteRef => text()();

  /// 文件名（章节目录内的相对名 / 压缩包文件名）
  TextColumn get fileName => text()();
  IntColumn get fileSize => integer().withDefault(const Constant(0))();
  TextColumn get fileHash => text().nullable()();

  /// 远端文件修改时间（毫秒 epoch；下载完成后回写到本地文件，
  /// 保证幂等：再次比对时 mtime 一致不重复下载）
  IntColumn get remoteMtime => integer().withDefault(const Constant(0))();

  /// 本地目标路径（.part 临时文件 = targetPath + '.part'）
  TextColumn get targetPath => text()();

  /// pending / running / paused / completed / failed / canceled
  TextColumn get state => text().withDefault(const Constant('pending'))();
  IntColumn get transferredBytes => integer().withDefault(const Constant(0))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get error => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

// ============================================================
// DAO（Data Access Object）
// ============================================================

/// 漫画库根目录 DAO
///
/// 通过 [AppDatabase.libraryRootDao] 访问。
@DriftAccessor(tables: [LibraryRoots])
class LibraryRootDao extends DatabaseAccessor<AppDatabase>
    with _$LibraryRootDaoMixin {
  LibraryRootDao(super.db);

  Future<List<LibraryRootRow>> getAll() =>
      (select(libraryRoots)..orderBy([(t) => OrderingTerm.asc(t.name)])).get();

  Stream<List<LibraryRootRow>> watchAll() => (select(
    libraryRoots,
  )..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();

  Future<LibraryRootRow?> getById(int id) =>
      (select(libraryRoots)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<void> upsert(LibraryRootsCompanion entry) =>
      into(libraryRoots).insertOnConflictUpdate(entry);

  /// 插入并返回自增 id
  Future<int> insert(LibraryRootsCompanion entry) =>
      into(libraryRoots).insert(entry);

  Future<int> remove(int id) =>
      (delete(libraryRoots)..where((t) => t.id.equals(id))).go();
}

/// 漫画 DAO
///
/// 通过 [AppDatabase.comicDao] 访问。
/// 挂载 [Chapters] 用于列表查询的章节数聚合。
@DriftAccessor(tables: [Comics, Chapters])
class ComicDao extends DatabaseAccessor<AppDatabase> with _$ComicDaoMixin {
  ComicDao(super.db);

  /// 标题模糊搜索 + 自然排序键排序
  Future<List<ComicRow>> getAll({String? search}) {
    final query = select(comics);
    if (search != null && search.isNotEmpty) {
      query.where((t) => t.title.like('%$search%'));
    }
    query.orderBy([(t) => OrderingTerm.asc(t.sortKey)]);
    return query.get();
  }

  /// last_read_at 属于阅读进度，只有展示阅读状态的查询订阅它。
  Stream<List<ComicRow>> watchAll() => customSelect(
    'SELECT * FROM comics ORDER BY sort_key',
    readsFrom: {comics, attachedDatabase.readingProgresses},
  ).map((row) => comics.map(row.data)).watch();

  /// 最近添加（Phase 3 Library「最近添加」排序）
  Future<List<ComicRow>> getRecentlyAdded({int limit = 50}) =>
      (select(comics)
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
            ..limit(limit))
          .get();

  Future<List<ComicRow>> getFavorites() =>
      (select(comics)..where((t) => t.favorite.equals(true))).get();

  Future<ComicRow?> getById(int id) =>
      (select(comics)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// 响应式监听单本漫画（详情页使用，收藏 / 元数据变化自动推送）
  Stream<ComicRow?> watchById(int id) => customSelect(
    'SELECT * FROM comics WHERE id = ?',
    variables: [Variable.withInt(id)],
    readsFrom: {comics, attachedDatabase.readingProgresses},
  ).map((row) => comics.map(row.data)).watchSingleOrNull();

  /// 侧栏只需要公开漫画数，无需联查章节或创建漫画实体。
  Stream<int> watchPublicCount() {
    final count = comics.id.count();
    final query = selectOnly(comics)
      ..addColumns([count])
      ..where(comics.isPrivate.equals(false));
    return query.watchSingle().map((row) => row.read(count)!).distinct();
  }

  Stream<Map<int, int>> watchPublicCountsByRoot() {
    final root = comics.libraryRootId;
    final count = comics.id.count();
    final query = selectOnly(comics)
      ..addColumns([root, count])
      ..where(comics.isPrivate.equals(false) & root.isNotNull())
      ..groupBy([root]);
    return query.watch().map(
      (rows) => {for (final row in rows) row.read(root)!: row.read(count)!},
    );
  }

  /// 先按书名或最近加入顺序选取漫画，再统计这些漫画的章节和阅读位置。
  Stream<List<(ComicRow, int, double?)>> watchPublicSearch(
    String search,
    int recentLimit, {
    int? resultLimit,
  }) => _selectComics(
    limit: search.isEmpty ? recentLimit : resultLimit,
    excludePrivate: true,
    filter: search.isEmpty ? null : comics.title.like('%$search%'),
    order: search.isEmpty
        ? [OrderingTerm.desc(comics.createdAt), OrderingTerm.desc(comics.id)]
        : [OrderingTerm.asc(comics.sortKey), OrderingTerm.asc(comics.id)],
  ).watch();

  /// 获取根目录下的全部漫画（增量扫描 diff 依据）
  Future<List<ComicRow>> getByLibraryRoot(int rootId) =>
      (select(comics)..where((t) => t.libraryRootId.equals(rootId))).get();

  /// 在书目中筛选和排序，再读取入选漫画的章节和阅读位置。
  Selectable<(ComicRow, int, double?)> selectComicList({
    Iterable<int>? onlyIds,
    String? search,
    String filter = 'all',
    String sort = 'title',
    bool descending = false,
    bool excludePrivate = true,
  }) {
    final predicates = [
      if (onlyIds != null) comics.id.isIn(onlyIds),
      if (search != null && search.isNotEmpty) comics.title.like('%$search%'),
      if (filter == 'favorites') comics.favorite.equals(true),
      if (filter == 'unread') comics.lastReadAt.isNull(),
      if (filter == 'read') comics.lastReadAt.isNotNull(),
    ];
    final Expression<Object> sortColumn = switch (sort) {
      'recentlyAdded' => comics.createdAt,
      'lastRead' => coalesce([comics.lastReadAt, Constant(DateTime(1970))]),
      'recentlyUpdated' => comics.updatedAt,
      _ => comics.sortKey,
    };
    return _selectComics(
      excludePrivate: excludePrivate,
      filter: Expression.and(predicates),
      order: [
        OrderingTerm(
          expression: sortColumn,
          mode: descending ? OrderingMode.desc : OrderingMode.asc,
        ),
        OrderingTerm.asc(comics.id),
      ],
    );
  }

  Stream<List<(ComicRow, int, double?)>> watchPublicComicsByRoot(int rootId) =>
      _selectComics(
        excludePrivate: true,
        filter: comics.libraryRootId.equals(rootId),
        order: [OrderingTerm.asc(comics.sortKey), OrderingTerm.asc(comics.id)],
      ).watch();

  Stream<List<(ComicRow, int, double?)>> watchPrivateComics() => _selectComics(
    excludePrivate: false,
    filter: comics.isPrivate.equals(true),
    order: [OrderingTerm.asc(comics.sortKey), OrderingTerm.asc(comics.id)],
  ).watch();

  Stream<List<(ComicRow, int, double?)>> watchMemberComics(Join membership) =>
      _selectComics(
        excludePrivate: false,
        membership: membership,
        order: [OrderingTerm.asc(comics.sortKey), OrderingTerm.asc(comics.id)],
      ).watch();

  /// 先截取最近阅读的漫画，再计算返回条目的章节数。
  Stream<List<(ComicRow, int, double?)>> watchHistory({
    required int limit,
    required bool excludePrivate,
  }) => _selectComics(
    limit: limit,
    excludePrivate: excludePrivate,
    filter: comics.lastReadAt.isNotNull(),
    order: [OrderingTerm.desc(comics.lastReadAt), OrderingTerm.asc(comics.id)],
  ).watch();

  Selectable<(ComicRow, int, double?)> _selectComics({
    int? limit,
    required bool excludePrivate,
    required List<OrderingTerm> order,
    Expression<bool>? filter,
    Join? membership,
  }) {
    var selection = Expression.and([
      ?filter,
      if (excludePrivate) comics.isPrivate.equals(false),
    ]);
    if (limit != null) {
      final ids = selectOnly(comics)
        ..addColumns([comics.id])
        ..where(selection)
        ..orderBy(order)
        ..limit(limit);
      selection = comics.id.isInQuery(ids);
    }
    final count = subqueryExpression<int>(
      selectOnly(chapters)
        ..addColumns([chapters.id.count()])
        ..where(chapters.comicId.equalsExp(comics.id)),
    );
    // Express the saved position in chapters, including the current page's
    // fraction. Missing chapters or page counts leave the position unknown.
    final position = CustomExpression<double>(
      '''
      (SELECT CASE WHEN current.page_count > 0 THEN
         (SELECT COUNT(*) FROM chapters AS earlier
          WHERE earlier.comic_id = current.comic_id
            AND (earlier.sort_key, earlier.id) < (current.sort_key, current.id))
         + MIN(MAX(progress.page + 1.0, 0.0), current.page_count)
             / current.page_count
       END
       FROM reading_progress AS progress
       JOIN chapters AS current
         ON current.id = progress.chapter_id AND current.comic_id = progress.comic_id
       WHERE progress.comic_id = comics.id)
      ''',
      watchedTables: [chapters, attachedDatabase.readingProgresses],
    );
    final query = select(comics).join([?membership])
      ..addColumns([count, position])
      ..where(selection)
      ..orderBy(order);
    return query.map(
      (row) => (row.readTable(comics), row.read(count)!, row.read(position)),
    );
  }

  Future<void> upsert(ComicsCompanion entry) =>
      into(comics).insertOnConflictUpdate(entry);

  /// 批量写入（Phase 2 扫描器使用）
  Future<void> upsertAll(List<ComicsCompanion> entries) =>
      batch((b) => b.insertAllOnConflictUpdate(comics, entries));

  Future<int> remove(int id) =>
      (delete(comics)..where((t) => t.id.equals(id))).go();

  /// 根目录被删除时清理其下漫画索引（章节 / 文件引用级联删除）
  Future<int> removeByLibraryRoot(int rootId) =>
      (delete(comics)..where((t) => t.libraryRootId.equals(rootId))).go();
}

/// 章节 DAO
///
/// 通过 [AppDatabase.chapterDao] 访问。
@DriftAccessor(tables: [Chapters])
class ChapterDao extends DatabaseAccessor<AppDatabase> with _$ChapterDaoMixin {
  ChapterDao(super.db);

  Future<List<ChapterRow>> getByComic(int comicId) =>
      (select(chapters)
            ..where((t) => t.comicId.equals(comicId))
            ..orderBy([(t) => OrderingTerm.asc(t.sortKey)]))
          .get();

  Stream<List<ChapterRow>> watchByComic(int comicId) =>
      (select(chapters)
            ..where((t) => t.comicId.equals(comicId))
            ..orderBy([(t) => OrderingTerm.asc(t.sortKey)]))
          .watch();

  Future<void> upsert(ChaptersCompanion entry) =>
      into(chapters).insertOnConflictUpdate(entry);

  Future<void> upsertAll(List<ChaptersCompanion> entries) =>
      batch((b) => b.insertAllOnConflictUpdate(chapters, entries));

  /// 重新扫描前清理该漫画的全部章节索引
  Future<int> removeByComic(int comicId) =>
      (delete(chapters)..where((t) => t.comicId.equals(comicId))).go();
}

/// 阅读进度 DAO
///
/// 通过 [AppDatabase.readingProgressDao] 访问。
@DriftAccessor(tables: [ReadingProgresses])
class ReadingProgressDao extends DatabaseAccessor<AppDatabase>
    with _$ReadingProgressDaoMixin {
  ReadingProgressDao(super.db);

  Future<ReadingProgressRow?> getByComic(int comicId) => (select(
    readingProgresses,
  )..where((t) => t.comicId.equals(comicId))).getSingleOrNull();

  // 同一事务中把进度与书目上的最近阅读时间作为一次进度变更发布。
  // 普通表更新（导入、直接写 DAO、清空历史）仍触发完整刷新。
  static const changePrefix = 'reading_progress:';

  Future<void> savePosition({
    required int comicId,
    required int? chapterId,
    required int page,
    required String pagePart,
    required double scrollOffset,
    required double? pageFraction,
    required double viewportFraction,
    required DateTime updatedAt,
  }) async {
    await customUpdate(
      '''
      INSERT INTO reading_progress
        (comic_id, chapter_id, page, page_part, scroll_offset, page_fraction, viewport_fraction, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(comic_id) DO UPDATE SET
        chapter_id=excluded.chapter_id, page=excluded.page, page_part=excluded.page_part,
        scroll_offset=excluded.scroll_offset, page_fraction=excluded.page_fraction,
        viewport_fraction=excluded.viewport_fraction, updated_at=excluded.updated_at
    ''',
      variables: [
        Variable.withInt(comicId),
        Variable<int>(chapterId),
        Variable.withInt(page),
        Variable.withString(pagePart),
        Variable.withReal(scrollOffset),
        Variable<double>(pageFraction),
        Variable.withReal(viewportFraction),
        Variable.withDateTime(updatedAt),
      ],
    );
    await _publishPosition(comicId, updatedAt);
  }

  Future<void> clearPosition(int comicId) async {
    await customUpdate(
      'DELETE FROM reading_progress WHERE comic_id = ?',
      variables: [Variable.withInt(comicId)],
    );
    await _publishPosition(comicId, null);
  }

  Future<void> _publishPosition(int comicId, DateTime? time) async {
    await customUpdate(
      'UPDATE comics SET last_read_at = ? WHERE id = ?',
      variables: [Variable<DateTime>(time), Variable.withInt(comicId)],
    );
    notifyUpdates({
      TableUpdate.onTable(readingProgresses),
      TableUpdate('$changePrefix$comicId'),
    });
  }

  Future<void> upsert(ReadingProgressesCompanion entry) =>
      into(readingProgresses).insertOnConflictUpdate(entry);

  Future<int> removeByComic(int comicId) =>
      (delete(readingProgresses)..where((t) => t.comicId.equals(comicId))).go();
}

/// 设备 DAO（Phase 8）
///
/// 通过 [AppDatabase.deviceDao] 访问。
@DriftAccessor(tables: [Devices])
class DeviceDao extends DatabaseAccessor<AppDatabase> with _$DeviceDaoMixin {
  DeviceDao(super.db);

  /// 全部已持久化设备（按最近在线倒序）
  Stream<List<DeviceRow>> watchAll() => (select(
    devices,
  )..orderBy([(t) => OrderingTerm.desc(t.lastSeenAt)])).watch();

  Future<List<DeviceRow>> getAll() => (select(
    devices,
  )..orderBy([(t) => OrderingTerm.desc(t.lastSeenAt)])).get();

  Future<DeviceRow?> getByDeviceId(String id) =>
      (select(devices)..where((t) => t.deviceId.equals(id))).getSingleOrNull();

  Future<void> upsert(DevicesCompanion entry) =>
      into(devices).insertOnConflictUpdate(entry);

  Future<int> removeByDeviceId(String id) =>
      (delete(devices)..where((t) => t.deviceId.equals(id))).go();
}

/// 应用设置 DAO
///
/// 通过 [AppDatabase.appSettingDao] 访问。
@DriftAccessor(tables: [AppSettings])
class AppSettingDao extends DatabaseAccessor<AppDatabase>
    with _$AppSettingDaoMixin {
  AppSettingDao(super.db);

  Future<String?> get(String key) async {
    final row = await (select(
      appSettings,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> set(String key, String value) => into(
    appSettings,
  ).insertOnConflictUpdate(AppSettingsCompanion.insert(key: key, value: value));

  Future<int> remove(String key) =>
      (delete(appSettings)..where((t) => t.key.equals(key))).go();
}

/// 物理文件引用 DAO
///
/// 通过 [AppDatabase.fileReferenceDao] 访问。
@DriftAccessor(tables: [FileReferences])
class FileReferenceDao extends DatabaseAccessor<AppDatabase>
    with _$FileReferenceDaoMixin {
  FileReferenceDao(super.db);

  Future<List<FileReferenceRow>> getByChapter(int chapterId) => (select(
    fileReferences,
  )..where((t) => t.chapterId.equals(chapterId))).get();

  Future<void> upsert(FileReferencesCompanion entry) =>
      into(fileReferences).insertOnConflictUpdate(entry);

  Future<void> upsertAll(List<FileReferencesCompanion> entries) =>
      batch((b) => b.insertAllOnConflictUpdate(fileReferences, entries));

  Future<int> removeByChapter(int chapterId) => (delete(
    fileReferences,
  )..where((t) => t.chapterId.equals(chapterId))).go();
}

/// 标签 DAO
///
/// 通过 [AppDatabase.tagDao] 访问。
@DriftAccessor(tables: [Tags, ComicTags])
class TagDao extends DatabaseAccessor<AppDatabase> with _$TagDaoMixin {
  TagDao(super.db);

  /// 全部标签（带漫画计数）
  Stream<List<(TagRow, int)>> watchAllWithCount() {
    final count = comicTags.comicId.count();
    final query = select(
      tags,
    ).join([leftOuterJoin(comicTags, comicTags.tagId.equalsExp(tags.id))]);
    query.addColumns([count]);
    query.groupBy([tags.id]);
    query.orderBy([OrderingTerm.asc(tags.name)]);
    return query.watch().map(
      (rows) => rows.map((row) {
        final c = row.read<int>(count) ?? 0;
        return (row.readTable(tags), c);
      }).toList(),
    );
  }

  Future<TagRow?> getByName(String name) async {
    final exact = await (select(
      tags,
    )..where((t) => t.name.equals(name))).getSingleOrNull();
    if (exact != null) return exact;
    // Match the normalized wire identity, including non-ASCII case pairs.
    final key = name.trim().toLowerCase();
    return (await select(
      tags,
    ).get()).where((tag) => tag.name.trim().toLowerCase() == key).firstOrNull;
  }

  Future<int> insert(TagsCompanion entry) => into(tags).insert(entry);

  Future<int> remove(int id) =>
      (delete(tags)..where((t) => t.id.equals(id))).go();

  /// 漫画的标签
  Selectable<TagRow> _byComic(int comicId) {
    final query = select(
      tags,
    ).join([innerJoin(comicTags, comicTags.tagId.equalsExp(tags.id))]);
    query.where(comicTags.comicId.equals(comicId));
    query.orderBy([OrderingTerm.asc(tags.name)]);
    return query.map((row) => row.readTable(tags));
  }

  Future<List<TagRow>> getByComic(int comicId) => _byComic(comicId).get();

  Stream<List<TagRow>> watchByComic(int comicId) => _byComic(comicId).watch();

  /// 设置漫画的标签集合（全量替换）
  Future<void> setComicTags(int comicId, List<int> tagIds) => batch((b) {
    b.deleteWhere(comicTags, (t) => t.comicId.equals(comicId));
    b.insertAll(comicTags, [
      for (final tagId in tagIds)
        ComicTagsCompanion.insert(comicId: comicId, tagId: tagId),
    ]);
  });

  /// 标签下的漫画 id
  Future<List<int>> getComicIdsByTag(int tagId) => (select(
    comicTags,
  )..where((t) => t.tagId.equals(tagId))).map((row) => row.comicId).get();
}

/// 自定义集合 DAO
///
/// 通过 [AppDatabase.collectionDao] 访问。
@DriftAccessor(tables: [Collections, CollectionComics])
class CollectionDao extends DatabaseAccessor<AppDatabase>
    with _$CollectionDaoMixin {
  CollectionDao(super.db);

  Future<CollectionRow?> getByName(String name) => (select(
    collections,
  )..where((t) => t.name.equals(name))).getSingleOrNull();

  Future<int> insert(CollectionsCompanion entry) =>
      into(collections).insert(entry);

  Future<int> rename(int id, String name) =>
      (update(collections)..where((t) => t.id.equals(id))).write(
        CollectionsCompanion(name: Value(name)),
      );

  Future<int> remove(int id) =>
      (delete(collections)..where((t) => t.id.equals(id))).go();

  /// 集合内的漫画 id
  Future<List<int>> getComicIds(int collectionId) =>
      (select(collectionComics)
            ..where((t) => t.collectionId.equals(collectionId)))
          .map((row) => row.comicId)
          .get();

  Future<void> addComic(int collectionId, int comicId) =>
      into(collectionComics).insertOnConflictUpdate(
        CollectionComicsCompanion.insert(
          collectionId: collectionId,
          comicId: comicId,
        ),
      );

  Future<void> removeComic(int collectionId, int comicId) =>
      (delete(collectionComics)..where(
            (t) =>
                t.collectionId.equals(collectionId) & t.comicId.equals(comicId),
          ))
          .go();
}

/// 漫画喜欢页 DAO
///
/// 通过 [AppDatabase.comicFavoritePageDao] 访问。
@DriftAccessor(tables: [ComicFavoritePages])
class ComicFavoritePageDao extends DatabaseAccessor<AppDatabase>
    with _$ComicFavoritePageDaoMixin {
  ComicFavoritePageDao(super.db);

  /// 某本书的全部喜欢页（响应式，阅读器角标 / 状态刷新）
  Stream<List<ComicFavoritePageRow>> watchByComic(int comicId) =>
      (select(comicFavoritePages)
            ..where((t) => t.comicId.equals(comicId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.chapterId),
              (t) => OrderingTerm.asc(t.page),
            ]))
          .watch();

  Future<List<ComicFavoritePageRow>> getByComic(int comicId) => (select(
    comicFavoritePages,
  )..where((t) => t.comicId.equals(comicId))).get();

  /// 加入喜欢页（幂等）
  Future<void> addPage({
    required int comicId,
    required int chapterId,
    required int page,
  }) => into(comicFavoritePages).insertOnConflictUpdate(
    ComicFavoritePagesCompanion.insert(
      comicId: comicId,
      chapterId: Value(chapterId),
      page: page,
    ),
  );

  /// 移除喜欢页
  Future<void> removePage({
    required int comicId,
    required int chapterId,
    required int page,
  }) =>
      (delete(comicFavoritePages)..where(
            (t) =>
                t.comicId.equals(comicId) &
                t.chapterId.equals(chapterId) &
                t.page.equals(page),
          ))
          .go();
}

/// 同步事件 DAO（Phase 9）
///
/// 通过 [AppDatabase.syncEventDao] 访问。
@DriftAccessor(tables: [SyncEvents])
class SyncEventDao extends DatabaseAccessor<AppDatabase>
    with _$SyncEventDaoMixin {
  SyncEventDao(super.db);

  /// 幂等写入（eventId 冲突时忽略，实现收到重复事件去重）
  Future<void> insertIgnore(SyncEventsCompanion entry) =>
      into(syncEvents).insert(entry, mode: InsertMode.insertOrIgnore);

  Future<bool> exists(String eventId) async =>
      await (select(
        syncEvents,
      )..where((t) => t.eventId.equals(eventId))).getSingleOrNull() !=
      null;

  /// 增量读取：timestamp > since，排除来源设备自身的事件（Pull 响应）
  Future<List<SyncEventRow>> eventsSince(
    DateTime? since, {
    String? excludeDeviceId,
    int limit = 200,
  }) {
    final query = select(syncEvents)
      ..orderBy([(t) => OrderingTerm.asc(t.timestamp)])
      ..limit(limit);
    final sinceValue = since;
    query.where((t) {
      final conditions = [
        if (sinceValue != null) t.timestamp.isBiggerThanValue(sinceValue),
        if (excludeDeviceId != null) t.deviceId.equals(excludeDeviceId).not(),
      ];
      return conditions.isEmpty
          ? const Constant(true)
          : conditions.reduce((a, b) => a & b);
    });
    return query.get();
  }

  /// 实体最新事件（LWW 冲突解决比较依据）
  ///
  /// [excludeEventId] 用于应用远端事件时排除事件自身
  /// （事件先落库去重、后做 LWW 比较，不排除会自我否决）。
  Future<SyncEventRow?> latestFor(
    String entityType,
    String entityId, {
    String? excludeEventId,
  }) {
    final query = select(syncEvents)
      ..orderBy([(t) => OrderingTerm.desc(t.timestamp)])
      ..limit(1);
    final excluded = excludeEventId;
    query.where((t) {
      var condition =
          t.entityType.equals(entityType) & t.entityId.equals(entityId);
      if (excluded != null) {
        condition = condition & t.eventId.equals(excluded).not();
      }
      return condition;
    });
    return query.getSingleOrNull();
  }

  /// 本地待推送事件数（Outbox 深度，UI 展示离线队列积压）
  Future<int> pendingCount(String selfDeviceId) =>
      syncEvents.count().getSingle();

  Future<int> removeAll() => delete(syncEvents).go();
}

/// 同步游标 DAO（Phase 9）
///
/// 通过 [AppDatabase.syncCursorDao] 访问。
@DriftAccessor(tables: [SyncCursors])
class SyncCursorDao extends DatabaseAccessor<AppDatabase>
    with _$SyncCursorDaoMixin {
  SyncCursorDao(super.db);

  Stream<List<SyncCursorRow>> watchAll() => (select(
    syncCursors,
  )..orderBy([(t) => OrderingTerm.asc(t.deviceId)])).watch();

  Future<List<SyncCursorRow>> getAll() => (select(
    syncCursors,
  )..orderBy([(t) => OrderingTerm.asc(t.deviceId)])).get();

  Future<SyncCursorRow?> getByDeviceId(String deviceId) => (select(
    syncCursors,
  )..where((t) => t.deviceId.equals(deviceId))).getSingleOrNull();

  Future<void> upsert(SyncCursorsCompanion entry) =>
      into(syncCursors).insertOnConflictUpdate(entry);

  /// 记录一次成功同步
  Future<void> markSynced(
    String deviceId, {
    DateTime? pullAt,
    DateTime? pushAt,
  }) {
    final now = DateTime.now();
    return (update(
      syncCursors,
    )..where((t) => t.deviceId.equals(deviceId))).write(
      SyncCursorsCompanion(
        lastPullAt: pullAt == null ? const Value.absent() : Value(pullAt),
        lastPushAt: pushAt == null ? const Value.absent() : Value(pushAt),
        lastSyncAt: Value(now),
        lastError: const Value(null),
      ),
    );
  }

  Future<void> markError(String deviceId, String error) =>
      (update(syncCursors)..where((t) => t.deviceId.equals(deviceId))).write(
        SyncCursorsCompanion(lastError: Value(error)),
      );

  /// 清除 lastError（连接测试 / whoami 恢复成功后调用，避免陈旧离线文案）
  Future<void> clearError(String deviceId) =>
      (update(syncCursors)..where((t) => t.deviceId.equals(deviceId))).write(
        const SyncCursorsCompanion(lastError: Value(null)),
      );

  Future<int> removeAll() => delete(syncCursors).go();
}

/// 同步冲突日志 DAO（Phase 9）
///
/// 通过 [AppDatabase.syncConflictDao] 访问。
@DriftAccessor(tables: [SyncConflicts])
class SyncConflictDao extends DatabaseAccessor<AppDatabase>
    with _$SyncConflictDaoMixin {
  SyncConflictDao(super.db);

  /// 记录冲突（按 entityType + entityId 去重：同一实体只保留最新一条）
  Future<void> log(SyncConflictsCompanion entry) async {
    await (delete(syncConflicts)..where(
          (t) =>
              t.entityType.equals(entry.entityType.value) &
              t.entityId.equals(entry.entityId.value),
        ))
        .go();
    await into(syncConflicts).insert(entry);
  }

  /// 冲突已解决（远端事件成功应用 / 用户手动确认）时删除对应记录
  Future<void> resolve(String entityType, String entityId) async {
    await (delete(syncConflicts)..where(
          (t) => t.entityType.equals(entityType) & t.entityId.equals(entityId),
        ))
        .go();
  }

  Stream<List<SyncConflictRow>> watchAll() =>
      (select(syncConflicts)
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
            ..limit(100))
          .watch();

  Future<List<SyncConflictRow>> getAll() =>
      (select(syncConflicts)
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
            ..limit(100))
          .get();

  Future<int> removeAll() => delete(syncConflicts).go();
}

/// 文件传输任务 DAO（Phase 10）
///
/// 通过 [AppDatabase.transferTaskDao] 访问。
@DriftAccessor(tables: [TransferTasks])
class TransferTaskDao extends DatabaseAccessor<AppDatabase>
    with _$TransferTaskDaoMixin {
  TransferTaskDao(super.db);

  Stream<List<TransferTaskRow>> watchAll() => (select(
    transferTasks,
  )..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).watch();

  Future<List<TransferTaskRow>> getAll() => (select(
    transferTasks,
  )..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).get();

  Future<TransferTaskRow?> getById(String id) =>
      (select(transferTasks)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<TransferTaskRow>> byFile({
    required String deviceId,
    required String comicSyncKey,
    required String chapterSortKey,
    required String fileName,
  }) =>
      (select(transferTasks)..where(
            (t) =>
                t.deviceId.equals(deviceId) &
                t.comicSyncKey.equals(comicSyncKey) &
                t.chapterSortKey.equals(chapterSortKey) &
                t.fileName.equals(fileName),
          ))
          .get();

  Future<void> upsert(TransferTasksCompanion entry) =>
      into(transferTasks).insertOnConflictUpdate(entry);

  Future<void> updateState(
    String id, {
    required String state,
    int? transferredBytes,
    String? error,
    bool clearError = false,
  }) => (update(transferTasks)..where((t) => t.id.equals(id))).write(
    TransferTasksCompanion(
      state: Value(state),
      transferredBytes: transferredBytes == null
          ? const Value.absent()
          : Value(transferredBytes),
      error: clearError
          ? const Value(null)
          : (error == null ? const Value.absent() : Value(error)),
      updatedAt: Value(DateTime.now()),
    ),
  );

  Future<int> remove(String id) =>
      (delete(transferTasks)..where((t) => t.id.equals(id))).go();

  Future<int> removeCompleted() =>
      (delete(transferTasks)..where((t) => t.state.equals('completed'))).go();

  /// 清空全部任务（一键清除，无论成败）
  Future<int> removeAll() => delete(transferTasks).go();

  /// 漫画的未完成任务数（判断整本同步是否完成）
  Future<List<TransferTaskRow>> byComic(String comicSyncKey) => (select(
    transferTasks,
  )..where((t) => t.comicSyncKey.equals(comicSyncKey))).get();
}

// ============================================================
// 数据库
// ============================================================

/// 应用数据库（基于 Drift）
///
/// 使用方式：
/// 1. 通过 [appDatabaseProvider] 获取实例（自动管理生命周期）
/// 2. 通过 `db.comicDao` / `db.chapterDao` 等访问各表
/// 3. 新增表时在 `@DriftDatabase` 的 `tables` 中注册
/// 4. 修改表结构后运行：
///    `dart run build_runner build --delete-conflicting-outputs`
@DriftDatabase(
  tables: [
    LibraryRoots,
    Comics,
    Chapters,
    ReadingProgresses,
    AppSettings,
    FileReferences,
    Tags,
    ComicTags,
    Collections,
    CollectionComics,
    ComicFavoritePages,
    Devices,
    SyncEvents,
    SyncCursors,
    SyncConflicts,
    TransferTasks,
    CharacterGroups,
    CharacterAppearances,
    CharacterAnalyzedPages,
  ],
  daos: [
    LibraryRootDao,
    ComicDao,
    ChapterDao,
    ReadingProgressDao,
    AppSettingDao,
    FileReferenceDao,
    TagDao,
    CollectionDao,
    ComicFavoritePageDao,
    DeviceDao,
    SyncEventDao,
    SyncCursorDao,
    SyncConflictDao,
    TransferTaskDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: AppConstants.databaseName));

  /// 测试用构造函数（传入内存数据库）
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => AppConstants.databaseVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (details) async {
      // SQLite 默认关闭外键约束，显式启用
      await customStatement('PRAGMA foreign_keys = ON');
    },
    onCreate: (m) => _migrateAtomically(schemaVersion, () async {
      await m.createAll();
      await _createPageColorIndex();
      await _versionPageColorIndex();
      await _createPageOcrIndex();
      await _createLargeLibraryIndexes();
      await _createTransferChapterIndex();
    }),
    onUpgrade: (m, from, to) => _migrateAtomically(to, () async {
      // v2（Phase 2）：comics 增加 sourcePath 锚点列 + 新增 file_references 表
      if (from < 2) {
        await m.addColumn(comics, comics.sourcePath);
        await m.createTable(fileReferences);
      }
      // v3（Phase 3）：标签 / 自定义集合 + comics.lastReadAt
      if (from < 3) {
        await m.addColumn(comics, comics.lastReadAt);
        await m.createTable(tags);
        await m.createTable(comicTags);
        await m.createTable(collections);
        await m.createTable(collectionComics);
      }
      // v4（Phase 8）：已配对设备表
      if (from < 4) {
        await m.createTable(devices);
      }
      // v5（Phase 9/10）：同步事件 / 游标 / 冲突日志 / 文件传输任务
      if (from < 5) {
        await m.createTable(syncEvents);
        await m.createTable(syncCursors);
        await m.createTable(syncConflicts);
        await m.createTable(transferTasks);
      }
      // v6：漫画喜欢页（阅读器长按喜欢，以书为单位）
      if (from < 6) {
        await m.createTable(comicFavoritePages);
      }
      // v7：隐私文件夹（comics.isPrivate）+ 冲突表去重（同一实体保留最新）
      if (from < 7) {
        await m.addColumn(comics, comics.isPrivate);
        await customStatement(
          'DELETE FROM sync_conflicts WHERE id NOT IN '
          '(SELECT MAX(id) FROM sync_conflicts '
          ' GROUP BY entity_type, entity_id)',
        );
      }
      // v8：图内续读锚点；旧像素偏移保持不变，旧记录没有精确位置。
      if (from < 8) {
        await m.addColumn(readingProgresses, readingProgresses.pageFraction);
        await m.addColumn(
          readingProgresses,
          readingProgresses.viewportFraction,
        );
      }
      // v9：横图拆分后的部位，旧记录仍按完整物理页恢复。
      if (from < 9) {
        await m.addColumn(readingProgresses, readingProgresses.pagePart);
      }
      if (from < 10) {
        await m.createTable(characterGroups);
        await m.createTable(characterAppearances);
        await m.createTable(characterAnalyzedPages);
        for (final statement in [
          'CREATE INDEX IF NOT EXISTS idx_character_groups_comic ON character_groups (comic_id)',
          'CREATE INDEX IF NOT EXISTS idx_character_appearances_comic ON character_appearances (comic_id)',
          'CREATE INDEX IF NOT EXISTS idx_character_appearances_group ON character_appearances (group_id)',
          'CREATE INDEX IF NOT EXISTS idx_character_appearances_source ON character_appearances (chapter_id, source_key)',
          'CREATE INDEX IF NOT EXISTS idx_character_pages_comic ON character_analyzed_pages (comic_id)',
        ]) {
          await customStatement(statement);
        }
      }
      if (from < 11) await _createPageColorIndex();
      if (from < 12) await _versionPageColorIndex();
      if (from < 14) await upgradePageOcrDocuments(this);
      if (from < 15) {
        // Before v10 the tables are created above with today's columns.
        if (from >= 10) {
          await m.addColumn(characterGroups, characterGroups.localNumber);
          await customStatement('''
            WITH numbered AS (
              SELECT id, ROW_NUMBER() OVER (PARTITION BY comic_id ORDER BY id) AS number
              FROM character_groups
            )
            UPDATE character_groups SET local_number = (
              SELECT number FROM numbered WHERE numbered.id = character_groups.id
            )
          ''');
        }
        await m.createIndex(idxCharacterGroupsNumber);
        await m.createIndex(idxCharacterGroupSamples);
      }
      if (from < 16) await _createPageOcrIndex();
      if (from < 17) await _createLargeLibraryIndexes();
      if (from < 18) await _createTransferChapterIndex();
    }),
  );

  Future<void> _createTransferChapterIndex() => customStatement(
    'CREATE INDEX IF NOT EXISTS idx_transfer_chapter_state '
    'ON transfer_tasks(comic_sync_key, chapter_sort_key, state)',
  );

  Future<void> _createLargeLibraryIndexes() async {
    for (final statement in [
      'CREATE INDEX IF NOT EXISTS idx_chapter_reading_order ON chapters(comic_id, sort_key, id)',
      'CREATE INDEX IF NOT EXISTS idx_comic_public_title ON comics(is_private, sort_key, id)',
      'CREATE INDEX IF NOT EXISTS idx_comic_public_added ON comics(is_private, created_at DESC, id DESC)',
      'CREATE INDEX IF NOT EXISTS idx_comic_public_history ON comics(is_private, last_read_at DESC, id)',
      'CREATE INDEX IF NOT EXISTS idx_comic_root_public_title ON comics(library_root_id, is_private, sort_key, id)',
    ]) {
      await customStatement(statement);
    }
  }

  // Commit the schema and its version together. Otherwise an interruption
  // after DDL can make the next open replay an already-applied ALTER TABLE.
  Future<void> _migrateAtomically(int version, Future<void> Function() apply) =>
      transaction(() async {
        await apply();
        await customStatement('PRAGMA user_version = $version');
      });

  Future<void> _versionPageColorIndex() async {
    // All v11 editions were extracted with algorithm 1. Preserve their pages
    // and coverage; newer algorithm versions must write their own metadata.
    await customStatement(
      'ALTER TABLE page_color_chapters ADD COLUMN algorithm INTEGER NOT NULL DEFAULT 1',
    );
    await customStatement(
      'CREATE INDEX idx_page_color_editions ON page_color_chapters (algorithm,revision)',
    );
    await customStatement(
      'CREATE INDEX idx_file_refs_color_hash ON file_references (file_hash,chapter_id)',
    );
  }

  Future<void> _createPageOcrIndex() async {
    for (final statement in pageOcrSchema) {
      await customStatement(statement);
    }
  }

  Future<void> _createPageColorIndex() async {
    for (final sql in pageColorSchema) {
      await customStatement(sql);
    }
  }
}
