import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';

import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_image_color_index.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_bookmarks.dart';
import 'package:flutter_starter/features/reader/presentation/reader_image_provider.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';

import '../../helpers/image_region_decodes.dart';
import '../../helpers/forui_test_app.dart';

Uint8List _page({required bool blue}) {
  final page = img.Image(width: 40, height: 40)
    ..clear(img.ColorRgb8(255, 0, 0));
  for (var y = 16; y < 24; y++) {
    for (var x = 0; x < 40; x++) {
      page.setPixelRgb(x, y, 0, blue ? 0 : 240, blue ? 240 : 0);
    }
  }
  return img.encodePng(page);
}

void main() {
  const chapter = Chapter(
    id: 7,
    comicId: 1,
    title: '第一话',
    path: 'cover.cbz',
    sortKey: '1',
  );
  for (final mode in ['单页选区', '双页横拼选区', '普通比例', '拼接缺页']) {
    testWidgets('书签悬停预览 · $mode', (tester) async {
      final square = mode == '普通比例';
      final viewport = square ? const Size(300, 350) : const Size(960, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.reset);
      final spread = mode == '双页横拼选区' || mode == '拼接缺页';
      final first = _page(blue: false);
      final second = _page(blue: true);
      final bookmark = Bookmark(
        id: 8,
        comicId: 1,
        chapterId: 7,
        page: 0,
        snapshot: first,
        coverCrop: BookmarkCoverCrop(
          firstPage: 0,
          secondPage: spread ? 1 : null,
          layout: BookmarkCoverLayout.horizontal,
          left: spread ? .25 : 0,
          top: square ? 0 : .4,
          width: spread ? .5 : 1,
          height: square ? 1 : .2,
          aspectRatio: square ? 1 : 5,
        ),
      );
      SharedPreferences.setMockInitialValues({});
      final reads = <int>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(
              LocalStorage(await SharedPreferences.getInstance()),
            ),
            bookmarkImageColorIndexProvider.overrideWith(
              (_) => BookmarkImageColorIndex((_, _, _) async => null),
            ),
            bookmarkThumbBytesProvider.overrideWith((_, key) async {
              reads.add(key.$2);
              if (key.$2 == 1 && mode == '拼接缺页') throw StateError('缺页');
              return key.$2 == 0 ? first : second;
            }),
          ],
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  BookmarkGrid(
                    viewportWidth: viewport.width,
                    thumbnailScale: square ? 2 : 1,
                    showHoverPreview: true,
                    items: [
                      (
                        bookmark: bookmark,
                        chapter: chapter,
                        sourceRevision: null,
                        comicTitle: '夜航',
                      ),
                    ],
                    onImageColorSelected: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(reads, contains(0));
      final before = List.of(reads);
      final mouse = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: const Offset(-1, -1));
      final tile = find.byKey(ValueKey(bookmark.identity));
      await mouse.moveTo(tester.getTopLeft(tile) + const Offset(40, 40));
      await tester.pump(const Duration(seconds: 1));
      final popup = find.byKey(const ValueKey('bookmark-hover-preview'));
      expect(popup, findsOneWidget);
      if (mode == '拼接缺页') {
        final image = tester.widget<Image>(
          find.descendant(of: popup, matching: find.byType(Image)),
        );
        expect(image.fit, BoxFit.contain);
        final source =
            (image.image as ResizeImage).imageProvider as ReaderMemoryImage;
        expect(source.bytes, first);
      } else {
        final region = tester.widget<ImageRegionPreview>(
          find
              .descendant(of: popup, matching: find.byType(ImageRegionPreview))
              .first,
        );
        expect(
          region.crop,
          Rect.fromLTWH(
            spread ? .25 : 0,
            square ? 0 : .4,
            spread ? .5 : 1,
            square ? 1 : .2,
          ),
        );
        expect(region.axis, Axis.horizontal);
        expect(region.pages, spread ? [first, second] : [first]);
        final bitmap = find.descendant(
          of: popup,
          matching: find.byType(RawImage),
        );
        await drainImageRegionDecodes(tester);
        expect(bitmap, findsOneWidget);
        final image = tester.widget<RawImage>(bitmap).image!;
        final pixels = (await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        ))!;
        int channel(double fraction, int component) {
          final x = (image.width * fraction).floor();
          return pixels.getUint8(
            ((image.height ~/ 2) * image.width + x) * 4 + component,
          );
        }

        // Samples on the center line verify the rendered colors, including
        // the ordered join between the two saved pages.
        expect(channel(.25, 0), lessThan(10));
        expect(channel(.25, 1), greaterThan(225));
        expect(channel(.75, 0), lessThan(10));
        expect(channel(.75, spread ? 2 : 1), greaterThan(225));
      }
      expect(reads, before);
      await mouse.removePointer();
      await unmountImagePreviews(tester);
      await tester.pump();
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }
}
