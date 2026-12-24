import 'dart:async';

import '../../../core/utils/logger.dart';
import '../../../core/utils/uuid.dart';
import 'sync_activity_store.dart';
import '../protocol/sync_round_protocol.dart';
import '../domain/sync_diagnostic_error.dart';
import '../domain/entities/sync_round.dart';
import '../domain/entities/sync_activity.dart';
import '../domain/sync_cancellation.dart';
import '../domain/sync_exception.dart';
import '../domain/sync_failure.dart';

typedef SendSyncRound =
    Future<bool> Function(String peer, SyncRoundNotice notice);

/// A user request owns the round. Background probes, metadata pages, task pulls
/// and Range retries can never start a round or erase diagnostics.
class SyncRoundCoordinator implements SyncRounds {
  SyncRoundCoordinator(
    this.activities,
    this.rotateFiles,
    this.send, {
    this.heartbeat = const Duration(seconds: 12),
    this.lease = const Duration(seconds: 50),
  });

  final SyncActivityStore activities;
  final Future<void> Function(String peer) rotateFiles;
  final SendSyncRound send;
  final Duration heartbeat;
  final Duration lease;
  final _remote =
      <String, ({String id, int sequence, String activity, Timer? timer})>{};
  final _retired = <(String, String)>{};
  final _outgoing = <String, String>{};
  bool _disposed = false;
  final _local = <_SyncRoundRun, Set<String>>{};

  void cancel({String? deviceId}) {
    for (final entry in _local.entries) {
      if (deviceId == null || entry.value.contains(deviceId)) {
        entry.key._cancel.cancel();
      }
    }
  }

  void _retire(String peer, String round) {
    _retired.add((peer, round));
    if (_retired.length > 256) _retired.remove(_retired.first);
  }

  Future<void> _rotate(String peer, String id) async {
    final previous = activities.roundByDevice[peer];
    if (previous == id) return;
    if (previous != null) _retire(peer, previous);
    _remote.remove(peer)?.timer?.cancel();
    activities.beginRound(peer, id);
    await rotateFiles(peer);
  }

  @override
  Future<T> run<T>(
    List<String> peers,
    SyncRoundPhase initial,
    Future<T> Function(SyncRoundRun run) work,
  ) async {
    final id = generateUuidV4();
    final run = _SyncRoundRun(id, initial, send, activities);
    final uniquePeers = peers.toSet();
    _local[run] = uniquePeers;
    try {
      await Future.wait(
        uniquePeers.map((peer) async {
          _outgoing[peer] = id;
          await _rotate(peer, id);
          run._pending[peer] = SyncRoundNotice(id, 0, initial);
          await run._publish(peer);
          if (!run._started.contains(peer) &&
              !run._unavailable.contains(peer)) {
            await run._publish(peer);
          }
        }),
      );
      run._timer = Timer.periodic(heartbeat, (_) {
        for (final peer in run._pending.keys) {
          final state = run._pending[peer]!;
          if (state.phase.isActive) {
            run.set(peer, state.phase, files: state.files);
          }
        }
      });
      run.checkCancellation();
      return await runZoned(() => work(run), zoneValues: {SyncRoundRun: id});
    } on SyncCancelledException {
      run._finishActive(SyncRoundPhase.canceled);
      rethrow;
    } catch (error) {
      run._finishActive(null, error: error);
      rethrow;
    } finally {
      _local.remove(run);
      run._timer?.cancel();
      run._finishActive(SyncRoundPhase.completed);
      await Future.wait(
        uniquePeers.map((peer) async {
          if (run._pending.containsKey(peer)) {
            await run._publish(peer);
            if (run._delivered[peer] != run._pending[peer]!.sequence) {
              await run._publish(peer);
            }
          }
          if (_outgoing[peer] == id) _outgoing.remove(peer);
        }),
      );
    }
  }

  /// Only an authenticated, explicit start can replace a peer's history. The
  /// sequence rejects delayed heartbeat/terminal updates after a newer stage.
  Future<void> receive(String peer, SyncRoundNotice notice) async {
    if (_disposed || _retired.contains((peer, notice.id))) return;
    var current = _remote[peer];
    if (current?.id != notice.id) {
      if (notice.sequence != 0) return;
      final outgoing = _outgoing[peer];
      // Simultaneous starts use the same winner on both devices.
      if (outgoing != null && outgoing.compareTo(notice.id) < 0) {
        _retire(peer, notice.id);
        return;
      }
      final rotating = _rotate(peer, notice.id);
      final activity = activities.start(
        kind: SyncActivityKind.merge,
        deviceId: peer,
        passive: true,
        roundId: notice.id,
      );
      current = (id: notice.id, sequence: -1, activity: activity, timer: null);
      _remote[peer] = current;
      await rotating;
    }
    current = _remote[peer];
    if (_disposed ||
        current == null ||
        current.id != notice.id ||
        notice.sequence <= current.sequence) {
      return;
    }
    current.timer?.cancel();
    final activity = current.activity;
    activities.showPeerRound(activity, notice);
    final timer = notice.phase.isActive
        ? Timer(lease, () {
            activities.interruptPeerRound(activity);
          })
        : null;
    _remote[peer] = (
      id: notice.id,
      sequence: notice.sequence,
      activity: activity,
      timer: timer,
    );
  }

  void dispose() {
    _disposed = true;
    cancel();
    for (final state in _remote.values) {
      state.timer?.cancel();
    }
    _remote.clear();
  }
}

class _SyncRoundRun implements SyncRoundRun {
  _SyncRoundRun(this.id, this._initialPhase, this._send, this._activities);
  final SyncActivityStore _activities;
  final SyncRoundPhase _initialPhase;
  final String id;
  final SendSyncRound _send;
  final _cancel = SyncCancellationScope();
  @override
  void checkCancellation() => _cancel.throwIfCancelled();

  final _pending = <String, SyncRoundNotice>{};
  final _unavailable = <String>{};
  Timer? _timer;

  final _started = <String>{};
  final _sending = <String, Future<void>>{};
  final _delivered = <String, int>{};

  @override
  void set(String peer, SyncRoundPhase phase, {int files = 0, Object? error}) {
    final state = _pending[peer];
    if (state == null || !state.phase.isActive) return;
    if (phase == SyncRoundPhase.metadataFailed) {
      error ??= _activities
          .currentRows(_activities.activities)
          .where(
            (row) =>
                row.kind == SyncActivityKind.metadata &&
                row.deviceId == peer &&
                row.error != null,
          )
          .firstOrNull
          ?.error;
    }
    final code = switch (error) {
      SyncHttpException e => e.statusCode,
      SyncFailure e => e.statusCode,
      _ => 0,
    };
    _pending[peer] = SyncRoundNotice(
      id,
      state.sequence + 1,
      phase,
      files: files,
      httpStatus: code >= 400 && code < 600 ? code : 0,
      reason: error == null ? null : syncDiagnosticError(error.toString()),
    );
    unawaited(_publish(peer));
  }

  Future<void> _publish(String peer) {
    final current = _sending[peer];
    if (current != null) return current;
    return _sending[peer] = _drain(peer).whenComplete(() {
      _sending.remove(peer);
    });
  }

  Future<void> _drain(String peer) async {
    if (_unavailable.contains(peer)) return;
    try {
      // A lost start (or its ACK) is replayed before the newest snapshot. The
      // receiver accepts the same start idempotently, without rotating twice.
      if (!_started.contains(peer)) {
        if (!await _send(peer, SyncRoundNotice(id, 0, _initialPhase))) {
          _unavailable.add(peer); // Older paired app.
          return;
        }
        _started.add(peer);
        _delivered[peer] = 0;
      }
      while (_pending[peer]!.sequence > _delivered[peer]!) {
        final next = _pending[peer]!;
        if (!await _send(peer, next)) {
          _unavailable.add(peer);
          return;
        }
        _delivered[peer] = next.sequence;
      }
    } catch (e) {
      AppLogger.w('本轮同步状态通知未送达', e);
    }
  }

  void _finishActive(SyncRoundPhase? phase, {Object? error}) {
    for (final peer in _pending.keys) {
      final current = _pending[peer]!;
      set(
        peer,
        phase ??
            (current.phase == SyncRoundPhase.files
                ? SyncRoundPhase.filesFailed
                : SyncRoundPhase.metadataFailed),
        files: current.files,
        error: error,
      );
    }
  }
}
