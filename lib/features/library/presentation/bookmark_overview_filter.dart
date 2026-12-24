import '../domain/entities/bookmark.dart';

/// active 为 true 且 value 为空时只显示无标签的书签。
typedef BookmarkTagFilter = ({bool active, String? value});

/// 页面只保留当前公开快照和一次查询。颜色排名只改变候选及顺序，
/// 同一条书签的文字和标签无需随每批取色进度重新匹配。
class BookmarkOverviewFilter {
  List<BookmarkOverviewEntry>? _source;
  (BookmarkTagFilter, String)? _query;
  List<BookmarkOverviewEntry>? _candidates;
  List<BookmarkOverviewEntry>? _visible;
  final _matches = Map<BookmarkOverviewEntry, bool>.identity();

  List<BookmarkOverviewEntry> select(
    List<BookmarkOverviewEntry> items, {
    required BookmarkTagFilter tag,
    required String keyword,
    List<BookmarkOverviewEntry>? ranked,
  }) {
    final candidates = ranked ?? items;
    if (!tag.active && keyword.isEmpty) {
      clear();
      return candidates;
    }
    if (!identical(_source, items) || _query != (tag, keyword)) {
      clear();
      _source = items;
      _query = (tag, keyword);
    }
    if (identical(_candidates, candidates)) return _visible!;
    bool accepts(BookmarkOverviewEntry entry) {
      final bookmark = entry.bookmark;
      if (tag.active && bookmark.category != tag.value) return false;
      return keyword.isEmpty ||
          entry.comicTitle.toLowerCase().contains(keyword) ||
          entry.chapterTitle.toLowerCase().contains(keyword) ||
          bookmark.note?.toLowerCase().contains(keyword) == true ||
          bookmark.category?.toLowerCase().contains(keyword) == true;
    }

    final visible = List<BookmarkOverviewEntry>.unmodifiable(
      candidates.where((entry) {
        if (ranked == null) return accepts(entry);
        return _matches[entry] ??= accepts(entry);
      }),
    );
    _candidates = candidates;
    return _visible = visible;
  }

  void clear() {
    _query = null;
    _source = null;
    _candidates = null;
    _visible = null;
    _matches.clear();
  }
}
