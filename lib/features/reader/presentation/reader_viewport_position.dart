/// 同一可见内容点在物理页和视口中的归一化位置。
typedef ReaderViewportPosition = ({
  int pageIndex,
  double pageFraction,
  double viewportFraction,
});

/// 从列表条目的相对边界采样其第一个可见点。
///
/// [leadingEdge] / [trailingEdge] 以视口高度为单位，可以超出 0..1。
/// 保留视口内比例，使尚未到达视口顶部的短页也能恢复原来的位置。
ReaderViewportPosition? viewportPositionForItem({
  required int pageIndex,
  required double leadingEdge,
  required double trailingEdge,
}) {
  if (pageIndex < 0 ||
      !leadingEdge.isFinite ||
      !trailingEdge.isFinite ||
      leadingEdge >= 1 ||
      trailingEdge <= 0) {
    return null;
  }
  final span = trailingEdge - leadingEdge;
  if (!span.isFinite || span <= 0) return null;

  final viewportFraction = leadingEdge.clamp(0.0, 1.0).toDouble();
  final pageFraction = ((viewportFraction - leadingEdge) / span)
      .clamp(0.0, 1.0)
      .toDouble();
  return (
    pageIndex: pageIndex,
    pageFraction: pageFraction,
    viewportFraction: viewportFraction,
  );
}

/// 根据新布局高度恢复同一内容点，允许长图行首位于视口上方。
///
/// 返回值是列表条目行首的 alignment；无效位置或尺寸退回顶部对齐。
double viewportAlignmentFor({
  required ReaderViewportPosition position,
  required double pageHeight,
  required double viewportHeight,
}) {
  if (position.pageIndex < 0 ||
      !position.pageFraction.isFinite ||
      position.pageFraction < 0 ||
      position.pageFraction > 1 ||
      !position.viewportFraction.isFinite ||
      position.viewportFraction < 0 ||
      position.viewportFraction > 1 ||
      !pageHeight.isFinite ||
      pageHeight <= 0 ||
      !viewportHeight.isFinite ||
      viewportHeight <= 0) {
    return 0;
  }
  final alignment =
      position.viewportFraction -
      position.pageFraction * pageHeight / viewportHeight;
  return alignment.isFinite ? alignment : 0;
}
