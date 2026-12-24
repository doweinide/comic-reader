import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, ScrollCacheExtent;
import 'package:flutter_starter/features/reader/presentation/widgets/reader_bookmark_drag.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Image _image(int width, int height, {Color color = Colors.blue}) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(width, height);
  } finally {
    picture.dispose();
  }
}

const _full = Rect.fromLTWH(0, 0, 1, 1);

void main() {
  late ReaderBookmarkDrag drag;
  late GlobalKey frame;
  setUp(() {
    frame = GlobalKey();
    drag = ReaderBookmarkDrag();
  });
  tearDown(() => drag.dispose());

  Future<void> mount(WidgetTester t, Size size, Widget child) async {
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: CustomPaint(
              key: frame,
              foregroundPainter: ReaderBookmarkDragPainter(drag),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  Widget page(
    ui.Image image,
    int index, {
    Rect crop = _full,
    int rotation = 0,
    Widget? child,
  }) => BookmarkSelectionPage(
    page: index,
    nativeSize: Size(image.width.toDouble(), image.height.toDouble()),
    crop: crop,
    quarterTurns: rotation,
    child: child ?? RawImage(image: image, fit: BoxFit.contain),
  );

  void expectRect(Rect actual, Rect expected) {
    expect(actual.left, closeTo(expected.left, 1e-6));
    expect(actual.right, closeTo(expected.right, 1e-6));
    expect(actual.top, closeTo(expected.top, 1e-6));
    expect(actual.bottom, closeTo(expected.bottom, 1e-6));
  }

  testWidgets('忽略留白和零面积，反向拖动按真实绘图区映射', (tester) async {
    final image = _image(200, 200);
    addTearDown(image.dispose);
    await mount(tester, const Size(300, 200), page(image, 3));
    drag.begin(frame.currentContext!, const Offset(30, 10));
    expect(drag.end(const Offset(260, 160)), isNull);
    drag.begin(frame.currentContext!, const Offset(90, 40));
    expect(drag.end(const Offset(90, 160)), isNull);
    drag.begin(frame.currentContext!, const Offset(210, 160));
    drag.move(const Offset(90, 40));
    expect(drag.highlights, [const Rect.fromLTRB(90, 40, 210, 160)]);
    final result = drag.end(const Offset(90, 40))!;
    expect(result.page, 3);
    expect(result.selection.secondPage, isNull);
    expectRect(result.selection.rect, const Rect.fromLTRB(.2, .2, .8, .8));
  });

  testWidgets('缩放与旋转后恢复原始方向坐标并限制到页视口', (tester) async {
    final image = _image(200, 100);
    addTearDown(image.dispose);
    await mount(
      tester,
      const Size(200, 200),
      page(
        image,
        0,
        rotation: 1,
        child: ClipRect(
          child: Transform.scale(
            alignment: Alignment.topLeft,
            scale: 2,
            child: RotatedBox(
              quarterTurns: 1,
              child: RawImage(image: image, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
    drag.begin(frame.currentContext!, const Offset(180, 20));
    final result = drag.end(const Offset(120, 80))!;
    expectRect(result.selection.rect, const Rect.fromLTRB(.05, .6, .2, .9));
    expect(result.selection.aspectRatio, closeTo(1.0, 1e-6));
  });

  testWidgets('拆分半页从被平移的图像还原位置，越界拖动止于原图边缘', (tester) async {
    final image = _image(200, 100);
    addTearDown(image.dispose);
    await mount(
      tester,
      const Size(100, 100),
      page(
        image,
        7,
        crop: const Rect.fromLTRB(.5, 0, 1, 1),
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: 200,
            maxWidth: 200,
            child: Transform.translate(
              offset: const Offset(-100, 0),
              child: RawImage(image: image, fit: BoxFit.fill),
            ),
          ),
        ),
      ),
    );
    drag.begin(frame.currentContext!, const Offset(10, 20));
    final result = drag.end(const Offset(210, 90))!;
    expectRect(result.selection.rect, const Rect.fromLTRB(.55, .2, 1, .9));
    expect(result.page, 7);
  });

  testWidgets('从三个可见行的中间页向两侧跨缝，选区随当前拖动方向更新', (tester) async {
    drag.dispose();
    drag = ReaderBookmarkDrag(pageAxis: Axis.vertical);
    const middlePage = 2002; // UI page 2003, with both adjacent pages visible.
    final top = _image(200, 100),
        middle = _image(200, 150),
        bottom = _image(400, 100);
    addTearDown(top.dispose);
    addTearDown(middle.dispose);
    addTearDown(bottom.dispose);
    await mount(
      tester,
      const Size(200, 300),
      Column(
        children: [
          SizedBox(width: 200, height: 100, child: page(top, middlePage - 1)),
          SizedBox(width: 200, height: 150, child: page(middle, middlePage)),
          SizedBox(width: 200, height: 50, child: page(bottom, middlePage + 1)),
        ],
      ),
    );
    drag.begin(frame.currentContext!, const Offset(40, 200));
    drag.move(const Offset(160, 275));
    expect(drag.highlights, hasLength(2));
    expectRect(drag.highlights[0], const Rect.fromLTRB(40, 200, 160, 250));
    expectRect(drag.highlights[1], const Rect.fromLTRB(40, 250, 160, 275));
    drag.move(const Offset(160, 50));
    expect(drag.highlights, hasLength(2));
    expectRect(drag.highlights[0], const Rect.fromLTRB(40, 50, 160, 100));
    expectRect(drag.highlights[1], const Rect.fromLTRB(40, 100, 160, 200));
    final result = drag.end(const Offset(160, 50))!;
    expect(result.page, middlePage);
    expect(result.selection.firstPage, middlePage - 1);
    expect(result.selection.secondPage, middlePage);
    expect(result.selection.axis, Axis.vertical);
    expectRect(result.selection.rect, const Rect.fromLTRB(.2, .2, .8, .8));
    expect(result.selection.aspectRatio, closeTo(.8, .0001));
  });

  testWidgets('长图接缝只露出两段时，选区包含第8755与8756页的正确像素', (tester) async {
    drag.dispose();
    drag = ReaderBookmarkDrag(pageAxis: Axis.vertical);
    final image = _image(200, 1000);
    addTearDown(image.dispose);
    final scroll = ScrollController(initialScrollOffset: 900);
    addTearDown(scroll.dispose);
    await mount(
      tester,
      const Size(200, 180),
      SingleChildScrollView(
        controller: scroll,
        child: Column(
          children: [
            for (final index in [8754, 8755])
              SizedBox(width: 200, height: 1000, child: page(image, index)),
          ],
        ),
      ),
    );
    drag.begin(frame.currentContext!, const Offset(160, 160));
    drag.move(const Offset(40, 20));
    expect(drag.highlights, hasLength(2));
    expectRect(drag.highlights[0], const Rect.fromLTRB(40, 20, 160, 100));
    expectRect(drag.highlights[1], const Rect.fromLTRB(40, 100, 160, 160));
    final result = drag.end(const Offset(40, 20))!;
    expect(result.page, 8755);
    expect(result.selection.firstPage, 8754);
    expect(result.selection.secondPage, 8755);
    expect(result.selection.axis, Axis.vertical);
    expectRect(result.selection.rect, const Rect.fromLTRB(.2, .46, .8, .53));
  });

  testWidgets('连续滚过多行后保留原图锚点与可见高亮，可向回缩小', (tester) async {
    drag.dispose();
    drag = ReaderBookmarkDrag(pageAxis: Axis.vertical);
    final image = _image(200, 300);
    addTearDown(image.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await mount(
      tester,
      const Size(200, 160),
      ListView.builder(
        controller: scroll,
        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
        itemCount: 4,
        itemExtent: 300,
        itemBuilder: (_, index) => page(image, index),
      ),
    );
    const pointer = Offset(160, 100);
    drag.begin(
      frame.currentContext!,
      const Offset(40, 60),
      scrollPosition: scroll.position,
    );
    expect(drag.limitScrollDelta(1000), 300);
    scroll.jumpTo(340);
    await tester.pump();
    expect(
      find.byWidgetPredicate((w) => w is BookmarkSelectionPage && w.page == 0),
      findsNothing,
    );
    drag.move(pointer);
    expectRect(drag.highlights.single, const Rect.fromLTRB(40, 0, 160, 100));
    var repaints = 0;
    drag.addListener(() => repaints++);
    drag.move(pointer);
    expect(repaints, 0);
    expect(drag.limitScrollDelta(1000), 260);

    // The third row is newly laid out; the two earlier rows are recycled.
    scroll.jumpTo(700);
    await tester.pump();
    drag.move(pointer);
    expectRect(drag.highlights.single, const Rect.fromLTRB(40, 0, 160, 100));
    expect(drag.limitScrollDelta(20), 20);
    scroll.jumpTo(40);
    await tester.pump();
    drag.move(pointer);
    expectRect(drag.highlights.single, const Rect.fromLTRB(40, 20, 160, 100));

    scroll.jumpTo(700);
    await tester.pump();
    final result = drag.end(pointer)!;
    expect(result.page, 0);
    expect(result.selection.firstPage, 0);
    expect(result.selection.secondPage, 2);
    expectRect(
      result.selection.rect,
      const Rect.fromLTRB(.2, 60 / 900, .8, 800 / 900),
    );
  });

  testWidgets('反向框选不同高度的三页，高亮像素覆盖所有独立重绘的页面', (tester) async {
    drag.dispose();
    drag = ReaderBookmarkDrag(pageAxis: Axis.vertical);
    final capture = GlobalKey();
    final heights = [60, 120, 100];
    final images = [
      for (final h in heights) _image(200, h, color: Colors.black),
    ];
    for (final img in images) {
      addTearDown(img.dispose);
    }
    final middle = ValueNotifier(images[1]);
    final replacement = _image(200, heights[1], color: const Color(0xffff0000));
    addTearDown(middle.dispose);
    addTearDown(replacement.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: capture,
            child: SizedBox(
              width: 200,
              height: 280,
              child: drag.buildCanvas(
                Column(
                  children: [
                    for (var i = 0; i < heights.length; i++)
                      SizedBox(
                        height: heights[i].toDouble(),
                        width: 200,
                        child: RepaintBoundary(
                          child: i == 1
                              ? ValueListenableBuilder(
                                  valueListenable: middle,
                                  builder: (_, image, _) => page(image, 6),
                                )
                              : page(images[i], 5 + i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    drag.begin(drag.canvasKey.currentContext!, const Offset(160, 240));
    drag.move(const Offset(40, 30));
    await tester.pump();
    expect(drag.highlights, hasLength(3));
    // The middle row receives its final decoded image while the pointer is still.
    middle.value = replacement;
    await tester.pump();
    final boundary =
        capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final snapshot = boundary.toImageSync();
    final bytes = await tester.runAsync(() => snapshot.toByteData());
    snapshot.dispose();
    expect(bytes!.getUint8((100 * 200 + 20) * 4), 255);
    for (final y in [40, 100, 200]) {
      int blue(int x) => bytes.getUint8((y * 200 + x) * 4 + 2);
      expect(blue(20), 0);
      expect(blue(80), greaterThan(10));
    }
    final result = drag.end(const Offset(40, 30))!;
    expect(result.page, 7);
    expect(result.selection.firstPage, 5);
    expect(result.selection.secondPage, 7);
    expectRect(
      result.selection.rect,
      const Rect.fromLTRB(.2, 30 / 280, .8, 240 / 280),
    );
  });

  testWidgets('旋转后的上下跨页选区还原为原图的横向拼接', (tester) async {
    drag.dispose();
    drag = ReaderBookmarkDrag(pageAxis: Axis.vertical);
    final image = _image(120, 120);
    addTearDown(image.dispose);
    await mount(
      tester,
      const Size(120, 240),
      Column(
        children: [
          for (final n in [3, 4])
            Expanded(
              child: page(
                image,
                n,
                rotation: 3,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: RawImage(image: image, fit: BoxFit.contain),
                ),
              ),
            ),
        ],
      ),
    );
    drag.begin(frame.currentContext!, const Offset(96, 60));
    final result = drag.end(const Offset(24, 180))!;
    expect(result.page, 3);
    expect(result.selection.firstPage, 4);
    expect(result.selection.secondPage, 3);
    expect(result.selection.axis, Axis.horizontal);
    expectRect(result.selection.rect, const Rect.fromLTRB(.25, .2, .75, .8));
  });

  testWidgets('右开双页跨缝按视觉页序拼接，锚点保留在鼠标按下页', (tester) async {
    final image = _image(180, 180);
    addTearDown(image.dispose);
    await mount(
      tester,
      const Size(300, 200),
      Row(
        children: [
          Expanded(child: page(image, 5)),
          Expanded(child: page(image, 4)),
        ],
      ),
    );
    drag.begin(frame.currentContext!, const Offset(225, 55));
    drag.move(const Offset(75, 145));
    expect(drag.highlights.length, 2);
    final result = drag.end(const Offset(75, 145))!;
    expect(result.page, 4);
    expect(result.selection.firstPage, 5);
    expect(result.selection.secondPage, 4);
    expect(result.selection.axis, Axis.horizontal);
    expectRect(result.selection.rect, const Rect.fromLTRB(.25, .2, .75, .8));
    expect(result.selection.aspectRatio, closeTo(5 / 3, 1e-6));
  });
  testWidgets('不同宽高的双页高亮与拼接原图中的实际选区一致', (tester) async {
    final narrow = _image(100, 200);
    final wide = _image(200, 100);
    addTearDown(narrow.dispose);
    addTearDown(wide.dispose);
    await mount(
      tester,
      const Size(300, 200),
      Row(
        children: [
          Expanded(child: page(narrow, 2)),
          Expanded(child: page(wide, 3)),
        ],
      ),
    );
    drag.begin(frame.currentContext!, const Offset(75, 80));
    drag.move(const Offset(225, 125));
    expectRect(
      drag.highlights[0],
      Rect.fromLTRB(75, 200 * 7 / 30, 125, 200 * 5 / 6),
    );
    expectRect(drag.highlights[1], const Rect.fromLTRB(150, 80, 225, 125));
    final region = drag.end(const Offset(225, 125))!.selection;
    expectRect(region.rect, Rect.fromLTRB(.1, 7 / 30, .6, 5 / 6));
  });
}
