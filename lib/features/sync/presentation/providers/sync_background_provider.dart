import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/logger.dart';
import '../../../../platform/sync_background_bridge.dart';
import '../../domain/entities/sync_task.dart';
import 'sync_progress_provider.dart';
import 'sync_providers.dart';

/// Keep system progress attached to the app, including the receiving device
/// and the time after the sync page has been closed.
final syncBackgroundAutoStartProvider = Provider<void>((ref) {
  final bridge = ref.watch(syncBackgroundBridgeProvider);
  if (!bridge.enabled) return;
  final coordinator = SyncBackgroundCoordinator(bridge);
  final activities = ref.watch(syncActivityStoreProvider);
  final files = ref.watch(syncFileProgressStoreProvider);
  Future<void>? expiry;
  var disposed = false;
  final lifecycle = AppLifecycleListener(
    onResume: () async {
      coordinator.resume();
      final pending = expiry;
      if (pending == null) return;
      try {
        await pending;
        if (disposed || !identical(expiry, pending)) return;
        expiry = null;
        final paused = await ref.read(transferTaskStoreProvider).getByStates({
          SyncTaskState.paused,
          SyncTaskState.running,
          SyncTaskState.verifying,
        });
        if (disposed) return;
        final scheduler = ref.read(syncSchedulerProvider);
        final service = ref.read(fileSyncServiceProvider);
        for (final peer
            in paused
                .where(
                  (task) =>
                      task.isInFlight ||
                      task.error == SyncTask.waitingForConnection,
                )
                .map((task) => task.deviceId)
                .toSet()) {
          scheduler.resumeSync(peer);
          await service.resumePeerTransfers(peer);
        }
      } catch (error, stack) {
        AppLogger.w('回到前台后续传失败', error, stack);
      }
    },
  );
  bridge.setExpirationHandler(() async {
    if (!coordinator.expire()) return;
    try {
      await (expiry = ref.read(cancelSynchronizationProvider)(
        interrupted: true,
      ));
    } catch (error, stack) {
      expiry = null;
      AppLogger.w('系统后台时间到期，暂停同步失败', error, stack);
    }
  });
  // A suspended Flutter view doesn't schedule frames. Listen to the workers
  // directly so notification updates don't depend on a widget/provider rebuild.
  final metadataUpdates = activities.watch().listen(
    (rows) => coordinator.show(
      currentSyncProgress(rows, files.latest, files.updatedAt),
    ),
  );
  final fileUpdates = files.changes.listen(
    (file) => coordinator.show(
      currentSyncProgress(activities.activities, file, files.updatedAt),
    ),
  );
  ref.onDispose(() {
    disposed = true;
    unawaited(metadataUpdates.cancel());
    unawaited(fileUpdates.cancel());
    bridge.setExpirationHandler(null);
    lifecycle.dispose();
    coordinator.dispose();
  });
});

/// File chunks can arrive faster than the OS can render notifications. Keep
/// just the latest state, issuing native operations in order. A short grace
/// period bridges the gap between metadata pages and queued file transfers.
class SyncBackgroundCoordinator {
  SyncBackgroundCoordinator(this._bridge);
  final SyncBackgroundBridge _bridge;
  static const _updates = Duration(milliseconds: 400);
  static const _finishGrace = Duration(milliseconds: 800);

  SyncProgressSnapshot? _current;
  Timer? _timer;
  bool _publishing = false;
  bool _active = false;
  bool _denied = false;
  bool _expired = false;
  bool _manual = false;
  bool _disposed = false;

  void show(SyncProgressSnapshot? next) {
    if (_disposed || next == _current) return;
    final wasRunning = _current?.phase == 'running';
    _current = next;
    if (next?.phase == 'running') {
      _manual |= next!.userInitiated;
      if (!wasRunning) _timer?.cancel();
      if (_denied || _expired) return;
      if (!_active && !_publishing) {
        unawaited(_publish());
      } else if (_timer?.isActive != true) {
        _timer = Timer(_updates, _publish);
      }
    } else {
      _timer?.cancel();
      if (_expired ||
          next?.phase == 'canceled' ||
          next?.phase == 'failed' ||
          next?.phase == 'paused') {
        unawaited(_publish());
      } else {
        _timer = Timer(_finishGrace, _publish);
      }
    }
  }

  void resume() {
    if (!_denied || _expired || _disposed) return;
    _denied = false;
    if (_current?.phase == 'running') unawaited(_publish());
  }

  bool expire() {
    if (_disposed || _expired || _current?.phase != 'running') return false;
    _expired = true;
    _timer?.cancel();
    return true;
  }

  Future<void> _publish() async {
    if (_publishing || _disposed) return;
    final state = _current;
    _publishing = true;
    try {
      if (state == null || state.phase != 'running') {
        final hadActivity = _active || _expired;
        _active = false;
        _denied = false;
        _expired = false;
        _manual = false;
        if (hadActivity) await _bridge.stop(state?.phase ?? 'completed');
      } else if (!_denied && !_expired) {
        final percent = state.totalBytes > 0
            ? (100 * state.transferredBytes ~/ state.totalBytes).clamp(0, 100)
            : null;
        _active = await _bridge.update({
          'title': state.title,
          'detail': state.detail,
          'progress': percent,
          'transferredBytes': state.transferredBytes,
          'totalBytes': state.totalBytes,
          'receivedCount': state.receivedCount,
          'sentCount': state.sentCount,
          'userInitiated': _manual,
        });
        _denied = !_active;
      }
    } finally {
      _publishing = false;
      if (_disposed) {
        if (_active) await _bridge.stop('canceled');
      } else if (_current != state && _timer?.isActive != true) {
        unawaited(_publish());
      }
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (!_publishing && _active) unawaited(_bridge.stop('canceled'));
  }
}
