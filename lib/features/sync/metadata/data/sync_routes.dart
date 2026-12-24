import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/storage/local_storage.dart';
import '../../../../core/utils/logger.dart';
import '../../../../core/utils/wakelock_guard.dart';
import '../../../files/data/services/file_system_service_impl.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../domain/sync_service.dart';
import '../../data/sync_round_coordinator.dart';
import '../../protocol/sync_round_protocol.dart';
import '../../identity/domain/token_store.dart';
import '../../data/sync_activity_store.dart';
import '../../data/sync_file_progress_store.dart';
import '../../domain/entities/sync_task.dart';
import '../../domain/entities/manifest.dart';
import '../../domain/entities/sync_activity.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/entities/sync_event_page.dart';
import '../../domain/entities/sync_selection.dart';
import 'manifest_builder.dart';
import 'archive_event_address.dart';
import '../../protocol/transfer_status_protocol.dart';
import '../../transfer/data/transfer_task_local_data_source.dart';
import '../../data/local/sync_archive_identities.dart';
import 'sync_event_local_data_source.dart';
import '../../protocol/sync_protocol.dart';
import '../../protocol/page_color_protocol.dart';
import '../../protocol/page_ocr_protocol.dart';
import '../../../library/domain/contracts/page_ocr_exchange.dart';
import '../../../library/domain/contracts/page_color_exchange.dart';
import '../../domain/sync_exception.dart';
import '../../data/local/sync_comic_index.dart';
import '../../domain/sync_keys.dart';
import '../../domain/sync_cancellation.dart';
import '../../domain/sync_constants.dart';
import '../../transfer/data/network_guarded_stream.dart';
import 'package:flutter_starter/features/files/data/local/keys/privacy_storage_keys.dart';

part 'page_color_routes.dart';
part 'page_ocr_routes.dart';
part 'reverse_receive_routes.dart';
part 'archive_proof_routes.dart';

/// 同步 HTTP 路由（Phase 9 / 10）
///
/// 挂载到与配对服务同一个 shelf 服务（mDNS 广播该端口）：
/// - GET  /sync/events?paged=1&cursor= ：序列分页拉取事件
/// - POST /sync/events         ：推送事件（对端应用 + 冲突解决）
/// - GET  /sync/library        ：漫画库列表
/// - POST /sync/library/receive?comic= ：从已鉴权设备接收该书缺少的文件
/// - GET  /sync/manifest?comic=：漫画文件清单
/// - GET  /file/hash?ref=           ：文件 sha256（传输后完整性校验）
/// - GET  /file/hash?ref=&mode=sampled：压缩包抽样摘要（快速比对）
/// - GET  /file/download?ref=       ：流式下载（Range / 206 断点续传）
/// - GET  /file/upload/offset?...   ：查询上传 .part 进度
/// - POST /file/upload              ：流式上传（接收方流式追加 .part）
///
/// 全部路由经 Bearer Token + X-Device-Id 鉴权（仅已配对设备可访问）；
/// 文件访问基于 opaque ref（chapterId + 文件名），拒绝任意路径。
///
/// 文件读取经 [fileSystem]：Android 端源文件是 SAF 文档 Uri，
/// dart:io 的 File 无法直接访问，需 stat / cacheFile 中转。
class SyncRoutes {
  SyncRoutes({
    required this.db,
    required this.eventStore,
    required this.tokenStore,
    required this.syncService,
    required this.manifestBuilder,
    required this.incomingDir,
    required this.localStorage,
    FileSystemService? fileSystem,
    this.onTransferActivity,
    this.networkGate,
    this.networkPolicyChanges,
    this.activityStore,
    this.fileProgress,
    this.selection,
    this.pageColors,
    this.pageOcr,
    this.receiveMissingComic,
    this.resumeTransfers,
    this.rounds,
    this.metadataTimeout = const Duration(seconds: 30),
  }) : fileSystem = fileSystem ?? const FileSystemServiceImpl();

  final SyncRoundCoordinator? rounds;
  final AppDatabase db;
  final SyncEventLocalDataSource eventStore;
  final SyncTokenStore tokenStore;
  final SyncService syncService;
  final ManifestBuilder manifestBuilder;
  final Directory incomingDir;
  final LocalStorage localStorage;
  final FileSystemService fileSystem;
  final Future<bool> Function()? networkGate;
  final Stream<bool>? networkPolicyChanges;
  final SyncActivityStore? activityStore;
  final SyncFileProgressStore? fileProgress;
  final SyncSelection Function()? selection;
  final PageColorExchange? pageColors;
  final PageOcrExchange? pageOcr;
  final Future<int> Function(
    String deviceId,
    String comicSyncKey,
    SyncCancellationScope cancellation,
  )?
  receiveMissingComic;
  final Future<int> Function(String deviceId)? resumeTransfers;
  final _receivePlans = <(String, String), _ReverseReceivePlan>{};
  final _proofReads = <(String, String), _FileReadProof>{};

  /// One bounded server request, including upload, apply and response drain.
  final Duration metadataTimeout;
  static const _metadataDeadlineKey = 'sync.metadataDeadline';
  final _metadataRequests = <_MetadataDeadline, (String, String?)>{};
  final _cancelledSessions = <(String, String)>{};
  // One entry per paired device. Older clients without a session ID still
  // distinguish a continuation page from the first pull of a new round.
  final _collectionPasses = <String, ({String? session, String? nextCursor})>{};
  final _annotationPasses = <String, ({String? session, String? nextCursor})>{};
  final _progressPasses = <String, ({String? session, String? nextCursor})>{};
  final _readerSettingPasses =
      <String, ({String? session, String? nextCursor})>{};

  static const _fileScopeKey = 'sync.fileScope';
  final _fileScopes = <String, SyncCancellationScope>{};
  final _recentFileSessions = <(String, String)>{};

  final _uploadWrites = <Completer<void>, String>{};
  final _runningRequests = <Future<void>>{};
  bool _closing = false;

  /// Stop accepting requests and let the active database work finish before
  /// the library that owns these routes is closed.
  Future<void> close() async {
    _closing = true;
    cancelMetadata();
    await Future.wait([cancelFileStreams(), ..._runningRequests]);
  }

  Future<T> _trackRequest<T>(Future<T> work) {
    final finished = work.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _runningRequests.add(finished);
    unawaited(finished.whenComplete(() => _runningRequests.remove(finished)));
    return work;
  }

  /// Release planning leases independently of the network policy that closes
  /// already-open download and upload streams when the server is disposed.
  void cancelFilePlanning({String? deviceId}) {
    for (final entry in _proofReads.entries.toList()) {
      if (deviceId == null || deviceId == entry.key.$1) {
        entry.value.dispose();
        _proofReads.remove(entry.key);
      }
    }
    for (final entry in _receivePlans.entries) {
      if (deviceId == null || deviceId == entry.key.$1) entry.value.cancel();
    }
  }

  Future<void> cancelFileStreams({String? deviceId}) async {
    cancelFilePlanning(deviceId: deviceId);
    final closing = [
      for (final entry in _uploadWrites.entries)
        if (deviceId == null || entry.value == deviceId) entry.key.future,
    ];
    for (final peer in _fileScopes.keys.toList()) {
      if (deviceId == null || peer == deviceId) {
        _fileScopes.remove(peer)?.cancel();
      }
    }
    for (final session in _recentFileSessions.toList()) {
      if (deviceId != null && deviceId != session.$1) continue;
      _recentFileSessions.remove(session);
      _rememberCancelled(session);
    }
    await Future.wait(closing);
  }

  void _rememberCancelled((String, String) session) {
    _cancelledSessions.add(session);
    while (_cancelledSessions.length > 128) {
      _cancelledSessions.remove(_cancelledSessions.first);
    }
  }

  /// Cancel receiving operations without affecting pairing or file streams.
  /// Retain a bounded set of operation IDs so a peer cannot resume cancelled
  /// pagination by issuing the next request with the same correlation ID.
  void cancelMetadata({String? deviceId}) {
    for (final entry in _metadataRequests.entries.toList()) {
      if (deviceId != null && entry.value.$1 != deviceId) continue;
      final session = entry.value.$2;
      if (session != null) {
        _rememberCancelled((entry.value.$1, session));
      }
      entry.key.cancel();
    }
  }

  shelf.Response _cancelledResponse() => _json(409, {
    'error': '同步已取消',
    'code': 'sync_cancelled',
  }).change(headers: {SyncProtocol.versionHeader: SyncProtocol.version});

  /// 本机作为服务端的传输活跃度回调：+1 开始，-1 结束（UI 显示「传输中」）
  final void Function(int delta)? onTransferActivity;

  /// 校验隐私密码（`x-privacy-password` 头 vs 本机存储的 sha256）
  ///
  /// 隐私漫画的清单、文件、Hash 和已有私有目标的上传需正确密码；
  /// 本机未设置隐私密码时一律拒绝（隐私内容不应外泄）。
  bool _validPrivacyPassword(shelf.Request request) {
    final password = request.headers['x-privacy-password'] ?? '';
    if (password.isEmpty) return false;
    final stored = localStorage.getString(
      PrivacyStorageKeys.privacyPasswordHash,
    );
    if (stored == null) return false;
    return sha256.convert(utf8.encode(password)).toString() == stored;
  }

  /// ref → 可读文件缓存（续传重连 / Hash 查询热路径）
  ///
  /// 流式下载是单次请求，但断点续传重连、Hash 查询仍会重复走
  /// ref 解析（DB 查询 + SAF 列目录）+ stat + cacheFile。同 ref
  /// 短时间内结果稳定，缓存 60s / 256 条足够覆盖一次任务生命周期。
  final _resolvedCache = <String, (File, int, DateTime)>{};
  static const _resolvedCacheTtl = Duration(seconds: 60);
  static const _resolvedCacheMax = 256;

  (File, int)? _cachedResolved(String ref) {
    final entry = _resolvedCache[ref];
    if (entry == null) return null;
    if (DateTime.now().isAfter(entry.$3.add(_resolvedCacheTtl))) {
      _resolvedCache.remove(ref);
      return null;
    }
    return (entry.$1, entry.$2);
  }

  void _cacheResolved(String ref, (File, int) resolved) {
    if (_resolvedCache.length >= _resolvedCacheMax) {
      _resolvedCache.remove(_resolvedCache.keys.first);
    }
    _resolvedCache[ref] = (resolved.$1, resolved.$2, DateTime.now());
  }

  /// 挂载到配对服务的 Router
  void mount(Router router) {
    router
      ..get('/sync/whoami', _auth(_handleWhoami))
      ..post('/sync/round', _auth(_handleRound))
      ..get(PeerTransferEntry.path, _auth(_handleTransferStatus))
      ..post(
        '${PeerTransferEntry.path}/resume',
        _auth(_fileSelected(_handleResumeTransfers)),
      )
      ..get(
        '/sync/events',
        _auth(
          _metadata(
            SyncActivityPhase.pushing,
            '向对端发送增量同步数据',
            _handlePullEvents,
          ),
        ),
      )
      ..get(
        '/sync/progress',
        _auth(
          _metadata(
            SyncActivityPhase.readingProgress,
            '向对端提供阅读进度',
            _handleProgress,
          ),
        ),
      )
      ..post(
        '/sync/events',
        _auth(
          _metadata(
            SyncActivityPhase.pulling,
            '接收并应用对端同步数据',
            _handlePushEvents,
          ),
        ),
      )
      ..post(
        PageColorProtocol.path,
        _auth(
          _metadata(SyncActivityPhase.applying, '交换页面颜色索引', _exchangeColors),
        ),
      )
      ..post(
        PageOcrProtocol.path,
        _auth(_metadata(SyncActivityPhase.applying, '交换页面台词索引', _exchangeOcr)),
      )
      ..get('/sync/library', _auth(_fileSelected(_handleLibrary)))
      ..post('/sync/library/receive', _auth(_fileSelected(_handleReceiveComic)))
      ..get('/sync/manifest', _auth(_fileSelected(_handleManifest)))
      ..get('/file/hash', _auth(_fileSelected(_handleFileHash)))
      ..get('/file/download', _auth(_fileSelected(_handleDownload)))
      ..get('/file/upload/offset', _auth(_fileSelected(_handleUploadOffset)))
      ..post('/file/upload', _auth(_fileSelected(_handleUpload)));
  }

  // ---------------- 鉴权 ----------------

  shelf.Handler _auth(shelf.Handler next) => (request) {
    if (_closing) return _cancelledResponse();
    return _trackRequest(_authenticate(request, next));
  };

  Future<shelf.Response> _authenticate(
    shelf.Request request,
    shelf.Handler next,
  ) async {
    final deviceId = request.headers['x-device-id'];
    final authorization = request.headers['authorization'] ?? '';
    if (deviceId == null || !authorization.startsWith('Bearer ')) {
      return _json(401, {'error': '缺少认证信息'});
    }
    final token = authorization.substring(7);
    final expected = await tokenStore.read(deviceId);
    if (_closing) return _cancelledResponse();
    if (expected == null || expected != token) {
      AppLogger.w(
        '同步鉴权失败：deviceId=$deviceId '
        'hasLocalToken=${expected != null} '
        'path=${request.requestedUri.path}',
      );
      return _json(403, {'error': '设备未配对或令牌无效'});
    }
    return next(request);
  }

  Future<shelf.Response> _handleTransferStatus(shelf.Request request) async {
    final peer = request.headers['x-device-id']!;
    final params = request.url.queryParameters;
    final after = params['after'];
    if (after != null && after.length > 256) {
      return _json(400, {'error': '文件任务游标无效'});
    }
    final round = activityStore?.roundByDevice[peer];
    if (params['round'] != null && params['round'] != round) {
      return _json(409, {'error': '同步轮次已更新'});
    }
    final page = await TransferTaskLocalDataSource(
      db,
    ).peerStatusPage(peer, after: after);
    if (activityStore?.roundByDevice[peer] != round) {
      return _json(409, {'error': '同步轮次已更新'});
    }
    return _json(200, {
      'round': round,
      'tasks': [for (final task in page.tasks) task.toJson()],
      'next': page.next,
    });
  }

  Future<shelf.Response> _handleResumeTransfers(shelf.Request request) async {
    final callback = resumeTransfers;
    if (callback == null) return _json(404, {'error': '对端未启用断点恢复'});
    if (request.headers[SyncProtocol.versionHeader] != SyncProtocol.version) {
      return _json(426, {'error': SyncProtocol.versionMismatch});
    }
    final peer = request.headers['x-device-id']!;
    final round = request.headers[SyncRoundNotice.header];
    if (round != null && activityStore?.roundByDevice[peer] != round) {
      return _json(409, {'error': '同步轮次已更新'});
    }
    final denied = await _networkAccessError();
    if (denied != null) return denied;
    return _json(200, {'tasks': await callback(peer)});
  }

  Future<shelf.Response> _handleRound(shelf.Request request) async {
    if (rounds == null) return _json(404, {'error': '未启用同步状态通知'});
    if (request.headers[SyncProtocol.versionHeader] != SyncProtocol.version) {
      return _json(426, {'error': SyncProtocol.versionMismatch});
    }
    final notice = SyncRoundNotice.parse(request.url.queryParameters);
    if (notice == null) return _json(400, {'error': '无效的同步轮次状态'});
    await rounds!.receive(request.headers['x-device-id']!, notice);
    return _json(200, {'ok': true});
  }

  /// 令牌探活：鉴权通过即返回本机视角的 deviceId
  FutureOr<shelf.Response> _handleWhoami(shelf.Request request) {
    return _json(200, {
      'deviceId': request.headers['x-device-id'],
      'serverTime': DateTime.now().millisecondsSinceEpoch,
    });
  }

  // ---------------- 元数据（Phase 9） ----------------

  shelf.Handler _fileSelected(shelf.Handler next) => (request) {
    if (!(selection?.call() ?? SyncSelection.all).comicFiles) {
      return _json(403, {'error': '对端未启用漫画文件同步'});
    }
    if (!request.url.path.startsWith('file/')) return next(request);
    final peer = request.headers['x-device-id']!;
    final session = request.headers['x-sync-session'];
    if (session != null && session.isNotEmpty && session.length <= 128) {
      final key = (peer, session);
      if (_cancelledSessions.contains(key)) return _cancelledResponse();
      _recentFileSessions.add(key);
      while (_recentFileSessions.length > 128) {
        _recentFileSessions.remove(_recentFileSessions.first);
      }
    }
    final scope = _fileScopes.putIfAbsent(peer, SyncCancellationScope.new);
    return next(request.change(context: {_fileScopeKey: scope}));
  };

  Set<String> _allowedEntityTypes(shelf.Request request) {
    final local = selection?.call() ?? SyncSelection.all;
    final header = request.headers['x-sync-content'];
    // A client without a content header predates independent bookmarks.
    if (header == null) {
      return local.entityTypes.difference(const {
        'bookmark_entry',
        'privacy_placement',
        ...SyncSelection.readerSettingTypes,
      });
    }
    final requested = header.split(',').map((type) => type.trim()).toSet();
    return local.negotiatedEntityTypes.intersection(requested);
  }

  /// Wrapped inside [_auth], so rejected requests never create activity history.
  shelf.Handler _metadata(
    SyncActivityPhase phase,
    String detail,
    FutureOr<shelf.Response> Function(shelf.Request, String?) handler,
  ) => (request) async {
    if (request.headers[SyncProtocol.versionHeader] != SyncProtocol.version) {
      return _json(426, {'error': SyncProtocol.versionMismatch});
    }
    final rawSession = request.headers['x-sync-session'];
    final session =
        rawSession != null && rawSession.isNotEmpty && rawSession.length <= 128
        ? rawSession
        : null;
    final deviceId = request.headers['x-device-id']!;
    if (session != null && _cancelledSessions.contains((deviceId, session))) {
      return _cancelledResponse();
    }
    // A correlation hint only: identity and access always come from _auth.
    final activity = activityStore?.startMetadataRequest(
      deviceId: deviceId,
      sessionId: session,
      roundId: SyncRoundNotice.validId(request.headers[SyncRoundNotice.header]),
      phase: phase,
      detail: detail,
    );
    final deadline = _MetadataDeadline(metadataTimeout);
    _metadataRequests[deadline] = (deviceId, session);
    var finished = false;
    void finish([Object? error]) {
      if (finished) return;
      finished = true;
      deadline.dispose();
      _metadataRequests.remove(deadline);
      if (activity != null) {
        activityStore!.finishMetadataRequest(activity, error: error);
      }
    }

    unawaited(deadline.expired.then((_) => finish(deadline.error)));
    try {
      final guarded = request.change(
        body: deadline.bind(request.read()),
        context: {_metadataDeadlineKey: deadline},
      );
      final response = (await deadline.wait(
        _trackRequest(Future.sync(() => handler(guarded, activity))),
      )).change(headers: {SyncProtocol.versionHeader: SyncProtocol.version});
      if (response.statusCode >= 400 || response.isEmpty) {
        finish(
          response.statusCode >= 400
              ? '元数据请求失败（HTTP ${response.statusCode}）'
              : null,
        );
        return response;
      }
      // Building JSON is not sending it. Consume with backpressure, but also
      // release an abandoned response that is never listened to or resumed.
      return response.change(
        body: deadline.bind(response.read(), onFinish: finish),
      );
    } on SyncCancelledException {
      finish(const SyncCancelledException());
      return _cancelledResponse();
    } on TimeoutException {
      finish(deadline.error);
      return _json(408, {
        'error': '元数据请求超时，请重试',
      }).change(headers: {SyncProtocol.versionHeader: SyncProtocol.version});
    } catch (error) {
      finish(error);
      rethrow;
    }
  };

  Future<shelf.Response> _handleProgress(
    shelf.Request request,
    String? activity,
  ) async {
    final events = _allowedEntityTypes(request).contains('reading_progress')
        ? await syncService.progressSnapshot()
        : const <SyncEvent>[];
    final response = _json(200, {'events': SyncProtocol.eventsToJson(events)});
    if (activity != null) {
      activityStore!.update(activity, phase: SyncActivityPhase.pushing);
      activityStore!.recordEvents(activity, events, sent: true);
    }
    return response;
  }

  FutureOr<shelf.Response> _handlePullEvents(
    shelf.Request request,
    String? activity,
  ) async {
    final deviceId = request.headers['x-device-id']!;
    final allowedTypes = _allowedEntityTypes(request);
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '') ??
        SyncConstants.syncEventPullLimit;
    if (request.url.queryParameters['paged'] != '1' ||
        request.url.queryParameters.containsKey('since')) {
      return _json(426, {'error': SyncProtocol.versionMismatch});
    }
    try {
      final cursor = request.url.queryParameters['cursor'];
      final session = request.headers['x-sync-session'];
      final collections =
          allowedTypes.contains('collection_comic') ||
          allowedTypes.contains('collection');
      if (collections) {
        await _prepareCollections(request, cursor: cursor);
      }
      if (allowedTypes.contains('privacy_placement')) {
        await syncService.preparePrivacyPlacements();
      }
      final bookmarks = allowedTypes.any(
        SyncEvent.pageAnnotationTypes.contains,
      );
      if (bookmarks) {
        await _preparePageAnnotations(request, cursor: cursor);
      }
      final progress = allowedTypes.contains('reading_progress');
      final previousProgress = _progressPasses[deviceId];
      if (progress &&
          (session != null
              ? session != previousProgress?.session
              : cursor == null || cursor != previousProgress?.nextCursor)) {
        await syncService.backfillProgress(
          check: (request.context[_metadataDeadlineKey] as _MetadataDeadline?)
              ?.check,
        );
      }
      final readerSettings = allowedTypes.any(
        SyncSelection.readerSettingTypes.contains,
      );
      final previousSettings = _readerSettingPasses[deviceId];
      if (readerSettings &&
          (session != null
              ? session != previousSettings?.session
              : cursor == null || cursor != previousSettings?.nextCursor)) {
        await syncService.backfillReaderSettings(
          check: (request.context[_metadataDeadlineKey] as _MetadataDeadline?)
              ?.check,
        );
      }
      final page = await eventStore.shareableEventPage(
        cursor: cursor,
        excludeDeviceId: deviceId,
        limit: limit,
        entityTypes: allowedTypes,
      );
      if (!_allowedEntityTypes(request).containsAll(allowedTypes)) {
        return _json(409, {'error': '同步内容选择已变化，请重新同步'});
      }
      if (collections) {
        _collectionPasses[deviceId] = (
          session: session,
          nextCursor: page.hasMore ? page.nextCursor : null,
        );
      }
      if (bookmarks) {
        _annotationPasses[deviceId] = (
          session: request.headers['x-sync-session'],
          nextCursor: page.hasMore ? page.nextCursor : null,
        );
      }
      if (progress) {
        _progressPasses[deviceId] = (
          session: session,
          nextCursor: page.hasMore ? page.nextCursor : null,
        );
      }
      if (readerSettings) {
        _readerSettingPasses[deviceId] = (
          session: session,
          nextCursor: page.hasMore ? page.nextCursor : null,
        );
      }
      final response = _json(200, {
        'eventPageVersion': 1,
        'events': SyncProtocol.eventsToJson(page.events),
        'nextCursor': page.nextCursor,
        'hasMore': page.hasMore,
        'allowedEntityTypes': allowedTypes.toList()..sort(),
        'serverTime': DateTime.now().millisecondsSinceEpoch,
      });
      if (activity != null) {
        activityStore!.recordEvents(activity, page.events, sent: true);
      }
      return response;
    } on FormatException {
      return _json(400, {'error': '同步游标无效，请重新完整同步'});
    } on SyncHttpException catch (error) {
      return _json(error.statusCode, {'error': error.message});
    }
  }

  Future<void> _prepareCollections(
    shelf.Request request, {
    String? cursor,
  }) async {
    final peer = request.headers['x-device-id']!;
    final session = request.headers['x-sync-session'];
    final previous = _collectionPasses[peer];
    if (session != null && previous?.session == session) return;
    if (session == null && cursor != null && previous?.nextCursor == cursor) {
      return;
    }
    await syncService.backfillCollections(
      check:
          (request.context[_metadataDeadlineKey] as _MetadataDeadline?)?.check,
    );
    if (session != null) {
      _collectionPasses[peer] = (session: session, nextCursor: null);
    }
  }

  Future<void> _preparePageAnnotations(
    shelf.Request request, {
    String? cursor,
    Set<String>? incomingBooks,
  }) async {
    final peer = request.headers['x-device-id']!;
    final session = request.headers['x-sync-session'];
    final previous = _annotationPasses[peer];
    if (session != null && previous?.session == session) return;
    if (session == null && cursor != null && previous?.nextCursor == cursor) {
      return;
    }
    await syncService.backfillPageAnnotations(
      // A direct push without a session only needs to protect the existing
      // annotations of the books in this batch before applying its updates.
      comicKeys: session == null ? incomingBooks : null,
      check:
          (request.context[_metadataDeadlineKey] as _MetadataDeadline?)?.check,
    );
    if (session != null) {
      _annotationPasses[peer] = (session: session, nextCursor: null);
    }
  }

  FutureOr<shelf.Response> _handlePushEvents(
    shelf.Request request,
    String? activity,
  ) async {
    shelf.Response oversized() => _json(413, {
      'error': '元数据批次超过 8 MiB 限制，请分批同步',
      'maxBytes': SyncEventPage.maxEncodedBytes,
    });
    final declared = int.tryParse(request.headers['content-length'] ?? '');
    if (declared != null && declared > SyncEventPage.maxEncodedBytes) {
      return oversized();
    }
    final bytes = BytesBuilder(copy: false);
    try {
      // Do not decode or apply any event until the complete bounded request has
      // arrived. The declared length is only an early rejection hint.
      await for (final chunk in request.read()) {
        if (bytes.length + chunk.length > SyncEventPage.maxEncodedBytes) {
          return oversized();
        }
        bytes.add(chunk);
      }
    } on TimeoutException {
      rethrow;
    } on SyncCancelledException {
      rethrow;
    } catch (_) {
      return _json(400, {'error': '元数据正文读取中断，未应用本批事件'});
    }
    final List<SyncEvent> events;
    try {
      final body = SyncProtocol.decodeJson(utf8.decode(bytes.takeBytes()));
      events = SyncProtocol.eventsFromJson(body['events']);
    } on FormatException {
      return _json(400, {'error': '元数据 JSON 或 UTF-8 格式无效'});
    } on TypeError {
      return _json(400, {'error': '元数据事件字段格式无效'});
    }
    // Re-read the current choice after receiving the body. Reject the whole
    // batch before applying anything so its sender cannot acknowledge a cursor
    // that silently skipped a category disabled during this request.
    final allowedTypes = _allowedEntityTypes(request);
    final batchTypes = <String>{
      for (final event in events) ...[
        event.entityType,
        if (event.hasRangeCover) SyncSelection.bookmarkRangeCapability,
      ],
    };
    if (events.any(
      (e) => !SyncSelection.allEntityTypes.contains(e.entityType),
    )) {
      return _json(409, {'error': '同步事件类型不受支持'});
    }
    if (!allowedTypes.containsAll(batchTypes)) {
      return _json(409, {'error': '同步内容选择已变化，请重新同步'});
    }
    if (activity != null) {
      activityStore!.recordEvents(activity, events, sent: false);
      activityStore!.update(activity, phase: SyncActivityPhase.applying);
    }
    var applied = 0;
    var skipped = 0;
    shelf.Response? selectionChanged() {
      // A transaction already running may commit, but an expired client must
      // never leave the rest of its batch applying silently in the background.
      (request.context[_metadataDeadlineKey] as _MetadataDeadline?)?.check();
      final current = _allowedEntityTypes(request);
      if (current.containsAll(batchTypes)) {
        return null;
      }
      return _json(409, {
        'error': '同步内容选择已变化，请重新同步',
        'applied': applied,
        'skipped': skipped,
      });
    }

    if (batchTypes.contains('collection') ||
        batchTypes.contains('collection_comic')) {
      try {
        await _prepareCollections(request);
      } on SyncHttpException catch (error) {
        return _json(error.statusCode, {'error': error.message});
      }
    }
    if (batchTypes.any(SyncEvent.pageAnnotationTypes.contains)) {
      try {
        await _preparePageAnnotations(
          request,
          // A digest may resolve to a different local name. Protect legacy
          // local bookmarks before applying the first direct push as well.
          incomingBooks:
              events.any((e) => e.payload.containsKey(archiveDigestField))
              ? null
              : {
                  for (final event in events)
                    if (event.payload['comicSyncKey'] case final String key)
                      key,
                },
        );
      } on SyncHttpException catch (error) {
        return _json(error.statusCode, {'error': error.message});
      }
    }
    for (final event in events) {
      // Each apply may await database work while the user changes the choice.
      // Keep the committed prefix for idempotent retry, but never acknowledge
      // or continue applying the rest of a batch that is no longer allowed.
      final changed = selectionChanged();
      if (changed != null) return changed;
      try {
        if (await syncService.applyRemoteEvent(event)) {
          applied++;
        } else {
          skipped++;
        }
      } on SyncHttpException catch (error) {
        // 已提交前缀可由 eventId 去重，失败项回滚后重推；不确认整个批次。
        return _json(error.statusCode, {
          'error': error.message,
          'applied': applied,
          'skipped': skipped,
        });
      }
    }
    final changed = selectionChanged();
    if (changed != null) return changed;
    return _json(200, {'applied': applied, 'skipped': skipped});
  }

  // ---------------- Manifest（Phase 10） ----------------

  FutureOr<shelf.Response> _handleLibrary(shelf.Request request) async {
    // 隐私范围（scope=privacy）：需正确密码；普通拉取排除隐私漫画
    final includePrivate = request.url.queryParameters['scope'] == 'privacy';
    if (includePrivate && !_validPrivacyPassword(request)) {
      return _json(403, {'error': '隐私密码错误，无法同步隐私内容'});
    }

    final proof = await _readFileProof<ManifestLibraryIndex>(
      request,
      'library:$includePrivate',
      (scope) => manifestBuilder.libraryIndex(check: scope.throwIfCancelled),
    );
    if (proof.response case final response?) return response;
    if (includePrivate && !_validPrivacyPassword(request)) {
      return _json(403, {'error': '隐私密码已变化，请重新授权'});
    }
    final library = await manifestBuilder.refreshLibraryIndex(proof.value!);
    final archives = await SyncArchiveIdentities.load(db);
    // 单次全量章节查询（N+1 优化），按 comicId 分组统计
    final allChapters = await (db.select(db.chapters)).get();
    final chapterCountByComic = <int, int>{};
    final sizeByComic = <int, int>{};
    for (final chapter in allChapters) {
      chapterCountByComic[chapter.comicId] =
          (chapterCountByComic[chapter.comicId] ?? 0) + 1;
      sizeByComic[chapter.comicId] =
          (sizeByComic[chapter.comicId] ?? 0) + chapter.fileSize;
    }
    final entries = [
      for (final entry in library.entries.entries)
        if (!entry.value.isPrivate || includePrivate)
          SyncProtocol.remoteComicToJson(
            library.ambiguous.contains(entry.key)
                ? RemoteComicEntry(
                    syncKey: entry.key,
                    title: entry.key,
                    chapterCount: 0,
                    totalBytes: 0,
                    ambiguous: true,
                  )
                : RemoteComicEntry(
                    syncKey: entry.key,
                    title: entry.value.title,
                    chapterCount: chapterCountByComic[entry.value.id] ?? 0,
                    totalBytes: sizeByComic[entry.value.id] ?? 0,
                    private: entry.value.isPrivate,
                    archiveDigest: archives.byComicKey[entry.key]?.digest,
                  ),
          ),
    ];
    return _json(200, {'comics': entries});
  }

  FutureOr<shelf.Response> _handleManifest(shelf.Request request) async {
    final syncKey = request.url.queryParameters['comic'] ?? '';
    final proof =
        await _readFileProof<
          ({int owner, ComicManifest manifest, ManifestLibraryIndex index})
        >(request, 'manifest:$syncKey', (scope) async {
          final index = await manifestBuilder.libraryIndex(
            onlyKey: syncKey,
            check: scope.throwIfCancelled,
          );
          final comic = index.resolve(syncKey);
          if (comic == null) throw SyncHttpException('漫画不存在', 404);
          if (comic.isPrivate && !_validPrivacyPassword(request)) {
            throw SyncHttpException('隐私漫画需要密码', 403);
          }
          scope.throwIfCancelled();
          return (
            owner: comic.id,
            index: index,
            manifest: await manifestBuilder.manifestForComic(comic),
          );
        });
    if (proof.response case final response?) return response;
    final snapshot = proof.value!;
    // Ownership and privacy can change while a large chapter is enumerated.
    final books = await SyncComicIndex.sources(db, syncKey);
    final owner = books.where((book) => book.id == snapshot.owner).firstOrNull;
    final index = ManifestLibraryIndex(books);
    if (owner == null || SyncKeys.comicSyncKey(owner.sourcePath) != syncKey) {
      return _json(409, {'error': '漫画来源已变化，请重新同步'});
    }
    if ((owner.isPrivate || index.hidden.contains(syncKey)) &&
        !_validPrivacyPassword(request)) {
      return _json(403, {'error': '隐私漫画需要密码'});
    }
    if (!snapshot.index.hasSameSources(index, syncKey)) {
      return _json(409, {'error': '漫画来源已变化，请重新同步'});
    }
    return _json(200, SyncProtocol.manifestToJson(snapshot.manifest));
  }

  // ---------------- 文件（Phase 10） ----------------

  /// Check the current owner on every request, before consulting file caches.
  /// Knowing an opaque ref, or having downloaded it before it became private,
  /// never grants access to private bytes.
  Future<shelf.Response?> _fileAccessError(shelf.Request request) async {
    final ref = request.url.queryParameters['ref'] ?? '';
    final identity = ManifestBuilder.decodeFileRef(ref);
    if (identity == null) return _json(404, {'error': '文件不存在'});
    final chapter = await (db.select(
      db.chapters,
    )..where((t) => t.id.equals(identity.$1))).getSingleOrNull();
    if (chapter == null) return _json(404, {'error': '文件不存在'});
    final comic = await db.comicDao.getById(chapter.comicId);
    if (comic == null) return _json(404, {'error': '文件不存在'});
    if (comic.isPrivate && !_validPrivacyPassword(request)) {
      return _json(403, {'error': '隐私漫画需要密码，请重新授权隐私同步'});
    }
    return null;
  }

  Future<shelf.Response?> _uploadAccessError(
    shelf.Request request,
    String comicSyncKey,
  ) async {
    final ComicRow? comic;
    try {
      comic = await manifestBuilder.findComicBySyncKey(
        comicSyncKey,
        forWrite: true,
      );
    } on SyncHttpException catch (error) {
      return _json(error.statusCode, {'error': error.message});
    }
    if (comic != null && comic.isPrivate && !_validPrivacyPassword(request)) {
      return _json(403, {'error': '隐私漫画需要密码，请重新授权隐私同步'});
    }
    return null;
  }

  Future<String?> _fileNetworkDenial() async {
    final gate = networkGate;
    if (gate == null) return null;
    try {
      if (await gate()) return null;
    } catch (_) {
      // Unknown network is prohibited when a policy is configured.
    }
    return '当前网络不满足文件同步条件，请连接允许的网络后重试';
  }

  Future<shelf.Response?> _networkAccessError() async {
    final reason = await _fileNetworkDenial();
    return reason == null ? null : _json(503, {'error': reason});
  }

  /// 解析 ref → (本地可读文件, 总字节数)
  ///
  /// SAF 路径经 cacheFile 落地应用缓存目录（原生层按
  /// uri+size+mtime 摘要去重，重复请求零拷贝），
  /// 之后即可用普通 File 支持流式读取与 Range。
  /// 结果经短 TTL 缓存，续传重连不重复解析。
  Future<(File, int)?> _resolveReadableFile(String ref) async {
    final cached = _cachedResolved(ref);
    if (cached != null) return cached;

    final path = await manifestBuilder.resolveFileRef(ref);
    if (path == null) return null;
    final stat = await fileSystem.stat(path);
    if (stat == null) return null;
    try {
      final localPath = await fileSystem.cacheFile(path);
      final resolved = (File(localPath), stat.size);
      _cacheResolved(ref, resolved);
      return resolved;
    } catch (e) {
      AppLogger.w('文件缓存失败（$path）', e);
      return null;
    }
  }

  FutureOr<shelf.Response> _handleFileHash(shelf.Request request) async {
    final denied = await _fileAccessError(request);
    if (denied != null) return denied;
    final networkDenied = await _networkAccessError();
    if (networkDenied != null) return networkDenied;
    final ref = request.url.queryParameters['ref'] ?? '';
    final sampledRequested = request.url.queryParameters['mode'] == 'sampled';
    final mode = sampledRequested ? 'sampled' : 'full';
    final proof = await _readFileProof<ContentSampleHash>(
      request,
      'hash:$mode:$ref',
      (scope) async {
        await WakelockGuard.acquire();
        onTransferActivity?.call(1);
        try {
          scope.throwIfCancelled();
          final path = await manifestBuilder.resolveFileRef(ref);
          if (path == null) throw SyncHttpException('文件不存在', 404);
          if (sampledRequested) {
            if (!ManifestBuilder.isArchivePath(path)) {
              throw SyncHttpException('仅支持压缩包抽样', 400);
            }
            return await manifestBuilder.sampleHashPath(path);
          }
          return (hash: await manifestBuilder.hashPath(path), sampled: false);
        } finally {
          onTransferActivity?.call(-1);
          await WakelockGuard.release();
        }
      },
    );
    if (proof.response case final response?) return response;
    final access = await _fileAccessError(request);
    if (access != null) return access;
    final value = proof.value!;
    return _json(200, {
      'hash': value.hash,
      if (sampledRequested) 'mode': value.sampled ? 'sample-v1' : 'sha256',
    });
  }

  FutureOr<shelf.Response> _handleDownload(shelf.Request request) async {
    final denied = await _fileAccessError(request);
    if (denied != null) return denied;
    final networkDenied = await _networkAccessError();
    if (networkDenied != null) return networkDenied;
    final ref = request.url.queryParameters['ref'] ?? '';
    final resolved = await _resolveReadableFile(ref);
    if (resolved == null) return _json(404, {'error': '文件不存在'});
    final (file, total) = resolved;
    if (total == 0) {
      return shelf.Response(
        200,
        body: _serveFile(
          const Stream<List<int>>.empty(),
          request,
          ref,
          offset: 0,
          total: 0,
        ),
        headers: {
          'content-type': 'application/octet-stream',
          'content-length': '0',
          'accept-ranges': 'bytes',
        },
      );
    }

    final rangeHeader = request.headers['range'];
    if (rangeHeader != null) {
      final match = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(rangeHeader);
      if (match != null) {
        final start = int.parse(match.group(1)!);
        var end = (match.group(2) ?? '').isEmpty
            ? total - 1
            : int.parse(match.group(2)!);
        end = math.min(end, total - 1);
        if (start > end || start >= total) {
          return shelf.Response(
            416,
            headers: {'content-range': 'bytes */$total'},
          );
        }
        return shelf.Response(
          206,
          body: _serveFile(
            file.openRead(start, end + 1),
            request,
            ref,
            offset: end == total - 1 ? start : 0,
            total: end == total - 1 ? total : end - start + 1,
          ),
          headers: {
            'content-type': 'application/octet-stream',
            'content-length': '${end - start + 1}',
            'content-range': 'bytes $start-$end/$total',
            'accept-ranges': 'bytes',
          },
        );
      }
    }
    return shelf.Response(
      200,
      body: _serveFile(file.openRead(), request, ref, offset: 0, total: total),
      headers: {
        'content-type': 'application/octet-stream',
        'content-length': '$total',
        'accept-ranges': 'bytes',
      },
    );
  }

  /// 对端正在拉取时，本机（作为数据源）保持亮屏 + 报告传输活跃，
  /// 直到该下载流结束 / 出错。
  Stream<List<int>> _serveFile(
    Stream<List<int>> source,
    shelf.Request request,
    String ref, {
    required int offset,
    required int total,
  }) async* {
    final scope = request.context[_fileScopeKey] as SyncCancellationScope;
    scope.throwIfCancelled();
    final report = fileProgress?.openRequest(
      fileKey: ref,
      device: request.headers['x-device-id']!,
      sending: true,
      offset: offset,
      total: total,
    );
    var transferred = offset;
    var state = SyncTaskState.canceled;
    await WakelockGuard.acquire();
    onTransferActivity?.call(1);
    var released = false;
    Future<void> release() async {
      if (released) return;
      released = true;
      report?.call(transferred, state);
      onTransferActivity?.call(-1);
      await WakelockGuard.release();
    }

    final removeCancel = scope.onCancel(() {
      state = SyncTaskState.canceled;
      unawaited(release());
    });
    try {
      await for (final chunk in networkGuardedStream(
        source,
        networkGate: networkGate,
        policyChanges: networkPolicyChanges,
        cancellation: scope,
      )) {
        scope.throwIfCancelled();
        transferred += chunk.length;
        report?.call(transferred, SyncTaskState.running);
        yield chunk;
      }
      state = transferred == total
          ? SyncTaskState.completed
          : SyncTaskState.failed;
    } on SyncCancelledException {
      state = SyncTaskState.canceled;
      rethrow;
    } on SyncNetworkPolicyException {
      state = SyncTaskState.paused;
      rethrow;
    } catch (_) {
      state = SyncTaskState.failed;
      rethrow;
    } finally {
      removeCancel();
      await release();
    }
  }

  /// 查询上传 .part 进度（流式续传的权威偏移）
  FutureOr<shelf.Response> _handleUploadOffset(shelf.Request request) async {
    final parsed = _parseUploadIdentity(request);
    if (parsed == null) return _json(400, {'error': '上传参数错误'});
    final (comic, chapter, fileName) = parsed;

    final denied = await _uploadAccessError(request, comic);
    if (denied != null) return denied;
    final networkDenied = await _networkAccessError();
    if (networkDenied != null) return networkDenied;

    final targetDir = Directory('${incomingDir.path}/$comic/$chapter');
    final finalFile = File('${targetDir.path}/$fileName');
    final partFile = File('${targetDir.path}/$fileName.part');

    if (await finalFile.exists()) {
      final len = await finalFile.length();
      return _json(200, {'offset': len, 'completed': true});
    }
    final offset = await partFile.exists() ? await partFile.length() : 0;
    return _json(200, {'offset': offset, 'completed': false});
  }

  /// 流式上传：请求体直接追加写入 .part，收满 total 后转正
  ///
  /// 连接中断时保留已写入字节，对端按 .part 长度续传。
  FutureOr<shelf.Response> _handleUpload(shelf.Request request) async {
    final query = request.url.queryParameters;
    final parsed = _parseUploadIdentity(request);
    if (parsed == null) return _json(400, {'error': '上传参数错误'});
    final (comic, chapter, fileName) = parsed;
    final denied = await _uploadAccessError(request, comic);
    if (denied != null) return denied;
    final networkDenied = await _networkAccessError();
    if (networkDenied != null) return networkDenied;
    final total = int.tryParse(query['total'] ?? '') ?? -1;
    final offset = int.tryParse(request.headers['x-offset'] ?? '') ?? -1;
    if (total < 0 || offset < 0) {
      return _json(400, {'error': '上传参数错误'});
    }

    // A cancellation completes after any current write and file-handle close.
    final writeDone = Completer<void>();
    _uploadWrites[writeDone] = request.headers['x-device-id']!;
    await WakelockGuard.acquire();
    onTransferActivity?.call(1);
    final scope = request.context[_fileScopeKey] as SyncCancellationScope;
    File? uploadPart;
    void Function(int, SyncTaskState)? report;
    var transferred = offset;
    var state = SyncTaskState.failed;
    try {
      final targetDir = Directory('${incomingDir.path}/$comic/$chapter');
      await targetDir.create(recursive: true);
      final finalFile = File('${targetDir.path}/$fileName');
      final partFile = File('${targetDir.path}/$fileName.part');
      uploadPart = partFile;

      // 已完成：幂等返回
      if (await finalFile.exists()) {
        final len = await finalFile.length();
        return _json(200, {'offset': len, 'completed': true});
      }

      // offset 必须与已有 .part 长度一致（顺序追加）
      final currentLength = await partFile.exists()
          ? await partFile.length()
          : 0;
      if (offset != currentLength) {
        return _json(409, {
          'error': '偏移不一致（期望 $currentLength，收到 $offset）',
          'expectedOffset': currentLength,
        });
      }

      scope.throwIfCancelled();
      report = fileProgress?.openRequest(
        fileKey: jsonEncode([comic, chapter, fileName]),
        device: request.headers['x-device-id']!,
        sending: false,
        offset: currentLength,
        total: total,
      );
      var received = 0;
      final raf = await partFile.open(mode: FileMode.append);
      try {
        await for (final chunk in networkGuardedStream(
          request.read(),
          networkGate: networkGate,
          policyChanges: networkPolicyChanges,
          cancellation: scope,
        )) {
          if (currentLength + received + chunk.length > total) {
            return _json(400, {
              'error': '上传字节超出预期',
              'offset': currentLength + received,
              'completed': false,
            });
          }
          await raf.writeFrom(chunk);
          received += chunk.length;
          transferred = currentLength + received;
          report?.call(transferred, SyncTaskState.running);
        }
      } finally {
        try {
          await raf.close();
        } catch (_) {}
      }

      scope.throwIfCancelled();
      final newOffset = currentLength + received;
      if (newOffset > total) {
        return _json(500, {'error': '上传字节超出预期（$newOffset > $total）'});
      }
      var completed = false;
      if (newOffset == total) {
        await partFile.rename(finalFile.path);
        completed = true;
      }
      state = completed ? SyncTaskState.completed : SyncTaskState.paused;
      return _json(200, {'offset': newOffset, 'completed': completed});
    } on SyncCancelledException {
      state = SyncTaskState.canceled;
      return _cancelledResponse();
    } on SyncNetworkPolicyException {
      state = SyncTaskState.paused;
      final offset = uploadPart != null && await uploadPart.exists()
          ? await uploadPart.length()
          : 0;
      return _json(503, {
        'error': '当前网络不满足文件同步条件，可从当前偏移续传',
        'offset': offset,
        'completed': false,
      });
    } catch (e) {
      // 连接中断等：.part 已保留已写字节，对端按偏移续传
      AppLogger.w('文件上传处理失败', e);
      return _json(500, {'error': '上传中断，可从当前偏移续传'});
    } finally {
      report?.call(transferred, state);
      onTransferActivity?.call(-1);
      await WakelockGuard.release();
      _uploadWrites.remove(writeDone);
      writeDone.complete();
    }
  }

  /// 解析上传目标三元组（comic / chapter / file）
  static (String, String, String)? _parseUploadIdentity(shelf.Request request) {
    final query = request.url.queryParameters;
    final comic = _sanitizeSegment(query['comic'] ?? '');
    final chapter = _sanitizeSegment(query['chapter'] ?? '');
    final fileName = _sanitizeSegment(query['file'] ?? '');
    if (comic == null || chapter == null || fileName == null) return null;
    return (comic, chapter, fileName);
  }

  // ---------------- 工具 ----------------

  /// 段安全校验（拒绝路径分隔符与上跳）
  static String? _sanitizeSegment(String segment) {
    final trimmed = segment.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('/') ||
        trimmed.contains('\\') ||
        trimmed.contains(':') ||
        trimmed.codeUnits.any((unit) => unit < 32) ||
        trimmed == '.' ||
        trimmed == '..') {
      return null;
    }
    return trimmed;
  }

  static shelf.Response _json(int status, Map<String, dynamic> body) =>
      shelf.Response(
        status,
        body: jsonEncode(body),
        headers: {'content-type': 'application/json'},
      );
}

/// A request deadline also closes its streams. Future.timeout alone would
/// release the UI while an incomplete POST or late event loop kept running.
class _MetadataDeadline {
  _MetadataDeadline(Duration timeout) {
    _timer = Timer(timeout, () {
      _expired.complete();
    });
  }

  late final Timer _timer;
  final _expired = Completer<void>();
  Future<void> get expired => _expired.future;
  Object error = TimeoutException('元数据请求超时，请重试');

  void cancel() {
    if (_expired.isCompleted) return;
    error = const SyncCancelledException();
    _timer.cancel();
    _expired.complete();
  }

  void check() {
    if (_expired.isCompleted) throw error;
  }

  Future<T> wait<T>(Future<T> work) =>
      Future.any([work, expired.then<T>((_) => throw error)]);

  void dispose() => _timer.cancel();

  Stream<List<int>> bind(
    Stream<List<int>> source, {
    void Function([Object? error])? onFinish,
  }) {
    late final StreamController<List<int>> output;
    StreamSubscription<List<int>>? input;
    var ended = false;
    var paused = false;

    void cancelInput() {
      final subscription = input;
      input = null;
      if (subscription != null) {
        // A source's asynchronous cancellation may itself stall. Forward the
        // cancellation without letting it hold the HTTP handler or task open.
        unawaited(subscription.cancel().catchError((Object _) {}));
      }
    }

    void finish([Object? failure, StackTrace? stack]) {
      if (ended) return;
      ended = true;
      cancelInput();
      onFinish?.call(failure);
      if (failure != null) output.addError(failure, stack);
      unawaited(output.close());
    }

    void start() {
      if (ended) return;
      try {
        check();
        input = source.listen(
          (chunk) {
            if (!ended) output.add(chunk);
          },
          onError: finish,
          onDone: finish,
          cancelOnError: true,
        );
        if (paused) input!.pause();
      } catch (failure, stack) {
        finish(failure, stack);
      }
    }

    output = StreamController<List<int>>(
      sync: true,
      onListen: () => scheduleMicrotask(start),
      onPause: () {
        paused = true;
        input?.pause();
      },
      onResume: () {
        paused = false;
        input?.resume();
      },
      onCancel: () {
        if (!ended) {
          ended = true;
          cancelInput();
          onFinish?.call(StateError('元数据响应发送中断，请重试'));
        }
      },
    );
    unawaited(expired.then((_) => finish(error)));
    return output.stream;
  }
}
