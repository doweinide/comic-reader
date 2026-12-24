import 'dart:async';

import '../../../core/utils/uuid.dart';
import '../domain/entities/sync_progress.dart';
import '../domain/entities/sync_task.dart';

typedef _FileProgress = ({
  String device,
  SyncTaskState state,
  bool sending,
  int bytes,
  int total,
});

/// Session-only progress for local queue workers and files served to peers.
/// No comic names, paths or file references enter system progress events.
class SyncFileProgressStore {
  SyncFileProgressStore({this.settleDelay = const Duration(milliseconds: 450)});
  final Duration settleDelay;
  final _changes = StreamController<SyncProgressSnapshot>.broadcast();
  final _files = <String, _FileProgress>{};
  final _active = <String, _FileProgress>{};
  final _devices = <String>{};
  int _bytes = 0;
  int _total = 0;
  final _requests = <String, ({String device, Object token})>{};
  final _requestChanges = StreamController<Map<String, int>>.broadcast();
  Timer? _settle;
  String? _session;
  SyncProgressSnapshot? latest;
  DateTime? updatedAt;

  Stream<SyncProgressSnapshot> get changes => _changes.stream;

  /// Authenticated HTTP streams handled by this device, grouped by peer.
  Stream<Map<String, int>> watchRequestCounts() => Stream.multi((output) {
    final subscription = _requestChanges.stream.listen(
      output.add,
      onDone: output.close,
    );
    output.add(_requestCounts());
    output.onCancel = subscription.cancel;
  });

  Map<String, int> _requestCounts() {
    final counts = <String, int>{};
    for (final request in _requests.values) {
      counts.update(request.device, (count) => count + 1, ifAbsent: () => 1);
    }
    return Map.unmodifiable(counts);
  }

  /// A new Range request takes over an interrupted stream's logical file.
  /// A late callback from the old response cannot finish the replacement.
  void Function(int, SyncTaskState) openRequest({
    required String fileKey,
    required String device,
    required bool sending,
    required int offset,
    required int total,
  }) {
    if (_requestChanges.isClosed) return (_, _) {};
    final key = 'http/$device/${sending ? 'out' : 'in'}/$fileKey';
    final token = Object();
    final replacing = _requests.containsKey(key);
    _requests[key] = (device: device, token: token);
    if (!replacing) _requestChanges.add(_requestCounts());
    final interval = Stopwatch();
    void report(int bytes, SyncTaskState state) {
      if (!identical(_requests[key]?.token, token)) return;
      if (state == SyncTaskState.running) {
        if (bytes != total &&
            interval.isRunning &&
            interval.elapsedMilliseconds < 250) {
          return;
        }
        if (bytes != offset) {
          interval
            ..reset()
            ..start();
        }
      } else {
        _requests.remove(key);
        _requestChanges.add(_requestCounts());
      }
      record(
        id: key,
        device: device,
        sending: sending,
        state: state,
        bytes: bytes,
        total: total,
      );
    }

    report(offset, SyncTaskState.running);
    return report;
  }

  void recordTask(SyncTask task) => record(
    id: task.id,
    device: task.deviceId,
    sending: task.direction == TransferDirection.upload,
    state: task.state,
    bytes: task.transferredBytes,
    total: task.totalBytes,
  );

  void record({
    required String id,
    required String device,
    required bool sending,
    required SyncTaskState state,
    required int bytes,
    required int total,
  }) {
    if (_changes.isClosed || state == SyncTaskState.pending) return;
    final active = _busy(state);
    if (!active && !_files.containsKey(id)) return;
    final change = (
      device: device,
      state: state,
      sending: sending,
      bytes: bytes.clamp(0, total > 0 ? total : bytes),
      total: total,
    );
    final previous = _files[id];
    if (previous == change) return;
    _bytes += change.bytes - (previous?.bytes ?? 0);
    _total += change.total - (previous?.total ?? 0);
    _devices.add(device);
    if (active) {
      _active[id] = change;
    } else {
      _active.remove(id);
    }
    _session ??= generateUuidV4();
    _files[id] = change;
    _settle?.cancel();
    if (_active.isNotEmpty) {
      _publish(finished: false);
    } else {
      // Jobs briefly leave the queue between byte verification, chapter
      // registration, and the next file. Keep a single notification across it.
      _settle = Timer(settleDelay, () {
        _publish(finished: true);
        _files.clear();
        _devices.clear();
        _total = 0;
        _bytes = 0;
        _session = null;
      });
    }
  }

  static bool _busy(SyncTaskState state) =>
      state == SyncTaskState.running ||
      state == SyncTaskState.verifying ||
      state == SyncTaskState.merging;

  void _publish({required bool finished}) {
    var indeterminate = false;
    var sending = false;
    var receiving = false;
    final states = <SyncTaskState>{};
    for (final file in finished ? _files.values : _active.values) {
      indeterminate |= file.total <= 0 && _busy(file.state);
      states.add(file.state);
      sending |= file.sending;
      receiving |= !file.sending;
    }
    final phase = !finished
        ? 'running'
        : states.contains(SyncTaskState.failed)
        ? 'failed'
        : states.contains(SyncTaskState.canceled)
        ? 'canceled'
        : states.contains(SyncTaskState.paused)
        ? 'paused'
        : 'completed';
    final title = switch (phase) {
      'failed' => '漫画文件传输失败',
      'canceled' => '漫画文件传输已取消',
      'paused' => '漫画文件传输已暂停',
      'completed' => sending && !receiving ? '漫画文件已发送' : '漫画文件传输完成',
      _ when states.contains(SyncTaskState.running) =>
        sending && receiving
            ? '正在收发漫画文件'
            : sending
            ? '正在发送漫画文件'
            : '正在接收漫画文件',
      _ when states.contains(SyncTaskState.verifying) => '正在校验漫画文件',
      _ => '正在将漫画加入书架',
    };
    final snapshot = (
      id: _session!,
      phase: phase,
      title: title,
      detail: '${_files.length} 个文件',
      deviceId: _devices.length == 1 ? _devices.single : null,
      userInitiated: false,
      transferredBytes: _bytes,
      totalBytes: indeterminate ? 0 : _total,
      receivedCount: 0,
      sentCount: 0,
    );
    if (snapshot == latest) return;
    latest = snapshot;
    updatedAt = DateTime.now();
    _changes.add(snapshot);
  }

  void dispose() {
    _settle?.cancel();
    _files.clear();
    _active.clear();
    _devices.clear();
    _requests.clear();
    unawaited(_changes.close());
    unawaited(_requestChanges.close());
  }
}
