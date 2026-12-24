/// 自定义集合（用户手动创建的漫画容器）
class ComicCollection {
  const ComicCollection({required this.id, required this.name});

  final int id;
  final String name;
}

/// 成员列表中第一本可见漫画的首页，路径为空时仍可按漫画 ID 使用缩略图。
typedef CollectionCover = ({int comicId, String? path, bool isPrivate});

/// 收藏夹和当前可见的成员摘要。
class CollectionWithCount {
  const CollectionWithCount({
    required this.collection,
    required this.comicCount,
    this.cover,
  });

  final ComicCollection collection;
  final int comicCount;
  final CollectionCover? cover;
}
