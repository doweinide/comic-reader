/// 同步任务类型
enum SyncTaskType {
  /// 阅读进度 / 书签 / 收藏等元数据
  progress,

  /// 漫画元数据（标题 / 标签 / 封面）
  metadata,

  /// 漫画文件传输
  fileTransfer,
}

/// 同步任务状态
///
/// [verifying]：字节已传完，正在 sha256 校验 / .part 转正。
/// [merging]：章节文件齐套，正在登记入库（漫画库可见前的短暂阶段）。
enum SyncTaskState {
  pending,
  running,
  verifying,
  merging,
  paused,
  completed,
  failed,
  canceled,
}

/// 传输方向（Phase 10）
enum TransferDirection { download, upload }

/// 同步任务（文件传输的任务单元）
///
/// Phase 10 断点续传依据此实体持久化传输状态，
/// App 重启后按 state + transferredBytes 恢复。
class SyncTask {
  const SyncTask({
    required this.id,
    required this.deviceId,
    required this.type,
    required this.comicSyncKey,
    required this.remoteRef,
    required this.fileName,
    required this.targetPath,
    this.direction = TransferDirection.download,
    this.state = SyncTaskState.pending,
    this.progress = 0.0,
    this.totalBytes = 0,
    this.transferredBytes = 0,
    this.comicTitle = '',
    this.chapterSortKey = '',
    this.chapterTitle = '',
    this.fileHash,
    this.remoteMtimeMs = 0,
    this.attempts = 0,
    this.error,
    this.createdAt,
    this.updatedAt,
  });

  /// Persistent pause reason. Only a connectivity pause may wake automatically.
  static const waitingForConnection = '等待设备重新连接后自动续传';

  final String id;

  /// 目标 / 来源设备
  final String deviceId;

  final SyncTaskType type;

  /// 漫画跨设备标识（sourcePath 基名）
  final String comicSyncKey;
  final String comicTitle;

  /// 章节排序键（本地目录名）+ 标题
  final String chapterSortKey;
  final String chapterTitle;

  /// 服务端文件引用（下载用，防恶意路径）
  final String remoteRef;

  /// 文件名（章节目录内相对名 / 压缩包文件名）
  final String fileName;

  /// 本地目标路径（.part = targetPath + '.part'）
  final String targetPath;

  final TransferDirection direction;

  final SyncTaskState state;

  /// 完成度 0.0 ~ 1.0
  final double progress;

  /// 总字节数（文件传输）
  final int totalBytes;

  /// 已传输字节数（断点续传恢复偏移）
  final int transferredBytes;

  /// 内容 Hash（完整性校验，sha256 hex；可选）
  final String? fileHash;

  /// 远端文件修改时间（毫秒 epoch；下载后回写本地文件保证幂等）
  final int remoteMtimeMs;

  /// 已重试次数
  final int attempts;

  /// 失败原因
  final String? error;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// 是否处于活跃工作流（规划去重 / 队列回收用）
  bool get isActive =>
      state == SyncTaskState.pending ||
      state == SyncTaskState.running ||
      state == SyncTaskState.verifying ||
      state == SyncTaskState.merging ||
      state == SyncTaskState.paused;

  /// 是否正在占用传输通道（含传输后校验）
  bool get isInFlight =>
      state == SyncTaskState.running || state == SyncTaskState.verifying;

  SyncTask copyWith({
    SyncTaskState? state,
    double? progress,
    int? totalBytes,
    int? transferredBytes,
    int? attempts,
    String? error,
    bool clearError = false,
    DateTime? updatedAt,
  }) => SyncTask(
    id: id,
    deviceId: deviceId,
    type: type,
    comicSyncKey: comicSyncKey,
    comicTitle: comicTitle,
    chapterSortKey: chapterSortKey,
    chapterTitle: chapterTitle,
    remoteRef: remoteRef,
    fileName: fileName,
    targetPath: targetPath,
    direction: direction,
    state: state ?? this.state,
    progress: progress ?? this.progress,
    totalBytes: totalBytes ?? this.totalBytes,
    transferredBytes: transferredBytes ?? this.transferredBytes,
    fileHash: fileHash,
    remoteMtimeMs: remoteMtimeMs,
    attempts: attempts ?? this.attempts,
    error: clearError ? null : (error ?? this.error),
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
