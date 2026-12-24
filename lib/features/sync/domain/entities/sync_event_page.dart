import 'sync_event.dart';

/// 序列游标协议：事件少于页长或整页隐藏时仍以 hasMore 判断结束。
class SyncEventPage {
  /// Keep ordinary pages small enough to complete on a slow local network.
  /// A single larger legal event is sent alone; [maxEncodedBytes] remains the
  /// protocol's hard acceptance limit for compatibility with existing logs.
  static const targetEncodedBytes = 512 * 1024;
  static const maxEncodedBytes = 8 * 1024 * 1024;
  const SyncEventPage({
    required this.events,
    required this.hasMore,
    this.nextCursor,
    this.allowedEntityTypes,
  });
  final List<SyncEvent> events;
  final String? nextCursor;
  final bool hasMore;

  /// Types accepted by the serving peer for this request.
  final Set<String>? allowedEntityTypes;
}
