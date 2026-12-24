import 'sync_selection.dart';

/// 同步操作类型
enum SyncOperation { create, update, delete }

/// 同步事件（增量同步的最小单元）
///
/// 阅读进度、书签、收藏、标签和收藏夹都以事件形式同步。各实体按
/// 变更时间、设备、版本和事件 ID 选择最新状态，删除也参与比较。
class SyncEvent {
  // Peers negotiate event types. Older peers can continue exchanging their
  // original page bookmark without interpreting a separate panel as that mark.
  static const bookmarkTypes = {'bookmark', 'bookmark_entry'};
  static const pageAnnotationTypes = {...bookmarkTypes, 'favorite_page'};

  const SyncEvent({
    required this.eventId,
    required this.deviceId,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.timestamp,
    this.version = 0,
    this.payload = const {},
  });

  /// 事件唯一标识
  final String eventId;

  /// 来源设备
  final String deviceId;

  /// 实体类型：`reading_progress` / `bookmark` / `favorite` / `tag` ...
  final String entityType;

  /// 实体 ID
  final String entityId;

  final SyncOperation operation;

  /// 事件时间戳（冲突解决的比较依据）
  final DateTime timestamp;

  /// 逻辑版本号（递增）
  final int version;

  /// 变更内容（实体序列化 JSON）
  final Map<String, dynamic> payload;

  bool get hasRangeCover {
    final crop = payload['coverCrop'];
    return bookmarkTypes.contains(entityType) &&
        operation != SyncOperation.delete &&
        crop is Map &&
        crop['lastPage'] is int;
  }

  bool acceptedBy(Set<String> content) =>
      SyncSelection.allEntityTypes.contains(entityType) &&
      content.contains(entityType) &&
      (!hasRangeCover ||
          content.contains(SyncSelection.bookmarkRangeCapability));

  /// 页级标记保留亚秒时间，避免 SQLite 秒精度使同秒编辑/删除顺序丢失。
  static int comparePageAnnotations(SyncEvent a, SyncEvent b) =>
      compareChanges(a, b);

  /// 已携带 changedAt 的事件优先使用其亚秒时间，旧记录沿用原时间。
  DateTime get changedAt {
    final raw = payload['changedAt'];
    return raw is String ? DateTime.tryParse(raw) ?? timestamp : timestamp;
  }

  static int compareChanges(SyncEvent a, SyncEvent b) {
    final time = a.changedAt.compareTo(b.changedAt);
    if (time != 0) return time;
    final device = a.deviceId.compareTo(b.deviceId);
    if (device != 0) return device;
    final version = a.version.compareTo(b.version);
    return version != 0 ? version : a.eventId.compareTo(b.eventId);
  }
}
