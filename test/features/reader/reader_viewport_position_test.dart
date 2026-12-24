import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/reader/presentation/reader_viewport_position.dart';

void main() {
  test('长图中段以页内可见点恢复，支持远小于零的alignment', () {
    final position = viewportPositionForItem(
      pageIndex: 4,
      leadingEdge: -3,
      trailingEdge: 2,
    );
    expect(position, (pageIndex: 4, pageFraction: 0.6, viewportFraction: 0.0));
    expect(
      viewportAlignmentFor(
        position: position!,
        pageHeight: 3000,
        viewportHeight: 600,
      ),
      -3,
    );
  });

  test('短页在视口下方开始时保留视口内锚点，不强制对齐顶部', () {
    final position = viewportPositionForItem(
      pageIndex: 2,
      leadingEdge: 0.35,
      trailingEdge: 0.85,
    );
    expect(position, (pageIndex: 2, pageFraction: 0.0, viewportFraction: 0.35));
    expect(
      viewportAlignmentFor(
        position: position!,
        pageHeight: 750,
        viewportHeight: 1000,
      ),
      0.35,
    );
  });

  test('页面与视口尺寸变化后同一页内内容点仍位于原视口比例', () {
    final position = viewportPositionForItem(
      pageIndex: 1,
      leadingEdge: -2,
      trailingEdge: 3,
    )!;
    expect(position.pageFraction, 0.4);

    for (final dimensions in [
      (pageHeight: 5000.0, viewportHeight: 1000.0),
      (pageHeight: 2500.0, viewportHeight: 800.0),
      (pageHeight: 10000.0, viewportHeight: 600.0),
    ]) {
      final alignment = viewportAlignmentFor(
        position: position,
        pageHeight: dimensions.pageHeight,
        viewportHeight: dimensions.viewportHeight,
      );
      final restoredPoint =
          alignment +
          position.pageFraction *
              dimensions.pageHeight /
              dimensions.viewportHeight;
      expect(restoredPoint, closeTo(position.viewportFraction, 1e-12));
    }
    expect(
      viewportAlignmentFor(
        position: position,
        pageHeight: 2500,
        viewportHeight: 800,
      ),
      -1.25,
    );
  });

  test('交界页和超长页的采样在相同几何下可还原原行首位置', () {
    for (final edges in [
      (leading: -8.0, trailing: 2.0),
      (leading: -0.5, trailing: 0.3),
      (leading: 0.0, trailing: 1.0),
      (leading: 0.1, trailing: 0.4),
      (leading: 0.6, trailing: 1.4),
    ]) {
      final position = viewportPositionForItem(
        pageIndex: 0,
        leadingEdge: edges.leading,
        trailingEdge: edges.trailing,
      )!;
      expect(position.pageFraction, inInclusiveRange(0.0, 1.0));
      expect(position.viewportFraction, inInclusiveRange(0.0, 1.0));
      expect(
        viewportAlignmentFor(
          position: position,
          pageHeight: (edges.trailing - edges.leading) * 600,
          viewportHeight: 600,
        ),
        closeTo(edges.leading, 1e-12),
      );
    }
  });

  test('无交集、反向、零高与非有限条目无法生成位置', () {
    for (final edges in [
      (leading: 1.0, trailing: 2.0),
      (leading: 2.0, trailing: 3.0),
      (leading: -1.0, trailing: 0.0),
      (leading: -2.0, trailing: -1.0),
      (leading: 0.5, trailing: 0.5),
      (leading: 0.8, trailing: 0.2),
      (leading: double.nan, trailing: 0.5),
      (leading: 0.0, trailing: double.nan),
      (leading: double.negativeInfinity, trailing: 0.5),
      (leading: 0.0, trailing: double.infinity),
      (leading: -1e308, trailing: 1e308),
    ]) {
      expect(
        viewportPositionForItem(
          pageIndex: 0,
          leadingEdge: edges.leading,
          trailingEdge: edges.trailing,
        ),
        isNull,
      );
    }
    expect(
      viewportPositionForItem(pageIndex: -1, leadingEdge: 0, trailingEdge: 1),
      isNull,
    );
  });

  test('无效尺寸与溢出几何降级为顶部对齐', () {
    const position = (pageIndex: 0, pageFraction: 0.5, viewportFraction: 0.0);
    for (final dimensions in [
      (pageHeight: 0.0, viewportHeight: 600.0),
      (pageHeight: -1.0, viewportHeight: 600.0),
      (pageHeight: double.nan, viewportHeight: 600.0),
      (pageHeight: double.infinity, viewportHeight: 600.0),
      (pageHeight: 1200.0, viewportHeight: 0.0),
      (pageHeight: 1200.0, viewportHeight: -1.0),
      (pageHeight: 1200.0, viewportHeight: double.nan),
      (pageHeight: 1200.0, viewportHeight: double.infinity),
      (pageHeight: 1e308, viewportHeight: 1e-308),
    ]) {
      expect(
        viewportAlignmentFor(
          position: position,
          pageHeight: dimensions.pageHeight,
          viewportHeight: dimensions.viewportHeight,
        ),
        0,
      );
    }
  });

  test('无效页码或归一化比例降级为顶部对齐', () {
    for (final position in [
      (pageIndex: -1, pageFraction: 0.5, viewportFraction: 0.0),
      (pageIndex: 0, pageFraction: -0.1, viewportFraction: 0.0),
      (pageIndex: 0, pageFraction: 1.1, viewportFraction: 0.0),
      (pageIndex: 0, pageFraction: double.nan, viewportFraction: 0.0),
      (pageIndex: 0, pageFraction: double.infinity, viewportFraction: 0.0),
      (pageIndex: 0, pageFraction: 0.5, viewportFraction: -0.1),
      (pageIndex: 0, pageFraction: 0.5, viewportFraction: 1.1),
      (pageIndex: 0, pageFraction: 0.5, viewportFraction: double.nan),
      (pageIndex: 0, pageFraction: 0.5, viewportFraction: double.infinity),
    ]) {
      expect(
        viewportAlignmentFor(
          position: position,
          pageHeight: 1200,
          viewportHeight: 600,
        ),
        0,
      );
    }
  });
}
