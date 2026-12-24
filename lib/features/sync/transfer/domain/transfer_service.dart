import '../../domain/entities/sync_task.dart';

/// 文件传输进度
class TransferProgress {
  const TransferProgress({
    required this.taskId,
    required this.transferredBytes,
    required this.totalBytes,
  });

  final String taskId;
  final int transferredBytes;
  final int totalBytes;

  /// 完成度 0.0 ~ 1.0
  double get percent => totalBytes > 0 ? transferredBytes / totalBytes : 0;
}

/// 漫画文件传输服务契约（Phase 10 实现）
///
/// 流式传输 + 断点续传（不分片）：
/// - 下载：单次请求 + HTTP Range，响应体流式写入 .part
/// - 上传：单次请求推送剩余字节，对端流式追加 .part
/// - 断点续传（App 重启后按 .part / 对端偏移恢复）
/// - 并发传输与带宽控制
/// - 完整性校验（下载完成后 sha256 对账）
abstract class TransferService {
  /// 开始传输（下载 / 上传），返回进度流
  Stream<TransferProgress> transfer(SyncTask task);

  /// 暂停传输（中断当前流，保留 .part 进度）
  Future<void> pause(String taskId);

  /// 恢复传输（从已传输偏移继续）
  Future<void> resume(String taskId);

  /// 取消传输并清理临时文件
  Future<void> cancel(String taskId);
}
