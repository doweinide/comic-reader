import 'package:flutter_starter/core/result/result.dart';

import '../entities/comic_list_item.dart';
import '../entities/tag.dart';

/// 标签仓库契约
abstract class TagRepository {
  /// 全部标签（带漫画计数，响应式）
  Stream<List<TagWithCount>> watchTags();

  /// 标签下的漫画（带章节数，响应式）
  Stream<List<ComicListItem>> watchComicsByTag(int tagId);

  /// 创建标签（重名返回失败）
  Future<Result<Tag>> createTag(String name);

  /// 删除标签（关联自动级联清理）
  Future<Result<void>> deleteTag(int id);

  /// 漫画当前标签
  Stream<List<Tag>> watchComicTags(int comicId);

  Future<Result<List<Tag>>> getComicTags(int comicId);

  /// 设置漫画的标签集合（全量替换）
  Future<Result<void>> setComicTags(int comicId, List<int> tagIds);
}
