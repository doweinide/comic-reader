import '../../../library/domain/entities/reading_progress.dart';
import '../../../library/domain/entities/bookmark.dart';
import '../../../reader/domain/entities/reader_config.dart';

/// 元数据变更事件接收器（Phase 9）
///
/// Library 数据层在本地写入（进度 / 收藏 / 标签 / 集合）时调用，
/// 把变更转成 [SyncEvent] 写入 Outbox，等待推送给已配对设备。
///
/// 普通阅读元数据的 Outbox 写入与本地变更同事务提交，失败向上返回并回滚。
/// 隐私漫画的进度、收藏和漫画级成员关系仅保留本机，不进入广播队列。
abstract class SyncEventSink {
  /// Outbox 有新事件时触发（供 SyncScheduler 做自动同步）
  ///
  /// 只表示「本地有变更待推送」，不携带事件内容。
  Stream<void> get onOutboxActivity;

  /// A null config resets that scope to its inherited default.
  Future<void> recordReaderConfig({
    int? comicId,
    required ReaderConfig? config,
  });

  Future<void> recordReaderPairing({
    required int comicId,
    required int chapterId,
    required Set<String> sourceKeys,
  });

  /// 记录阅读进度变更，并返回该操作是否应更新本机进度。
  Future<bool> recordProgress({
    required int comicId,
    int? chapterId,
    required int page,
    ReadingPagePart pagePart = ReadingPagePart.full,
    required double scrollOffset,
    double? pageFraction,
    double viewportFraction = 0.0,
    DateTime? updatedAt,
  });

  /// 显式移入或移出隐私文件夹，与目录变更同事务提交。
  Future<void> recordPrivacyPlacement(int comicId, bool isPrivate);

  /// 收藏状态变更
  Future<void> recordFavorite({required int comicId, required bool favorite});

  /// 物理页喜欢状态；持久化失败向上返回。默认空实现兼容旧接收器。
  Future<void> recordFavoritePage({
    required int comicId,
    required int chapterId,
    required int page,
    required bool favorite,
  }) async {}

  /// 笔记/快照书签；删除使用该条书签自身身份的墓碑，持久化失败向上返回。
  Future<void> recordBookmark({
    required Bookmark bookmark,
    required bool deleted,
  }) async {}

  /// 标签创建 / 删除（delete = 墓碑）
  Future<void> recordTagChange({
    required String tagName,
    required bool deleted,
  });

  /// 书名推导的初始归属。已有手动移除或标签墓碑时返回 false。
  Future<bool> recordTitleTag(int comicId, String tagName);

  /// 漫画-标签关联变更（assigned=false 为移除墓碑）
  Future<void> recordComicTag({
    required int comicId,
    required String tagName,
    required bool assigned,
  });

  /// 集合创建 / 删除
  Future<void> recordCollectionChange({
    required String collectionName,
    required bool deleted,
  });

  /// 记录旧名与新名，失败时回滚整个改名事务。
  Future<void> recordCollectionRename({
    required String previousName,
    required String name,
  });

  /// 集合-漫画成员关系变更
  Future<void> recordCollectionComic({
    required String collectionName,
    required int comicId,
    required bool member,
  });

  /// 记录进度清除墓碑。存量进度尚未写入事件时也需保留其相对顺序。
  Future<void> recordProgressCleared({
    required int comicId,
    DateTime? previouslyReadAt,
  });
}
