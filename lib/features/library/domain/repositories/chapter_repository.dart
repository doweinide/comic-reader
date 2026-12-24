import 'package:flutter_starter/core/result/result.dart';

import '../entities/chapter.dart';

/// 章节仓库契约
///
/// 约定：[Chapter.id] 为 `0` 表示未持久化（插入），
/// 大于 `0` 表示更新既有记录。
abstract class ChapterRepository {
  /// 获取漫画的全部章节（按 sortKey 自然排序）
  Future<Result<List<Chapter>>> getChapters(int comicId);

  /// 监听章节变化（响应式，Library UI 使用）
  Stream<List<Chapter>> watchChapters(int comicId);

  /// 保存章节（新增或更新，扫描器写入索引时使用）
  Future<Result<Chapter>> saveChapter(Chapter chapter);

  /// 增量同步章节（按 path diff：新增 / 更新 / 删除消失项）
  ///
  /// Phase 2 扫描器核心写入路径，同时维护 file_references 索引。
  Future<Result<void>> syncChapters(int comicId, List<Chapter> chapters);

  /// 删除漫画下的全部章节索引（重新扫描前清理）
  Future<Result<void>> deleteChapters(int comicId);
}
