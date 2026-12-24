import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../../core/utils/uuid.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../domain/entities/manifest.dart';
import '../../protocol/sync_round_protocol.dart';
import '../../domain/entities/sync_round.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/entities/sync_event_page.dart';
import '../../domain/entities/sync_selection.dart';
import '../../domain/sync_cancellation.dart';
import '../../domain/sync_exception.dart';
import '../../protocol/sync_protocol.dart';
import '../../protocol/page_color_protocol.dart';
import '../../protocol/page_ocr_protocol.dart';
import '../../protocol/transfer_status_protocol.dart';

/// 同步 HTTP 客户端（Phase 9 / 10）
///
/// 统一携带配对令牌（Bearer + X-Device-Id）访问对端：
/// - 元数据：事件 Pull / Push、漫画库、Manifest
/// - 文件：流式下载（Range 续传）、Hash 查询、流式上传
class SyncClient {
  SyncClient({
    Dio? dio,
    this.metadataTimeout = const Duration(seconds: 30),
    this.receivePollInterval = const Duration(milliseconds: 200),
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               // 对端息屏唤醒 / Wi-Fi 休眠恢复较慢，连接超时放宽
               connectTimeout: const Duration(seconds: 10),
               // 流式传输：接收超时按「字节间隔」计，对端慢写也应放行
               receiveTimeout: const Duration(seconds: 90),
               followRedirects: false,
               validateStatus: (_) => true,
             ),
           );

  static final Object _metadataSessionKey = Object();
  static final Object _metadataSelectionKey = Object();
  static final Object _cancellationKey = Object();

  Future<T> withCancellation<T>(
    SyncCancellationScope scope,
    Future<T> Function() operation,
  ) => runZoned(operation, zoneValues: {_cancellationKey: scope});

  /// Keeps one operation's pages correlated without mutable client state.
  /// Nested work (such as a full merge) inherits its caller's session.
  Future<T> withMetadataSession<T>(
    String sessionId,
    Future<T> Function() operation,
  ) {
    if (Zone.current[_metadataSessionKey] != null) return operation();
    return runZoned(operation, zoneValues: {_metadataSessionKey: sessionId});
  }

  /// Each queued operation supplies its own immutable content selection.
  /// Unlike the correlation session, an enclosing operation must not override
  /// this choice or make a later queue entry inherit a previous selection.
  Future<T> withMetadataSelection<T>(
    SyncSelection selection,
    Future<T> Function() operation,
  ) => runZoned(operation, zoneValues: {_metadataSelectionKey: selection});

  final Dio _dio;

  /// A metadata page must finish, including its body. File streams keep their
  /// separate transfer timeouts and are deliberately outside this deadline.
  final Duration metadataTimeout;
  final Duration receivePollInterval;

  Future<T> _metadataRequest<T>(
    String action,
    Future<T> Function(CancelToken token) request, {
    bool cancellable = true,
  }) => _cancellableRequest(
    action,
    request,
    timeout: metadataTimeout,
    cancellable: cancellable,
  );

  Future<T> _cancellableRequest<T>(
    String action,
    Future<T> Function(CancelToken token) request, {
    Duration? timeout,
    bool cancellable = true,
  }) async {
    final scope = cancellable
        ? Zone.current[_cancellationKey] as SyncCancellationScope?
        : null;
    scope?.throwIfCancelled();
    final token = CancelToken();
    final unregister = scope?.onCancel(() => token.cancel('同步已取消'));
    try {
      var pending = request(token);
      if (timeout != null) {
        pending = pending.timeout(
          timeout,
          onTimeout: () {
            token.cancel('$action 超时');
            throw SyncHttpException('$action 超时，请检查对端状态后重试');
          },
        );
      }
      return await (scope == null ? pending : scope.wait(pending));
    } catch (_) {
      scope?.throwIfCancelled();
      rethrow;
    } finally {
      unregister?.call();
      // On a parse/size failure, release the response body as well.
      if (!token.isCancelled) token.cancel('元数据请求已结束');
    }
  }

  Map<String, String> _headers(String token, String selfDeviceId) => {
    'authorization': 'Bearer $token',
    'x-device-id': selfDeviceId,
    SyncProtocol.versionHeader: SyncProtocol.version,
    if (SyncRoundRun.currentId case final String round)
      SyncRoundNotice.header: round,
    if (Zone.current[_metadataSessionKey] case final String session)
      'x-sync-session': session,
    if (Zone.current[_metadataSelectionKey] case final SyncSelection selection)
      'x-sync-content': (selection.negotiatedEntityTypes.toList()..sort()).join(
        ',',
      ),
  };

  Map<String, dynamic> _decode(dynamic bytes) {
    if (bytes is! List<int> || bytes.isEmpty) return {};
    final decoded = jsonDecode(utf8.decode(bytes));
    return decoded is Map<String, dynamic> ? decoded : {};
  }

  void _ensureOk(Response response, String action) {
    if (response.statusCode != 200) {
      final body = _decode(response.data);
      if (body['code'] == 'sync_cancelled') {
        throw const SyncCancelledException();
      }
      throw SyncHttpException(
        body['error'] as String? ?? '$action 失败（${response.statusCode}）',
        response.statusCode ?? 0,
      );
    }
  }

  void _ensureMetadataProtocol(Response response) {
    final versions = response.headers[SyncProtocol.versionHeader];
    if (versions == null ||
        versions.length != 1 ||
        versions.single != SyncProtocol.version) {
      throw SyncHttpException(SyncProtocol.versionMismatch, 426);
    }
  }

  Future<bool> publishRound({
    required String address,
    required String token,
    required String selfDeviceId,
    required SyncRoundNotice notice,
  }) => _cancellableRequest('通知对端同步状态', (cancel) async {
    final response = await _dio.post<List<int>>(
      'http://$address/sync/round',
      queryParameters: notice.toQuery(),
      cancelToken: cancel,
      options: Options(
        headers: _headers(token, selfDeviceId),
        responseType: ResponseType.bytes,
      ),
    );
    if (response.statusCode == 404) return false;
    _ensureOk(response, '通知对端同步状态');
    return true;
  }, timeout: const Duration(seconds: 4));

  /// 鉴权探活：对端已认识本机令牌时返回 true
  ///
  /// 401/403 视为令牌无效或对方已解除配对；网络错误抛出 [SyncHttpException]。
  Future<bool> whoami({
    required String address,
    required String token,
    required String selfDeviceId,
  }) async {
    final response = await _metadataRequest(
      '校验设备连接',
      (cancelToken) => _dio.get<List<int>>(
        'http://$address/sync/whoami',
        cancelToken: cancelToken,
        options: Options(
          headers: _headers(token, selfDeviceId),
          responseType: ResponseType.bytes,
        ),
      ),
      cancellable: false,
    );
    final code = response.statusCode ?? 0;
    if (code == 200) return true;
    if (code == 401 || code == 403) return false;
    _ensureOk(response, '令牌校验');
    return false;
  }

  Future<int> requestTransferResume({
    required String address,
    required String token,
    required String selfDeviceId,
  }) => _metadataRequest('继续对端文件传输', (cancel) async {
    final response = await _dio.post<List<int>>(
      'http://$address${PeerTransferEntry.path}/resume',
      cancelToken: cancel,
      options: Options(
        headers: _headers(token, selfDeviceId),
        responseType: ResponseType.bytes,
      ),
    );
    if (response.statusCode == 404) return 0;
    _ensureOk(response, '继续对端文件传输');
    final count = _decode(response.data)['tasks'];
    if (count is! int || count < 0) {
      throw SyncHttpException('对端返回的续传任务数无效', 502);
    }
    return count;
  });

  /// Returns null for a paired peer that predates the transfer-status route.
  /// Status reads neither advance sync cursors nor create passive activities.
  Future<List<PeerTransferEntry>?> fetchTransferStatus({
    required String address,
    required String token,
    required String selfDeviceId,
    String? roundId,
  }) async {
    final entries = <PeerTransferEntry>[];
    String? after;
    var round = roundId;
    do {
      final page = await _metadataRequest('查看对端文件任务', (cancel) async {
        final response = await _dio.get<ResponseBody>(
          'http://$address${PeerTransferEntry.path}',
          queryParameters: {'after': ?after, 'round': ?round},
          options: Options(
            headers: _headers(token, selfDeviceId),
            responseType: ResponseType.stream,
          ),
          cancelToken: cancel,
        );
        if (response.statusCode == 404) return null;
        if (response.statusCode != 200) {
          throw SyncHttpException('对端文件任务暂不可用', response.statusCode ?? 0);
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.data!.stream) {
          if (bytes.length + chunk.length > 512 * 1024) {
            throw const FormatException('对端文件任务响应过大');
          }
          bytes.add(chunk);
        }
        return _decode(bytes.takeBytes());
      });
      if (page == null) return null;
      final currentRound = page['round'] as String?;
      if ((after != null || round != null) && currentRound != round) {
        throw SyncHttpException('对端同步轮次已更新', 409);
      }
      round = currentRound;
      final rows = page['tasks'] as List;
      if (rows.length > PeerTransferEntry.pageSize) {
        throw const FormatException('对端文件任务分页无效');
      }
      for (final row in rows.cast<Map<String, dynamic>>()) {
        final entry = PeerTransferEntry.fromJson(row);
        if (entry.id.isEmpty ||
            (entries.isNotEmpty && entry.id.compareTo(entries.last.id) <= 0)) {
          throw const FormatException('对端文件任务顺序无效');
        }
        entries.add(entry);
      }
      after = page['next'] as String?;
      if (after != null &&
          (rows.length != PeerTransferEntry.pageSize ||
              after != entries.last.id)) {
        throw const FormatException('对端文件任务游标无效');
      }
    } while (after != null);
    return entries;
  }

  // ---------------- 元数据（Phase 9） ----------------

  /// A missing route is an older peer. A disabled peer returns no catalog.
  Future<Map<String, dynamic>?> exchangePageColors({
    required String address,
    required String token,
    required String selfDeviceId,
    required Map<String, Object?> message,
  }) => _exchangePageIndex(
    address: address,
    token: token,
    selfDeviceId: selfDeviceId,
    message: message,
    path: PageColorProtocol.path,
    header: PageColorProtocol.header,
    maxBytes: PageColorProtocol.maxBytes,
    label: '颜色索引',
  );

  Future<Map<String, dynamic>?> exchangePageOcr({
    required String address,
    required String token,
    required String selfDeviceId,
    required Map<String, Object?> message,
  }) => _exchangePageIndex(
    address: address,
    token: token,
    selfDeviceId: selfDeviceId,
    message: message,
    path: PageOcrProtocol.path,
    header: PageOcrProtocol.header,
    maxBytes: PageOcrProtocol.maxBytes,
    label: '台词索引',
  );

  Future<Map<String, dynamic>?> _exchangePageIndex({
    required String address,
    required String token,
    required String selfDeviceId,
    required Map<String, Object?> message,
    required String path,
    required String header,
    required int maxBytes,
    required String label,
  }) => _metadataRequest('交换页面$label', (cancel) async {
    final response = await _dio.post<ResponseBody>(
      'http://$address$path',
      data: message,
      cancelToken: cancel,
      options: Options(
        headers: {..._headers(token, selfDeviceId), header: '1'},
        responseType: ResponseType.stream,
      ),
    );
    if (response.statusCode == 404) return null;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.data!.stream) {
      if (bytes.length + chunk.length > maxBytes) {
        throw SyncHttpException('对端$label响应过大', 413);
      }
      bytes.add(chunk);
    }
    if (response.statusCode != 200) {
      final body = _decode(bytes.takeBytes());
      if (body['code'] == 'sync_cancelled') {
        throw const SyncCancelledException();
      }
      throw SyncHttpException(
        body['error'] as String? ?? '交换$label失败',
        response.statusCode ?? 0,
      );
    }
    _ensureMetadataProtocol(response);
    final body = SyncProtocol.decodeJson(utf8.decode(bytes.takeBytes()));
    return body['enabled'] == false ? null : body;
  });

  Future<Map<String, dynamic>> _getEventData({
    required String address,
    required String token,
    required String selfDeviceId,
    required Map<String, dynamic> params,
  }) => _metadataRequest('拉取同步数据', (cancelToken) async {
    final response = await _dio.get<ResponseBody>(
      'http://$address/sync/events',
      queryParameters: params,
      cancelToken: cancelToken,
      options: Options(
        headers: _headers(token, selfDeviceId),
        responseType: ResponseType.stream,
      ),
    );
    final builder = BytesBuilder(copy: false);
    final stream = response.data?.stream;
    if (stream != null) {
      await for (final chunk in stream) {
        if (builder.length + chunk.length > SyncEventPage.maxEncodedBytes) {
          cancelToken.cancel('事件响应超过大小限制');
          throw SyncHttpException('对端事件响应超过 8 MiB，请升级对端并使用分页同步', 413);
        }
        builder.add(chunk);
      }
    }
    final value = _decode(builder.takeBytes());
    if (response.statusCode != 200) {
      if (value['code'] == 'sync_cancelled') {
        throw const SyncCancelledException();
      }
      throw SyncHttpException(
        value['error'] as String? ?? '拉取事件失败',
        response.statusCode ?? 0,
      );
    }
    _ensureMetadataProtocol(response);
    return value;
  });

  Future<SyncEventPage> pullEventPage({
    required String address,
    required String token,
    required String selfDeviceId,
    String? cursor,
    int limit = 200,
  }) async {
    final value = await _getEventData(
      address: address,
      token: token,
      selfDeviceId: selfDeviceId,
      params: {'paged': '1', 'limit': limit, 'cursor': ?cursor},
    );
    if (value['eventPageVersion'] != 1) {
      throw SyncHttpException(SyncProtocol.versionMismatch, 426);
    }
    if (value['nextCursor'] is! String ||
        (value['nextCursor'] as String).isEmpty ||
        value['hasMore'] is! bool ||
        value['events'] is! List) {
      throw SyncHttpException('对端事件分页响应无效', 500);
    }
    final events = SyncProtocol.eventsFromJson(value['events']);
    final rawAllowedTypes = value['allowedEntityTypes'];
    if (rawAllowedTypes is! List ||
        rawAllowedTypes.any(
          (type) =>
              type is! String || !SyncSelection.supportedContent.contains(type),
        )) {
      throw SyncHttpException('对端同步内容选择响应无效', 500);
    }
    return SyncEventPage(
      events: events,
      hasMore: value['hasMore'] as bool,
      nextCursor: value['nextCursor'] as String,
      allowedEntityTypes: Set<String>.unmodifiable(
        rawAllowedTypes.cast<String>(),
      ),
    );
  }

  Future<List<SyncEvent>> fetchProgress({
    required String address,
    required String token,
    required String selfDeviceId,
  }) async {
    final response = await _metadataRequest(
      '读取阅读进度',
      (cancelToken) => _dio.get<List<int>>(
        'http://$address/sync/progress',
        cancelToken: cancelToken,
        options: Options(
          headers: _headers(token, selfDeviceId),
          responseType: ResponseType.bytes,
        ),
      ),
    );
    if (response.statusCode == 404) {
      throw SyncHttpException('对端不支持读取阅读进度快照', 404);
    }
    _ensureOk(response, '读取阅读进度');
    _ensureMetadataProtocol(response);
    return SyncProtocol.eventsFromJson(_decode(response.data)['events']);
  }

  /// Read all current sequence pages. [since] only filters the result locally;
  /// it is never used as a network cursor, so equal timestamps cannot skip rows.
  Future<List<SyncEvent>> pullEvents({
    required String address,
    required String token,
    required String selfDeviceId,
    DateTime? since,
    int limit = 200,
  }) async {
    final events = <SyncEvent>[];
    final seen = <String>{};
    String? cursor;
    while (true) {
      final page = await pullEventPage(
        address: address,
        token: token,
        selfDeviceId: selfDeviceId,
        cursor: cursor,
        limit: limit,
      );
      final next = page.nextCursor!;
      if (page.hasMore && (next == cursor || !seen.add(next))) {
        throw SyncHttpException('对端事件分页重复，请重试', 500);
      }
      events.addAll(
        page.events.where(
          (event) => since == null || event.timestamp.isAfter(since),
        ),
      );
      if (!page.hasMore) return events;
      cursor = next;
    }
  }

  /// 推送事件到对端（对端逐个应用 + 冲突解决）。
  Future<void> pushEvents({
    required String address,
    required String token,
    required String selfDeviceId,
    required List<SyncEvent> events,
  }) async {
    final body = jsonEncode({'events': SyncProtocol.eventsToJson(events)});
    if (utf8.encode(body).length > SyncEventPage.maxEncodedBytes) {
      throw SyncHttpException('同步事件批次超过 8 MiB', 413);
    }
    final response = await _metadataRequest(
      '推送同步数据',
      (cancelToken) => _dio.post<List<int>>(
        'http://$address/sync/events',
        data: body,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            ..._headers(token, selfDeviceId),
            'content-type': 'application/json',
          },
          responseType: ResponseType.bytes,
        ),
      ),
    );
    _ensureOk(response, '推送事件');
    _ensureMetadataProtocol(response);
  }

  // ---------------- Manifest（Phase 10） ----------------

  /// A slow archive identity check can span several short HTTP requests.
  /// The same query and credentials are presented on every poll. Older peers
  /// ignore the hint and return their normal result on the initial request.
  Future<Map<String, dynamic>> _readWithArchiveProof(
    String action, {
    required String url,
    required Map<String, String> headers,
    required Duration? firstRequestTimeout,
    Map<String, String> query = const {},
  }) async {
    final operation = generateUuidV4();
    final scope = Zone.current[_cancellationKey] as SyncCancellationScope?;
    var polling = false;
    var delayMultiplier = 1;
    while (true) {
      final response = await _cancellableRequest(
        action,
        (cancel) => _dio.get<List<int>>(
          url,
          queryParameters: {
            ...query,
            'operation': operation,
            if (polling) 'poll': '1',
          },
          cancelToken: cancel,
          options: Options(
            // 旧端可能要等整份文件 Hash 完成后才返回响应头；首请求不受
            // Dio 的共享接收超时限制，后续轮询仍由 metadataTimeout 控制。
            receiveTimeout: !polling && firstRequestTimeout == null
                ? Duration.zero
                : null,
            headers: {...headers, SyncProtocol.archiveProofHeader: '1'},
            responseType: ResponseType.bytes,
          ),
        ),
        timeout: polling ? metadataTimeout : firstRequestTimeout,
      );
      if (response.statusCode != 202) {
        _ensureOk(response, action);
        return _decode(response.data);
      }
      _ensureMetadataProtocol(response);
      final receipt = _decode(response.data);
      if (receipt['state'] != 'planning' || receipt['operation'] != operation) {
        throw SyncHttpException('对端返回的文件校验标识无效', 502);
      }
      polling = true;
      final wait = Future<void>.delayed(receivePollInterval * delayMultiplier);
      await (scope?.wait(wait) ?? wait);
      if (delayMultiplier < 5) delayMultiplier++;
    }
  }

  /// 对端漫画库列表
  ///
  /// [includePrivate] 为 true 时携带 [privacyPassword] 请求隐私范围
  /// （scope=privacy），对端校验密码后返回包含隐私漫画的完整列表。
  Future<List<RemoteComicEntry>> fetchLibrary({
    required String address,
    required String token,
    required String selfDeviceId,
    bool includePrivate = false,
    String? privacyPassword,
  }) async {
    final body = await _readWithArchiveProof(
      '读取漫画库',
      url: 'http://$address/sync/library',
      query: {if (includePrivate) 'scope': 'privacy'},
      headers: {
        ..._headers(token, selfDeviceId),
        if (includePrivate) 'x-privacy-password': privacyPassword ?? '',
      },
      firstRequestTimeout: metadataTimeout,
    );
    return [
      if (body['comics'] is List)
        for (final item in body['comics'] as List)
          if (item is Map<String, dynamic>)
            SyncProtocol.remoteComicFromJson(item),
    ];
  }

  /// 让已配对设备从本机拉取一本公开漫画缺少的文件，返回新建任务数。
  Future<int> requestMissingComic({
    required String address,
    required String token,
    required String selfDeviceId,
    required String comicSyncKey,
  }) async {
    final operation = generateUuidV4();
    Future<Response<List<int>>> request({
      bool poll = false,
      bool cancel = false,
    }) => _metadataRequest(
      poll ? '查询对端文件规划' : '请求对端接收漫画',
      (tokenForRequest) => _dio.post<List<int>>(
        'http://$address/sync/library/receive',
        queryParameters: {
          'comic': comicSyncKey,
          'operation': operation,
          if (poll) 'poll': '1',
          if (cancel) 'cancel': '1',
        },
        cancelToken: tokenForRequest,
        options: Options(
          headers: _headers(token, selfDeviceId),
          responseType: ResponseType.bytes,
        ),
      ),
      cancellable: !cancel,
    );

    final scope = Zone.current[_cancellationKey] as SyncCancellationScope?;
    var accepted = false;
    try {
      var response = await request();
      if (response.statusCode == 404) {
        throw SyncHttpException('双向合并漫画需将两台设备更新到支持此功能的版本', 426);
      }
      var delayMultiplier = 1;
      while (response.statusCode == 202) {
        _ensureMetadataProtocol(response);
        final receipt = _decode(response.data);
        if (receipt['state'] != 'planning' ||
            receipt['operation'] != operation) {
          throw SyncHttpException('对端返回的文件规划标识无效', 502);
        }
        accepted = true;
        final pause = Future<void>.delayed(
          receivePollInterval * delayMultiplier,
        );
        await (scope?.wait(pause) ?? pause);
        if (delayMultiplier < 5) delayMultiplier++;
        response = await request(poll: true);
      }
      _ensureOk(response, '请求对端接收漫画');
      _ensureMetadataProtocol(response);
      final created = _decode(response.data)['created'];
      if (created is! int || created < 0) {
        throw SyncHttpException('对端返回的文件任务数无效', 502);
      }
      return created;
    } on SyncCancelledException {
      // Only a peer that acknowledged an operation understands cancellation.
      // An older peer would interpret this POST as a second request to plan.
      if (accepted && scope?.isCancelled == true) {
        unawaited(
          request(
            cancel: true,
          ).then<void>((_) {}, onError: (Object _, StackTrace _) {}),
        );
      }
      rethrow;
    }
  }

  /// 对端漫画 Manifest（隐私漫画需携带 [privacyPassword]）
  Future<ComicManifest> fetchManifest({
    required String address,
    required String token,
    required String selfDeviceId,
    required String comicSyncKey,
    String? privacyPassword,
  }) async {
    final body = await _readWithArchiveProof(
      '读取漫画清单',
      url: 'http://$address/sync/manifest',
      query: {'comic': comicSyncKey},
      headers: {
        ..._headers(token, selfDeviceId),
        if (privacyPassword != null && privacyPassword.isNotEmpty)
          'x-privacy-password': privacyPassword,
      },
      firstRequestTimeout: metadataTimeout,
    );
    return SyncProtocol.manifestFromJson(body);
  }

  /// 查询对端文件 sha256（完整性校验基准）
  Future<String> fetchFileHash({
    required String address,
    required String token,
    required String selfDeviceId,
    required String ref,
    String? privacyPassword,
  }) async {
    final body = await _readWithArchiveProof(
      '计算文件 Hash',
      url: 'http://$address/file/hash',
      query: {'ref': ref},
      headers: {
        ..._headers(token, selfDeviceId),
        if (privacyPassword != null && privacyPassword.isNotEmpty)
          'x-privacy-password': privacyPassword,
      },
      // A legacy peer calculates SHA-256 before sending its first headers.
      firstRequestTimeout: null,
    );
    return body['hash'] as String? ?? '';
  }

  /// 仅在清单声明支持有界抽样时请求。
  Future<ContentSampleHash> fetchFileSampleHash({
    required String address,
    required String token,
    required String selfDeviceId,
    required String ref,
    String? privacyPassword,
  }) async {
    final body = await _readWithArchiveProof(
      '比对压缩包',
      url: 'http://$address/file/hash',
      query: {'ref': ref, 'mode': 'sampled'},
      headers: {
        ..._headers(token, selfDeviceId),
        if (privacyPassword != null && privacyPassword.isNotEmpty)
          'x-privacy-password': privacyPassword,
      },
      firstRequestTimeout: metadataTimeout,
    );
    return (
      hash: body['hash'] as String? ?? '',
      sampled: body['mode'] == 'sample-v1',
    );
  }

  // ---------------- 文件传输（Phase 10 · 流式） ----------------

  /// 流式下载：从 [start] 拉到文件末尾（单次请求，无分片）
  ///
  /// [start] > 0 时携带 `Range: bytes=start-`，对端返回 206 剩余字节流；
  /// 对端忽略 Range 返回 200 时 [DownloadStreamResult.isFullBody] 为 true。
  Future<DownloadStreamResult> downloadStream({
    required String address,
    required String token,
    required String selfDeviceId,
    required String ref,
    String? privacyPassword,
    int start = 0,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get<ResponseBody>(
      'http://$address/file/download',
      queryParameters: {'ref': ref},
      cancelToken: cancelToken,
      options: Options(
        headers: {
          ..._headers(token, selfDeviceId),
          if (privacyPassword != null && privacyPassword.isNotEmpty)
            'x-privacy-password': privacyPassword,
          if (start > 0) 'range': 'bytes=$start-',
        },
        responseType: ResponseType.stream,
      ),
    );
    final status = response.statusCode ?? 0;
    final body = response.data;
    if (status != 200 && status != 206) {
      final errBytes = BytesBuilder(copy: false);
      if (body != null) {
        await for (final chunk in body.stream) {
          errBytes.add(chunk);
        }
      }
      final error = _decode(errBytes.takeBytes());
      if (error['code'] == 'sync_cancelled') {
        throw const SyncCancelledException();
      }
      throw SyncHttpException(
        error['error'] as String? ?? '下载失败（$status）',
        status,
      );
    }

    var total = 0;
    final contentRange = response.headers.value('content-range') ?? '';
    final rangeMatch = RegExp(
      r'bytes\s+\d+-\d+/(\d+)',
    ).firstMatch(contentRange);
    if (rangeMatch != null) {
      total = int.parse(rangeMatch.group(1)!);
    } else {
      final length = response.headers.value('content-length');
      if (length != null) total = int.tryParse(length) ?? 0;
    }
    return DownloadStreamResult(
      statusCode: status,
      totalSize: total,
      bytes: body?.stream ?? const Stream<Uint8List>.empty(),
    );
  }

  /// 查询对端上传 .part 进度（断点续传权威偏移）
  Future<RemoteUploadProgress> fetchUploadOffset({
    required String address,
    required String token,
    required String selfDeviceId,
    required String comicSyncKey,
    required String chapterSortKey,
    required String fileName,
    String? privacyPassword,
  }) async {
    final response = await _dio.get<List<int>>(
      'http://$address/file/upload/offset',
      queryParameters: {
        'comic': comicSyncKey,
        'chapter': chapterSortKey,
        'file': fileName,
      },
      options: Options(
        headers: {
          ..._headers(token, selfDeviceId),
          if (privacyPassword != null && privacyPassword.isNotEmpty)
            'x-privacy-password': privacyPassword,
        },
        responseType: ResponseType.bytes,
      ),
    );
    _ensureOk(response, '查询上传进度');
    final body = _decode(response.data);
    return RemoteUploadProgress(
      offset: (body['offset'] as num?)?.toInt() ?? 0,
      completed: body['completed'] == true,
    );
  }

  /// 流式上传：单次请求推送从 [offset] 到文件末尾的剩余字节
  ///
  /// [body] 为剩余字节流；对端按 `x-offset` 校验并追加落盘。
  Future<void> uploadStream({
    required String address,
    required String token,
    required String selfDeviceId,
    required String comicSyncKey,
    required String chapterSortKey,
    required String fileName,
    String? privacyPassword,
    required int offset,
    required int totalSize,
    required Stream<List<int>> body,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.post<List<int>>(
      'http://$address/file/upload',
      queryParameters: {
        'comic': comicSyncKey,
        'chapter': chapterSortKey,
        'file': fileName,
        'total': totalSize,
      },
      data: body,
      cancelToken: cancelToken,
      options: Options(
        headers: {
          ..._headers(token, selfDeviceId),
          if (privacyPassword != null && privacyPassword.isNotEmpty)
            'x-privacy-password': privacyPassword,
          'x-offset': '$offset',
          'content-type': 'application/octet-stream',
        },
        responseType: ResponseType.bytes,
      ),
    );
    _ensureOk(response, '上传文件');
  }
}

/// 流式下载响应
class DownloadStreamResult {
  const DownloadStreamResult({
    required this.statusCode,
    required this.totalSize,
    required this.bytes,
  });

  final int statusCode;
  final int totalSize;
  final Stream<Uint8List> bytes;

  /// true = 服务器忽略 Range 返回了整个文件（从 0 开始）
  bool get isFullBody => statusCode == 200;
}

/// 对端上传进度（.part 长度 / 是否已完成）
class RemoteUploadProgress {
  const RemoteUploadProgress({required this.offset, required this.completed});

  final int offset;
  final bool completed;
}
