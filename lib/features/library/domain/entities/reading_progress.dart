/// 原始物理页的显示部位；左右半页与竖向滚动锚点独立。
enum ReadingPagePart {
  full,
  left,
  right;

  static ReadingPagePart fromName(Object? value) => switch (value) {
    'left' => left,
    'right' => right,
    _ => full,
  };
}

/// 阅读进度
///
/// 每本漫画一条当前进度记录（记录当前章节 + 页码）。
/// Phase 9 通过 SyncEvent 在设备间同步（Last Write Wins）。
class ReadingProgress {
  const ReadingProgress({
    required this.comicId,
    required this.chapterId,
    this.page = 0,
    this.pagePart = ReadingPagePart.full,
    this.scrollOffset = 0.0,
    this.pageFraction,
    this.viewportFraction = 0.0,
    this.updatedAt,
  });

  final int comicId;

  /// 当前阅读的章节
  final int chapterId;

  /// 当前页码（从 0 开始）
  final int page;

  /// 同一物理页内的显示部位，不改变页码和竖向锚点语义。
  final ReadingPagePart pagePart;

  /// 历史连续滚动偏移（像素），保留原始语义，不用于比例定位。
  final double scrollOffset;

  /// 当前物理页内的锚点比例（0–1）；null 表示只有章节/页码。
  final double? pageFraction;

  /// 页内锚点对应的视口位置比例（0–1），默认位于视口顶部。
  final double viewportFraction;

  final DateTime? updatedAt;

  /// 本地保存和跨版本同步共用的比例校验；无效值不解释为位置。
  static double? normalizeFraction(Object? value) {
    if (value is! num || !value.isFinite) return null;
    return value.toDouble().clamp(0.0, 1.0);
  }
}
