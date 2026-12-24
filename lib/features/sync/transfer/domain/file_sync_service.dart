import '../../domain/entities/device.dart';
import '../../domain/entities/manifest.dart';
import '../../domain/sync_exception.dart';
import '../../domain/sync_cancellation.dart';

/// 某台设备仍有漫画无法合并，但此前的双向下载任务已持久化。
class PartialFilePlanException extends SyncHttpException {
  PartialFilePlanException(super.message, super.statusCode, this.createdTasks);

  final int createdTasks;
}

/// Manifest 比对结果（Phase 10）
class ManifestDiff {
  const ManifestDiff({
    required this.remoteManifest,
    this.toDownload = const [],
    this.remoteMissing = const [],
    this.remoteMissingPages = false,
    this.matchedLocalComicKey,
  });

  /// 远端清单（比对基准）
  final ComicManifest remoteManifest;

  /// 需要下载的章节文件（新建 / 已修改）
  /// (章节条目, 文件条目)
  final List<(ChapterManifestEntry, FileManifestEntry)> toDownload;

  /// 远端缺失、本地多出的章节 sortKey（Deleted File 检测；
  /// 默认不自动删除，仅在镜像模式下使用）
  final List<String> remoteMissing;

  /// 共有章节中有仅本机持有的文件。
  final bool remoteMissingPages;

  /// A verified identical archive can have a different name on this device.
  final String? matchedLocalComicKey;

  bool get needsReversePull => remoteMissing.isNotEmpty || remoteMissingPages;

  bool get isEmpty => toDownload.isEmpty && !needsReversePull;

  /// 需要下载的总字节数
  int get totalBytes => toDownload.fold(0, (sum, e) => sum + e.$2.size);
}

/// 漫画文件同步策略（Phase 10）
enum FileSyncStrategy {
  /// 整本漫画
  wholeComic,

  /// 指定章节
  selectedChapter,

  /// 收藏的漫画（自动同步）
  favorites,

  /// 最近阅读的漫画（自动同步）
  recentReading,

  /// 双向合并公开漫画库，按书、章、文件补齐。
  allComics,

  /// 对端隐私文件夹全部漫画（需验证对端隐私密码）
  privacyComics,
}

/// 漫画文件同步服务契约（Phase 10）
///
/// Manifest 比对 → 生成传输任务 → TransferService 执行：
/// - 支持整本 / 章节 / 收藏 / 最近阅读 / 手动同步策略
/// - 全部章节完成后自动登记进本地漫画库
///
/// 隐私漫画（[RemoteComicEntry.private]）必须携带 [privacyPassword]：
/// 拉取隐私列表 / 隐私清单 / 隐私整本同步均需对端密码校验。
abstract class FileSyncService {
  /// 拉取远端漫画库列表
  ///
  /// [includePrivate] 为 true 时携带 [privacyPassword] 请求隐私范围。
  Future<List<RemoteComicEntry>> fetchRemoteLibrary(
    Device peer, {
    bool includePrivate = false,
    String? privacyPassword,
  });

  /// 验证对端隐私密码（请求隐私范围列表；失败抛 [SyncHttpException]）
  Future<void> verifyPrivacyPassword(Device peer, String password);

  /// 拉取远端漫画 Manifest（隐私漫画需携带 [privacyPassword]）
  Future<ComicManifest> fetchRemoteManifest(
    Device peer,
    String comicSyncKey, {
    String? privacyPassword,
  });

  /// 比对远端与本地图谱，得到需要下载的文件（不落任务）
  Future<ManifestDiff> diffWithRemote(
    Device peer,
    String comicSyncKey, {
    String? privacyPassword,
  });

  /// 按策略创建传输任务（已存在同文件的任务跳过）
  ///
  /// [wholeComic] / [selectedChapter]：按 comicSyncKey（+ chapterSortKey）；
  /// [favorites] / [recentReading]：本机收藏 / 最近阅读的全部漫画；
  /// [privacyComics]：对端隐私文件夹全部漫画（需 [privacyPassword]）。
  /// 返回新建任务数；全库合并计入两台设备已接受的下载任务。
  Future<int> planSync({
    required Device peer,
    required FileSyncStrategy strategy,
    String? comicSyncKey,
    String? chapterSortKey,
    int recentLimit = 20,
    String? privacyPassword,
  });

  /// 接受已配对设备的合并请求，下载本机尚缺的公开漫画文件。
  Future<int> receiveMissingComic(
    String deviceId,
    String comicSyncKey, [
    SyncCancellationScope? cancellation,
  ]);

  /// 执行全部待处理任务（并发受带宽控制约束）
  ///
  /// 返回成功 / 失败任务数。暂停的任务不会被自动执行。
  Future<(int succeeded, int failed)> runPending();

  /// 恢复执行（App 重启后恢复未完成传输）
  Future<(int succeeded, int failed)> resumeAll();

  /// 单个暂停或失败的任务可独立续传，包括取消整轮后保留的断点。
  Future<void> resumeTask(String taskId);

  /// 按设备续传持久队列并立即返回受理数量。主动操作可恢复暂停项并通知对端。
  Future<int> resumePeerTransfers(
    String deviceId, {
    bool includePaused = false,
    bool notifyPeer = false,
  });

  /// 暂停全部运行中的传输；网络暂停可以在重新连接后自动恢复。
  Future<void> pauseAll({bool networkInterrupted = false});

  /// 取消本轮文件规划并暂停所选设备的传输，保留任务、文件和续传断点。
  /// 不指定设备时停止全部当前文件同步。
  Future<void> cancelSync({String? deviceId, bool interrupted = false});

  /// 清除已完成 / 已取消的任务记录
  Future<void> clearFinishedTasks();

  /// 一键清除全部任务（无论成败；进行中的传输先取消）
  ///
  /// 清理未入库的下载和临时文件；已有完整本地原件的章节可恢复到
  /// 原路径，仅存于同步目录的漫画、章节和关联阅读数据继续保留。
  Future<void> clearAllTasks();
}
