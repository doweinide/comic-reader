import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/domain/entities/page_color_index.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_display.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_browse_gallery.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_gallery.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';
import 'package:flutter_starter/shared/widgets/page_thumbnail_image.dart';

import '../../helpers/image_region_decodes.dart';
import '../../helpers/forui_test_app.dart';

final _tall = img.encodePng(
  img.Image(width: 48, height: 480)..clear(img.ColorRgb8(46, 100, 180)),
);
final _short = img.encodePng(
  img.Image(width: 48, height: 60)..clear(img.ColorRgb8(220, 70, 30)),
);
final _hits = [
  for (var page = 0; page < 60; page++)
    PageColorHit(
      comicId: 5,
      chapterId: 7,
      page: page,
      comicTitle: '夜航',
      chapterTitle: '第一话',
      path: '/comic/night.cbz',
      revision: 'night-v1',
      rgb: 0x2e64b4,
      score: 1,
      swatches: page == 0
          ? const [
              BookmarkImageSwatch(rgb: 0x2e64b4, fraction: .6),
              BookmarkImageSwatch(rgb: 0xe8a922, fraction: .15),
            ]
          : const [],
    ),
];

Finder _card(int page) => find.byKey(ValueKey(('page-color-hit', 7, page)));
Finder _thumbnail(int page) =>
    find.descendant(of: _card(page), matching: find.byType(PageThumbnailImage));
final _preview = find.byKey(const ValueKey('page-color-hover-preview'));
final _image = find.byKey(const ValueKey('page-color-hover-image'));

Future<void> _show(
  WidgetTester tester,
  List<PageColorHit> opened, {
  String layout = 'masonry',
  ValueChanged<int>? onColor,
  bool browse = false,
  bool showControls = false,
  Size viewport = const Size(1120, 820),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final storage = LocalStorage(await SharedPreferences.getInstance());
  await storage.setString(LibraryStorageKeys.pageColorDisplay, '$layout/flat');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        bookmarkThumbBytesProvider.overrideWith(
          (_, key) async => key.$2 == 0 ? _tall : _short,
        ),
        pageColorBrowsePalettesProvider.overrideWith((_, _) async => const {}),
      ],
      child: MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (showControls) const PageColorDisplayControls(),
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    if (browse)
                      PageColorBrowseGallery(
                        chapters: const [
                          PageColorChapter(
                            id: 7,
                            comicId: 5,
                            path: '/comic/night.cbz',
                            revision: 'night-v1',
                            pageCount: 60,
                            comicTitle: '夜航',
                            chapterTitle: '第一话',
                          ),
                        ],
                        onOpen: (hit, _) => opened.add(hit),
                        onImageColorSelected: onColor ?? (_) {},
                      )
                    else
                      PageColorGallery(
                        hits: _hits,
                        onOpen: (hit, _) => opened.add(hit),
                        onImageColorSelected: onColor,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _hoverDelay(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(milliseconds: 180));
}

void main() {
  for (final browse in [false, true]) {
    testWidgets(
      '${browse ? '全库浏览' : '颜色结果'}关闭悬停后保留点击，重新开启后普通页可预览',
      (tester) async {
        final opened = <PageColorHit>[];
        await _show(
          tester,
          opened,
          layout: 'grid',
          browse: browse,
          showControls: true,
        );
        final card = _card(0);
        final trigger = find.byKey(
          const ValueKey('page-color-display-options'),
        );
        final toggle = find.byKey(
          const ValueKey('page-color-show-hover-preview'),
        );
        await tester.tap(trigger);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        await tester.tap(trigger);
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(tester.element(card));
        final storage = container.read(localStorageProvider);
        expect(
          storage.getBool(LibraryStorageKeys.pageColorShowHoverPreview),
          isFalse,
        );
        container.invalidate(pageColorDisplayProvider);
        await tester.pump();
        expect(
          container.read(pageColorDisplayProvider).showHoverPreview,
          isFalse,
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        final point = tester.getCenter(card);
        await mouse.addPointer(location: const Offset(-1, -1));
        await mouse.moveTo(point);
        await _hoverDelay(tester);
        expect(_preview, findsNothing);
        await mouse.down(point);
        await mouse.up();
        await tester.pump();
        expect(opened.single.page, 0);

        await mouse.moveTo(const Offset(-1, -1));
        await tester.tap(trigger);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        await tester.tap(trigger);
        await tester.pumpAndSettle();
        expect(
          storage.getBool(LibraryStorageKeys.pageColorShowHoverPreview),
          isTrue,
        );
        await mouse.moveTo(tester.getCenter(_thumbnail(1)));
        await _hoverDelay(tester);
        expect(_preview, findsOneWidget);
        expect(tester.widget<ImageRegionPreview>(_image).pages.single, _short);
        await mouse.removePointer();
        await unmountImagePreviews(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }

  testWidgets(
    '整页布局在浮层尺寸接近缩略图时仍显示预览',
    (tester) async {
      await _show(tester, [], layout: 'full', viewport: const Size(1120, 280));
      final thumbnail = _thumbnail(1);
      final preview = find.descendant(
        of: thumbnail,
        matching: find.byType(ImageRegionPreview),
      );
      expect(tester.widget<ImageRegionPreview>(preview).coverAlignment, isNull);
      final thumbnailSize = tester.getSize(thumbnail);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(-1, -1));
      try {
        await mouse.moveTo(tester.getCenter(thumbnail));
        await _hoverDelay(tester);
        expect(_preview, findsOneWidget);
        expect(
          tester.getSize(_image).longestSide,
          lessThan(thumbnailSize.longestSide * 1.25),
        );
      } finally {
        await mouse.removePointer();
        await unmountImagePreviews(tester);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    '长图色带显示索引的真实占比，点击色块筛选且不打开阅读器',
    (tester) async {
      final opened = <PageColorHit>[];
      final selected = <int>[];
      await _show(tester, opened, onColor: selected.add);
      final first = find.byTooltip('#2E64B4 (60.0%)');
      final second = find.byTooltip('#E8A922 (15.0%)');
      expect(first, findsOneWidget);
      expect(tester.getCenter(first).dx, lessThan(tester.getCenter(second).dx));
      final secondPoint = tester.getCenter(second);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(-1, -1));
      await mouse.moveTo(secondPoint);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('#E8A922 (15.0%)'), findsOneWidget);
      expect(_preview, findsNothing);
      await mouse.down(secondPoint);
      await mouse.up();
      await tester.pump();
      expect(selected, [0xe8a922]);
      expect(opened, isEmpty);
      await mouse.removePointer();
      await tester.tap(first);
      await tester.pump();
      expect(selected, [0xe8a922, 0x2e64b4]);
      expect(opened, isEmpty);
      await unmountImagePreviews(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  for (final openMenu in [false, true]) {
    testWidgets(
      '长图${openMenu ? '右键菜单' : '悬停预览'}打开后缩放窗口并连续切页',
      (tester) async {
        await _show(tester, [], layout: 'grid');
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        final card = _card(0);
        final point = tester.getTopLeft(card) + const Offset(32, 32);
        await mouse.addPointer(location: const Offset(-1, -1));
        try {
          await mouse.moveTo(point);
          await _hoverDelay(tester);
          expect(_preview, findsOneWidget);
          if (openMenu) {
            await mouse.down(point);
            await mouse.up();
            await tester.pumpAndSettle();
            expect(find.text('打开书籍详情'), findsOneWidget);
            expect(_preview, findsNothing);
          }
          final navigator = Navigator.of(tester.element(card));
          MaterialPageRoute<void> route(String name) => MaterialPageRoute<void>(
            builder: (_) => Scaffold(body: Text(name)),
          );
          tester.view.physicalSize = const Size(620, 780);
          navigator.push(route('第一页'));
          await tester.pump();
          tester.view.physicalSize = const Size(900, 780);
          navigator.pushReplacement(route('第二页'));
          await tester.pumpAndSettle();
          expect(find.text('第二页'), findsOneWidget);
          expect(find.text('打开书籍详情'), findsNothing);
          expect(_preview, findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          await mouse.removePointer();
          await unmountImagePreviews(tester);
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }

  testWidgets(
    '瀑布流的长页和普通页均可预览，快速掠过不触发，移出关闭',
    (tester) async {
      final opened = <PageColorHit>[];
      await _show(tester, opened);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final shortPoint = tester.getCenter(_thumbnail(1));
      final tallPoint = tester.getCenter(_thumbnail(0));
      const outside = Offset(-1, -1);
      await mouse.addPointer(location: outside);
      await mouse.moveTo(tallPoint);
      await tester.pump();
      await mouse.moveTo(outside);
      await _hoverDelay(tester);
      expect(_preview, findsNothing);
      await mouse.moveTo(tallPoint);
      await _hoverDelay(tester);
      expect(_preview, findsOneWidget);
      expect(find.descendant(of: _preview, matching: _image), findsOneWidget);
      final screen =
          Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
      final panel = tester.getRect(_preview);
      expect(screen.intersect(panel), panel);
      final preview = tester.widget<ImageRegionPreview>(_image);
      expect(preview.pages.single, same(_tall));
      expect(preview.crop, const Rect.fromLTWH(0, 0, 1, 1));
      expect(preview.coverAlignment, isNull);
      await drainImageRegionDecodes(tester);
      final image = tester.widget<RawImage>(
        find.descendant(of: _image, matching: find.byType(RawImage)),
      );
      expect(image.fit, BoxFit.contain);
      expect(image.image!.width / image.image!.height, closeTo(.1, .01));
      expect(opened, isEmpty);
      await mouse.moveTo(shortPoint);
      await tester.pump();
      expect(_preview, findsNothing);
      await _hoverDelay(tester);
      expect(_preview, findsOneWidget);
      expect(tester.widget<ImageRegionPreview>(_image).pages.single, _short);
      await mouse.moveTo(outside);
      await tester.pump();
      expect(_preview, findsNothing);
      await mouse.removePointer();
      await unmountImagePreviews(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    '网格滚轮滚动收起浮层，再悬停时单击仍打开原页',
    (tester) async {
      final opened = <PageColorHit>[];
      await _show(tester, opened, layout: 'grid');
      final point = tester.getCenter(_card(0));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(-1, -1));
      await mouse.moveTo(point);
      await _hoverDelay(tester);
      expect(_preview, findsOneWidget);
      final position = Scrollable.of(tester.element(_card(0))).position;
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: point,
          scrollDelta: const Offset(0, 24),
          kind: PointerDeviceKind.mouse,
        ),
      );
      await _hoverDelay(tester);
      expect(position.pixels, greaterThan(0));
      expect(tester.getRect(_card(0)).contains(point), isTrue);
      expect(_preview, findsNothing);
      await mouse.moveTo(tester.getCenter(_card(1)));
      await tester.pump();
      final newPoint = tester.getCenter(_card(0));
      await mouse.moveTo(newPoint);
      await _hoverDelay(tester);
      expect(_preview, findsOneWidget);
      await mouse.down(newPoint);
      await mouse.up();
      await tester.pump();
      expect(_preview, findsNothing);
      expect(opened.single, same(_hits.first));
      await mouse.removePointer();
      await unmountImagePreviews(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    '触屏按住长页没有悬浮预览，松手仍打开原页',
    (tester) async {
      final opened = <PageColorHit>[];
      await _show(tester, opened);
      final touch = await tester.startGesture(
        tester.getCenter(_card(0)),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(_preview, findsNothing);
      expect(opened, isEmpty);
      await touch.up();
      await tester.pump();
      expect(_preview, findsNothing);
      expect(opened.single, same(_hits.first));
      await unmountImagePreviews(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
