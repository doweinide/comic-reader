import '../../domain/entities/sync_event.dart';

/// 同步状态
enum SyncStatus { idle, syncing, synced, error, offline }

/// 元数据同步服务契约（Phase 9 实现）
///
/// 同步 ReadingProgress / Favorite / FavoritePage / Bookmark / Tag / Collection，
/// 采用 SyncEvent 事件流增量同步，不直接同步 SQLite 文件（ADR）。
abstract class SyncService {
  /// 当前同步状态（持续流，UI 展示 Sync Status）
  Stream<SyncStatus> get status;

  /// 推送本地事件到已配对设备
  Future<void> pushEvents(String deviceId, List<SyncEvent> events);

  /// 拉取目标设备指定时间之后的事件（增量 Pull）
  Future<List<SyncEvent>> pullEvents(String deviceId, {DateTime? since});

  /// 立即触发一次同步（手动 / 自动触发）
  ///
  /// [fullSync] 为 true 时忽略游标全量比对（Full Sync），
  /// 否则按各设备游标增量同步（Incremental Sync）。
  Future<void> syncNow({bool fullSync = false});

  /// Cancel running and queued metadata operations; null cancels all peers.
  /// Already committed events remain available for an idempotent retry.
  Future<void> cancelSync({String? deviceId});

  /// 与指定设备同步（Push + Pull 一轮）
  Future<void> syncWithDevice(
    String deviceId, {
    bool fullSync = false,
    bool userInitiated = false,
  });

  /// 补齐升级前已在隐私文件夹中的漫画。
  Future<void> preparePrivacyPlacements();

  /// 为旧库补录收藏夹基线，并从已有成员事件恢复缺失的关系。
  Future<void> backfillCollections({void Function()? check});

  /// 旧版只读端点使用的公开漫画进度快照。
  Future<List<SyncEvent>> progressSnapshot();

  /// 交换前补录存量公开阅读进度的原始变更时间。
  Future<void> backfillProgress({void Function()? check});

  /// 交换前发布已有阅读设置。
  Future<void> backfillReaderSettings({void Function()? check});

  /// 在交换书签前，为没有事件的历史书签和喜欢页补齐原始版本。
  Future<void> backfillPageAnnotations({
    Set<String>? comicKeys,
    void Function()? check,
  });

  /// 按操作时间交换增量，返回未成功的设备 ID。
  Future<List<String>> mergeWithDevices(List<String> deviceIds);

  /// 漫画入库后补齐暂存的收藏、标签、收藏夹归属及进度、书签和旧喜欢页。
  /// 页级数据可只重放新登记的章节。
  Future<void> restoreProgress(String comicSyncKey, {String? chapterSortKey});

  /// 应用一个远端事件（Push 接收路径；含冲突解决）
  /// 返回是否实际生效（去重 / LWW 落败 / 目标缺失时返回 false）
  Future<bool> applyRemoteEvent(SyncEvent event);
}
