import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/overflow_marquee.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('书名仅溢出时循环滚动，停用动画或宽度充足时恢复单行', (tester) async {
    const title = '长书名 · 漫画典藏作品集 第十二卷 特别增补版';
    const style = TextStyle(fontSize: 16);
    Future<void> mount(double width, {bool reduced = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Center(
                child: SizedBox(
                  width: width,
                  child: const OverflowMarquee(title, style: style),
                ),
              ),
            ),
          ),
        );
    await mount(100);
    final copy = find.text(title);
    expect(copy, findsNWidgets(2));
    final start = tester.getTopLeft(copy.first).dx;
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getTopLeft(copy.first).dx, closeTo(start - 34, .1));
    await tester.pump(const Duration(minutes: 1));
    expect(tester.getTopLeft(copy.first).dx, closeTo(start, .1));
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getTopLeft(copy.first).dx, closeTo(start - 34, .1));
    await mount(100, reduced: true);
    expect(copy, findsOneWidget);
    await mount(750);
    expect(copy, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
