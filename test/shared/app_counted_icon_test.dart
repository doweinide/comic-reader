import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/shared/widgets/app_counted_icon.dart';

void main() {
  testWidgets('数量由图标右上角向外延伸，零值与大数保留完整语义', (tester) async {
    const icon = Icon(Icons.bookmark);
    for (final scale in [1.0, 2.0]) {
      for (final count in <int?>[null, 0, 17, 1000]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Center(
                child: AppCountedIcon(size: 20, count: count, child: icon),
              ),
            ),
          ),
        );
        final counted = find.byType(AppCountedIcon);
        final text = find.descendant(of: counted, matching: find.byType(Text));
        final glyph = tester.getRect(find.byWidget(icon));
        final bounds = tester.getRect(counted);
        if (count == null) {
          expect(text, findsNothing);
          expect(bounds, glyph);
          continue;
        }
        final label = tester.widget<Text>(text);
        expect(label.data, count == 1000 ? '999+' : '$count');
        expect(label.style!.fontSize, lessThan(9));
        expect(tester.getSemantics(text).label, '$count');
        final badge = tester.getRect(text);
        expect(badge.left, inExclusiveRange(glyph.center.dx, glyph.right));
        expect(badge.top, lessThan(glyph.top));
        expect(badge.bottom, inExclusiveRange(glyph.top, glyph.top + 4));
        expect(badge.right, lessThanOrEqualTo(bounds.right + .001));
        expect(badge.height, lessThan(9 * scale));
      }
    }
  });

  testWidgets('浅色和深色下图标右上角的缺口均为透明', (tester) async {
    const capture = ValueKey('capture');
    const glyph = ColoredBox(color: Colors.red);
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const Center(
            child: RepaintBoundary(
              key: capture,
              child: AppCountedIcon(size: 24, count: 18, child: glyph),
            ),
          ),
        ),
      );
      final text = find.text('18');
      expect(
        tester.widget<Text>(text).style!.color,
        Theme.of(tester.element(text)).colorScheme.onSurfaceVariant,
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(capture),
      );
      final rect = tester
          .getRect(find.byWidget(glyph))
          .shift(-tester.getTopLeft(find.byKey(capture)));
      final alphas = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final data = (await image.toByteData())!;
          int alphaAt(double x, double y) => data.getUint8(
            (((rect.top + y) * 2).floor() * image.width +
                        ((rect.left + x) * 2).floor()) *
                    4 +
                3,
          );
          // 数字左侧的一像素间隙必须透底，左右下方保留实心图像。
          return [alphaAt(15.5, 2), alphaAt(14, 2), alphaAt(20, 7)];
        } finally {
          image.dispose();
        }
      });
      expect(alphas, [0, 255, 255]);
    }
  });
}
