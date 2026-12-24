import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/logger.dart';
import '../../../../core/utils/uuid.dart';
import '../../../../core/utils/wakelock_guard.dart';
import '../../../files/data/services/file_system_service_impl.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../library/domain/contracts/library_index_identity.dart';
import '../../connectivity/domain/device_connectivity.dart';
import '../../data/local/private_transfer_registry.dart';
import '../../data/local/sync_archive_identities.dart';
import '../../domain/entities/device.dart';
import '../../domain/entities/manifest.dart';
import '../../domain/entities/sync_task.dart';
import '../../domain/repositories/device_repository.dart';
import '../../domain/sync_cancellation.dart';
import '../../domain/sync_constants.dart';
import '../../domain/sync_exception.dart';
import '../../domain/sync_keys.dart';
import '../../identity/data/device_identity_store.dart';
import '../../identity/domain/token_store.dart';
import '../../metadata/data/manifest_builder.dart';
import '../../metadata/data/sync_client.dart';
import '../domain/file_sync_service.dart';
import 'file_manifest_matcher.dart';
import 'incoming_chapter_store.dart';
import 'transfer_service_impl.dart';
import 'transfer_task_local_data_source.dart';

export 'incoming_chapter_store.dart' show ChapterRegisteredCallback;

/// 编排远端访问、任务规划、传输队列和取消。清单比对与章节登记各自独立。
class FileSyncServiceImpl implements FileSyncService {
  FileSyncServiceImpl(
    this._db,
    this._client,
    this._tokenStore,
    this._deviceRepository,
    this._identityStore,
    this._taskStore,
    this._transferService,
    this._manifestBuilder,
    this._incomingBase, {
    int? maxConcurrency,
    Future<bool> Function()? networkGate,
    FileSystemService? fileSystem,
    this._chapterIdentity,
    this._connectivity,
    this._onChapterRegistered,
  }) : maxConcurrency =
           maxConcurrency ?? SyncConstants.transferDefaultConcurrency,
       _networkAllowed = networkGate,
       _fileSystem = fileSystem ?? const FileSystemServiceImpl();

  final AppDatabase _db;
  final SyncClient _client;
  final SyncTokenStore _tokenStore;
  final DeviceRepository _deviceRepository;
  final DeviceIdentityStore _identityStore;
  final TransferTaskLocalDataSource _taskStore;
  final TransferServiceImpl _transferService;
  final ManifestBuilder _manifestBuilder;
  final Directory _incomingBase;
  final ChapterRegisteredCallback? _onChapterRegistered;
  final FileSystemService _fileSystem;
  final LibraryIndexIdentity? _chapterIdentity;

  /// 当前并发上限（会根据 RTT 动态调节）
  int maxConcurrency;
  final Future<bool> Function()? _networkAllowed;
  final DeviceConnectivity? _connectivity;

  /// 连续成功次数（用于提升并发）
  int _successStreak = 0;

  /// 正在执行的队列 drain（单飞：避免多次 resume/runPending 叠 worker 池）
  Future<(int, int)>? _inFlightRun;
  Future<void> _taskWrites = Future<void>.value();
  Future<void>? _inFlightClear;
  Future<void>? _closing;
  final _planningWork = <Future<void>>{};
  bool _clearingTasks = false;
  static final _planningScopeKey = Object();
  final Map<String, Set<SyncCancellationScope>> _planning = {};
  final Set<String> _cancelledDevices = {};
  final Map<String, int> _planningRevisions = {};
  int _cancelAllInProgress = 0;
  int _resumeRevision = 0;

  SyncCancellationScope? get _planningScope =>
      Zone.current[_planningScopeKey] as SyncCancellationScope?;

  void _checkPlanningCancelled() {
    if (_closing != null) throw const SyncCancelledException();
    _planningScope?.throwIfCancelled();
  }

  /// 本进程已领取、尚未释放的传输任务 id
  final Set<String> _claimedTaskIds = <String>{};

  late final _matcher = FileManifestMatcher(_db, _manifestBuilder);
  late final _incoming = IncomingChapterStore(
    _db,
    _taskStore,
    _manifestBuilder,
    _incomingBase,
    _fileSystem,
    chapterIdentity: _chapterIdentity,
    onChapterRegistered: _onChapterRegistered,
  );

  String? _cachedDeviceId;

  Future<String> _selfDeviceId() async =>
      _cachedDeviceId ??= (await _identityStore.load()).deviceId;

  /// 解析对端：有 Connectivity 时必须等待验证，不绕过失败使用旧地址。
  Future<(String, String)?> _peer(String deviceId) async {
    _checkPlanningCancelled();
    final token = await _tokenStore.read(deviceId);
    if (token == null) return null;

    final device = await _deviceRepository.getDevice(deviceId);
    String? address = device?.address;

    final connectivity = _connectivity;
    if (connectivity != null) {
      address = connectivity.of(deviceId) == null
          ? await connectivity.probe(deviceId, candidateAddress: address)
          : await connectivity.resolveAddress(deviceId);
    }
    if (address == null || address.isEmpty) return null;
    _checkPlanningCancelled();
    return (address, token);
  }

  /// HTTP 成功 → 把地址写回 Connectivity（下次 resolve 秒回）
  void _confirmAddress(String deviceId, String address) {
    _connectivity?.confirmReachable(deviceId, address);
  }

  // ---------------- 远端访问 ----------------

  @override
  Future<List<RemoteComicEntry>> fetchRemoteLibrary(
    Device peer, {
    bool includePrivate = false,
    String? privacyPassword,
  }) async {
    final p = await _peer(peer.deviceId);
    _checkPlanningCancelled();
    if (p == null) throw StateError('设备离线或无访问令牌');
    final (address, token) = p;
    final comics = await _client.fetchLibrary(
      address: address,
      token: token,
      selfDeviceId: await _selfDeviceId(),
      includePrivate: includePrivate,
      privacyPassword: privacyPassword,
    );
    _checkPlanningCancelled();
    if (privacyPassword != null && privacyPassword.isNotEmpty) {
      _transferService.authorizePrivacy(peer.deviceId, privacyPassword);
      final registry = PrivateTransferRegistry(_db);
      for (final comic in comics.where((comic) => comic.private)) {
        await registry.markPrivate(peer.deviceId, comic.syncKey);
      }
    }
    // 拉取成功 = 地址可用：写回 Connectivity，传输阶段不再重探
    _confirmAddress(peer.deviceId, address);
    return comics;
  }

  @override
  Future<void> verifyPrivacyPassword(Device peer, String password) async {
    await fetchRemoteLibrary(
      peer,
      includePrivate: true,
      privacyPassword: password,
    );
  }

  @override
  Future<ComicManifest> fetchRemoteManifest(
    Device peer,
    String comicSyncKey, {
    String? privacyPassword,
  }) async {
    if (privacyPassword != null && privacyPassword.isNotEmpty) {
      await fetchRemoteLibrary(
        peer,
        includePrivate: true,
        privacyPassword: privacyPassword,
      );
    }
    final p = await _peer(peer.deviceId);
    _checkPlanningCancelled();
    if (p == null) throw StateError('设备离线或无访问令牌');
    final (address, token) = p;
    final manifest = await _client.fetchManifest(
      address: address,
      token: token,
      selfDeviceId: await _selfDeviceId(),
      comicSyncKey: comicSyncKey,
      privacyPassword: privacyPassword,
    );
    _checkPlanningCancelled();
    _confirmAddress(peer.deviceId, address);
    return manifest;
  }

  // ---------------- Manifest 比对 ----------------

  @override
  Future<ManifestDiff> diffWithRemote(
    Device peer,
    String comicSyncKey, {
    String? privacyPassword,
  }) => _compareManifest(peer, comicSyncKey, privacyPassword: privacyPassword);

  Future<ManifestDiff> _compareManifest(
    Device peer,
    String comicSyncKey, {
    String? privacyPassword,
    bool onlyMissingFiles = false,
    bool mergingLibraries = false,
    Map<String, SyncArchiveIdentity>? archiveMatches,
    ManifestLibraryIndex? localIndex,
  }) async {
    final remote = await fetchRemoteManifest(
      peer,
      comicSyncKey,
      privacyPassword: privacyPassword,
    );
    return _matcher.compare(
      comicSyncKey,
      remote,
      private: privacyPassword != null,
      onlyMissingFiles: onlyMissingFiles,
      mergingLibraries: mergingLibraries,
      sampleRemote: (file) => _archiveSample(peer, file, privacyPassword),
      checkCancelled: _checkPlanningCancelled,
      archiveMatches: archiveMatches,
      localIndex: localIndex,
    );
  }

  Future<String> _archiveSample(
    Device peer,
    FileManifestEntry file,
    String? privacyPassword,
  ) async {
    if (!file.supportsArchiveSample) {
      throw SyncHttpException('对端版本无法快速区分压缩包来源，请更新对端后重试', 409);
    }
    final endpoint = await _peer(peer.deviceId);
    final ref = file.ref;
    if (endpoint == null || ref == null) throw StateError('无法核对远端压缩包');
    final sample = await _client.fetchFileSampleHash(
      address: endpoint.$1,
      token: endpoint.$2,
      selfDeviceId: await _selfDeviceId(),
      ref: ref,
      privacyPassword: privacyPassword,
    );
    if (!sample.sampled) throw SyncHttpException('对端无法抽样核对压缩包', 409);
    return FileManifestEntry.requireSha256(sample.hash);
  }

  // ---------------- 任务规划 ----------------

  Future<int> _mergePublicLibraries(Device peer) async {
    final remote = await fetchRemoteLibrary(peer);
    final archives = remote.any((book) => book.archiveDigest != null)
        ? FileManifestMatcher.archiveMatches(
            remote,
            await SyncArchiveIdentities.load(_db),
          )
        : const <String, SyncArchiveIdentity>{};
    final local = await _manifestBuilder.libraryIndex();
    final remoteKeys = <String>{};
    final ambiguous = {...local.ambiguous};
    for (final comic in remote.where((comic) => !comic.private)) {
      if (!remoteKeys.add(comic.syncKey) || comic.ambiguous) {
        ambiguous.add(comic.syncKey);
      }
    }
    final conflicts = [
      for (final key in ambiguous.difference(local.hidden)) '「$key」对应多个同名漫画来源',
    ];
    final sendKeys = local.visible.difference(remoteKeys);
    var received = 0;
    var sent = 0;
    try {
      for (final key in remoteKeys.difference(local.hidden)) {
        if (ambiguous.contains(key)) continue;
        _checkPlanningCancelled();
        try {
          final diff = await _compareManifest(
            peer,
            key,
            mergingLibraries: true,
            archiveMatches: archives,
          );
          sendKeys.remove(diff.matchedLocalComicKey);
          received += await _createTasks(peer, diff);
          if (diff.needsReversePull && local.visible.contains(key)) {
            sendKeys.add(key);
          }
        } on SyncHttpException catch (error) {
          if (error.statusCode != 409) rethrow;
          // An unverified alias must not re-enter the round as a reverse download.
          sendKeys.remove(archives[key]?.comicKey);
          conflicts.add(error.message);
        }
      }
      if (sendKeys.isNotEmpty) {
        final endpoint = await _peer(peer.deviceId);
        if (endpoint == null) throw StateError('设备离线或无访问令牌');
        final deviceId = await _selfDeviceId();
        for (final key in sendKeys) {
          _checkPlanningCancelled();
          await _requireAllowedNetwork();
          try {
            sent += await _client.requestMissingComic(
              address: endpoint.$1,
              token: endpoint.$2,
              selfDeviceId: deviceId,
              comicSyncKey: key,
            );
          } on SyncHttpException catch (error) {
            if (error.statusCode != 409) rethrow;
            conflicts.add(error.message);
          }
        }
      }
      if (conflicts.isNotEmpty) {
        throw SyncHttpException(conflicts.join('；'), 409);
      }
      return received + sent;
    } on SyncCancelledException {
      rethrow;
    } catch (error, stack) {
      // 即使后续书籍规划失败（包括旧版对端无法接收），此前的下载仍可执行。
      _checkPlanningCancelled();
      if (received > 0) _startReceivedFiles();
      if (received + sent == 0) rethrow;
      Error.throwWithStackTrace(
        PartialFilePlanException(
          error.toString(),
          error is SyncHttpException ? error.statusCode : 500,
          received + sent,
        ),
        stack,
      );
    }
  }

  @override
  Future<int> receiveMissingComic(
    String deviceId,
    String comicSyncKey, [
    SyncCancellationScope? cancellation,
  ]) => _withPlanningScope(deviceId, () async {
    _validatePathSegment(comicSyncKey);
    final peer = await _deviceRepository.getDevice(deviceId);
    if (peer == null || peer.pairStatus != PairStatus.paired) {
      throw StateError('设备未配对');
    }
    await _requireAllowedNetwork();
    final index = await _manifestBuilder.libraryIndex(onlyKey: comicSyncKey);
    if (index.resolve(comicSyncKey)?.isPrivate == true) return 0;
    // 共有文件的版本由发起方的普通拉取确定；反向仅拉缺失文件，
    // 避免两端各下载对方的旧版并在下一轮反复交换。
    final diff = await _compareManifest(
      peer,
      comicSyncKey,
      onlyMissingFiles: true,
      mergingLibraries: true,
      localIndex: index,
    );
    if (diff.toDownload.isEmpty) return 0;
    await _requireAllowedNetwork();
    final destination = await _manifestBuilder.findComicBySyncKey(
      comicSyncKey,
      forWrite: true,
    );
    if (destination?.isPrivate == true) return 0;
    final created = <String>[];
    try {
      final count = await _createTasks(peer, diff, createdIds: created);
      _checkPlanningCancelled();
      _startReceivedFiles();
      return count;
    } finally {
      // An abandoned or cancelled remote receipt owns only its own tasks.
      if (_planningScope?.isCancelled == true) {
        for (final task in created) {
          await _transferService.pause(task);
        }
      }
    }
  }, cancellation: cancellation);

  void _startReceivedFiles() {
    unawaited(
      runPending().then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {
          AppLogger.w('执行已规划的漫画文件传输失败', error, stack);
        },
      ),
    );
  }

  Future<void> _requireAllowedNetwork() async {
    _checkPlanningCancelled();
    final gate = _networkAllowed;
    if (gate != null && !await gate()) {
      throw StateError('当前条件不允许传输漫画文件');
    }
    _checkPlanningCancelled();
  }

  @override
  Future<int> planSync({
    required Device peer,
    required FileSyncStrategy strategy,
    String? comicSyncKey,
    String? chapterSortKey,
    int recentLimit = 20,
    String? privacyPassword,
  }) => _withPlanningScope(
    peer.deviceId,
    () => _planSync(
      peer: peer,
      strategy: strategy,
      comicSyncKey: comicSyncKey,
      chapterSortKey: chapterSortKey,
      recentLimit: recentLimit,
      privacyPassword: privacyPassword,
    ),
  );

  Future<int> _withPlanningScope(
    String deviceId,
    Future<int> Function() plan, {
    SyncCancellationScope? cancellation,
  }) async {
    if (_closing != null) throw const SyncCancelledException();
    if (_cancelAllInProgress > 0) throw const SyncCancelledException();
    final scope = cancellation ?? SyncCancellationScope();
    scope.throwIfCancelled();
    _planningRevisions.update(
      deviceId,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    _cancelledDevices.remove(deviceId);
    (_planning[deviceId] ??= {}).add(scope);
    try {
      return await scope.wait(
        _trackPlanning(
          _client.withCancellation(
            scope,
            () => runZoned(plan, zoneValues: {_planningScopeKey: scope}),
          ),
        ),
      );
    } finally {
      final active = _planning[deviceId];
      active?.remove(scope);
      if (active?.isEmpty == true) _planning.remove(deviceId);
    }
  }

  Future<T> _trackPlanning<T>(Future<T> work) {
    final finished = work.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _planningWork.add(finished);
    unawaited(finished.whenComplete(() => _planningWork.remove(finished)));
    return work;
  }

  Future<int> _planSync({
    required Device peer,
    required FileSyncStrategy strategy,
    String? comicSyncKey,
    String? chapterSortKey,
    required int recentLimit,
    String? privacyPassword,
  }) async {
    _checkPlanningCancelled();
    switch (strategy) {
      case FileSyncStrategy.wholeComic:
        if (comicSyncKey == null) {
          throw ArgumentError('整本同步需要 comicSyncKey');
        }
        final diff = await diffWithRemote(
          peer,
          comicSyncKey,
          privacyPassword: privacyPassword,
        );
        return _createTasks(peer, diff, onlyChapter: chapterSortKey);
      case FileSyncStrategy.selectedChapter:
        if (comicSyncKey == null || chapterSortKey == null) {
          throw ArgumentError('章节同步需要 comicSyncKey + chapterSortKey');
        }
        final diff = await diffWithRemote(
          peer,
          comicSyncKey,
          privacyPassword: privacyPassword,
        );
        return _createTasks(peer, diff, onlyChapter: chapterSortKey);
      case FileSyncStrategy.favorites:
        var count = 0;
        for (final comic in await _db.comicDao.getFavorites()) {
          count += await _planWholeComicQuietly(
            peer,
            SyncKeys.comicSyncKey(comic.sourcePath),
          );
        }
        return count;
      case FileSyncStrategy.recentReading:
        var count = 0;
        final comics =
            await (_db.select(_db.comics)
                  ..where((t) => t.lastReadAt.isNotNull())
                  ..orderBy([(t) => OrderingTerm.desc(t.lastReadAt)])
                  ..limit(recentLimit))
                .get();
        for (final comic in comics) {
          count += await _planWholeComicQuietly(
            peer,
            SyncKeys.comicSyncKey(comic.sourcePath),
          );
        }
        return count;
      case FileSyncStrategy.allComics:
        return _mergePublicLibraries(peer);
      case FileSyncStrategy.privacyComics:
        // 同步隐私文件夹：需先验证对端隐私密码（fetchRemoteLibrary
        // scope=privacy 校验失败会抛 403），再逐本同步全部隐私漫画。
        if (privacyPassword == null || privacyPassword.isEmpty) {
          throw ArgumentError('同步隐私文件夹需要隐私密码');
        }
        var count = 0;
        final library = await fetchRemoteLibrary(
          peer,
          includePrivate: true,
          privacyPassword: privacyPassword,
        );
        for (final entry in library.where((e) => e.private)) {
          count += await _planWholeComicQuietly(
            peer,
            entry.syncKey,
            privacyPassword: privacyPassword,
          );
        }
        return count;
    }
  }

  /// 对端没有该漫画时静默跳过（收藏 / 最近阅读批量规划）
  Future<int> _planWholeComicQuietly(
    Device peer,
    String syncKey, {
    String? privacyPassword,
  }) async {
    _checkPlanningCancelled();
    try {
      final diff = await diffWithRemote(
        peer,
        syncKey,
        privacyPassword: privacyPassword,
      );
      return _createTasks(peer, diff);
    } on SyncCancelledException {
      rethrow;
    } catch (e) {
      _checkPlanningCancelled();
      AppLogger.d('跳过远端不存在的漫画（$syncKey）：$e');
      return 0;
    }
  }

  /// 按比对结果创建传输任务（同文件活跃任务去重，废弃任务清理）
  Future<int> _createTasks(
    Device peer,
    ManifestDiff diff, {
    String? onlyChapter,
    List<String>? createdIds,
  }) {
    // 两端可同时发起合并。串行登记，避免两次查询同时判定文件尚未排队。
    final result = _taskWrites.then(
      (_) => _writeTasks(
        peer,
        diff,
        onlyChapter: onlyChapter,
        createdIds: createdIds,
      ),
    );
    _taskWrites = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<int> _writeTasks(
    Device peer,
    ManifestDiff diff, {
    String? onlyChapter,
    List<String>? createdIds,
  }) async {
    _checkPlanningCancelled();
    if (_clearingTasks) throw StateError('正在清理同步缓存，请稍后重试');
    var created = 0;
    _validatePathSegment(diff.remoteManifest.syncKey);
    // 先验证整份计划，不能写入一半任务后才发现后续文件越界。
    for (final (chapter, file) in diff.toDownload) {
      _checkPlanningCancelled();
      _validatePathSegment(chapter.sortKey);
      _validatePathSegment(file.name);
      if (ComicFileRules.isComicInfoName(file.name) &&
          (!chapter.isDirectory ||
              file.size > ComicFileRules.maxComicInfoBytes)) {
        throw const FormatException('ComicInfo.xml 传输大小或来源无效');
      }
    }
    final comicDir = '${_incomingBase.path}/${diff.remoteManifest.syncKey}';

    for (final (chapter, file) in diff.toDownload) {
      if (_clearingTasks) throw StateError('正在清理同步缓存，请稍后重试');
      if (onlyChapter != null && chapter.sortKey != onlyChapter) continue;
      final ref = file.ref;
      if (ref == null) continue;

      // 活跃任务（pending/running/verifying/merging/paused）去重
      final sameFile = await _taskStore.byFile(
        deviceId: peer.deviceId,
        comicSyncKey: diff.remoteManifest.syncKey,
        chapterSortKey: chapter.sortKey,
        fileName: file.name,
      );
      _checkPlanningCancelled();
      if (sameFile.any((task) => task.isActive)) continue;
      for (final old in sameFile) {
        _checkPlanningCancelled();
        await _taskStore.remove(old.id);
      }

      // 目标路径：文件夹章节 → 章节子目录；压缩包章节 → 漫画目录直接放文件
      final targetPath = chapter.isDirectory
          ? '$comicDir/${chapter.sortKey}/${file.name}'
          : '$comicDir/${file.name}';

      // 断点续传：已有 .part 则保留进度
      final partFile = File('$targetPath.part');
      final resumed = await partFile.exists() ? await partFile.length() : 0;
      _checkPlanningCancelled();
      final taskId = generateUuidV4();
      await _taskStore.insert(
        SyncTask(
          id: taskId,
          deviceId: peer.deviceId,
          type: SyncTaskType.fileTransfer,
          direction: TransferDirection.download,
          comicSyncKey: diff.remoteManifest.syncKey,
          comicTitle: diff.remoteManifest.title,
          chapterSortKey: chapter.sortKey,
          chapterTitle: chapter.title,
          remoteRef: ref,
          fileName: file.name,
          targetPath: targetPath,
          totalBytes: file.size,
          transferredBytes: resumed,
          fileHash: file.hash,
          remoteMtimeMs: file.modifiedAtMs,
          state: SyncTaskState.pending,
        ),
      );
      createdIds?.add(taskId);
      // Cancellation can arrive while SQLite commits this single task. Keep
      // the resulting task and its breakpoint, but never start it afterwards.
      if (_planningScope?.isCancelled == true) {
        await _transferService.pause(taskId);
        _checkPlanningCancelled();
      }
      created++;
    }
    return created;
  }

  static void _validatePathSegment(String value) {
    if (value.isEmpty ||
        value == '.' ||
        value == '..' ||
        value.contains('/') ||
        value.contains('\\') ||
        value.contains(':') ||
        value.codeUnits.any((unit) => unit < 32)) {
      throw StateError('远端清单包含不安全的文件名或目录名');
    }
  }

  // ---------------- 执行 ----------------

  @override
  Future<(int, int)> runPending() async {
    await _requireAllowedNetwork();
    return _runQueue();
  }

  @override
  Future<(int, int)> resumeAll() async {
    if (_closing != null) return (0, 0);
    _resumeRevision++;
    _cancelledDevices.clear();
    // paused → pending；僵尸 running/verifying（本进程未在跑）→ pending。
    // 真正 in-flight 的任务绝不重置，否则会与当前 worker 双开同一任务。
    // merging 不在此重置：文件已齐，交给 _runQueue 的合并回收。
    final tasks = await _taskStore.getAll();
    for (final task in tasks) {
      if (_closing != null) return (0, 0);
      if (task.state == SyncTaskState.paused ||
          task.state == SyncTaskState.failed) {
        await _transferService.resume(task.id);
      } else if (task.isInFlight && !_transferService.isRunning(task.id)) {
        await _taskStore.update(task.copyWith(state: SyncTaskState.pending));
      }
    }
    return runPending();
  }

  @override
  Future<void> resumeTask(String taskId) async {
    final task = await _taskStore.getById(taskId);
    if (task == null) return;
    await _withPlanningScope(task.deviceId, () async {
      await _requireAllowedNetwork();
      await _transferService.resume(taskId);
      _checkPlanningCancelled();
      _startReceivedFiles();
      return 1;
    });
  }

  @override
  Future<int> resumePeerTransfers(
    String deviceId, {
    bool includePaused = false,
    bool notifyPeer = false,
  }) {
    Future<int> resume() =>
        _resumePeerQueue(deviceId, includePaused, notifyPeer);
    return includePaused
        ? _withPlanningScope(deviceId, resume)
        : _trackPlanning(resume());
  }

  Future<int> _resumePeerQueue(
    String deviceId,
    bool includePaused,
    bool notifyPeer,
  ) async {
    if (_closing != null ||
        _clearingTasks ||
        _cancelAllInProgress > 0 ||
        _cancelledDevices.contains(deviceId)) {
      return 0;
    }
    final tasks = await _taskStore.unfinishedForPeer(
      deviceId,
      includePaused: includePaused,
    );
    if (tasks.isEmpty && !notifyPeer) return 0;
    await _requireAllowedNetwork();
    _checkPlanningCancelled();
    final registry = PrivateTransferRegistry(_db);
    final privateKeys = <String>{};
    for (var i = 0; i < tasks.length; i += 256) {
      privateKeys.addAll(
        await registry.privateAmong(
          tasks.skip(i).take(256).map((t) => t.comicSyncKey),
        ),
      );
    }
    var local = 0;
    var requeued = false;
    for (final task in tasks) {
      if (_closing != null ||
          _cancelledDevices.contains(deviceId) ||
          _clearingTasks) {
        break;
      }
      if (privateKeys.contains(task.comicSyncKey)) continue;
      if (task.state == SyncTaskState.paused) {
        if (!includePaused && task.error != SyncTask.waitingForConnection) {
          continue;
        }
        await _transferService.resume(
          task.id,
          onlyIfNetworkPaused: !includePaused,
        );
        requeued = true;
      }
      local++;
    }
    _checkPlanningCancelled();
    if (local > 0 && (requeued || _inFlightRun == null)) _startReceivedFiles();
    if (!notifyPeer || _cancelledDevices.contains(deviceId)) return local;
    final peer = await _peer(deviceId);
    if (peer == null) throw StateError('对端离线，等待重新连接');
    return local +
        await _client.requestTransferResume(
          address: peer.$1,
          token: peer.$2,
          selfDeviceId: await _selfDeviceId(),
        );
  }

  /// 单飞队列：已有 drain 在跑则等待其结束后再看是否还有 pending
  Future<(int, int)> _runQueue() async {
    while (_closing == null && !_clearingTasks) {
      final inflight = _inFlightRun;
      if (inflight != null) {
        await inflight;
        if (!await _hasPendingTasks()) {
          return (0, 0);
        }
        continue;
      }

      final future = _client.withMetadataSession(
        generateUuidV4(),
        _drainUntilIdle,
      );
      _inFlightRun = future;
      try {
        return await future;
      } finally {
        if (identical(_inFlightRun, future)) {
          _inFlightRun = null;
        }
      }
    }
    return (0, 0);
  }

  Future<bool> _hasPendingTasks() async {
    if (_closing != null) return false;
    final pendingDevices = await _taskStore.getPendingDeviceIds();
    return pendingDevices.any((id) => !_cancelledDevices.contains(id));
  }

  Future<(int, int)> _drainUntilIdle() async {
    // 传输 / 校验 / 合并期间保持亮屏（大文件后处理不能干等息屏）
    await WakelockGuard.acquire();
    try {
      var succeeded = 0;
      var failed = 0;
      // 处理「drain 期间又有人 planSync / resume 进来」的新 pending
      for (var round = 0; round < 64; round++) {
        final (ok, fail) = await _runQueueInner();
        succeeded += ok;
        failed += fail;
        if (!await _hasPendingTasks()) break;
        if (ok == 0 && fail == 0) break; // pending 但 claim 不到，避免死循环
      }
      return (succeeded, failed);
    } finally {
      await WakelockGuard.release();
    }
  }

  Future<(int, int)> _runQueueInner() async {
    // 回收孤立 running/verifying：本进程没有在跑的任务，却在库里是活跃态
    // （异常退出 / 多入口并发）。按 pending 重新入队。
    final inFlight = await _taskStore.getByStates(const {
      SyncTaskState.running,
      SyncTaskState.verifying,
    });
    for (final task in inFlight) {
      if (!_cancelledDevices.contains(task.deviceId) &&
          !_transferService.isRunning(task.id) &&
          !_claimedTaskIds.contains(task.id)) {
        await _taskStore.update(task.copyWith(state: SyncTaskState.pending));
      }
    }

    // 回收孤立 merging：文件已齐但入库中断 → 重新走合并
    final mergingZombies = await _taskStore.getByStates(const {
      SyncTaskState.merging,
    });
    final seenMergeKeys = <(String, String)>{};
    for (final task in mergingZombies) {
      final key = (task.comicSyncKey, task.chapterSortKey);
      if (!seenMergeKeys.add(key)) continue;
      if (_clearingTasks) return (0, 0);
      await _incoming.finalizeIfComplete(
        task.comicSyncKey,
        task.chapterSortKey,
      );
    }

    final tasks = (await _taskStore.getByStates(const {SyncTaskState.pending}))
        .where(
          (t) =>
              !_cancelledDevices.contains(t.deviceId) &&
              !_claimedTaskIds.contains(t.id) &&
              !_transferService.isRunning(t.id),
        )
        .toList();
    if (tasks.isEmpty) return (0, 0);

    var succeeded = 0;
    var failed = 0;
    final queue = Queue.of(tasks);

    // 动态并发 worker 池：按 RTT / 成功率调节 worker 数（P2）
    // 起点 = maxConcurrency；连续失败降并发，连续成功升并发。
    var workerCount = maxConcurrency.clamp(
      SyncConstants.transferMinConcurrency,
      tasks.length,
    );

    /// 原子领取：同一任务全局只允许一个 worker
    SyncTask? claimNext() {
      if (_closing != null || _clearingTasks || _cancelAllInProgress > 0) {
        return null;
      }
      while (queue.isNotEmpty) {
        final candidate = queue.removeFirst();
        if (_cancelledDevices.contains(candidate.deviceId) ||
            _claimedTaskIds.contains(candidate.id) ||
            _transferService.isRunning(candidate.id)) {
          continue;
        }
        _claimedTaskIds.add(candidate.id);
        return candidate;
      }
      return null;
    }

    final workers = List.generate(workerCount, (workerIndex) async {
      while (true) {
        final task = claimNext();
        if (task == null) break;
        try {
          await for (final _ in _transferService.transfer(task)) {}
        } catch (_) {
          // 传输失败：任务已由 TransferService 落库为 failed
        } finally {
          _claimedTaskIds.remove(task.id);
        }
        final stored = await _taskStore.getById(task.id);
        if (stored == null) continue;
        switch (stored.state) {
          case SyncTaskState.completed:
            succeeded++;
            _onTransferSuccess();
            if (_clearingTasks) continue;
            await _incoming.finalizeIfComplete(
              task.comicSyncKey,
              task.chapterSortKey,
            );
          case SyncTaskState.failed:
            failed++;
            _onTransferFailure();
          default:
            break; // paused / canceled 不计
        }
      }
    });
    await Future.wait(workers);
    return (succeeded, failed);
  }

  /// 连续成功 → 逐步提升并发（RTT 友好场景可开更多流）
  void _onTransferSuccess() {
    _successStreak++;
    if (_successStreak >= 3 &&
        maxConcurrency < SyncConstants.transferMaxConcurrency) {
      maxConcurrency++;
      _successStreak = 0;
      AppLogger.d('传输并发提升至 $maxConcurrency');
    }
  }

  /// 失败 → 降低并发，避免压垮对端 / 弱网
  void _onTransferFailure() {
    _successStreak = 0;
    if (maxConcurrency > SyncConstants.transferMinConcurrency) {
      maxConcurrency--;
      AppLogger.d('传输并发降至 $maxConcurrency');
    }
  }

  @override
  Future<void> pauseAll({bool networkInterrupted = false}) async {
    final tasks = await _taskStore.getAll();
    for (final task in tasks) {
      if (task.isInFlight ||
          task.state == SyncTaskState.pending ||
          (!networkInterrupted &&
              task.state == SyncTaskState.paused &&
              task.error == SyncTask.waitingForConnection)) {
        await _transferService.pause(
          task.id,
          networkInterrupted: networkInterrupted,
        );
      }
    }
  }

  @override
  Future<void> cancelSync({String? deviceId, bool interrupted = false}) async {
    final interruptedPeers = <String>{};
    final revisions = Map<String, int>.of(_planningRevisions);
    final resumeRevision = _resumeRevision;
    bool stillCancelled(String peerId) =>
        _resumeRevision == resumeRevision &&
        (_planningRevisions[peerId] ?? 0) == (revisions[peerId] ?? 0);
    if (deviceId == null) {
      _cancelAllInProgress++;
      _cancelledDevices.addAll(_planning.keys);
    } else {
      _cancelledDevices.add(deviceId);
    }
    for (final entry in _planning.entries.toList()) {
      if (deviceId != null && entry.key != deviceId) continue;
      for (final scope in entry.value.toList()) {
        scope.cancel();
      }
    }
    try {
      final tasks = await _taskStore.getAll();
      for (final task in tasks) {
        if (deviceId != null && task.deviceId != deviceId) continue;
        if (!stillCancelled(task.deviceId)) continue;
        _cancelledDevices.add(task.deviceId);
      }
      for (final task in tasks) {
        if (deviceId != null && task.deviceId != deviceId) continue;
        if (!stillCancelled(task.deviceId)) continue;
        if (task.isInFlight ||
            task.state == SyncTaskState.pending ||
            (task.state == SyncTaskState.paused &&
                task.error == SyncTask.waitingForConnection)) {
          if (interrupted) interruptedPeers.add(task.deviceId);
          await _transferService.pause(
            task.id,
            networkInterrupted: interrupted,
          );
          if (!_transferService.isRunning(task.id)) {
            final latest = await _taskStore.getById(task.id);
            if (latest?.isInFlight == true && stillCancelled(task.deviceId)) {
              await _taskStore.update(
                latest!.copyWith(
                  state: SyncTaskState.paused,
                  error: interrupted ? SyncTask.waitingForConnection : null,
                  clearError: !interrupted,
                ),
              );
            }
          }
        }
      }
    } finally {
      if (deviceId == null) _cancelAllInProgress--;
      _cancelledDevices.removeAll(interruptedPeers.where(stillCancelled));
    }
  }

  /// Preserve transfer parts and drain writers before the library DB closes.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    await cancelSync(interrupted: true);
    await Future.wait([
      ..._planningWork,
      _taskWrites,
      ?_inFlightRun,
      ?_inFlightClear,
    ]);
  }

  @override
  Future<void> clearFinishedTasks() async {
    final tasks = await _taskStore.getAll();
    for (final task in tasks) {
      if (task.state == SyncTaskState.completed ||
          task.state == SyncTaskState.canceled) {
        await _taskStore.remove(task.id);
      }
    }
  }

  @override
  Future<void> clearAllTasks() async {
    final inFlight = _inFlightClear;
    if (inFlight != null) return inFlight;
    _clearingTasks = true;
    final future = _clearAllTasks();
    _inFlightClear = future;
    try {
      await future;
    } finally {
      _clearingTasks = false;
      _inFlightClear = null;
    }
  }

  Future<void> _clearAllTasks() async {
    for (final scopes in _planning.values) {
      for (final scope in scopes) {
        scope.cancel();
      }
    }
    await _taskWrites;
    for (final task in await _taskStore.getAll()) {
      if (task.isInFlight) await _transferService.cancel(task.id);
    }
    await _inFlightRun;

    await _incoming.clearDownloads();
    await _taskStore.removeAll();
  }

  static String stripArchiveExtension(String name) =>
      IncomingChapterStore.stripArchiveExtension(name);
}
