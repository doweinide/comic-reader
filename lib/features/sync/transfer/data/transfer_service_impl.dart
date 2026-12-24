import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../../../core/utils/logger.dart';
import '../../../../core/utils/uuid.dart';
import '../../../../core/utils/wakelock_guard.dart';
import '../../../../platform/platform_file_bridge.dart' show setSyncedFileTime;
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../connectivity/domain/device_connectivity.dart';
import '../../domain/entities/manifest.dart';
import '../../domain/entities/sync_task.dart';
import '../../domain/repositories/device_repository.dart';
import '../../domain/sync_cancellation.dart';
import '../../domain/sync_constants.dart';
import '../../domain/sync_exception.dart';
import '../../identity/data/device_identity_store.dart';
import '../../identity/domain/token_store.dart';
import '../../metadata/data/manifest_builder.dart';
import '../../metadata/data/sync_client.dart';
import '../../metadata/data/sync_event_local_data_source.dart';
import '../domain/transfer_service.dart';
import 'transfer_task_local_data_source.dart';

/// [TransferService] 实现（Phase 10 · 流式传输）
///
/// 流式传输引擎（下载 / 上传共用骨架，不分片）：
/// - 下载：单次 HTTP 请求 + Range 从偏移到末尾，响应体流式写入 .part
/// - 上传：单次 HTTP 请求推送剩余字节流，对端流式追加 .part
/// - 断点续传：下载以 .part 长度为偏移；上传以对端 .part 长度为偏移
/// - ZIP 完整性：下载完成后 sha256 对账（Hash 不符 → 删 .part 重下）
/// - 网络中断：连接级重试（指数退避），从当前 .part 偏移重连续传
/// - 带宽控制：令牌桶限速（maxBytesPerSec）
/// - 地址：经 Connectivity 确认（mDNS candidate 可能过期）
/// - 暂停 / 取消：中断当前流（.part 保留 / 删除）
class TransferServiceImpl implements TransferService {
  TransferServiceImpl(
    this._taskStore,
    this._client,
    this._tokenStore,
    this._deviceRepository,
    this._identityStore, {
    this.ioBufferSize = SyncConstants.transferIoBufferSize,
    this.maxRetries = SyncConstants.transferMaxRetries,
    this.maxBytesPerSec,
    this._connectivity,
    this._eventStore,
    Future<bool> Function()? networkGate,
  }) : _networkAllowed = networkGate;

  final TransferTaskLocalDataSource _taskStore;
  final SyncClient _client;
  final SyncTokenStore _tokenStore;
  final DeviceRepository _deviceRepository;
  final DeviceIdentityStore _identityStore;
  final DeviceConnectivity? _connectivity;
  final SyncEventLocalDataSource? _eventStore;
  final Future<bool> Function()? _networkAllowed;

  /// 流式读写缓冲（字节；只影响写盘粒度与进度上报，不切 HTTP 请求）
  final int ioBufferSize;

  /// 单任务连接级重试上限
  final int maxRetries;

  /// 限速（字节/秒；null = 不限）
  final int? maxBytesPerSec;

  /// 暂停标志（任务 id）
  final _pauseFlags = <String>{};
  final _networkPauses = <String>{};

  /// 取消标志（任务 id）
  final _cancelFlags = <String>{};

  /// 当前进程正在执行的传输任务 id（区分「僵尸 running」）
  final _activeIds = <String>{};

  /// 进行中任务的 Dio CancelToken（暂停 / 取消时立刻断流）
  final _cancelTokens = <String, CancelToken>{};

  // Deliberately session-only: task persistence never contains privacy passwords.
  final _privacyPasswords = <String, String>{};

  /// Called only after a peer has accepted the user's privacy password.
  /// Restarted tasks require an explicit authorization again.
  void authorizePrivacy(String deviceId, String password) {
    if (password.isEmpty) {
      _privacyPasswords.remove(deviceId);
    } else {
      _privacyPasswords[deviceId] = password;
    }
  }

  Future<String?> _privacyPasswordFor(SyncTask task) async {
    final password = _privacyPasswords[task.deviceId];
    if (password == null || !await _taskStore.isPrivateSource(task)) {
      return null;
    }
    return password;
  }

  /// 任务是否在本进程实际执行中
  bool isRunning(String taskId) => _activeIds.contains(taskId);

  /// 每设备剩余下载量（令牌桶时间片）
  DateTime _nextSlot = DateTime.now();

  /// 限速等待（令牌桶：按缓冲字节数预约时间片）
  Future<void> _throttle(int bytes) async {
    final rate = maxBytesPerSec;
    if (rate == null || rate <= 0) return;
    final now = DateTime.now();
    if (_nextSlot.isBefore(now)) _nextSlot = now;
    final durationMicros = (bytes / rate * 1e6).round();
    _nextSlot = _nextSlot.add(Duration(microseconds: durationMicros));
    final wait = _nextSlot.difference(now);
    if (wait.isNegative) return;
    await Future<void>.delayed(wait);
  }

  Future<void> _ensureNetworkAllowed() async {
    final gate = _networkAllowed;
    if (gate == null) return;
    var allowed = false;
    try {
      allowed = await gate();
    } catch (_) {
      throw _ConnectionUnavailable('无法确认当前网络，已暂停文件传输');
    }
    if (!allowed) {
      throw _ConnectionUnavailable('当前网络不满足同步条件');
    }
  }

  /// 解析对端地址：有 Connectivity 时必须等待有效确认，仓库地址仅作候选。
  Future<(String, String)?> _peer(String deviceId) async {
    final token = await _tokenStore.read(deviceId);
    if (token == null) throw SyncHttpException('设备无访问令牌，请重新配对', 403);

    final device = await _deviceRepository.getDevice(deviceId);
    String? address = device?.address;

    final connectivity = _connectivity;
    if (connectivity != null) {
      address = connectivity.of(deviceId) == null
          ? await connectivity.probe(deviceId, candidateAddress: address)
          : await connectivity.resolveAddress(deviceId);
    }
    if (address == null || address.isEmpty) return null;
    return (address, token);
  }

  // ---------------- 契约 ----------------

  @override
  Stream<TransferProgress> transfer(SyncTask task) {
    final controller = StreamController<TransferProgress>();
    controller.onListen = () {
      unawaited(
        _client.withMetadataSession(
          generateUuidV4(),
          () => _runTransfer(task, controller),
        ),
      );
    };
    return controller.stream;
  }

  Future<void> _runTransfer(
    SyncTask task,
    StreamController<TransferProgress> controller,
  ) async {
    final stored = await _taskStore.getById(task.id);
    if (stored == null ||
        stored.state == SyncTaskState.paused ||
        stored.state == SyncTaskState.canceled ||
        stored.state == SyncTaskState.completed ||
        stored.state == SyncTaskState.merging) {
      await controller.close();
      return;
    }
    final updated = task.copyWith(
      state: SyncTaskState.running,
      clearError: true,
    );
    await _taskStore.update(updated);
    var current = updated;
    _activeIds.add(task.id);
    final cancelToken = CancelToken();
    _cancelTokens[task.id] = cancelToken;
    // 传输 / 校验期间手机不息屏
    await WakelockGuard.acquire();

    void report(int transferred, int total) {
      if (!controller.isClosed) {
        controller.add(
          TransferProgress(
            taskId: task.id,
            transferredBytes: transferred,
            totalBytes: total,
          ),
        );
      }
    }

    try {
      // _peer / 下载 / 上传 的任何异常都必须落库为 failed，
      // 否则任务会永远停在 running（UI 一直「传输中」）。
      try {
        final peer = await _peer(task.deviceId);
        if (peer == null) {
          throw _ConnectionUnavailable('设备离线');
        }
        final (address, token) = peer;

        if (task.direction == TransferDirection.upload) {
          current = await _runUpload(
            current,
            address,
            token,
            cancelToken,
            report,
          );
        } else {
          current = await _runDownload(
            current,
            address,
            token,
            cancelToken,
            report,
          );
        }
      } on SyncCancelledException {
        final latest = await _taskStore.getById(task.id);
        if (latest != null && latest.state != SyncTaskState.canceled) {
          await _taskStore.update(latest.copyWith(state: SyncTaskState.paused));
        }
        return;
      } on _PausedException {
        final latest = await _taskStore.getById(task.id) ?? current;
        final network = _networkPauses.remove(task.id);
        await _taskStore.update(
          latest.copyWith(
            state: SyncTaskState.paused,
            error: network ? SyncTask.waitingForConnection : null,
            clearError: !network,
          ),
        );
        return; // 暂停：保留进度，静默结束流
      } on _CanceledException {
        await _deletePart(task.targetPath);
        await _taskStore.update(
          current.copyWith(state: SyncTaskState.canceled, transferredBytes: 0),
        );
        return;
      } catch (e, s) {
        AppLogger.w('传输失败（${task.fileName}）', e, s);
        // 可能仍是 running（_peer 抛错时 inner catch 未覆盖）：强制 failed
        if (current.state != SyncTaskState.completed) {
          final latest = await _taskStore.getById(task.id) ?? current;
          final interrupted = _isConnectionFailure(e);
          await _taskStore.update(
            latest.copyWith(
              state: interrupted ? SyncTaskState.paused : SyncTaskState.failed,
              error: interrupted
                  ? SyncTask.waitingForConnection
                  : friendlyTransferError(e),
            ),
          );
        }
        if (!controller.isClosed) {
          controller.addError(e);
        }
        return;
      }

      if (current.state == SyncTaskState.completed) {
        _pauseFlags.remove(task.id);
        _cancelFlags.remove(task.id);
        report(current.transferredBytes, current.totalBytes);
      }
    } finally {
      _activeIds.remove(task.id);
      _cancelTokens.remove(task.id);
      await WakelockGuard.release();
      if (!controller.isClosed) {
        await controller.close();
      }
    }
  }

  @override
  Future<void> pause(String taskId, {bool networkInterrupted = false}) async {
    if (networkInterrupted) {
      if (_pauseFlags.contains(taskId) && !_networkPauses.contains(taskId)) {
        return;
      }
      _networkPauses.add(taskId);
    } else {
      _networkPauses.remove(taskId);
    }
    _pauseFlags.add(taskId);
    _cancelTokens[taskId]?.cancel('paused');
    // 传输通道仍在跑（含校验）→ 由流内标志落地；否则直接改库
    if (isRunning(taskId)) return;
    final task = await _taskStore.getById(taskId);
    if (task != null &&
        task.state != SyncTaskState.running &&
        task.state != SyncTaskState.verifying &&
        task.state != SyncTaskState.merging &&
        task.state != SyncTaskState.completed) {
      await _taskStore.update(
        task.copyWith(
          state: SyncTaskState.paused,
          error: networkInterrupted ? SyncTask.waitingForConnection : null,
          clearError: !networkInterrupted,
        ),
      );
    }
  }

  @override
  Future<void> resume(String taskId, {bool onlyIfNetworkPaused = false}) async {
    final task = await _taskStore.getById(taskId);
    if (onlyIfNetworkPaused &&
        (task?.error != SyncTask.waitingForConnection ||
            (_pauseFlags.contains(taskId) &&
                !_networkPauses.contains(taskId)))) {
      return;
    }
    _pauseFlags.remove(taskId);
    _networkPauses.remove(taskId);
    _cancelFlags.remove(taskId);
    if (task != null &&
        (task.state == SyncTaskState.paused ||
            task.state == SyncTaskState.failed)) {
      await _taskStore.update(
        task.copyWith(state: SyncTaskState.pending, clearError: true),
      );
    }
  }

  @override
  Future<void> cancel(String taskId) async {
    _cancelFlags.add(taskId);
    _cancelTokens[taskId]?.cancel('canceled');
    // 传输中（含校验）：只置标志，由流内收尾删 .part，避免边校验边删
    if (isRunning(taskId)) return;
    final task = await _taskStore.getById(taskId);
    if (task != null &&
        task.state != SyncTaskState.running &&
        task.state != SyncTaskState.verifying &&
        task.state != SyncTaskState.completed) {
      await _deletePart(task.targetPath);
      await _taskStore.update(
        task.copyWith(
          state: SyncTaskState.canceled,
          transferredBytes: 0,
          clearError: true,
        ),
      );
    }
  }

  // ---------------- 下载（流式 + Range 续传） ----------------

  Future<SyncTask> _runDownload(
    SyncTask task,
    String address,
    String token,
    CancelToken cancelToken,
    void Function(int, int) report,
  ) async {
    final selfDeviceId = await _selfDeviceId();
    final partFile = File('${task.targetPath}.part');
    await partFile.parent.create(recursive: true);

    var totalBytes = task.totalBytes;
    var current = task;

    Object lastError = StateError('下载失败');
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      _checkFlags(task.id);

      // 断点续传：以 .part 长度为偏移；超过总大小则重下
      var offset = 0;
      if (await partFile.exists()) {
        offset = await partFile.length();
        if (totalBytes > 0 && offset > totalBytes) {
          await _deletePart(task.targetPath);
          offset = 0;
        }
      }

      // 已有完整 .part：直接进入校验 / 转正
      if (totalBytes > 0 && offset >= totalBytes) {
        current = current.copyWith(
          totalBytes: totalBytes,
          transferredBytes: totalBytes,
          progress: 1,
        );
        await _taskStore.update(current);
        report(totalBytes, totalBytes);
        break;
      }

      try {
        await _ensureNetworkAllowed();
        _checkFlags(task.id);
        final streamResult = await _client.downloadStream(
          address: address,
          token: token,
          selfDeviceId: selfDeviceId,
          ref: task.remoteRef,
          privacyPassword: await _privacyPasswordFor(task),
          start: offset,
          cancelToken: cancelToken,
        );

        if (streamResult.totalSize > 0) {
          totalBytes = streamResult.totalSize;
          current = current.copyWith(totalBytes: totalBytes);
          await _taskStore.update(current);
        }

        // 服务器忽略 Range：整文件从 0 重写
        final truncate = streamResult.isFullBody;
        if (truncate) offset = 0;

        var raf = await partFile.open(
          mode: truncate ? FileMode.write : FileMode.append,
        );
        var lastPersist = DateTime.fromMillisecondsSinceEpoch(0);
        try {
          await for (final bytes in streamResult.bytes) {
            _checkFlags(task.id);
            await raf.writeFrom(bytes);
            offset += bytes.length;
            await _throttle(bytes.length);

            final now = DateTime.now();
            final finished = totalBytes > 0 && offset >= totalBytes;
            if (finished || now.difference(lastPersist).inMilliseconds >= 300) {
              current = current.copyWith(
                totalBytes: totalBytes,
                transferredBytes: offset,
                progress: totalBytes > 0 ? offset / totalBytes : 0,
              );
              await _taskStore.update(current);
              report(offset, totalBytes);
              lastPersist = now;
            }
          }
        } finally {
          try {
            await raf.close();
          } catch (_) {}
        }

        if (totalBytes > 0 && offset < totalBytes) {
          throw SocketException('连接提前中断（$offset / $totalBytes）');
        }
        if (totalBytes <= 0) {
          totalBytes = offset;
          current = current.copyWith(totalBytes: totalBytes);
        }

        current = current.copyWith(
          totalBytes: totalBytes,
          transferredBytes: offset,
          progress: totalBytes > 0 ? offset / totalBytes : 1,
        );
        await _taskStore.update(current);
        report(offset, totalBytes);
        break; // 流接收完整，进入校验
      } on SyncCancelledException {
        rethrow;
      } on _PausedException {
        rethrow;
      } on _CanceledException {
        rethrow;
      } on SyncHttpException catch (e) {
        lastError = e;
        // 416：.part 偏移超出远端文件（远端已变更）→ 清进度后重试
        if (e.statusCode == 416) {
          await _deletePart(task.targetPath);
        } else if (_isNonRetryable(e)) {
          rethrow;
        }
      } on DioException catch (e) {
        lastError = e;
        final pausedOrCanceled = await _mapCancel(e, task.id);
        if (pausedOrCanceled != null) throw pausedOrCanceled;
      } catch (e) {
        lastError = e;
      }

      if (attempt < maxRetries) {
        await Future<void>.delayed(
          SyncConstants.transferRetryBackoff * (1 << attempt),
        );
      } else {
        throw lastError;
      }
    }

    // 字节已齐：进入校验态，再校验 ZIP 或转正普通图片。
    _checkFlags(task.id);
    current = current.copyWith(
      state: SyncTaskState.verifying,
      totalBytes: totalBytes,
      transferredBytes: totalBytes,
      progress: 1,
    );
    await _taskStore.update(current);
    report(totalBytes, totalBytes);

    if (_isArchiveFile(task.fileName) ||
        ComicFileRules.isComicInfoName(task.fileName)) {
      // 压缩包完整性校验：图片页依靠字节数与 HTTP 传输校验。
      await _ensureNetworkAllowed();
      _checkFlags(task.id);
      final password = task.fileHash == null
          ? await _privacyPasswordFor(task)
          : null;
      final verification = SyncCancellationScope();
      unawaited(cancelToken.whenCancel.then((_) => verification.cancel()));
      final List<String> hashes;
      try {
        hashes = await _client.withCancellation(
          verification,
          () => Future.wait([
            task.fileHash == null
                ? _client.fetchFileHash(
                    address: address,
                    token: token,
                    selfDeviceId: selfDeviceId,
                    ref: task.remoteRef,
                    privacyPassword: password,
                  )
                : Future.value(task.fileHash!),
            ManifestBuilder.hashFile(
              partFile,
              check: verification.throwIfCancelled,
            ),
          ]),
        );
      } on SyncCancelledException {
        _checkFlags(task.id);
        rethrow;
      }
      _checkFlags(task.id);
      if (FileManifestEntry.requireSha256(hashes.first) != hashes.last) {
        await _deletePart(task.targetPath);
        throw StateError(
          _isArchiveFile(task.fileName)
              ? '压缩包完整性校验失败，已删除损坏文件'
              : 'ComicInfo.xml 完整性校验失败，已删除损坏文件',
        );
      }
    } else if (await partFile.length() != totalBytes) {
      await _deletePart(task.targetPath);
      throw StateError('图片文件长度校验失败，已删除不完整文件');
    }

    _checkFlags(task.id);

    // .part → 最终文件（保留远端 mtime，保证幂等比对）
    await partFile.rename(task.targetPath);
    if (task.remoteMtimeMs > 0) {
      try {
        await setSyncedFileTime(
          File(task.targetPath),
          DateTime.fromMillisecondsSinceEpoch(task.remoteMtimeMs),
        );
      } catch (_) {} // 部分平台不允许改 mtime，忽略
    }
    final done = current.copyWith(
      state: SyncTaskState.completed,
      totalBytes: totalBytes,
      transferredBytes: totalBytes,
      progress: 1,
      clearError: true,
    );
    await _taskStore.update(done);
    await _onTransferSucceeded(task.deviceId, address);
    return done;
  }

  static bool _isArchiveFile(String name) {
    return ComicFileRules.isArchivePath(name);
  }

  /// 传输成功 = 对端可达：确认在线 + 清掉进度同步上的陈旧错误，
  /// 避免传输挤占带宽时探测失败留下的「连接超时」一直挂在 UI 上。
  Future<void> _onTransferSucceeded(String deviceId, String address) async {
    if (address.isNotEmpty) {
      _connectivity?.confirmReachable(deviceId, address);
    }
    try {
      await _eventStore?.clearError(deviceId);
    } catch (_) {}
  }

  // ---------------- 上传（流式 + 对端 .part 续传） ----------------

  Future<SyncTask> _runUpload(
    SyncTask task,
    String address,
    String token,
    CancelToken cancelToken,
    void Function(int, int) report,
  ) async {
    final selfDeviceId = await _selfDeviceId();
    final sourceFile = File(task.targetPath);
    if (!await sourceFile.exists()) {
      throw StateError('本地文件不存在：${task.targetPath}');
    }
    final totalBytes = await sourceFile.length();
    var current = task.copyWith(totalBytes: totalBytes);
    await _taskStore.update(current);
    report(task.transferredBytes.clamp(0, totalBytes), totalBytes);

    if (totalBytes == 0) {
      final done = current.copyWith(
        state: SyncTaskState.completed,
        transferredBytes: 0,
        progress: 1,
        clearError: true,
      );
      await _taskStore.update(done);
      await _onTransferSucceeded(task.deviceId, address);
      return done;
    }

    Object lastError = StateError('上传失败');
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      _checkFlags(task.id);
      try {
        await _ensureNetworkAllowed();
        _checkFlags(task.id);
        // 权威续传偏移 = 对端 .part 长度
        var offset = 0;
        try {
          final remote = await _client.fetchUploadOffset(
            address: address,
            token: token,
            selfDeviceId: selfDeviceId,
            comicSyncKey: task.comicSyncKey,
            chapterSortKey: task.chapterSortKey,
            fileName: task.fileName,
            privacyPassword: await _privacyPasswordFor(task),
          );
          if (remote.completed) {
            current = current.copyWith(
              transferredBytes: totalBytes,
              progress: 1,
            );
            await _taskStore.update(current);
            report(totalBytes, totalBytes);
            final done = current.copyWith(
              state: SyncTaskState.completed,
              clearError: true,
            );
            await _taskStore.update(done);
            return done;
          }
          offset = remote.offset.clamp(0, totalBytes);
        } catch (_) {
          // 旧对端无 offset 接口：回退本地已记录进度
          offset = task.transferredBytes.clamp(0, totalBytes);
        }

        if (offset >= totalBytes) {
          final done = current.copyWith(
            state: SyncTaskState.completed,
            transferredBytes: totalBytes,
            progress: 1,
            clearError: true,
          );
          await _taskStore.update(done);
          report(totalBytes, totalBytes);
          return done;
        }

        current = current.copyWith(transferredBytes: offset);
        await _taskStore.update(current);
        report(offset, totalBytes);

        await _ensureNetworkAllowed();
        _checkFlags(task.id);
        await _client.uploadStream(
          address: address,
          token: token,
          selfDeviceId: selfDeviceId,
          comicSyncKey: task.comicSyncKey,
          chapterSortKey: task.chapterSortKey,
          fileName: task.fileName,
          privacyPassword: await _privacyPasswordFor(task),
          offset: offset,
          totalSize: totalBytes,
          body: _trackedUploadBody(
            sourceFile: sourceFile,
            startOffset: offset,
            totalBytes: totalBytes,
            taskId: task.id,
            onProgress: (transferred) {
              current = current.copyWith(
                transferredBytes: transferred,
                progress: totalBytes > 0 ? transferred / totalBytes : 1,
              );
              report(transferred, totalBytes);
            },
            persist: (transferred) async {
              current = current.copyWith(
                transferredBytes: transferred,
                progress: totalBytes > 0 ? transferred / totalBytes : 1,
              );
              await _taskStore.update(current);
            },
          ),
          cancelToken: cancelToken,
        );

        current = current.copyWith(transferredBytes: totalBytes, progress: 1);
        await _taskStore.update(current);
        report(totalBytes, totalBytes);

        final done = current.copyWith(
          state: SyncTaskState.completed,
          clearError: true,
        );
        await _taskStore.update(done);
        await _onTransferSucceeded(task.deviceId, address);
        return done;
      } on SyncCancelledException {
        rethrow;
      } on _PausedException {
        rethrow;
      } on _CanceledException {
        rethrow;
      } on SyncHttpException catch (e) {
        lastError = e;
        // 409 = 偏移不一致：下一轮重新查询对端 offset，可恢复
        if (_isNonRetryable(e) && e.statusCode != 409) rethrow;
      } on DioException catch (e) {
        lastError = e;
        final pausedOrCanceled = await _mapCancel(e, task.id);
        if (pausedOrCanceled != null) throw pausedOrCanceled;
      } catch (e) {
        if (e is _PausedException || e is _CanceledException) rethrow;
        if (_cancelFlags.remove(task.id)) throw const _CanceledException();
        if (_pauseFlags.contains(task.id)) {
          _pauseFlags.remove(task.id);
          throw const _PausedException();
        }
        lastError = e;
      }

      if (attempt < maxRetries) {
        await Future<void>.delayed(
          SyncConstants.transferRetryBackoff * (1 << attempt),
        );
      } else {
        throw lastError;
      }
    }
    throw lastError;
  }

  /// 上传请求体：从 [startOffset] 流式读本地文件，边读边报进度 / 落库
  Stream<List<int>> _trackedUploadBody({
    required File sourceFile,
    required int startOffset,
    required int totalBytes,
    required String taskId,
    required void Function(int transferred) onProgress,
    required Future<void> Function(int transferred) persist,
  }) async* {
    var transferred = startOffset;
    var lastPersist = DateTime.fromMillisecondsSinceEpoch(0);
    final raf = await sourceFile.open();
    try {
      await raf.setPosition(startOffset);
      while (transferred < totalBytes) {
        _checkFlags(taskId);
        final remaining = totalBytes - transferred;
        final toRead = remaining < ioBufferSize ? remaining : ioBufferSize;
        final bytes = await raf.read(toRead);
        if (bytes.isEmpty) break;
        transferred += bytes.length;

        final now = DateTime.now();
        final finished = transferred >= totalBytes;
        if (finished || now.difference(lastPersist).inMilliseconds >= 300) {
          onProgress(transferred);
          await persist(transferred);
          lastPersist = now;
        }
        yield bytes;
      }
    } finally {
      try {
        await raf.close();
      } catch (_) {}
    }
  }

  // ---------------- 内部工具 ----------------

  Future<String> _selfDeviceId() async =>
      _selfDeviceIdCache ??= (await _identityStore.load()).deviceId;

  String? _selfDeviceIdCache;

  void _checkFlags(String taskId) {
    if (_cancelFlags.remove(taskId)) throw const _CanceledException();
    if (_pauseFlags.contains(taskId)) {
      _pauseFlags.remove(taskId);
      throw const _PausedException();
    }
  }

  /// Dio 取消 → 暂停 / 取消信号；非取消返回 null
  Future<Object?> _mapCancel(DioException e, String taskId) async {
    if (e.type != DioExceptionType.cancel) return null;
    if (_cancelFlags.remove(taskId)) return const _CanceledException();
    if (_pauseFlags.remove(taskId)) return const _PausedException();
    // CancelToken 被外部取消但无业务标志：按取消处理
    return const _CanceledException();
  }

  /// 4xx（鉴权 / 不存在 / 参数错误）是确定性失败，重试只会拖成
  /// 「一直显示传输中」，直接抛出让任务尽快落库为 failed。
  static bool _isNonRetryable(Object e) {
    if (e is SyncHttpException) {
      final code = e.statusCode;
      return code >= 400 && code < 500;
    }
    return false;
  }

  static bool _isConnectionFailure(Object error) {
    if (error is _ConnectionUnavailable ||
        error is SocketException ||
        error is HttpException ||
        error is TimeoutException) {
      return true;
    }
    if (error is SyncHttpException) {
      return const {0, 408, 503, 504}.contains(error.statusCode);
    }
    return error is DioException &&
        (error.error is SocketException ||
            error.error is HttpException ||
            const {
              DioExceptionType.connectionError,
              DioExceptionType.connectionTimeout,
              DioExceptionType.sendTimeout,
              DioExceptionType.receiveTimeout,
            }.contains(error.type));
  }

  Future<void> _deletePart(String targetPath) async {
    final partFile = File('$targetPath.part');
    if (await partFile.exists()) {
      try {
        await partFile.delete();
      } catch (_) {}
    }
  }
}

class _ConnectionUnavailable extends StateError {
  _ConnectionUnavailable(super.message);
}

/// 暂停信号（流内静默处理）
class _PausedException implements Exception {
  const _PausedException();
}

/// 取消信号（流内静默处理）
class _CanceledException implements Exception {
  const _CanceledException();
}

/// 传输错误的用户可读描述（任务列表 error 字段展示用）
String friendlyTransferError(Object e) {
  if (e is DioException) {
    return switch (e.type) {
      DioExceptionType.cancel => '传输已中断',
      DioExceptionType.connectionTimeout =>
        '连接超时：对端忙碌或网络拥塞，请稍后重试（传输中请双方保持亮屏与同一 Wi-Fi）',
      DioExceptionType.receiveTimeout => '响应超时：网络不稳定或对端忙碌',
      DioExceptionType.connectionError => '无法连接对端：设备离线或不在同一网络',
      _ => '网络错误（${e.type.name}）',
    };
  }
  return '$e';
}
