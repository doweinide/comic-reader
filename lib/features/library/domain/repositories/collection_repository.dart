import 'package:flutter_starter/core/result/result.dart';

import '../entities/comic_collection.dart';
import '../entities/comic_list_item.dart';

/// 自定义集合仓库契约
abstract class CollectionRepository {
  /// 全部集合及其可见成员数、第一本漫画的封面（按成员列表顺序）。
  Stream<List<CollectionWithCount>> watchCollections({
    bool excludePrivate = false,
    Map<int, List<int>> memberOrders = const {},
  });

  /// 漫画 id 到所属集合 id 的响应式索引；无归属的漫画不出现在 Map 中。
  Stream<Map<int, Set<int>>> watchMemberships();

  /// 创建集合（重名返回失败）
  Future<Result<ComicCollection>> createCollection(String name);

  /// 修改集合名称，保留原有 id 与成员。
  Future<Result<void>> renameCollection(int id, String name);

  /// 删除集合（关联自动级联清理）
  Future<Result<void>> deleteCollection(int id);

  /// 集合内漫画（带章节数）
  Stream<List<ComicListItem>> watchComicsInCollection(int collectionId);

  /// 添加漫画到集合（幂等）
  Future<Result<void>> addComic(int collectionId, int comicId);

  /// 从集合移除漫画
  Future<Result<void>> removeComic(int collectionId, int comicId);

  /// 拖动修改归属，不改变收藏状态或源文件。
  ///
  /// [fromCollectionId] 为空时仅加入目标，保留其他归属；非空时仅移出源。
  /// [toCollectionId] 为空时移出所有集合；非空的源和目标相同则不修改。
  Future<Result<void>> moveComic({
    required int comicId,
    int? fromCollectionId,
    int? toCollectionId,
  });
}
