import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/logger.dart';
import '../../../../core/utils/uuid.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../library/domain/contracts/page_color_exchange.dart';
import '../../../library/domain/contracts/page_ocr_exchange.dart';
import '../../../library/domain/repositories/bookmark_repository.dart';
import '../../connectivity/domain/device_connectivity.dart';
import '../../data/local/sync_comic_index.dart';
import '../../data/sync_activity_store.dart';
import '../../domain/entities/device.dart';
import '../../domain/entities/sync_activity.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/entities/sync_round.dart';
import '../../domain/entities/sync_selection.dart';
import '../../domain/repositories/device_repository.dart';
import '../../domain/sync_cancellation.dart';
import '../../domain/sync_exception.dart';
import '../../domain/sync_failure.dart';
import '../../domain/sync_keys.dart';
import '../../identity/data/device_identity_store.dart';
import '../../identity/domain/token_store.dart';
import '../domain/sync_service.dart';
import 'archive_event_address.dart';
import 'collection_sync.dart';
import 'favorite_tag_sync.dart';
import 'manifest_builder.dart';
import 'page_annotation_sync.dart';
import 'page_color_sync.dart';
import 'page_ocr_sync.dart';
import 'privacy_placement_store.dart';
import 'reader_settings_sync.dart';
import 'reading_progress_sync.dart';
import 'sync_client.dart';
import 'sync_event_local_data_source.dart';

/// [SyncService] 实现（Phase 9）
///
/// 同步编排（对每台已配对设备）：
/// 1. Resolve：经 Connectivity 确认地址（mDNS 只是 candidate）
/// 2. Pull：按游标拉取对端事件 → 逐个应用（去重 + 冲突解决）
/// 3. Push：把本地事件日志中游标之后的事件推给对端（离线队列排空）
/// 4. 更新游标 / 状态（synced / error / offline）
///
/// 多设备：[syncNow] 并行执行，单设备失败不阻塞其他设备，
/// 全局状态按「是否有任一成功」聚合，避免一台离线拖成全局 offline。
///
/// 每个实体按变更时间、设备、版本和事件 ID 选择最新状态。删除墓碑
/// 参与同一顺序，不同条目各自保留，缺少本地来源的变更可在补齐后重放。
class MetadataSyncServiceImpl implements SyncService {
  MetadataSyncServiceImpl(
    this._db,
    this._eventStore,
    this._tokenStore,
    this._deviceRepository,
    this._identityStore,
    this._client, [
    this._pullLimit = 200,
    this._connectivity,
    this._bookmarks,
    this._activityStore,
    this._selection,
    this._pageColors,
    FileSystemService? fileSystem,
    this._rounds,
    this._pageOcr,
  ]) : _placements = PrivacyPlacementStore(
         _db,
         _eventStore,
         fileSystem: fileSystem,
       );
  final PrivacyPlacementStore _placements;
  late final _collections = CollectionSync(_db, _eventStore, _selfDeviceId);
  late final _favoriteTags = FavoriteTagSync(_db, _eventStore);
  late final _progress = ReadingProgressSync(_db, _eventStore);
  late final _annotations = PageAnnotationSync(
    _db,
    _eventStore,
    _bookmarks,
    _selfDeviceId,
  );
  late final _readerSettings = ReaderSettingsSync(_db, _eventStore);
  final SyncRounds? _rounds;

  final AppDatabase _db;
  final SyncEventLocalDataSource _eventStore;
  final SyncTokenStore _tokenStore;
  final DeviceRepository _deviceRepository;
  final DeviceIdentityStore _identityStore;
  final SyncClient _client;
  final int _pullLimit;

  /// 连通性服务（可选；缺失时回退设备仓库地址）
  final DeviceConnectivity? _connectivity;
  final BookmarkRepository? _bookmarks;
  final SyncActivityStore? _activityStore;
  final SyncSelection Function()? _selection;
  final PageColorExchange? _pageColors;
  final PageOcrExchange? _pageOcr;

  SyncSelection get _selected => _selection?.call() ?? SyncSelection.all;

  bool _hasSyncContent(SyncSelection selection) =>
      selection.entityTypes.isNotEmpty ||
      (_pageColors != null && selection.pageColorIndex) ||
      (_pageOcr != null && selection.pageOcrIndex);

  static final _cancellationKey = Object();
  final _operations = <SyncCancellationScope, String?>{};
  final _merges = <SyncCancellationScope, Set<String>>{};
  final _outboundWork = <Future<void>>{};
  Future<void>? _closing;

  void _checkCancellation() =>
      (Zone.current[_cancellationKey] as SyncCancellationScope?)
          ?.throwIfCancelled();

  Future<T> _runOperation<T>(
    String? deviceId,
    Future<T> Function() operation,
  ) async {
    if (_closing != null) throw const SyncCancelledException();
    final cancellation = SyncCancellationScope();
    _operations[cancellation] = deviceId;
    try {
      return await _client.withCancellation(
        cancellation,
        () => runZoned(
          () => cancellation.wait(_trackWork(Future.sync(operation))),
          zoneValues: {_cancellationKey: cancellation},
        ),
      );
    } finally {
      _operations.remove(cancellation);
    }
  }

  Future<T> _trackWork<T>(Future<T> work) {
    final finished = work.then<void>((_) {}, onError: (Object _) {});
    _outboundWork.add(finished);
    unawaited(finished.whenComplete(() => _outboundWork.remove(finished)));
    return work;
  }

  @override
  Future<void> cancelSync({String? deviceId}) async {
    for (final entry in _operations.entries.toList()) {
      if (deviceId == null || entry.value == deviceId) entry.key.cancel();
    }
    for (final entry in _merges.entries.toList()) {
      if (deviceId == null) {
        entry.key.cancel();
      } else {
        entry.value.add(deviceId);
      }
    }
    if (_operations.keys.every((scope) => scope.isCancelled)) {
      _setStatus(SyncStatus.idle);
    }
  }

  void _checkSelection(SyncSelection selection) {
    _checkCancellation();
    if (_selected.metadataScope != selection.metadataScope ||
        _selected.pageColorIndex != selection.pageColorIndex ||
        _selected.pageOcrIndex != selection.pageOcrIndex) {
      throw const SyncFailure(SyncFailureKind.sync, '同步内容已更改，请重新同步');
    }
  }

  final _statusController = StreamController<SyncStatus>.broadcast();
  SyncStatus _status = SyncStatus.idle;

  /// 防止并发 syncNow 重叠
  bool _syncAllInFlight = false;
  final Map<String, Future<void>> _deviceSyncs = {};

  @override
  Stream<SyncStatus> get status => _statusController.stream;

  void _setStatus(SyncStatus status) {
    if (_status == status) return;
    _status = status;
    if (!_statusController.isClosed) _statusController.add(status);
  }

  Future<String> _selfDeviceId() async =>
      (await _identityStore.load()).deviceId;

  /// 对端连接失败原因（UI 展示，避免笼统的「离线或未配对」）
  static const _errNoDevice = '设备记录不存在，请重新配对';
  static const _errBlocked = '设备已拉黑';
  static const _errNoAddress = '设备地址未知（历史配对未交换地址），请到设备页测试连接或重新配对';
  static const _errNoToken = '缺少配对令牌，请重新配对';

  /// 解析对端：成功返回 (设备, 地址, 令牌)；失败返回 (null, '', '', 原因)。
  ///
  /// 地址优先走 Connectivity 确认（mDNS 可能过期）；
  /// unpaired 但地址 + 令牌仍在时仍允许同步（历史 403 误降级的恢复路径）。
  Future<(Device?, String, String, String?)> _resolvePeer(
    String deviceId,
  ) async {
    final device = await _deviceRepository.getDevice(deviceId);
    if (device == null) return (null, '', '', _errNoDevice);
    if (device.pairStatus == PairStatus.blocked) {
      return (null, '', '', _errBlocked);
    }
    final token = await _tokenStore.read(deviceId);
    if (token == null) return (null, '', '', _errNoToken);

    // 存量地址也必须先验证，不能绕过身份/鉴权探测直接请求旧地址。
    String? address;
    final connectivity = _connectivity;
    if (connectivity != null) {
      try {
        if (connectivity.of(deviceId) == null && device.address != null) {
          address = await connectivity.probe(
            deviceId,
            candidateAddress: device.address,
          );
        } else {
          address = await connectivity.resolveAddress(deviceId);
        }
      } catch (e) {
        AppLogger.d('Connectivity 地址解析失败（$deviceId）：$e');
      }
      if (address == null || address.isEmpty) {
        final failure = connectivity.of(deviceId)?.failure;
        return (null, '', '', failure ?? '无法连接对端：请检查设备是否在线及局域网连接');
      }
    } else {
      address = device.address;
    }
    if (address == null || address.isEmpty) {
      return (null, '', '', _errNoAddress);
    }
    return (device, address, token, null);
  }

  // ---------------- 契约：Push / Pull ----------------

  @override
  Future<List<SyncEvent>> pullEvents(String deviceId, {DateTime? since}) =>
      _runOperation(deviceId, () => _pullEvents(deviceId, since: since));

  Future<List<SyncEvent>> _pullEvents(
    String deviceId, {
    DateTime? since,
  }) async {
    final selection = _selected;
    if (selection.entityTypes.isEmpty) return [];
    final (device, address, token, reason) = await _resolvePeer(deviceId);
    _checkCancellation();
    if (device == null) {
      throw SyncFailure(
        SyncFailureKind.connection,
        reason ?? '设备不可用',
        deviceId: deviceId,
      );
    }
    final self = await _selfDeviceId();
    _checkSelection(selection);
    final events = await _client.withMetadataSelection(
      selection,
      () => _client.pullEvents(
        address: address,
        token: token,
        selfDeviceId: self,
        since: since,
        limit: _pullLimit,
      ),
    );
    _checkSelection(selection);
    return events.where((event) => selection.allows(event.entityType)).toList();
  }

  @override
  Future<void> pushEvents(String deviceId, List<SyncEvent> events) =>
      _runOperation(deviceId, () => _pushEvents(deviceId, events));

  Future<void> _pushEvents(String deviceId, List<SyncEvent> events) async {
    final selection = _selected;
    if (selection.entityTypes.isEmpty) return;
    final shareable = await _eventStore.filterShareable(
      events,
      entityTypes: selection.negotiatedEntityTypes,
    );
    if (shareable.isEmpty) return;
    final (device, address, token, reason) = await _resolvePeer(deviceId);
    _checkCancellation();
    if (device == null) {
      throw SyncFailure(
        SyncFailureKind.connection,
        reason ?? '设备不可用',
        deviceId: deviceId,
      );
    }
    final self = await _selfDeviceId();
    _checkSelection(selection);
    await _client.withMetadataSelection(selection, () async {
      var batch = shareable;
      if (batch.any(
        (e) =>
            e.hasRangeCover ||
            SyncSelection.readerSettingTypes.contains(e.entityType),
      )) {
        final peer = await _client.pullEventPage(
          address: address,
          token: token,
          selfDeviceId: self,
          limit: 1,
        );
        _checkSelection(selection);
        final accepted =
            peer.allowedEntityTypes ??
            selection.entityTypes.difference(SyncSelection.readerSettingTypes);
        batch = await _eventStore.filterShareable(batch, entityTypes: accepted);
        _checkSelection(selection);
      }
      if (batch.isNotEmpty) {
        await _client.pushEvents(
          address: address,
          token: token,
          selfDeviceId: self,
          events: batch,
        );
      }
    });
  }

  // ---------------- 契约：同步编排 ----------------

  @override
  Future<void> syncNow({bool fullSync = false}) async {
    if (_closing != null) throw const SyncCancelledException();
    if (!_hasSyncContent(_selected)) {
      _setStatus(SyncStatus.idle);
      return;
    }
    if (_syncAllInFlight) return;
    _syncAllInFlight = true;
    final cancellation = SyncCancellationScope();
    final cancelledDevices = <String>{};
    _merges[cancellation] = cancelledDevices;
    try {
      final devices = await cancellation.wait(_deviceRepository.getDevices());
      final paired = devices
          .where(
            (d) =>
                d.pairStatus == PairStatus.paired &&
                !cancelledDevices.contains(d.deviceId),
          )
          .toList(growable: false);
      if (paired.isEmpty) {
        _setStatus(SyncStatus.idle);
        return;
      }
      _setStatus(SyncStatus.syncing);

      // 每设备独立 future：单设备失败不阻塞其他设备（P1）
      final results = await cancellation.wait(
        Future.wait([
          for (final device in paired)
            _syncOneQuietly(device.deviceId, fullSync: fullSync),
        ]),
      );

      final anyOk = results.contains(true);
      final allOk = results.every((ok) => ok);
      if (allOk) {
        _setStatus(SyncStatus.synced);
      } else if (anyOk) {
        // 部分成功：保持 synced，失败设备错误已写入各自 cursor
        _setStatus(SyncStatus.synced);
      } else if (results.every((ok) => !ok)) {
        // 全失败：看是否全是离线类
        _setStatus(SyncStatus.error);
      }
    } on SyncCancelledException {
      _setStatus(SyncStatus.idle);
      rethrow;
    } finally {
      _merges.remove(cancellation);
      _syncAllInFlight = false;
    }
  }

  /// 单设备同步（吞掉异常，返回是否成功）
  Future<bool> _syncOneQuietly(String deviceId, {bool fullSync = false}) async {
    try {
      await syncWithDevice(deviceId, fullSync: fullSync);
      return true;
    } on SyncCancelledException {
      rethrow;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> syncWithDevice(
    String deviceId, {
    bool fullSync = false,
    bool userInitiated = false,
  }) {
    Future<void> sync() => _syncWithDevice(
      deviceId,
      fullSync: fullSync,
      userInitiated: userInitiated,
    );
    final rounds = _rounds;
    return !userInitiated || rounds == null
        ? sync()
        : rounds.run([deviceId], SyncRoundPhase.metadata, (_) => sync());
  }

  @override
  Future<List<String>> mergeWithDevices(List<String> deviceIds) async {
    if (_closing != null) throw const SyncCancelledException();
    final selection = _selected;
    final cancellation = SyncCancellationScope();
    final cancelledDevices = <String>{};
    _merges[cancellation] = cancelledDevices;
    try {
      return await cancellation.wait(
        _trackWork(
          _client.withMetadataSession(
            generateUuidV4(),
            () => _client.withMetadataSelection(
              selection,
              () => _mergeWithDevices(
                deviceIds,
                selection: selection,
                cancellation: cancellation,
                cancelledDevices: cancelledDevices,
              ),
            ),
          ),
        ),
      );
    } finally {
      _merges.remove(cancellation);
    }
  }

  Future<List<String>> _mergeWithDevices(
    List<String> deviceIds, {
    required SyncSelection selection,
    required SyncCancellationScope cancellation,
    required Set<String> cancelledDevices,
  }) async {
    cancellation.throwIfCancelled();
    _checkSelection(selection);
    if (!_hasSyncContent(selection)) return [];
    // A prior version could already have registered files after acknowledging
    // their reading data. An explicit retry also repairs those existing books.
    await _db.transaction(() => _restoreSkippedBookLinks(selection: selection));
    cancellation.throwIfCancelled();
    final failed = <String>[];
    var wasCancelled = false;
    for (final id in deviceIds) {
      cancellation.throwIfCancelled();
      if (cancelledDevices.contains(id)) {
        wasCancelled = true;
        continue;
      }
      try {
        _checkSelection(selection);
        await _syncWithDevice(id, expectedSelection: selection);
      } on SyncCancelledException {
        wasCancelled = true;
      } catch (_) {
        failed.add(id);
      }
    }
    cancellation.throwIfCancelled();
    if (wasCancelled) throw const SyncCancelledException();
    return failed;
  }

  Future<void> _syncWithDevice(
    String deviceId, {
    bool fullSync = false,
    bool userInitiated = false,
    SyncSelection? expectedSelection,
  }) => _runOperation(
    deviceId,
    () => _queueSyncWithDevice(
      deviceId,
      fullSync: fullSync,
      userInitiated: userInitiated,
      expectedSelection: expectedSelection,
    ),
  );

  Future<void> _queueSyncWithDevice(
    String deviceId, {
    bool fullSync = false,
    bool userInitiated = false,
    SyncSelection? expectedSelection,
  }) {
    if (expectedSelection != null &&
        (expectedSelection.metadataScope != _selected.metadataScope ||
            expectedSelection.pageColorIndex != _selected.pageColorIndex ||
            expectedSelection.pageOcrIndex != _selected.pageOcrIndex)) {
      return Future<void>.error(
        const SyncFailure(SyncFailureKind.sync, '同步内容已更改，请重新同步'),
      );
    }
    if (!_hasSyncContent(_selected)) return Future<void>.value();
    // 手动、自动、完整合并共用每设备队列，避免旧请求覆盖新分页游标。
    final previous = _deviceSyncs[deviceId] ?? Future<void>.value();
    final activity = _activityStore?.start(
      kind: SyncActivityKind.metadata,
      deviceId: deviceId,
      detail: '等待同步所选阅读数据',
      userInitiated: userInitiated,
    );
    final cancellation =
        Zone.current[_cancellationKey] as SyncCancellationScope;
    final removeCancel = cancellation.onCancel(() {
      if (activity != null) _activityStore!.cancel(activity);
    });
    final result = cancellation
        .wait(previous)
        .then((_) async {
          try {
            final selection = expectedSelection ?? _selected;
            _checkSelection(selection);
            if (!_hasSyncContent(selection)) {
              if (activity != null) {
                _activityStore!.complete(activity, discardIfEmpty: true);
              }
              return;
            }
            if (activity != null) {
              _activityStore!.update(
                activity,
                phase: SyncActivityPhase.connecting,
                detail: '正在连接设备',
              );
            }
            await _client.withMetadataSession(
              activity ?? generateUuidV4(),
              () => _client.withMetadataSelection(
                selection,
                () => _performSyncWithDevice(
                  deviceId,
                  fullSync: fullSync,
                  activity: activity,
                  selection: selection,
                ),
              ),
            );
            if (activity != null) {
              _activityStore!.complete(
                activity,
                detail: '所选阅读数据已同步',
                discardIfEmpty: !fullSync,
              );
            }
          } on SyncCancelledException {
            if (activity != null) _activityStore!.cancel(activity);
            rethrow;
          } catch (error) {
            if (activity != null) _activityStore!.fail(activity, error);
            rethrow;
          }
        })
        .whenComplete(removeCancel);
    // A cancelled queued caller may finish immediately, but it must not remove
    // the serial barrier of an earlier transaction that is still settling.
    final settled = Future.wait<void>([
      previous,
      result.then<void>((_) {}, onError: (Object _) {}),
    ]).then<void>((_) {});
    _deviceSyncs[deviceId] = settled;
    unawaited(
      settled.then((_) {
        if (identical(_deviceSyncs[deviceId], settled)) {
          _deviceSyncs.remove(deviceId);
        }
      }),
    );
    return result;
  }

  Future<void> _performSyncWithDevice(
    String deviceId, {
    bool fullSync = false,
    String? activity,
    required SyncSelection selection,
  }) async {
    void checkSelection() => _checkSelection(selection);

    checkSelection();
    final requestedTypes = selection.negotiatedEntityTypes;
    var sharedTypes = selection.entityTypes.difference(
      SyncSelection.readerSettingTypes,
    );
    final pullScope = selection.metadataScope;
    final (device, address, token, reason) = await _resolvePeer(deviceId);
    _checkCancellation();
    if (device == null) {
      await _eventStore.markError(deviceId, reason ?? '设备不可用');
      // 不改全局状态：单设备问题只落在 cursor 上（P1 不污染 UI）
      throw SyncFailure(
        SyncFailureKind.connection,
        reason ?? '设备不可用',
        deviceId: deviceId,
      );
    }
    if (activity != null) {
      _activityStore!.update(activity, deviceName: device.name);
    }
    // 恢复历史误降级：地址 + 令牌可用则视为已配对
    if (device.pairStatus != PairStatus.paired) {
      await _deviceRepository.upsertDevice(
        device.copyWith(pairStatus: PairStatus.paired),
      );
    }
    final selfDeviceId = await _selfDeviceId();
    _checkCancellation();
    _setStatus(SyncStatus.syncing);

    try {
      checkSelection();
      if (fullSync) {
        if (pullScope == null) {
          await _eventStore.resetCursor(deviceId);
        } else {
          await _eventStore.resetPageCursors(deviceId, scope: pullScope);
        }
      }
      if (selection.collections) {
        await _placements.backfill(selfDeviceId);
        await backfillCollections(check: checkSelection);
      }
      if (selection.bookmarks) {
        await backfillPageAnnotations(check: checkSelection);
      }
      if (selection.readingProgress) {
        await backfillProgress(check: checkSelection);
      }
      if (selection.readerSettings) {
        await backfillReaderSettings(check: checkSelection);
      }
      checkSelection();
      await _eventStore.ensureCursor(deviceId);
      final cursor = await _eventStore.cursorOf(deviceId);

      // Sequence pages are the only network cursor. Timestamp fields below
      // remain status metadata, never a fallback for persisted old cursors.
      var newPullAt = cursor?.lastPullAt;
      var pullCursor = await _eventStore.pageCursor(
        deviceId,
        outgoing: false,
        scope: pullScope,
      );
      var adoptedLegacyCursor = false;
      if (pullCursor == null && selection.readerSettings && !fullSync) {
        pullCursor = await _eventStore.pageCursor(
          deviceId,
          outgoing: false,
          scope: selection.copyWith(readerSettings: false).metadataScope,
        );
        adoptedLegacyCursor = pullCursor != null;
      }
      final seenPullCursors = <String>{?pullCursor};
      var pullBatch = 0;
      while (requestedTypes.isNotEmpty) {
        checkSelection();
        pullBatch++;
        if (activity != null) {
          _activityStore!.update(
            activity,
            phase: SyncActivityPhase.pulling,
            detail: '正在接收第 $pullBatch 批阅读数据',
          );
        }
        final page = await _client.pullEventPage(
          address: address,
          token: token,
          selfDeviceId: selfDeviceId,
          cursor: pullCursor,
          limit: _pullLimit,
        );
        final receivedEvents = page.events;
        checkSelection();
        if (page.allowedEntityTypes case final Set<String> allowed) {
          sharedTypes = requestedTypes.intersection(allowed);
        }
        final events = receivedEvents
            .where((event) => event.acceptedBy(sharedTypes))
            .toList(growable: false);
        if (activity != null) {
          _activityStore!.recordEvents(activity, events, sent: false);
          _activityStore.update(
            activity,
            phase: SyncActivityPhase.applying,
            detail: '正在合并第 $pullBatch 批阅读数据（${events.length} 条）',
          );
        }
        if (page.hasMore) {
          final next = page.nextCursor!;
          if (next == pullCursor) {
            throw SyncHttpException('对端事件分页未前进', 500);
          }
          if (!seenPullCursors.add(next)) {
            throw SyncHttpException('对端事件分页重复，请重试或升级对端', 500);
          }
        }
        var applied = 0;
        for (final event in events) {
          checkSelection();
          await applyRemoteEvent(event);
          checkSelection();
          applied++;
          if (activity != null && applied % 25 == 0) {
            _activityStore!.update(
              activity,
              detail: '正在合并第 $pullBatch 批阅读数据（$applied/${events.length} 条）',
            );
          }
          if (newPullAt == null || event.timestamp.isAfter(newPullAt)) {
            newPullAt = event.timestamp;
          }
        }
        final next = page.nextCursor!;
        // A page is acknowledged only after successful application.
        checkSelection();
        if (next != pullCursor || (pullBatch == 1 && adoptedLegacyCursor)) {
          await _eventStore.savePageCursor(
            deviceId,
            next,
            outgoing: false,
            scope: pullScope,
          );
        }
        pullCursor = next;
        if (!page.hasMore) break;
      }

      // 2. 本机出站同样使用入站序列，包含事件来源时钟倒退与同秒多页。
      final pushScope = SyncSelection.negotiatedScope(sharedTypes);
      if (fullSync && pushScope != pullScope) {
        await _eventStore.resetPageCursors(deviceId, scope: pushScope);
      }
      var pushCursor = await _eventStore.pageCursor(
        deviceId,
        outgoing: true,
        scope: pushScope,
      );
      final seenPushCursors = <String>{?pushCursor};
      var newPushAt = cursor?.lastPushAt;
      var pushBatch = 0;
      while (requestedTypes.isNotEmpty) {
        checkSelection();
        if (activity != null) {
          _activityStore!.update(
            activity,
            phase: SyncActivityPhase.pushing,
            detail: '正在检查待发送的阅读数据',
          );
        }
        final page = await _eventStore.shareableEventPage(
          cursor: pushCursor,
          excludeDeviceId: deviceId,
          limit: _pullLimit,
          entityTypes: sharedTypes,
        );
        final events = await _eventStore.filterShareable(page.events);
        if (events.isNotEmpty) {
          pushBatch++;
          if (activity != null) {
            _activityStore!.update(
              activity,
              detail: '正在发送第 $pushBatch 批阅读数据（${events.length} 条）',
            );
          }
          checkSelection();
          await _client.pushEvents(
            address: address,
            token: token,
            selfDeviceId: selfDeviceId,
            events: events,
          );
          if (activity != null) {
            _activityStore!.recordEvents(activity, events, sent: true);
          }
          for (final event in events) {
            if (newPushAt == null || event.timestamp.isAfter(newPushAt)) {
              newPushAt = event.timestamp;
            }
          }
        }
        final next = page.nextCursor!;
        if (page.hasMore && next == pushCursor) throw StateError('本机事件分页未前进');
        if (page.hasMore && !seenPushCursors.add(next)) {
          throw StateError('本机事件分页重复，请重试');
        }
        checkSelection();
        if (next != pushCursor) {
          await _eventStore.savePageCursor(
            deviceId,
            next,
            outgoing: true,
            scope: pushScope,
          );
        }
        pushCursor = next;
        if (!page.hasMore) break;
      }

      final colors = _pageColors;
      if (colors != null && selection.pageColorIndex) {
        if (activity != null) {
          _activityStore!.update(activity, detail: '正在交换页面颜色索引');
        }
        await syncPageColors(
          colors,
          (message) async {
            checkSelection();
            final reply = await _client.exchangePageColors(
              address: address,
              token: token,
              selfDeviceId: selfDeviceId,
              message: message,
            );
            checkSelection();
            return reply;
          },
          check: checkSelection,
          record: (count, {required sent}) {
            if (activity != null) {
              _activityStore!.recordColorPages(activity, count, sent: sent);
            }
          },
        );
      }

      final ocr = _pageOcr;
      if (ocr != null && selection.pageOcrIndex) {
        if (activity != null) {
          _activityStore!.update(activity, detail: '正在交换页面台词索引');
        }
        await syncPageOcr(
          ocr,
          (message) => _client.exchangePageOcr(
            address: address,
            token: token,
            selfDeviceId: selfDeviceId,
            message: message,
          ),
          check: checkSelection,
          record: (count, {required sent}) {
            if (activity != null) {
              _activityStore!.recordOcrPages(activity, count, sent: sent);
            }
          },
        );
      }

      // 3. 游标与状态
      checkSelection();
      await _eventStore.markSynced(
        deviceId,
        // Status timestamps describe completed scopes; pagination never reads
        // them as a position.
        pullAt: pullScope == null && pushScope == null ? newPullAt : null,
        pushAt: pushScope == null ? newPushAt : null,
      );
      // Cancellation can arrive while the final status write is awaiting IO.
      // Keep the committed page, but do not revive the cancelled operation.
      checkSelection();
      // 同步成功 = 地址可用，写回 Connectivity（传输阶段秒回）
      _connectivity?.confirmReachable(deviceId, address);
      _setStatus(SyncStatus.synced);
    } on SyncCancelledException {
      _setStatus(SyncStatus.idle);
      rethrow;
    } on SyncHttpException catch (e, s) {
      _checkCancellation();
      AppLogger.w('同步失败（$deviceId）', e, s);
      await _eventStore.markError(deviceId, e.message);
      final kind = (e.statusCode == 401 || e.statusCode == 403)
          ? SyncFailureKind.auth
          : (e.isOffline ? SyncFailureKind.connection : SyncFailureKind.sync);
      if (kind == SyncFailureKind.auth) {
        // 对端不认识本机：仅降级状态，保留地址与令牌，
        // 便于测试连接 / whoami 成功后自动恢复
        final device = await _deviceRepository.getDevice(deviceId);
        if (device != null && device.pairStatus == PairStatus.paired) {
          await _deviceRepository.upsertDevice(
            device.copyWith(pairStatus: PairStatus.unpaired),
          );
        }
        AppLogger.w('对端拒绝鉴权，已将 $deviceId 标记为未配对（保留地址与令牌）');
      }
      if (kind == SyncFailureKind.connection) {
        _setStatus(SyncStatus.offline);
      } else if (kind == SyncFailureKind.sync) {
        _setStatus(SyncStatus.error);
      }
      throw SyncFailure(
        kind,
        e.message,
        deviceId: deviceId,
        statusCode: e.statusCode,
      );
    } on SyncFailure {
      rethrow;
    } on DioException catch (e, s) {
      _checkCancellation();
      // 网络层失败：映射成可读文案 + connection 类
      final message = friendlySyncNetworkError(e);
      AppLogger.w('同步失败（$deviceId）', e, s);
      await _eventStore.markError(deviceId, message);
      final offline =
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.connectionError ||
          e.error is SocketException ||
          e.error is HttpException ||
          e.error is TimeoutException;
      final kind = offline
          ? SyncFailureKind.connection
          : (e.error is FormatException
                ? SyncFailureKind.sync
                : SyncFailureKind.network);
      _setStatus(offline ? SyncStatus.offline : SyncStatus.error);
      throw SyncFailure(kind, message, deviceId: deviceId);
    } catch (e, s) {
      _checkCancellation();
      AppLogger.w('同步失败（$deviceId）', e, s);
      await _eventStore.markError(deviceId, '$e');
      _setStatus(SyncStatus.error);
      throw SyncFailure(SyncFailureKind.sync, '$e', deviceId: deviceId);
    }
  }

  // ---------------- 事件应用（冲突解决） ----------------

  @override
  Future<void> preparePrivacyPlacements() async {
    await _placements.backfill(await _selfDeviceId());
  }

  @override
  Future<void> backfillProgress({void Function()? check}) async =>
      _progress.backfill(await _selfDeviceId(), check: check);

  @override
  Future<List<SyncEvent>> progressSnapshot() async =>
      _progress.snapshot(await _selfDeviceId(), _checkCancellation);

  @override
  Future<void> backfillPageAnnotations({
    Set<String>? comicKeys,
    void Function()? check,
  }) => _annotations.backfill(comicKeys: comicKeys, check: check);

  @override
  Future<void> backfillReaderSettings({void Function()? check}) async {
    await _readerSettings.backfill(await _selfDeviceId(), check: check);
  }

  @override
  Future<void> restoreProgress(String comicSyncKey, {String? chapterSortKey}) =>
      _db.transaction(() async {
        await _readerSettings.restore(comicSyncKey, chapterKey: chapterSortKey);
        if (_selected.collections) {
          await _placements.restore(comicSyncKey);
        }
        final memberships = await _eventStore.bindPendingArchiveEvents(
          comicSyncKey,
          chapterKey: chapterSortKey,
        );
        for (final event in memberships) {
          await _collections.applyMembership(event);
        }
        // These changes were accepted earlier while their category was enabled.
        await _restoreSkippedBookLinks(comicKey: comicSyncKey);
        await _progress.restore(comicSyncKey, chapterSortKey: chapterSortKey);
        await _annotations.restore(
          comicSyncKey,
          chapterSortKey: chapterSortKey,
        );
      });

  Future<void> _restoreSkippedBookLinks({
    String? comicKey,
    Set<String>? collectionNames,
    SyncSelection selection = const SyncSelection(),
  }) async {
    final types = {
      if (collectionNames == null) 'favorite',
      if (collectionNames == null) 'comic_tag',
      'collection_comic',
    }.where(selection.allows);
    final prefixes = collectionNames
        ?.map((name) => SyncKeys.collectionComicId(name, ''))
        .toSet();
    final pending =
        await (_db.select(_db.syncConflicts)..where((row) {
              final skipped =
                  row.resolution.equals('skipped') & row.entityType.isIn(types);
              return prefixes == null
                  ? skipped
                  : skipped &
                        Expression.or(
                          prefixes.map(
                            (prefix) => row.entityId.isBetweenValues(
                              prefix,
                              '$prefix\u{10ffff}',
                            ),
                          ),
                        );
            }))
            .get();
    if (pending.isEmpty) return;
    // 登记单本来源只查这个键。整轮重放才需要完整的公开书目。
    final target = comicKey == null
        ? null
        : await SyncComicIndex.find(_db, comicKey, unique: true);
    if (comicKey != null && target == null) return;
    final books = comicKey == null
        ? ManifestLibraryIndex(await _db.comicDao.getAll())
        : null;
    for (final link in pending) {
      final parts = link.entityId.split('\x1f');
      final key = switch (link.entityType) {
        'favorite' => link.entityId,
        'comic_tag' when parts.length == 2 => parts.first,
        'collection_comic' when parts.length == 2 => parts.last,
        _ => null,
      };
      if (key == null || (comicKey != null && comicKey != key)) continue;
      if (books != null && !books.visible.contains(key)) continue;
      final latest = await _eventStore.latestFor(
        link.entityType,
        link.entityId,
      );
      if (latest == null || (latest.payload['comicSyncKey'] ?? key) != key) {
        continue;
      }
      await _eventStore.resolveConflict(link.entityType, link.entityId);
      switch (link.entityType) {
        case 'favorite':
          await _favoriteTags.applyFavorite(latest);
        case 'comic_tag':
          await _favoriteTags.applyComicTag(latest);
        case 'collection_comic':
          await _collections.applyMembership(
            latest,
            matchedBook: target ?? books?.entries[key],
          );
      }
    }
  }

  @override
  Future<bool> applyRemoteEvent(SyncEvent event) async {
    if (SyncSelection.readerSettingTypes.contains(event.entityType)) {
      if (!_selected.readerSettings) return false;
      final self = await _selfDeviceId();
      try {
        return await _db.transaction(() async {
          if (!_selected.readerSettings) return false;
          return _readerSettings.apply(event, self);
        });
      } on SyncHttpException {
        rethrow;
      } catch (error, stack) {
        AppLogger.w('阅读设置应用失败，保留重试', error, stack);
        throw SyncHttpException('阅读设置写入失败，请稍后重试', 503);
      }
    }
    if (event.entityType == PrivacyPlacementStore.type &&
        !PrivacyPlacementStore.valid(event)) {
      return false;
    }
    event = _annotations.metadataOnly(event);
    if (SyncEvent.pageAnnotationTypes.contains(event.entityType)) {
      try {
        _annotations.validate(event);
      } on FormatException {
        return false;
      }
      try {
        return await _db.transaction(() async {
          if (await _eventStore.targetsPrivateComic(event)) return false;
          final local = await _eventStore.recordArchiveEvent(event);
          if (local == null) return false;
          final applied = await _annotations.apply(local);
          if (applied) {
            await _eventStore.resolveConflict(local.entityType, local.entityId);
          }
          return applied;
        });
      } on SyncHttpException {
        rethrow;
      } catch (error, stack) {
        AppLogger.w('书签持久化失败，保留重试', error, stack);
        throw SyncHttpException('书签写入失败，请稍后重试', 503);
      }
    }
    try {
      return await _db.transaction(() async {
        if (await _eventStore.targetsPrivateComic(event)) return false;
        // 日志和业务写入一起提交。缺少来源或 LWW 落败仍保留日志。
        if (event.entityType == 'reading_progress' &&
            event.payload.containsKey(archiveDigestField)) {
          final bound = await _eventStore.recordArchiveEvent(event);
          if (bound == null) return false;
          event = bound;
        } else if (event.entityType == 'collection_comic' &&
            event.payload.containsKey(archiveDigestField)) {
          final name = event.payload['collectionName'];
          final key = event.payload['comicSyncKey'];
          if (name is! String ||
              key is! String ||
              SyncKeys.collectionComicId(name, key) != event.entityId) {
            return false;
          }
          final bound = await _eventStore.recordArchiveEvent(event);
          if (bound == null) return false;
          event = bound;
        } else if (!await _eventStore.insertEvent(event)) {
          if (event.entityType != 'collection' &&
              event.entityType != 'collection_comic') {
            return false;
          }
          final replay = await _eventStore.collectionEventForReplay(event);
          if (replay == null) return false;
          event = replay;
        }
        final applied = switch (event.entityType) {
          'reading_progress' => await _progress.apply(event),
          PrivacyPlacementStore.type => await _placements.apply(event),
          'favorite' => await _favoriteTags.applyFavorite(event),
          'tag' => await _favoriteTags.applyTag(event),
          'comic_tag' => await _favoriteTags.applyComicTag(event),
          'collection' => await _collections.applyCollection(event),
          'collection_comic' => await _collections.applyMembership(event),
          _ => false,
        };
        if (applied) {
          await _eventStore.resolveConflict(event.entityType, event.entityId);
          if (event.entityType == 'collection' &&
              event.operation != SyncOperation.delete) {
            // A peer may send legacy memberships on an earlier page than the folder.
            final name = event.payload['name'] as String? ?? event.entityId;
            await _restoreSkippedBookLinks(
              collectionNames: await _collections.aliasesFor(name),
            );
          }
        }
        return applied;
      });
    } on SyncHttpException {
      rethrow;
    } catch (e, s) {
      AppLogger.w('事件应用失败，保留重试（${event.entityType}）', e, s);
      throw SyncHttpException('阅读数据写入失败，请稍后重试', 503);
    }
  }

  @override
  Future<void> backfillCollections({void Function()? check}) =>
      _collections.backfill(check: check);

  /// 释放资源
  Future<void> dispose() async {
    await cancelSync();
    await _statusController.close();
  }

  /// Let an in-progress transaction settle before the library is released.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    await cancelSync();
    await Future.wait(_outboundWork.toList());
  }
}

/// 元数据同步的网络层错误文案（DioException → 用户可读）
String friendlySyncNetworkError(DioException e) {
  if (e.error is SocketException) return '无法连接对端：请检查设备是否在线及局域网连接';
  if (e.error is HttpException) return '连接中断：对端关闭了连接，请稍后重试';
  if (e.error is TimeoutException) return '连接超时：请检查对端状态或稍后重试';
  if (e.error is FormatException) return '对端响应格式无效，请确认两端应用版本兼容';
  return switch (e.type) {
    DioExceptionType.connectionTimeout => '连接超时：对端忙碌、网络拥塞或暂时不可达（大文件传输时更常见）',
    DioExceptionType.sendTimeout => '发送超时：网络不稳定',
    DioExceptionType.receiveTimeout => '响应超时：对端忙碌或网络不稳定',
    DioExceptionType.transformTimeout => '响应处理超时，请稍后重试',
    DioExceptionType.connectionError => '无法连接对端：设备离线或不在同一网络',
    DioExceptionType.cancel => '同步已取消，请重试',
    DioExceptionType.badCertificate => '连接验证失败，请检查设备网络',
    DioExceptionType.badResponse =>
      '对端响应异常（HTTP ${e.response?.statusCode ?? 0}），请稍后重试',
    DioExceptionType.unknown => '连接异常：请检查设备网络或稍后重试',
  };
}
