import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/public_chapter_query.dart';
import '../../metadata/data/manifest_builder.dart';
import '../../domain/entities/sync_task.dart';
import '../../domain/sync_diagnostic_error.dart';
import '../../domain/sync_keys.dart';
import '../../protocol/transfer_status_protocol.dart';
import '../../data/local/private_transfer_registry.dart';

/// 文件传输任务本地数据源（Phase 10）
///
/// 断点续传的持久化层：任务状态实时落库，
/// App 重启后按 state + transferredBytes 恢复。
class TransferTaskLocalDataSource {
  TransferTaskLocalDataSource(this._db, {this.onTaskChanged});

  final void Function(SyncTask)? onTaskChanged;

  final AppDatabase _db;

  TransferTaskDao get _dao => _db.transferTaskDao;

  Future<bool> isPrivateSource(SyncTask task) => PrivateTransferRegistry(
    _db,
  ).isPrivateOnDevice(task.deviceId, task.comicSyncKey);

  SyncTask _toEntity(TransferTaskRow row) => SyncTask(
    id: row.id,
    deviceId: row.deviceId,
    type: SyncTaskType.fileTransfer,
    direction: row.direction == 'upload'
        ? TransferDirection.upload
        : TransferDirection.download,
    comicSyncKey: row.comicSyncKey,
    comicTitle: row.comicTitle,
    chapterSortKey: row.chapterSortKey,
    chapterTitle: row.chapterTitle,
    remoteRef: row.remoteRef,
    fileName: row.fileName,
    totalBytes: row.fileSize,
    fileHash: row.fileHash,
    remoteMtimeMs: row.remoteMtime,
    targetPath: row.targetPath,
    state: _stateOf(row.state, row.error),
    progress: row.fileSize > 0 ? row.transferredBytes / row.fileSize : 0,
    transferredBytes: row.transferredBytes,
    attempts: row.attempts,
    error: _legacyNetworkFailure(row.state, row.error)
        ? SyncTask.waitingForConnection
        : row.error,
    createdAt: row.createdAt,
    updatedAt: row.updatedAt,
  );

  // Before connection pauses were distinguished, these failures were persisted
  // as failed. Other failures (permissions, integrity, space) require review.
  static bool _legacyNetworkFailure(String state, String? error) =>
      state == 'failed' &&
      error != null &&
      const [
        '连接提前中断',
        '设备离线或无访问令牌',
        '无法连接对端',
        '连接超时',
        '响应超时',
        '当前网络不满足同步条件',
        '无法确认当前网络',
      ].any(error.contains);

  static SyncTaskState _stateOf(String name, String? error) {
    if (_legacyNetworkFailure(name, error)) return SyncTaskState.paused;
    for (final s in SyncTaskState.values) {
      if (s.name == name) return s;
    }
    return SyncTaskState.pending;
  }

  static String _stateName(SyncTaskState state) => state.name;

  /// 响应式任务列表（UI 进度实时刷新）
  Stream<List<SyncTask>> watchAll() =>
      _dao.watchAll().map((rows) => rows.map(_toEntity).toList());

  // These markers only affect history. Chapter registration and retries still
  // read the full queue, including completed siblings of a partial chapter.
  static const _hiddenKey = 'sync_hidden_task_v1:';

  Expression<bool> visibleHistoryCondition() => notExistsQuery(
    _db.selectOnly(_db.appSettings)
      ..addColumns([_db.appSettings.key])
      ..where(
        _db.appSettings.key.equalsExp(
          const Constant(_hiddenKey) + _db.transferTasks.id,
        ),
      ),
  );

  Stream<List<SyncTask>> watchVisible() =>
      (_db.select(_db.transferTasks)
            ..where((_) => visibleHistoryCondition())
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .watch()
          .map((rows) => rows.map(_toEntity).toList());

  Future<void> rotateHistory(String deviceId) => _db.transaction(() async {
    await _db.customUpdate(
      'DELETE FROM app_settings WHERE key BETWEEN ? AND ? '
      'AND NOT EXISTS (SELECT 1 FROM transfer_tasks '
      'WHERE id = substr(app_settings.key, ?))',
      variables: [
        Variable.withString(_hiddenKey),
        Variable.withString('$_hiddenKey\uffff'),
        Variable.withInt(_hiddenKey.length + 1),
      ],
      updates: {_db.appSettings},
    );
    await _db.customUpdate(
      'INSERT OR IGNORE INTO app_settings (key, value) '
      "SELECT ? || id, '1' FROM transfer_tasks "
      "WHERE device_id = ? AND state IN ('completed', 'canceled', 'failed')",
      variables: [
        Variable.withString(_hiddenKey),
        Variable.withString(deviceId),
      ],
      updates: {_db.appSettings},
    );
  });

  /// 调度器和设备状态只需要正在传输、校验或入库的设备标识。
  Stream<Set<String>> watchBusyDeviceIds() {
    final tasks = _db.transferTasks;
    final query = _db.selectOnly(tasks, distinct: true)
      ..addColumns([tasks.deviceId])
      ..where(
        tasks.state.isIn([
          SyncTaskState.running.name,
          SyncTaskState.verifying.name,
          SyncTaskState.merging.name,
        ]),
      );
    return query
        .watch()
        .map((rows) => {for (final row in rows) row.read(tasks.deviceId)!})
        .distinct(
          (previous, current) =>
              previous.length == current.length &&
              previous.containsAll(current),
        );
  }

  Future<List<SyncTask>> getAll() async =>
      (await _dao.getAll()).map(_toEntity).toList();

  /// Seek by stable ID so concurrent progress writes never shift later pages.
  Future<({List<PeerTransferEntry> tasks, String? next})> peerStatusPage(
    String peer, {
    String? after,
  }) => _db.transaction(() async {
    final tasks = _db.transferTasks;
    final query = _db.select(tasks)
      ..where((row) => row.deviceId.equals(peer) & visibleHistoryCondition())
      ..orderBy([(row) => OrderingTerm.asc(row.id)])
      ..limit(PeerTransferEntry.pageSize + 1);
    if (after != null) query.where((row) => row.id.isBiggerThanValue(after));
    final rows = await query.get();
    final page = rows.take(PeerTransferEntry.pageSize);
    if (rows.isEmpty) return (tasks: <PeerTransferEntry>[], next: null);
    final privateKeys = await _privateComicKeys();
    privateKeys.addAll(
      await PrivateTransferRegistry(
        _db,
      ).privateAmong(page.map((row) => row.comicSyncKey)),
    );
    return (
      tasks: [
        for (final row in page)
          PeerTransferEntry(
            id: row.id,
            state: _stateOf(row.state, row.error),
            ownerSending: row.direction == 'upload',
            bytes: row.transferredBytes,
            total: row.fileSize,
            attempts: row.attempts,
            updatedAt: row.updatedAt,
            sourceChapterId:
                row.direction == 'download' &&
                    !privateKeys.contains(row.comicSyncKey)
                ? ManifestBuilder.decodeFileRef(row.remoteRef)?.$1
                : null,
            error: row.error == null ? null : syncDiagnosticError(row.error!),
          ),
      ],
      next: rows.length > PeerTransferEntry.pageSize ? page.last.id : null,
    );
  });

  /// Resolve display labels on the sending device. Even if a transfer kept an
  /// old alias after deduplication or a privacy move, the network response has
  /// never disclosed its title or filename.
  Future<Map<int, ({String comic, String chapter, String? archive})>>
  publicSourceLabels(Iterable<int> ids) async {
    final remaining = ids.toSet().toList();
    final result = <int, ({String comic, String chapter, String? archive})>{};
    if (remaining.isEmpty) return result;
    final privateKeys = await _privateComicKeys();
    for (var offset = 0; offset < remaining.length; offset += 400) {
      final batch = remaining.skip(offset).take(400).toList();
      final rows = await _db
          .customSelect(
            'SELECT c.id,c.path,c.comic_title,c.chapter_title,b.source_path '
            'FROM (${PublicChapterQuery.sql}) c JOIN comics b ON b.id=c.comic_id '
            'WHERE c.id IN (${List.filled(batch.length, '?').join(',')})',
            variables: batch.map(Variable.withInt).toList(),
          )
          .get();
      for (final row in rows) {
        if (privateKeys.contains(
          SyncKeys.comicSyncKey(row.read<String>('source_path')),
        )) {
          continue;
        }
        var path = row.read<String>('path');
        if (path.startsWith('content://')) {
          try {
            path = Uri.decodeComponent(path);
          } on ArgumentError {
            continue;
          } on FormatException {
            continue;
          }
        }
        result[row.read<int>('id')] = (
          comic: row.read<String>('comic_title'),
          chapter: row.read<String>('chapter_title'),
          archive: ManifestBuilder.isArchivePath(path)
              ? path.replaceAll('\\', '/').split('/').last
              : null,
        );
      }
    }
    return result;
  }

  Future<Set<String>> _privateComicKeys() async {
    final books = _db.comics;
    final query = _db.selectOnly(books)
      ..addColumns([books.sourcePath])
      ..where(books.isPrivate.equals(true));
    return {
      for (final row in await query.get())
        SyncKeys.comicSyncKey(row.read(books.sourcePath)!),
    };
  }

  Future<List<SyncTask>> getByStates(Set<SyncTaskState> states) async {
    final rows =
        await (_db.select(_db.transferTasks)
              ..where((task) => _matchesStates(task.state, states))
              ..orderBy([
                (task) => OrderingTerm.desc(task.createdAt),
                (task) => OrderingTerm.asc(task.rowId),
              ]))
            .get();
    return rows.map(_toEntity).toList();
  }

  Future<List<SyncTask>> unfinishedForPeer(
    String peer, {
    required bool includePaused,
  }) async {
    final query = _db.select(_db.transferTasks)
      ..where(
        (row) =>
            row.deviceId.equals(peer) &
            row.state.isNotIn(['completed', 'canceled']),
      );
    if (!includePaused) {
      query.where(
        (row) =>
            row.state.equals('paused').not() |
            row.error.equals(SyncTask.waitingForConnection),
      );
    }
    return (await query.get())
        .map(_toEntity)
        .where((task) => task.isActive)
        .toList();
  }

  Future<Set<String>> getPendingDeviceIds() async {
    final tasks = _db.transferTasks;
    final query = _db.selectOnly(tasks, distinct: true)
      ..addColumns([tasks.deviceId])
      ..where(_matchesStates(tasks.state, const {SyncTaskState.pending}));
    return {for (final row in await query.get()) row.read(tasks.deviceId)!};
  }

  static Expression<bool> _matchesStates(
    Expression<String> column,
    Set<SyncTaskState> states,
  ) {
    // 兼容旧库中未知的状态，沿用 _stateOf 将其视为 pending 的规则。
    if (states.contains(SyncTaskState.pending)) {
      return column.isNotIn(
        SyncTaskState.values
            .where((state) => !states.contains(state))
            .map((state) => state.name),
      );
    }
    return column.isIn(states.map((state) => state.name));
  }

  Future<SyncTask?> getById(String id) async {
    final row = await _dao.getById(id);
    return row == null ? null : _toEntity(row);
  }

  Future<void> insert(SyncTask task) => _dao.upsert(
    TransferTasksCompanion.insert(
      id: task.id,
      deviceId: task.deviceId,
      direction: Value(task.direction.name),
      comicSyncKey: task.comicSyncKey,
      comicTitle: Value(task.comicTitle),
      chapterSortKey: Value(task.chapterSortKey),
      chapterTitle: Value(task.chapterTitle),
      remoteRef: task.remoteRef,
      fileName: task.fileName,
      fileSize: Value(task.totalBytes),
      fileHash: Value(task.fileHash),
      remoteMtime: Value(task.remoteMtimeMs),
      targetPath: task.targetPath,
      state: Value(_stateName(task.state)),
      transferredBytes: Value(task.transferredBytes),
      attempts: Value(task.attempts),
      error: Value(task.error),
    ),
  );

  /// 部分字段更新（传输进度 / 状态变化；不变更任务身份字段）
  Future<void> update(SyncTask task) async {
    final count =
        await (_db.update(
          _db.transferTasks,
        )..where((t) => t.id.equals(task.id))).write(
          TransferTasksCompanion(
            state: Value(_stateName(task.state)),
            transferredBytes: Value(task.transferredBytes),
            fileSize: Value(task.totalBytes),
            attempts: Value(task.attempts),
            error: Value(task.error),
            updatedAt: Value(DateTime.now()),
          ),
        );

    if (count > 0) {
      if (task.state == SyncTaskState.pending ||
          task.state == SyncTaskState.merging) {
        await _db.appSettingDao.remove('$_hiddenKey${task.id}');
      }
      onTaskChanged?.call(task);
    }
  }

  Future<void> remove(String id) => _dao.remove(id);

  Future<void> removeCompleted() => _dao.removeCompleted();

  Future<void> removeAll() => _dao.removeAll();

  /// 同一文件（对端 + 漫画 + 章节 + 文件名）是否已有任务
  Future<bool> hasTaskFor({
    required String deviceId,
    required String comicSyncKey,
    required String chapterSortKey,
    required String fileName,
  }) async {
    final rows = await _dao.byFile(
      deviceId: deviceId,
      comicSyncKey: comicSyncKey,
      chapterSortKey: chapterSortKey,
      fileName: fileName,
    );
    return rows.isNotEmpty;
  }

  Future<List<SyncTask>> byFile({
    required String deviceId,
    required String comicSyncKey,
    required String chapterSortKey,
    required String fileName,
  }) async {
    final rows = await _dao.byFile(
      deviceId: deviceId,
      comicSyncKey: comicSyncKey,
      chapterSortKey: chapterSortKey,
      fileName: fileName,
    );
    return rows.map(_toEntity).toList();
  }

  /// 单个文件完成时，在同一条 SQL 中检查整章。仍有未就绪文件时不把
  /// 同章或其他章节的任务带回 Dart。跨设备的同章文件仍一起判定。
  Future<List<SyncTask>> readyChapter(
    String comicKey,
    String chapterKey,
  ) async {
    final tasks = _db.transferTasks;
    final chapter =
        tasks.comicSyncKey.equals(comicKey) &
        tasks.chapterSortKey.equals(chapterKey);
    final unfinished = _db.selectOnly(tasks)
      ..addColumns([tasks.id])
      ..where(
        chapter &
            tasks.state.isNotIn([
              SyncTaskState.completed.name,
              SyncTaskState.merging.name,
            ]),
      );
    final rows =
        await (_db.select(tasks)
              ..where((_) => chapter & notExistsQuery(unfinished))
              ..orderBy([(t) => OrderingTerm.asc(t.rowId)]))
            .get();
    return rows.map(_toEntity).toList(growable: false);
  }

  /// 漫画的全部任务（判断整本是否完成）
  Future<List<SyncTask>> byComic(String comicSyncKey) async =>
      (await _dao.byComic(comicSyncKey)).map(_toEntity).toList();
}
