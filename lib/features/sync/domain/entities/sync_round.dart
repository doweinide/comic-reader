import 'dart:async';

enum SyncRoundPhase {
  metadata,
  files,
  completed,
  metadataFailed,
  filesFailed,
  canceled;

  bool get isActive => this == metadata || this == files;
}

abstract interface class SyncRoundRun {
  static String? get currentId => Zone.current[SyncRoundRun] as String?;
  void checkCancellation();
  void set(String peer, SyncRoundPhase phase, {int files = 0, Object? error});
}

abstract interface class SyncRounds {
  Future<T> run<T>(
    List<String> peers,
    SyncRoundPhase initial,
    Future<T> Function(SyncRoundRun run) work,
  );
}
