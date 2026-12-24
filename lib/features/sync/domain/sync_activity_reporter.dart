import 'entities/sync_activity.dart';
import 'entities/sync_event.dart';

/// Reports execution independently of presentation and history storage.
abstract interface class SyncActivityReporter {
  String start({
    required SyncActivityKind kind,
    String? deviceId,
    String? deviceName,
    SyncActivityPhase phase = SyncActivityPhase.queued,
    String? detail,
  });

  void update(
    String id, {
    SyncActivityPhase? phase,
    String? detail,
    String? deviceName,
    int? fileCount,
  });

  void recordEvents(
    String id,
    Iterable<SyncEvent> events, {
    required bool sent,
  });
  void complete(String id, {String? detail, int? fileCount});
  void fail(String id, Object error);
  void cancel(String id, {String? detail});
}
