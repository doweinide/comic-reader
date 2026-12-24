import 'comic.dart';

/// 漫画列表项（Library / History UI 用的聚合值对象）
///
/// 章节数通过 SQL COUNT 聚合，避免 N+1 查询。
class ComicListItem {
  const ComicListItem({
    required this.comic,
    required this.chapterCount,
    this.readingFraction,
  });

  final Comic comic;
  final int chapterCount;

  /// Saved position in the whole book, if the chapter and page count are known.
  final double? readingFraction;

  /// 是否读过（有阅读记录）
  bool get hasRead => comic.lastReadAt != null;
}
