import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/image_region_picker.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/forui_test_app.dart';
import '../helpers/image_region_decodes.dart';
import '../helpers/reader_bookmark_cover.dart';

final _portrait = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAEAAAACACAIAAAA04/g9AAAA0klEQVR4nO3PUQkAIBTAwBfWEIYwtCH8OITBAtxm7fN1wwUNaEEDWtCAFjSgBQ1oQQNa0IAWNKAFDWhBA1rQgBY0oAUNaEEDWtCAFjSgBQ1oQQNa0IAWNKAFDWhBA1rQgBY0oAUNaEEDWtCAFjSgBQ1oQQNa0IAWNKAFDWhBA1rQgBY0oAUNaEEDWtCAFjSgBQ1oQQNa0IAWNKAFDWhBA1rQgBY0oAUNaEEDWtCAFjSgBQ1oQQNa0IAWNKAFDWhBA1rQgBY0oAUNaEEDWtCAFjx2AaBmAqQ3k7FJAAAAAElFTkSuQmCC',
);
final _landscape = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAIAAAABACAIAAABdtOgoAAAAjUlEQVR4nO3RQQ0AIAzAwIlFBCIQjYw9ekkFNLk592mxWT+IBwBAOwAA2gEA0A4AgHYAALQDAKAdAADtAABoBwBAOwAA2gEA0A4AgHYAALQDAKAdAADtAABoBwBAOwAA2gEA0A4AgHYAALQDAKAdAADtAABoBwBAOwAA2gEA0A4AgHYAALQDAKAdAADtPkvGAqQRnUxfAAAAAElFTkSuQmCC',
);

final _viewport = find.byKey(const ValueKey('image-region-picker-viewport'));
final _zoom = find.byKey(const ValueKey('image-region-picker-zoom'));
final _detail = find.byKey(const ValueKey('image-region-picker-detail'));

Future<Uint8List> _longDetailPage() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
  for (var x = 0; x < 512; x += 4) {
    canvas.drawRect(
      Rect.fromLTWH(x.toDouble(), 0, 2, 8192),
      Paint()..color = Colors.black,
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(512, 8192);
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

Future<void> _waitForDetail(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 220));
  for (var i = 0; i < 80 && _detail.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(_detail, findsOneWidget);
}

Future<Future<ImageRegionSelection?> Function()> _openPicker(
  WidgetTester tester, {
  required Future<Uint8List> Function(int) readPage,
  int page = 1,
  int? pageCount,
  bool hasPrevious = false,
  bool hasNext = false,
  bool reverseHorizontal = false,
  ImageRegionSelection? initial,
}) async {
  late Future<ImageRegionSelection?> result;
  await tester.pumpWidget(
    MaterialApp(
      builder: withForuiTheme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => result = showImageRegionPicker(
              context: context,
              page: page,
              pageCount: pageCount,
              readPage: readPage,
              hasPrevious: hasPrevious,
              hasNext: hasNext,
              reverseHorizontal: reverseHorizontal,
              initial: initial,
            ),
            child: const Text('打开选区'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开选区'));
  await tester.pump();
  return () => result;
}

Future<void> _waitForImage(WidgetTester tester) async {
  for (var i = 0; i < 50 && _viewport.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 30));
  }
  await tester.pumpAndSettle();
  expect(_viewport, findsOneWidget);
}

Future<void> _dragRegion(
  WidgetTester tester,
  Offset from,
  Offset to, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final image = tester.getRect(_viewport);
  Offset position(Offset point) =>
      image.topLeft + Offset(point.dx * image.width, point.dy * image.height);
  await tester.dragFrom(
    position(from),
    position(to) - position(from),
    kind: kind,
  );
  await tester.pump();
}

void _expectRegion(Rect actual, Rect expected, {double tolerance = .015}) {
  expect(actual.left, closeTo(expected.left, tolerance));
  expect(actual.top, closeTo(expected.top, tolerance));
  expect(actual.right, closeTo(expected.right, tolerance));
  expect(actual.bottom, closeTo(expected.bottom, tolerance));
}

Rect _projectRegion(Rect region, Rect image) => Rect.fromLTWH(
  image.left + region.left * image.width,
  image.top + region.top * image.height,
  region.width * image.width,
  region.height * image.height,
);

void main() {
  for (final upwards in [false, true]) {
    testWidgets('裁剪角停在${upwards ? '上' : '下'}边缘可续选两页，松手保留对角原图位置', (
      tester,
    ) async {
      const anchor = 2;
      const crop = Rect.fromLTRB(.2, .25, .8, .75);
      final reads = <int>[];
      final result = await _openPicker(
        tester,
        page: anchor,
        pageCount: 5,
        hasPrevious: true,
        hasNext: true,
        initial: (
          rect: crop,
          aspectRatio: crop.width / (2 * crop.height),
          firstPage: anchor,
          secondPage: null,
          axis: Axis.vertical,
        ),
        readPage: (page) async {
          reads.add(page);
          return _portrait;
        },
      );
      await _waitForImage(tester);
      final stage = tester.getRect(
        find.ancestor(of: _viewport, matching: find.byType(InteractiveViewer)),
      );
      final original = _projectRegion(crop, tester.getRect(_viewport));
      final corner = upwards ? original.topLeft : original.bottomRight;
      final drag = await tester.startGesture(
        corner,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveTo(
        Offset(corner.dx, upwards ? stage.top + 1 : stage.bottom - 1),
      );
      final last = upwards ? 0 : 4;
      for (var i = 0; i < 100 && !reads.contains(last); i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
      }
      await drag.up();
      await _waitForImage(tester);
      expect(reads.toSet(), upwards ? {0, 1, 2} : {2, 3, 4});
      expect(tester.getSize(_viewport).aspectRatio, closeTo(.5 / 3, .003));
      await tester.tap(find.text('使用此区域'));
      await tester.pumpAndSettle();
      final selection = (await result())!;
      expect(selection.firstPage, upwards ? 0 : 2);
      expect(selection.secondPage, upwards ? 2 : 4);
      expect(selection.axis, Axis.vertical);
      if (upwards) {
        expect(selection.rect.bottom, closeTo((2 + crop.bottom) / 3, .015));
        expect(selection.rect.top, lessThan(1 / 3));
        expect(selection.rect.right, closeTo(crop.right, .015));
      } else {
        expect(selection.rect.top, closeTo(crop.top / 3, .015));
        expect(selection.rect.bottom, greaterThan(2 / 3));
        expect(selection.rect.left, closeTo(crop.left, .015));
      }
      await drainImageRegionDecodes(tester);
    });
  }

  testWidgets('直接拖上下边只改变高度，左右范围不跟随鼠标偏移', (tester) async {
    const crop = Rect.fromLTRB(.2, .25, .8, .75);
    final result = await _openPicker(
      tester,
      page: 0,
      pageCount: 1,
      initial: (
        rect: crop,
        aspectRatio: .6,
        firstPage: 0,
        secondPage: null,
        axis: Axis.vertical,
      ),
      readPage: (_) async => _portrait,
    );
    await _waitForImage(tester);
    await _dragRegion(
      tester,
      const Offset(.5, .25),
      const Offset(.6, .1),
      kind: PointerDeviceKind.mouse,
    );
    await _dragRegion(
      tester,
      const Offset(.5, .75),
      const Offset(.4, .91),
      kind: PointerDeviceKind.mouse,
    );
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final selection = (await result())!;
    _expectRegion(selection.rect, const Rect.fromLTRB(.2, .1, .8, .91));
  });

  testWidgets('触屏拖左边、鼠标拖右边只改变宽度，纵向偏移不影响上下边', (tester) async {
    final result = await _openPicker(tester, readPage: (_) async => _portrait);
    await _waitForImage(tester);
    await _dragRegion(tester, const Offset(0, .5), const Offset(.2, .7));
    await _dragRegion(
      tester,
      const Offset(1, .5),
      const Offset(.8, .3),
      kind: PointerDeviceKind.mouse,
    );
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    _expectRegion((await result())!.rect, const Rect.fromLTRB(.2, 0, .8, 1));
  });

  for (final handle in [
    Alignment.centerLeft,
    Alignment.centerRight,
    Alignment.bottomRight,
  ]) {
    testWidgets('小选区聚焦后拖动 $handle 到视口边缘，持续扩选到原图边界', (tester) async {
      final result = await _openPicker(
        tester,
        page: 0,
        pageCount: 1,
        readPage: (_) async => _landscape,
      );
      await _waitForImage(tester);
      const crop = Rect.fromLTRB(.44, .30, .56, .70);
      await _dragRegion(tester, Offset.zero, crop.topLeft);
      await _dragRegion(tester, const Offset(1, 1), crop.bottomRight);
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();

      final stage = tester.getRect(
        find.ancestor(of: _viewport, matching: find.byType(InteractiveViewer)),
      );
      final focused = tester.getRect(_viewport);
      expect(focused.left, lessThan(stage.left));
      expect(focused.right, greaterThan(stage.right));
      final left = handle.x < 0;
      final drag = await tester.startGesture(
        handle.withinRect(_projectRegion(crop, focused)),
        kind: left ? PointerDeviceKind.touch : PointerDeviceKind.mouse,
      );
      await drag.moveTo(handle.withinRect(stage.deflate(1)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final moved = tester.getRect(_viewport);
      expect((focused.left - moved.left) * handle.x, greaterThan(0));
      if (handle.y == 0) {
        expect(moved.top, focused.top);
      } else {
        expect(moved.top, lessThan(focused.top));
      }
      await tester.pumpAndSettle();
      final end = tester.getRect(_viewport);
      expect(
        left ? end.left : end.right,
        inInclusiveRange(stage.left, stage.right),
      );
      await drag.up();
      await tester.tap(find.text('使用此区域'));
      await tester.pumpAndSettle();
      final selection = (await result())!;
      expect(selection.secondPage, isNull);
      _expectRegion(
        selection.rect,
        Rect.fromLTRB(
          left ? 0 : crop.left,
          crop.top,
          left ? crop.right : 1,
          handle.y == 0 ? crop.bottom : 1,
        ),
        tolerance: .001,
      );
    });
  }

  testWidgets('聚焦后角点贴着右边，向下拖动只纵向滚动，宽度不变', (tester) async {
    final result = await _openPicker(tester, readPage: (_) async => _landscape);
    await _waitForImage(tester);
    const crop = Rect.fromLTRB(.35, .42, .65, .58);
    await _dragRegion(tester, Offset.zero, crop.topLeft);
    await _dragRegion(tester, const Offset(1, 1), crop.bottomRight);
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    final stage = tester.getRect(
      find.ancestor(of: _viewport, matching: find.byType(InteractiveViewer)),
    );
    final focused = tester.getRect(_viewport);
    final corner = _projectRegion(crop, focused).bottomRight;
    expect(stage.right - corner.dx, lessThan(20));
    final drag = await tester.startGesture(corner);
    await drag.moveTo(Offset(corner.dx, stage.bottom - 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final moved = tester.getRect(_viewport);
    expect(moved.left, focused.left);
    expect(moved.top, lessThan(focused.top));
    await drag.up();
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final selection = (await result())!;
    expect(selection.rect.left, closeTo(crop.left, .001));
    expect(selection.rect.right, closeTo(crop.right, .001));
    expect(selection.rect.bottom, greaterThan(crop.bottom));
  });

  testWidgets('手机上先完整展示原页，默认选择范围为整页', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    final result = await _openPicker(tester, readPage: (_) async => _portrait);
    await _waitForImage(tester);
    final viewport = tester.getRect(_viewport);
    expect(viewport.width / viewport.height, closeTo(.5, .001));
    expect(viewport.left, greaterThan(0));
    expect(viewport.right, lessThan(320));
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final selection = (await result())!;
    expect(selection.firstPage, 1);
    expect(selection.secondPage, isNull);
    expect(selection.rect, const Rect.fromLTRB(0, 0, 1, 1));
    expect(selection.aspectRatio, .5);
  });

  testWidgets('手机上四角都能改变选区，另一角保持原位', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    final result = await _openPicker(tester, readPage: (_) async => _portrait);
    await _waitForImage(tester);

    await _dragRegion(tester, const Offset(1, 0), const Offset(.85, .14));
    await _dragRegion(tester, const Offset(0, 1), const Offset(.2, .76));
    await _dragRegion(tester, const Offset(.2, .14), const Offset(.28, .22));
    await _dragRegion(tester, const Offset(.85, .76), const Offset(.78, .68));
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();

    const crop = Rect.fromLTRB(.28, .22, .78, .68);
    final selection = (await result())!;
    _expectRegion(selection.rect, crop);
    expect(selection.aspectRatio, closeTo(crop.width / (2 * crop.height), .03));
  });

  testWidgets('鼠标拖动选区内部可等尺寸平移，移到图片边界时限位', (tester) async {
    const crop = Rect.fromLTWH(.25, .25, .4, .3);
    final result = await _openPicker(
      tester,
      initial: (
        rect: crop,
        aspectRatio: crop.width / (2 * crop.height),
        firstPage: 1,
        secondPage: null,
        axis: Axis.vertical,
      ),
      readPage: (_) async => _portrait,
    );
    await _waitForImage(tester);
    await _dragRegion(
      tester,
      crop.center,
      const Offset(1.1, 1.15),
      kind: PointerDeviceKind.mouse,
    );
    await _dragRegion(
      tester,
      const Offset(.2, .2),
      const Offset(.45, .45),
      kind: PointerDeviceKind.mouse,
    );
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();

    final selection = (await result())!;
    _expectRegion(selection.rect, const Rect.fromLTRB(.6, .7, 1, 1));
    expect(selection.rect.width, closeTo(crop.width, .0001));
    expect(selection.rect.height, closeTo(crop.height, .0001));
  });

  testWidgets('手柄拖过对角时仍保留有效选区', (tester) async {
    const crop = Rect.fromLTRB(.2, .25, .6, .55);
    final result = await _openPicker(
      tester,
      initial: (
        rect: crop,
        aspectRatio: crop.width / (2 * crop.height),
        firstPage: 1,
        secondPage: null,
        axis: Axis.vertical,
      ),
      readPage: (_) async => _portrait,
    );
    await _waitForImage(tester);
    await _dragRegion(tester, crop.topLeft, const Offset(.9, .9));
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();

    final selection = (await result())!;
    expect(selection.rect.bottomRight, crop.bottomRight);
    expect(selection.rect.width, inExclusiveRange(0, crop.width));
    expect(selection.rect.height, inExclusiveRange(0, crop.height));
  });

  testWidgets('松手后延迟居中放大，继续调整时保存原图坐标', (tester) async {
    final result = await _openPicker(tester, readPage: (_) async => _portrait);
    await _waitForImage(tester);
    final original = tester.getRect(_viewport);
    final stage = tester.getRect(
      find.ancestor(of: _viewport, matching: find.byType(InteractiveViewer)),
    );
    const crop = Rect.fromLTRB(.2, .16, .62, .54);
    await _dragRegion(tester, Offset.zero, crop.topLeft);
    await _dragRegion(tester, const Offset(1, 1), crop.bottomRight);

    await tester.pump(const Duration(milliseconds: 1199));
    expect(tester.getRect(_viewport), original);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();

    final focused = tester.getRect(_viewport);
    final selection = _projectRegion(crop, focused);
    expect(focused.height, greaterThan(original.height * 2));
    expect(selection.center.dx, closeTo(stage.center.dx, 1));
    expect(selection.center.dy, closeTo(stage.center.dy, 1));
    expect(selection.height, greaterThan(stage.height * .8));
    expect(stage.contains(selection.topLeft), isTrue);
    expect(stage.contains(selection.bottomRight), isTrue);

    const adjusted = Rect.fromLTRB(.25, .2, .62, .54);
    await _dragRegion(tester, crop.topLeft, adjusted.topLeft);
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    _expectRegion((await result())!.rect, adjusted);
  });

  testWidgets('重新按住选区时取消等待中的自动放大', (tester) async {
    const initial = Rect.fromLTWH(.2, .2, .4, .3);
    final result = await _openPicker(
      tester,
      initial: (
        rect: initial,
        aspectRatio: initial.width / (2 * initial.height),
        firstPage: 1,
        secondPage: null,
        axis: Axis.vertical,
      ),
      readPage: (_) async => _portrait,
    );
    await _waitForImage(tester);
    final original = tester.getRect(_viewport);
    const offset = Offset(.1, .08);
    final crop = initial.shift(offset);
    await _dragRegion(tester, initial.center, crop.center);
    await tester.pump(const Duration(milliseconds: 700));

    final hold = await tester.startGesture(
      _projectRegion(crop, original).center,
    );
    await tester.pump(const Duration(milliseconds: 1300));
    expect(tester.getRect(_viewport), original);
    await hold.up();
    await tester.pump(const Duration(milliseconds: 1500));
    expect(tester.getRect(_viewport), original);

    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    _expectRegion((await result())!.rect, crop);
  });

  testWidgets('长图选区自动放大后补高清裁片，保留底图和原图坐标', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(780, 1688);
    addTearDown(tester.view.reset);
    final bytes = (await tester.runAsync(_longDetailPage))!;
    var reads = 0;
    const initial = Rect.fromLTWH(.25, .4, .5, .03125);
    final result = await _openPicker(
      tester,
      initial: (
        rect: initial,
        aspectRatio: 1,
        firstPage: 1,
        secondPage: null,
        axis: Axis.vertical,
      ),
      readPage: (_) async {
        reads++;
        return bytes;
      },
    );
    await _waitForImage(tester);
    final baseFinder = find.descendant(
      of: _viewport,
      matching: find.byType(ImageRegionCanvas),
    );
    final base = tester.widget<ImageRegionCanvas>(baseFinder).images.single;
    const delta = Offset(.08, .08);
    await _dragRegion(tester, initial.center, initial.center + delta);
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    await _waitForDetail(tester);

    final detail = tester.widget<RawImage>(_detail).image!;
    final crop = tester.getRect(_detail);
    final full = tester.getRect(_viewport);
    final oldPixelsInCrop = base.image.width * crop.width / full.width;
    expect(detail.width, greaterThan(oldPixelsInCrop * 2));
    expect(detail.width * detail.height, lessThanOrEqualTo(2 * 1024 * 1024));
    expect(
      tester.widget<ImageRegionCanvas>(baseFinder).images.single,
      same(base),
    );
    expect(reads, 1);

    final previous = detail;
    await tester.tap(find.text('移动图片'));
    await tester.pump();
    await tester.dragFrom(tester.getCenter(_detail), const Offset(20, -12));
    await tester.pump();
    expect(tester.widget<RawImage>(_detail).image, same(previous));
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    _expectRegion((await result())!.rect, initial.shift(delta));
    await drainImageRegionDecodes(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手动放大长图补高清，切换来源立即移除旧裁片', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(780, 1688);
    addTearDown(tester.view.reset);
    final bytes = (await tester.runAsync(_longDetailPage))!;
    final result = await _openPicker(
      tester,
      hasNext: true,
      readPage: (_) async => bytes,
    );
    await _waitForImage(tester);
    final zoom = tester.getRect(_zoom);
    await tester.tapAt(Offset(zoom.right - 9, zoom.center.dy));
    await tester.pump();
    await _waitForDetail(tester);
    await selectBookmarkCoverSource(tester, 'next-vertical');
    await tester.pump();
    expect(_detail, findsNothing);
    await _waitForImage(tester);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await result(), isNull);
    await drainImageRegionDecodes(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('双页可选择相邻页，左右拼接可横跨接缝并记录顺序', (tester) async {
    final reads = <int>[];
    final result = await _openPicker(
      tester,
      hasPrevious: true,
      hasNext: true,
      reverseHorizontal: true,
      readPage: (index) async {
        reads.add(index);
        return index == 1 ? _portrait : _landscape;
      },
    );
    await _waitForImage(tester);
    expect(reads, [1]);
    expect(find.text('第 2 页'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('image-region-source-menu')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('image-region-source-previous-vertical')),
      findsNothing,
    );
    await selectBookmarkCoverSource(tester, 'next-vertical');
    await tester.pump();
    await _waitForImage(tester);
    expect(reads, [1, 2]);
    expect(find.text('第 2、3 页'), findsOneWidget);
    await selectBookmarkCoverSource(tester, 'previous-vertical');
    await tester.pump();
    await _waitForImage(tester);
    expect(reads, [1, 2, 0]);
    await selectBookmarkCoverSource(tester, 'next-horizontal');
    await tester.pump();
    await _waitForImage(tester);
    expect(tester.getSize(_viewport).aspectRatio, closeTo(2.5, .001));
    const crop = Rect.fromLTWH(.63, .1, .33, .45);
    await _dragRegion(tester, Offset.zero, crop.topLeft);
    await _dragRegion(tester, const Offset(1, 1), crop.bottomRight);
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final selection = (await result())!;
    expect(selection.axis, Axis.horizontal);
    expect(selection.firstPage, 2);
    expect(selection.secondPage, 1);
    expect(selection.rect.left, closeTo(crop.left, .01));
    expect(selection.rect.right, greaterThan(.8));
    expect(selection.aspectRatio, closeTo(2.5 * crop.width / crop.height, .04));
  });

  testWidgets('单页手选范围首次切到 RTL 横拼时，按不同宽高比映射到同一画面', (tester) async {
    final result = await _openPicker(
      tester,
      hasNext: true,
      reverseHorizontal: true,
      readPage: (page) async => page == 1 ? _portrait : _landscape,
    );
    await _waitForImage(tester);
    const crop = Rect.fromLTRB(.2, .15, .7, .8);
    await _dragRegion(tester, Offset.zero, crop.topLeft);
    await _dragRegion(tester, const Offset(1, 1), crop.bottomRight);
    await selectBookmarkCoverSource(tester, 'next-horizontal');
    await _waitForImage(tester);
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final saved = (await result())!;
    expect(
      (saved.firstPage, saved.secondPage, saved.axis),
      (2, 1, Axis.horizontal),
    );
    // At equal height the 2:1 neighbour fills the left 80%, while the
    // 1:2 bookmarked page occupies only the right 20% of the joined canvas.
    _expectRegion(saved.rect, const Rect.fromLTRB(.84, .15, .94, .8));
    expect(saved.aspectRatio, closeTo(.5 * crop.width / crop.height, .025));
  });

  testWidgets('从三页反向拼接切到中间的书签页，保留不同比例原图上的选区', (tester) async {
    final result = await _openPicker(
      tester,
      page: 1,
      pageCount: 3,
      hasPrevious: true,
      hasNext: true,
      initial: (
        firstPage: 2,
        secondPage: 0,
        axis: Axis.vertical,
        aspectRatio: .6,
        rect: const Rect.fromLTRB(.2, 1 / 3, .8, 2 / 3),
      ),
      readPage: (page) async => page == 1 ? _portrait : _landscape,
    );
    await _waitForImage(tester);
    expect(tester.getSize(_viewport).aspectRatio, closeTo(1 / 3, .001));
    await selectBookmarkCoverSource(tester, 'single');
    await _waitForImage(tester);
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final saved = (await result())!;
    expect((saved.firstPage, saved.secondPage), (1, null));
    _expectRegion(saved.rect, const Rect.fromLTRB(.2, .25, .8, .75));
    await drainImageRegionDecodes(tester);
  });

  testWidgets('旧双页选区回单页时只保留书签页上的交集', (tester) async {
    final result = await _openPicker(
      tester,
      hasNext: true,
      initial: (
        rect: const Rect.fromLTRB(.7, .2, .92, .84),
        aspectRatio: 2.5 * .22 / .64,
        firstPage: 2,
        secondPage: 1,
        axis: Axis.horizontal,
      ),
      readPage: (page) async => page == 1 ? _portrait : _landscape,
    );
    await _waitForImage(tester);
    await selectBookmarkCoverSource(tester, 'single');
    await _waitForImage(tester);
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final saved = (await result())!;
    expect(saved.firstPage, 1);
    expect(saved.secondPage, isNull);
    _expectRegion(saved.rect, const Rect.fromLTRB(0, .2, .6, .84));
  });

  testWidgets('旧横拼邻页一直未返回也能即时改存当前页的交集', (tester) async {
    final neighbor = Completer<Uint8List>();
    final reads = <int>[];
    final result = await _openPicker(
      tester,
      hasNext: true,
      initial: (
        rect: const Rect.fromLTRB(.7, .2, .92, .84),
        aspectRatio: 2.5 * .22 / .64,
        firstPage: 2,
        secondPage: 1,
        axis: Axis.horizontal,
      ),
      readPage: (page) {
        reads.add(page);
        return page == 2 ? neighbor.future : Future.value(_portrait);
      },
    );
    try {
      await tester.pump(const Duration(milliseconds: 300));
      expect(reads, [2, 1]);
      expect(_viewport, findsNothing);
      await selectBookmarkCoverSource(tester, 'single');
      // Use bounded pumps: a broken implementation would wait indefinitely
      // for the old neighbour and never expose an editable single page.
      for (var i = 0; i < 40 && _viewport.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(_viewport, findsOneWidget);
      await tester.tap(find.text('使用此区域'));
      await tester.pumpAndSettle();
      final saved = (await result())!;
      expect(saved.firstPage, 1);
      expect(saved.secondPage, isNull);
      _expectRegion(saved.rect, const Rect.fromLTRB(0, .2, .6, .84));
      expect(neighbor.isCompleted, isFalse);
    } finally {
      neighbor.completeError(StateError('已离开的相邻页'));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('双页载入时切回单页，迟到失败不覆盖当前手动选区', (tester) async {
    final delayedPage = Completer<Uint8List>();
    final reads = <int>[];
    final result = await _openPicker(
      tester,
      hasNext: true,
      readPage: (page) {
        reads.add(page);
        return page == 2 ? delayedPage.future : Future.value(_portrait);
      },
    );
    await _waitForImage(tester);
    const crop = Rect.fromLTRB(.18, .12, .85, .77);
    await _dragRegion(tester, Offset.zero, crop.topLeft);
    await _dragRegion(tester, const Offset(1, 1), crop.bottomRight);
    await selectBookmarkCoverSource(tester, 'next-vertical');
    expect(reads, [1, 2]);
    await selectBookmarkCoverSource(tester, 'single');
    delayedPage.completeError(StateError('迟到的损坏页'));
    await _waitForImage(tester);
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final chosen = (await result())!;
    expect(chosen.firstPage, 1);
    expect(chosen.secondPage, isNull);
    _expectRegion(chosen.rect, crop);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同一相邻页的横拼、竖拼以及另一个相邻页分别记住选区', (tester) async {
    final result = await _openPicker(
      tester,
      hasPrevious: true,
      hasNext: true,
      reverseHorizontal: true,
      readPage: (page) async => page == 1 ? _portrait : _landscape,
    );
    await _waitForImage(tester);
    await selectBookmarkCoverSource(tester, 'next-horizontal');
    await _waitForImage(tester);
    const crop = Rect.fromLTRB(.2, .13, .86, .79);
    await _dragRegion(tester, Offset.zero, crop.topLeft);
    await _dragRegion(tester, const Offset(1, 1), crop.bottomRight);
    for (final source in ['next-vertical', 'previous-horizontal']) {
      await selectBookmarkCoverSource(tester, source);
      await _waitForImage(tester);
      await tester.tap(find.text('整页'));
      await tester.pump();
      await _dragRegion(tester, Offset.zero, const Offset(.32, .4));
    }
    await selectBookmarkCoverSource(tester, 'next-horizontal');
    await _waitForImage(tester);
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final saved = (await result())!;
    _expectRegion(saved.rect, crop);
    expect(saved.firstPage, 2);
    expect(saved.secondPage, 1);
    expect(saved.axis, Axis.horizontal);
  });

  testWidgets('载入历史双页选区时保留原拼接顺序，整页可重置范围', (tester) async {
    final reads = <int>[];
    final result = await _openPicker(
      tester,
      hasNext: true,
      initial: (
        rect: const Rect.fromLTWH(.7, .1, .25, .5),
        aspectRatio: 1.25,
        firstPage: 2,
        secondPage: 1,
        axis: Axis.horizontal,
      ),
      readPage: (index) async {
        reads.add(index);
        return index == 1 ? _portrait : _landscape;
      },
    );
    await _waitForImage(tester);
    expect(reads, [2, 1]);
    await tester.tap(find.text('整页'));
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final selection = (await result())!;
    expect(selection.rect, const Rect.fromLTWH(0, 0, 1, 1));
    expect(selection.firstPage, 2);
    expect(selection.secondPage, 1);
    expect(selection.aspectRatio, 2.5);
  });

  testWidgets('短窗口放大平移页面后，仍可按原图坐标移动选区', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 450);
    addTearDown(tester.view.reset);
    const crop = Rect.fromLTWH(.24, .44, .24, .12);
    final result = await _openPicker(
      tester,
      initial: (
        rect: crop,
        aspectRatio: 1,
        firstPage: 1,
        secondPage: null,
        axis: Axis.vertical,
      ),
      readPage: (_) async => _portrait,
    );
    await _waitForImage(tester);
    final fit = tester.getRect(_viewport);
    await tester.ensureVisible(_zoom);
    final zoom = tester.getRect(_zoom);
    await tester.tapAt(Offset(zoom.left + zoom.width * .3, zoom.center.dy));
    await tester.pump();
    final zoomed = tester.getRect(_viewport);
    expect(zoomed.height, greaterThan(fit.height * 2));

    await tester.tap(find.text('移动图片'));
    await tester.pump();
    await tester.dragFrom(zoomed.center, const Offset(30, -25));
    await tester.pumpAndSettle();
    final moved = tester.getRect(_viewport);
    expect(moved.center.dx, greaterThan(zoomed.center.dx + 10));

    await tester.tap(find.text('框选'));
    await tester.pump();
    const delta = Offset(.05, .02);
    await _dragRegion(tester, crop.center, crop.center + delta);
    expect(tester.getRect(_viewport), moved);
    await tester.ensureVisible(find.text('使用此区域'));
    await tester.tap(find.text('使用此区域'));
    await tester.pumpAndSettle();
    final selection = (await result())!;
    _expectRegion(selection.rect, crop.shift(delta));
    expect(selection.aspectRatio, closeTo(1, .04));
  });

  testWidgets('窄屏大字体编辑和短横屏可切换面板，保存与取消位于顶部', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 650);
    addTearDown(tester.view.reset);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => withForuiTheme(
          context,
          MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.65)),
            child: child!,
          ),
        ),
        home: Scaffold(
          body: ImageRegionEditor(
            title: '编辑书签',
            saveLabel: '保存书签',
            page: 1,
            hasNext: true,
            readPage: (_) async => _portrait,
            onSave: (_) async => null,
            details: TextField(controller: controller),
          ),
        ),
      ),
    );
    await _waitForImage(tester);
    expect(find.byType(TextField), findsNothing);
    expect(
      tester.getBottomLeft(find.text('保存书签')).dy,
      lessThan(tester.getTopLeft(find.text('封面')).dy),
    );
    await tester.tap(find.text('书签信息'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '保留这格');
    tester.view.physicalSize = const Size(690, 320);
    await tester.pumpAndSettle();
    expect(find.text('保留这格'), findsOneWidget);
    await tester.tap(find.text('封面'));
    await tester.pumpAndSettle();
    expect(_viewport, findsOneWidget);
    expect(find.text('保存书签').hitTestable(), findsOneWidget);
    expect(find.text('取消').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('读取未完成时可取消并忽略迟到失败', (tester) async {
    final pending = Completer<Uint8List>();
    final result = await _openPicker(tester, readPage: (_) => pending.future);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('使用此区域'));
    expect(find.text('选择书签封面'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await result(), isNull);
    pending.completeError(StateError('页面已失效'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
