import 'dart:async';

import '../../domain/sync_cancellation.dart';

/// A file stream must be opened again after network permission is withdrawn.
/// Keeping the error distinct lets uploads retain their authoritative offset.
class SyncNetworkPolicyException implements Exception {
  const SyncNetworkPolicyException();

  @override
  String toString() => '当前网络不满足文件同步条件，可在允许的网络下续传';
}

/// Stop an active file source as soon as the network policy is withdrawn.
///
/// The policy subscription is installed before the initial check so a change
/// during that check cannot be missed. Backpressure and consumer cancellation
/// reach the source; permission being restored never resumes an old stream.
Stream<List<int>> networkGuardedStream(
  Stream<List<int>> source, {
  Future<bool> Function()? networkGate,
  Stream<bool>? policyChanges,
  SyncCancellationScope? cancellation,
}) {
  late final StreamController<List<int>> output;
  StreamSubscription<List<int>>? input;
  StreamSubscription<bool>? policy;
  void Function()? removeCancel;
  var ended = false;
  var paused = false;

  Future<void> cancelSubscriptions() async {
    removeCancel?.call();
    final inputSubscription = input;
    final policySubscription = policy;
    input = null;
    policy = null;
    await Future.wait([
      if (inputSubscription != null) inputSubscription.cancel(),
      if (policySubscription != null) policySubscription.cancel(),
    ]);
  }

  void finish([Object? error, StackTrace? stack]) {
    if (ended) return;
    ended = true;
    if (error != null) output.addError(error, stack ?? StackTrace.current);
    unawaited(cancelSubscriptions().whenComplete(output.close));
  }

  void revoke() => finish(const SyncNetworkPolicyException());

  Future<void> start() async {
    try {
      removeCancel = cancellation?.onCancel(
        () => finish(const SyncCancelledException()),
      );
      if (ended) return;
      policy = policyChanges?.listen(
        (allowed) {
          if (!allowed) revoke();
        },
        onError: (Object _, StackTrace _) => revoke(),
        onDone: revoke,
      );
      final allowed = networkGate == null || await networkGate();
      if (ended) return;
      if (!allowed) {
        revoke();
        return;
      }
      input = source.listen(
        (chunk) {
          if (!ended) output.add(chunk);
        },
        onError: (Object error, StackTrace stack) => finish(error, stack),
        onDone: finish,
        cancelOnError: true,
      );
      if (paused) input?.pause();
    } catch (_) {
      revoke();
    }
  }

  output = StreamController<List<int>>(
    onListen: () => unawaited(start()),
    onPause: () {
      paused = true;
      input?.pause();
    },
    onResume: () {
      paused = false;
      input?.resume();
    },
    onCancel: () async {
      ended = true;
      await cancelSubscriptions();
    },
  );
  return output.stream;
}
