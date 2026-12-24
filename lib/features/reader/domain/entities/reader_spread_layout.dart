import '../../../library/domain/entities/reading_progress.dart';
import 'reader_config.dart';

/// 以物理页索引描述的阅读屏幕，不包含窗口尺寸。
///
/// 调用方判断有效单双页布局，并把已确认的横向页面索引传入 [build]。
/// 物理页按升序排列；拆分半页按阅读方向排列，双页组的视觉顺序由展示层处理。
class ReaderSpreadLayout {
  ReaderSpreadLayout._(
    List<List<int>> spreads,
    List<int> spreadIndexByPage,
    List<ReadingPagePart> spreadParts,
  ) : spreads = List.unmodifiable(
        spreads.map((spread) => List<int>.unmodifiable(spread)),
      ),
      spreadIndexByPage = List.unmodifiable(spreadIndexByPage),
      spreadParts = List.unmodifiable(spreadParts);

  /// [pairingStarts] 指定必须作为组首的页面，不改变封面和横图独占规则。
  /// 边界只阻止前一页与该页配对，不能跨过中间页面合并。
  factory ReaderSpreadLayout.build({
    required int pageCount,
    required bool doublePage,
    bool coverAlone = true,
    Set<int> widePages = const {},
    Set<int> pairingStarts = const {},
    bool splitWidePages = false,
    ReadingDirection direction = ReadingDirection.rtl,
  }) {
    if (pageCount <= 0) return ReaderSpreadLayout._([], [], []);

    final spreads = <List<int>>[];
    final spreadIndexByPage = List<int>.filled(pageCount, 0);
    final spreadParts = <ReadingPagePart>[];
    var page = 0;
    while (page < pageCount) {
      if (!doublePage && splitWidePages && widePages.contains(page)) {
        spreadIndexByPage[page] = spreads.length;
        final parts = direction == ReadingDirection.rtl
            ? const [ReadingPagePart.right, ReadingPagePart.left]
            : const [ReadingPagePart.left, ReadingPagePart.right];
        for (final part in parts) {
          spreads.add([page]);
          spreadParts.add(part);
        }
        page++;
        continue;
      }
      final spread = <int>[page];
      if (doublePage &&
          !(coverAlone && page == 0) &&
          !widePages.contains(page) &&
          page + 1 < pageCount &&
          !widePages.contains(page + 1) &&
          !pairingStarts.contains(page + 1)) {
        spread.add(page + 1);
      }
      final spreadIndex = spreads.length;
      for (final index in spread) {
        spreadIndexByPage[index] = spreadIndex;
      }
      spreads.add(spread);
      spreadParts.add(ReadingPagePart.full);
      page += spread.length;
    }

    return ReaderSpreadLayout._(spreads, spreadIndexByPage, spreadParts);
  }

  /// 屏幕分组，成员均为章节内从 0 开始的物理页索引。
  final List<List<int>> spreads;

  /// 物理页索引 → 首个所在屏幕索引；拆分页不能仅凭此表定位第二半。
  final List<int> spreadIndexByPage;

  /// 每个屏幕的显示部位，与 [spreads] 等长；双页组始终显示整页。
  final List<ReadingPagePart> spreadParts;

  /// 定位原始物理页的指定部位，部位不可用时回退该页的首个屏幕。
  int spreadIndexFor(int pageIndex, ReadingPagePart part) {
    if (pageIndex < 0 || pageIndex >= spreadIndexByPage.length) return 0;
    final first = spreadIndexByPage[pageIndex];
    for (
      var index = first;
      index < spreads.length && spreads[index].contains(pageIndex);
      index++
    ) {
      if (spreadParts[index] == part) return index;
    }
    return first;
  }
}
