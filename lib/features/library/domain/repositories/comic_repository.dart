import 'package:flutter_starter/core/result/result.dart';

import '../entities/comic.dart';
import '../entities/comic_list_item.dart';
import '../entities/bookmark.dart';

/// 漫画排序方式
enum ComicSort {
  /// 标题（自然排序）
  title,

  /// 最近添加
  recentlyAdded,

  /// 最近阅读
  lastRead,

  /// 最近更新
  recentlyUpdated,
}

/// 漫画筛选方式（Library / Collections UI 使用）
enum ComicFilter {
  /// 全部
  all,

  /// 收藏
  favorites,

  /// 未读（无阅读记录）
  unread,

  /// 已读（有阅读记录）
  read,
}

/// 漫画仓库契约
///
/// Phase 2 由 Drift 实现；四端共享同一套 Domain。
///
/// 约定：[Comic.id] 为 `0` 表示未持久化（插入），
/// 大于 `0` 表示更新既有记录。
abstract class ComicRepository {
  /// 响应式公开漫画计数，独立于当前书架筛选和隐私解锁状态。
  Stream<int> watchPublicCount();

  /// 搜索公开漫画标题，最多返回 [resultLimit] 本，省略时返回所有匹配项。
  /// 空查询按加入时间返回最近的 [recentLimit] 本。
  Stream<List<ComicListItem>> watchPublicSearch(
    String query, {
    int recentLimit = 4,
    int? resultLimit,
  });

  /// 漫画列表（SQL 层筛选 + 排序 + 聚合章节数，响应式）
  ///
  /// [excludePrivate] 为 true（默认）时隐藏隐私漫画；
  /// 已解锁的书架可传 false 以包含隐私内容。
  Stream<List<ComicListItem>> watchComicList({
    String? search,
    ComicFilter filter,
    ComicSort sort,
    bool descending,
    bool excludePrivate = true,
  });

  /// 目录列表仅统计已归属到根目录的公开漫画。
  Stream<Map<int, int>> watchPublicCountsByRoot();
  Stream<List<ComicListItem>> watchPublicComicsByRoot(int rootId);
  Stream<List<ComicListItem>> watchPrivateComics();

  /// 阅读历史（有阅读记录的漫画，按最近阅读倒序）
  ///
  /// [excludePrivate] 为 true（默认）时隐藏隐私漫画；
  /// 隐私解锁后传 false 以包含隐私内容。
  Stream<List<ComicListItem>> watchHistory({
    int limit,
    bool excludePrivate = true,
  });

  /// 清空阅读历史（进度 + lastReadAt，不影响收藏 / 标签 / 集合）
  Future<Result<void>> clearHistory();

  /// 查询漫画列表（支持标题模糊搜索与排序）
  Future<Result<List<Comic>>> getComics({String? search, ComicSort sort});

  /// 响应式监听全部漫画（响应式 UI 使用）
  Stream<List<Comic>> watchComics({String? search});

  /// 获取根目录下的全部漫画（扫描器增量 diff 依据）
  Future<Result<List<Comic>>> getComicsByRoot(int libraryRootId);

  /// 获取单本漫画
  Future<Result<Comic?>> getComic(int id);

  /// 响应式监听单本漫画（详情页使用，收藏 / 元数据变化自动推送）
  Stream<Comic?> watchComic(int id);

  /// 保存漫画（新增或更新，扫描器写入索引时使用）
  Future<Result<Comic>> saveComic(Comic comic);

  /// 删除漫画索引
  ///
  /// 用户自管目录：只删索引，物理文件保留。
  /// 路径位于 app 托管同步缓存（`sync_incoming`）时，同时删除物理文件，
  /// 否则重新扫描 / 同步会把旧文件「回捞」进书架。
  Future<Result<void>> deleteComic(int id);

  /// 设置 / 取消收藏
  Future<Result<void>> setFavorite(int id, bool favorite);

  /// 设置 / 取消隐私（隐私文件夹成员）
  Future<Result<void>> setComicPrivate(int id, bool isPrivate);

  /// 书签位置键（含旧喜欢页兼容投影），以书为单位；不读取笔记/快照。
  Future<Result<Set<(int, int)>>> getFavoritePages(int comicId);

  /// 响应式监听轻量书签位置，保留旧喜欢页 API 名称。
  Stream<Set<(int, int)>> watchFavoritePages(int comicId);

  /// 快捷切换书签，返回切换后的状态（true = 已标记）。
  Future<Result<bool>> toggleFavoritePage(int comicId, int chapterId, int page);

  /// 幂等设置书签状态，已有完整笔记不被基础标记覆盖。
  Future<Result<void>> setFavoritePage(
    int comicId,
    int chapterId,
    int page,
    bool favorite, {
    Bookmark? bookmark,
  });
}
