/// 标签
class Tag {
  const Tag({required this.id, required this.name});

  final int id;
  final String name;
}

/// 标签 + 漫画计数（Collections UI 使用）
class TagWithCount {
  const TagWithCount({required this.tag, required this.comicCount});

  final Tag tag;
  final int comicCount;
}
