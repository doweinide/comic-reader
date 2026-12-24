import 'dart:async';

/// User cancellation is a terminal outcome, not a connection failure to retry.
class SyncCancelledException implements Exception {
  const SyncCancelledException();

  @override
  String toString() => '同步已取消';
}

/// One operation's cancellation signal. IO owners register their real abort
/// action; [wait] only releases a caller waiting for uncancellable work.
class SyncCancellationScope {
  final _signal = Completer<void>();
  final Set<void Function()> _listeners = {};

  bool get isCancelled => _signal.isCompleted;

  void cancel() {
    if (isCancelled) return;
    _signal.complete();
    final listeners = List.of(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      try {
        listener();
      } catch (_) {
        // A failed cleanup must not prevent other requests from being aborted.
      }
    }
  }

  void throwIfCancelled() {
    if (isCancelled) throw const SyncCancelledException();
  }

  /// Returns an unregister callback; late registrations are cancelled at once.
  void Function() onCancel(void Function() listener) {
    if (isCancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  Future<T> wait<T>(Future<T> work) async {
    if (isCancelled) {
      // The supplied future may already be running, so retain its error
      // listener even when this operation was cancelled before entering wait.
      unawaited(work.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
      throw const SyncCancelledException();
    }
    final value = await Future.any([
      work,
      _signal.future.then<T>((_) => throw const SyncCancelledException()),
    ]);
    throwIfCancelled();
    return value;
  }
}
