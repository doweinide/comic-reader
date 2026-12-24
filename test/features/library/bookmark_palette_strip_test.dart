import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_image_color_index.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_palette_cache_provider.dart';
import 'package:flutter_starter/features/library/presentation/widgets/bookmark_palette_strip.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_bookmarks.dart';
import 'package:flutter_starter/features/library/presentation/widgets/gallery_image_card.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/reader_bookmark_cover.dart';

void main() {
  testWidgets('同帧返回的书签色板逐帧挂载，退出后取消剩余色块', (tester) async {
    final colors = AsyncData(
      BookmarkImagePalette(const [
        BookmarkImageSwatch(rgb: 0x63a7db, fraction: 1),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Column(
            children: List.generate(
              9,
              (_) => BookmarkPaletteStrip(
                result: colors,
                onSelected: (_) {},
                onRetry: () {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(ImagePaletteStrip), findsNothing);
    await tester.pump();
    expect(find.byType(ImagePaletteStrip), findsNWidgets(2));
    await tester.pump();
    expect(find.byType(ImagePaletteStrip), findsNWidgets(4));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final grid in [true, false]) {
    testWidgets('${grid ? '网格' : '瀑布流'}预览下直接查看主色，按色筛选并按需读取', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);
      final sampled = <int>[];
      final entries = [
        for (var i = 0; i < 40; i++)
          BookmarkOverviewEntry(
            comicTitle: '海边 $i',
            bookmark: Bookmark(
              id: i,
              comicId: i,
              chapterId: i,
              page: 0,
              snapshot: readerBookmarkPagePng,
            ),
            chapter: Chapter(
              id: i,
              comicId: i,
              path: '/comic/$i',
              title: '第一话',
              sortKey: '1',
            ),
          ),
      ];
      final container = ProviderContainer(
        overrides: [
          bookmarkPaletteCacheProvider.overrideWithValue(null),
          bookmarkImageSampleLoaderProvider.overrideWithValue((
            entry,
            _,
            _,
          ) async {
            sampled.add(entry.bookmark.id);
            return Uint8List.fromList([99, 167, 219, 255, 255, 0, 0, 255]);
          }),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        bookmarkImageColorIndexProvider,
        (_, _) {},
      );
      addTearDown(subscription.close);
      subscription.read().update(entries, active: false);
      int? selected;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: LayoutBuilder(
                builder: (context, constraints) => CustomScrollView(
                  slivers: [
                    for (final entry in entries)
                      if (grid)
                        BookmarkGrid(
                          viewportWidth: constraints.maxWidth,
                          items: [
                            (
                              bookmark: entry.bookmark,
                              chapter: entry.chapter,
                              sourceRevision: entry.sourceRevision,
                              comicTitle: entry.comicTitle,
                            ),
                          ],
                          onImageColorSelected: (rgb) => selected = rgb,
                        )
                      else
                        BookmarkMasonry(
                          viewportWidth: constraints.maxWidth,
                          items: [
                            (
                              bookmark: entry.bookmark,
                              chapter: entry.chapter,
                              sourceRevision: entry.sourceRevision,
                              comicTitle: entry.comicTitle,
                            ),
                          ],
                          onImageColorSelected: (rgb) => selected = rgb,
                        ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final card = find.byType(GalleryImageCard).first;
      RenderBox paletteSlot() => tester.renderObject<RenderBox>(
        find.byWidget(tester.widget<GalleryImageCard>(card).palette!),
      );
      final placeholder = paletteSlot();
      tester.view.physicalSize = const Size(392, 652);
      await tester.pumpAndSettle();
      expect(paletteSlot(), same(placeholder));
      expect(sampled, contains(0));
      expect(sampled.toSet().length, lessThan(10));
      expect(sampled, isNot(contains(39)));

      final swatch = find.byTooltip('#63A7DB (50.0%)').first;
      final cover = tester.getRect(find.byType(Image).first);
      final strip = tester.getRect(find.byType(BookmarkPaletteStrip).first);
      expect(strip.top, closeTo(cover.bottom, 1));
      final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer();
      await pointer.moveTo(tester.getCenter(swatch));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('#63A7DB (50.0%)'), findsOneWidget);
      await tester.tap(swatch);
      await tester.pumpAndSettle();
      expect(selected, 0x63a7db);
      expect(sampled.where((id) => id == 0), hasLength(1));

      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(sampled, contains(39));
      expect(sampled.toSet().length, lessThan(20));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
