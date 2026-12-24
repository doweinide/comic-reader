import 'dart:async';

import '../../../core/utils/logger.dart';
import '../domain/entities/sync_round.dart';
import '../domain/sync_activity_reporter.dart';
import '../domain/entities/device.dart';
import '../domain/entities/sync_activity.dart';
import '../domain/entities/sync_selection.dart';
import '../domain/sync_cancellation.dart';
import '../domain/sync_exception.dart';
import '../metadata/domain/sync_service.dart';
import '../transfer/domain/file_sync_service.dart';

class LibraryMergeResult {
  const LibraryMergeResult({
    required this.createdTasks,
    required this.failedDevices,
    this.fileSyncStopped = false,
    this.resumedTasks = 0,
  });

  final int createdTasks;
  final List<String> failedDevices;
  final int resumedTasks;
  final bool fileSyncStopped;
}

/// Owns the merge beyond any one page's lifetime. File task creation is followed
/// immediately by a background drain, so later peers cannot hold up ready files.
class LibraryMergeService {
  LibraryMergeService({
    required this._metadata,
    required this._files,
    required this._activities,
    this._selection,
    this.rounds,
  });

  final SyncRounds? rounds;
  final SyncService _metadata;
  final FileSyncService _files;
  final SyncActivityReporter _activities;
  final SyncSelection Function()? _selection;
  Future<LibraryMergeResult>? _inFlight;
  Set<String> _activePeers = const {};
  SyncCancellationScope? _cancellation;

  Future<LibraryMergeResult> merge(List<Device> devices) {
    if (_inFlight != null) return _inFlight!;
    final cancellation = SyncCancellationScope();
    _cancellation = cancellation;
    final selection = _selection?.call() ?? const SyncSelection();
    final targets = List<Device>.unmodifiable(devices);
    _activePeers = targets.map((device) => device.deviceId).toSet();
    Future<LibraryMergeResult> work(SyncRoundRun? run) => _merge(
      targets,
      selection: selection,
      cancellation: cancellation,
      round: run,
    );
    final coordinator = rounds;
    return _inFlight =
        (coordinator == null || selection.isEmpty
                ? work(null)
                : coordinator.run(
                    _activePeers.toList(),
                    selection.comicFiles
                        ? SyncRoundPhase.files
                        : SyncRoundPhase.metadata,
                    work,
                  ))
            .whenComplete(() {
              _inFlight = null;
              _activePeers = const {};
              _cancellation = null;
            });
  }

  /// A newly paired device may arrive while another round is still running.
  /// Recheck its pairing before starting its own round.
  Future<void> syncNewPairing(
    String deviceId,
    Future<Device?> Function() resolvePeer,
  ) async {
    while (true) {
      final active = _inFlight;
      if (active != null) {
        if (_activePeers.contains(deviceId)) return;
        try {
          await active;
        } on SyncCancelledException {
          return;
        } catch (_) {
          // The previous round has already recorded its failure.
        }
        continue;
      }
      final peer = await resolvePeer();
      if (peer == null) return;
      if (_inFlight != null) continue;
      await merge([peer]);
      return;
    }
  }

  /// Stop this merge and its current requests. Completed data and file parts
  /// remain available for a later explicit synchronization.
  Future<void> cancel({bool interrupted = false}) async {
    final cancellation = _cancellation;
    if (cancellation == null) return;
    cancellation.cancel();
    await Future.wait([
      _metadata.cancelSync(),
      _files.cancelSync(interrupted: interrupted),
    ]);
  }

  Future<LibraryMergeResult> _merge(
    List<Device> devices, {
    required SyncSelection selection,
    required SyncCancellationScope cancellation,
    required SyncRoundRun? round,
  }) async {
    if (selection.isEmpty) {
      return const LibraryMergeResult(createdTasks: 0, failedDevices: []);
    }
    final activityId = _activities.start(
      kind: SyncActivityKind.merge,
      phase: selection.comicFiles
          ? SyncActivityPhase.planningFiles
          : SyncActivityPhase.pulling,
      detail: selection.comicFiles ? '检查漫画清单和内容差异' : '同步所选阅读数据',
    );
    var created = 0;
    var resumed = 0;
    var fileSyncStopped = false;
    bool canSyncFiles() {
      if (!selection.comicFiles) return false;
      final enabled = _selection?.call().comicFiles ?? true;
      if (!enabled) fileSyncStopped = true;
      return enabled;
    }

    final failed = <String>[];
    try {
      cancellation.throwIfCancelled();
      final fileCounts = <String, int>{};
      final failedPlans = <String>{};
      for (final device in devices) {
        cancellation.throwIfCancelled();
        if (!canSyncFiles()) continue;
        round?.set(device.deviceId, SyncRoundPhase.files);
        _activities.update(
          activityId,
          phase: SyncActivityPhase.planningFiles,
          deviceName: device.name,
          fileCount: created,
          detail: '正在检查「${device.name}」的漫画文件',
        );
        final planId = _activities.start(
          kind: SyncActivityKind.filePlanning,
          phase: SyncActivityPhase.planningFiles,
          deviceId: device.deviceId,
          deviceName: device.name,
          detail: '检查漫画清单和内容差异',
        );
        try {
          var continuing = 0;
          try {
            continuing = await cancellation.wait(
              _files.resumePeerTransfers(
                device.deviceId,
                includePaused: true,
                notifyPeer: true,
              ),
            );
          } on SyncHttpException catch (error, stack) {
            // A lost round announcement can reject a resume for that round.
            // The authenticated catalog and new task planning remain usable.
            if (error.statusCode != 409 && !error.isOffline) rethrow;
            AppLogger.w('无法接续上一轮漫画文件任务', error, stack);
          }
          cancellation.throwIfCancelled();
          resumed += continuing;
          if (!canSyncFiles()) {
            _activities.complete(planId, detail: '漫画文件同步已停止');
            continue;
          }
          final count = await cancellation.wait(
            _files.planSync(peer: device, strategy: FileSyncStrategy.allComics),
          );
          cancellation.throwIfCancelled();
          created += count;
          fileCounts[device.deviceId] = count;
          final startFiles = canSyncFiles();
          _activities.complete(
            planId,
            fileCount: count,
            detail: !startFiles
                ? (count == 0 ? '漫画文件同步已停止' : '已创建 $count 个文件任务，等待恢复漫画文件同步')
                : count == 0
                ? (continuing > 0 ? '已接续 $continuing 个文件任务' : '漫画文件无需更新')
                : '已创建 $count 个文件任务，后台传输',
          );
          _activities.update(activityId, fileCount: created);
          if (count > 0 && startFiles) unawaited(_runPending());
        } on SyncCancelledException {
          _activities.cancel(planId);
          rethrow;
        } catch (error) {
          if (error is SyncHttpException &&
              error.statusCode == 403 &&
              error.message.contains('未启用漫画文件同步') &&
              selection.hasMetadata) {
            fileSyncStopped = true;
            _activities.complete(planId, detail: '对端仅同步阅读数据');
            continue;
          }
          failedPlans.add(device.deviceId);
          failed.add(device.name);
          if (error is PartialFilePlanException) {
            created += error.createdTasks;
            canSyncFiles();
            _activities.update(planId, fileCount: error.createdTasks);
            _activities.update(activityId, fileCount: created);
          }
          round?.set(
            device.deviceId,
            SyncRoundPhase.filesFailed,
            error: error,
            files: error is PartialFilePlanException ? error.createdTasks : 0,
          );
          _activities.fail(planId, error);
        }
      }
      final ready = devices
          .where((device) => !failedPlans.contains(device.deviceId))
          .toList();
      var metadataFailures = const <String>[];
      if (selection.hasMetadata && ready.isNotEmpty) {
        cancellation.throwIfCancelled();
        final current = _selection?.call() ?? selection;
        if (selection.copyWith(comicFiles: current.comicFiles) != current) {
          throw StateError('同步内容已更改，请重新同步');
        }
        for (final device in ready) {
          round?.set(
            device.deviceId,
            SyncRoundPhase.metadata,
            files: fileCounts[device.deviceId] ?? 0,
          );
        }
        _activities.update(
          activityId,
          phase: SyncActivityPhase.pulling,
          detail: '同步所选阅读数据',
        );
        metadataFailures = await cancellation.wait(
          _metadata.mergeWithDevices([
            for (final device in ready) device.deviceId,
          ]),
        );
        cancellation.throwIfCancelled();
      }
      for (final device in ready) {
        final failedMetadata = metadataFailures.contains(device.deviceId);
        if (failedMetadata) failed.add(device.name);
        round?.set(
          device.deviceId,
          failedMetadata
              ? SyncRoundPhase.metadataFailed
              : SyncRoundPhase.completed,
          files: fileCounts[device.deviceId] ?? 0,
        );
      }
      if (selection.comicFiles) canSyncFiles();
      final stoppedDetail = created > 0
          ? '漫画文件同步已停止，保留已创建的 $created 个文件任务'
          : '漫画文件同步已停止';
      final detail = fileSyncStopped
          ? '${selection.hasMetadata ? '所选阅读数据同步已结束，' : ''}$stoppedDetail'
          : !selection.comicFiles
          ? '所选阅读数据已同步'
          : created > 0
          ? '${selection.hasMetadata ? '所选阅读数据已同步，' : ''}新建 $created 个文件任务，后台传输'
          : resumed > 0
          ? '已接续 $resumed 个文件任务，后台传输'
          : selection.hasMetadata
          ? '所选阅读数据已同步，漫画文件无需更新'
          : '漫画文件无需更新';
      if (failed.isEmpty) {
        _activities.complete(activityId, fileCount: created, detail: detail);
      } else {
        _activities.update(
          activityId,
          fileCount: created,
          detail: fileSyncStopped
              ? stoppedDetail
              : !selection.comicFiles
              ? '部分所选阅读数据未同步'
              : created > 0
              ? '已新建 $created 个文件任务，后台传输'
              : '未新建文件任务',
        );
        _activities.fail(activityId, '${failed.join('、')}同步失败，可重试');
      }
      return LibraryMergeResult(
        createdTasks: created,
        resumedTasks: resumed,
        failedDevices: List<String>.unmodifiable(failed),
        fileSyncStopped: fileSyncStopped,
      );
    } on SyncCancelledException {
      _activities.cancel(activityId);
      rethrow;
    } catch (error) {
      _activities.update(activityId, fileCount: created);
      _activities.fail(activityId, error);
      rethrow;
    }
  }

  Future<void> _runPending() async {
    try {
      await _files.runPending();
    } catch (error, stack) {
      // Per-file failures retain the file service's task state; a drain-level
      // failure must never escape an intentionally detached background call.
      AppLogger.w('合并文件任务执行失败', error, stack);
    }
  }
}
