/// 同步页展示用 View Model（与 data 行类型解耦）
library;

/// 游标展示视图
class SyncCursorRowView {
  const SyncCursorRowView({
    required this.deviceId,
    required this.deviceName,
    this.lastSyncAt,
    this.lastError,
  });

  final String deviceId;
  final String deviceName;
  final DateTime? lastSyncAt;
  final String? lastError;
}

/// 传输任务展示视图
class TransferTaskView {
  const TransferTaskView({
    required this.id,
    required this.deviceId,
    required this.comicTitle,
    required this.chapterTitle,
    required this.fileName,
    required this.state,
    required this.progress,
    required this.transferredBytes,
    required this.totalBytes,
    this.error,
    this.isRemote = false,
    this.sending = false,
    String? ownerTaskId,
    this.attempts = 0,
    this.updatedAt,
  }) : ownerTaskId = ownerTaskId ?? id;

  final bool isRemote;
  final bool sending;
  final String ownerTaskId;
  final int attempts;
  final DateTime? updatedAt;

  final String id;
  final String deviceId;
  final String comicTitle;
  final String chapterTitle;
  final String fileName;

  /// pending / running / verifying / merging / paused / completed / failed / canceled
  final String state;
  final double progress;
  final int transferredBytes;
  final int totalBytes;
  final String? error;

  bool get isUnfinished => state == 'pending' || state == 'paused' || isBusy;

  /// 传输通道占用中（传输 + 校验）
  bool get isInFlight => state == 'running' || state == 'verifying';

  /// 仍在处理中（传输 / 校验 / 合并入库）
  bool get isBusy =>
      state == 'running' || state == 'verifying' || state == 'merging';
}

String formatSyncBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';
}
