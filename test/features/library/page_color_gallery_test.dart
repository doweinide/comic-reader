import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/page_color_index.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_display.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_ocr_provider.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_browse_gallery.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_gallery.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_ocr_results_sliver.dart';
import 'package:flutter_starter/shared/utils/image_header_size.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/image_region_decodes.dart';
import '../../helpers/reader_bookmark_cover.dart';

Uint8List _halftonePage() {
  final image = img.Image(width: 1024, height: 1365);
  for (final pixel in image) {
    final tone = (pixel.x + pixel.y).isEven ? 0 : 255;
    pixel.setRgb(tone, tone, tone);
  }
  return img.encodePng(image);
}

Uint8List _longPageWithExtendedJpegHeader() {
  // Valid APP15 segments put the SOF past the bounded quick header probe.
  final page = img.encodeJpg(img.Image(width: 60, height: 600));
  final segment = Uint8List(65537)..setAll(0, [0xff, 0xef, 0xff, 0xff]);
  return Uint8List.fromList([
    page[0],
    page[1],
    ...segment,
    ...segment,
    ...page.skip(2),
  ]);
}

void main() {
  testWidgets('全库瀑布流下拉后沿用各列高度，后续页面继续填入最短列', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(790, 650);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final cover = img.encodePng(img.Image(width: 80, height: 128));
    // Same aspect as the unmeasured placeholder, even after a large jump.
    final page = img.encodePng(img.Image(width: 78, height: 100));
    final delayed = Completer<Uint8List>();
    final reads = <int>{};
    final chapter = PageColorChapter(
      id: 1,
      comicId: 1,
      path: '/book.cbz',
      revision: 'sha256-file:${'a' * 64}',
      pageCount: 10000,
      comicTitle: '漫画',
      chapterTitle: '第一话',
    );
    Finder card(int i) =>
        find.byKey(ValueKey(('page-color-hit', 1, i)), skipOffstage: false);
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            pageColorBrowsePalettesProvider.overrideWith((_, _) async => {}),
            bookmarkThumbBytesProvider.overrideWith((_, key) async {
              reads.add(key.$2);
              if (key.$2 == 31) return delayed.future;
              return key.$2 == 0 ? cover : page;
            }),
          ],
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: CustomScrollView(
                controller: scroll,
                slivers: [
                  PageColorBrowseGallery(
                    chapters: [chapter],
                    onOpen: (_, _) {},
                    onImageColorSelected: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final short = tester.getRect(card(1));
      final offset = tester.getSize(card(0)).height - short.height;
      expect(offset, greaterThan(0));
      expect(reads, isNot(contains(16)));
      final stride = tester.getTopLeft(card(4)).dy - short.top;
      for (final row in [1, 2, 3, 4, 5, 6, 7, 8, 1000, 4]) {
        scroll.jumpTo(row * stride);
        await tester.pumpAndSettle();
        final first = tester.getRect(card(row * 4));
        final last = tester.getRect(card(row * 4 + 3));
        expect(first.left, short.left, reason: '第 ${row + 1} 行应从第二列接排');
        expect(
          last.top - first.top,
          closeTo(row > 8 ? offset * 2 : offset, .01),
        );
        expect(first.height, closeTo(short.height, .01));
        if (row == 8) {
          // A late image in the preceding band must move the next band too.
          delayed.complete(cover);
          await tester.pumpAndSettle();
          expect(
            tester.getSize(card(31)).height,
            closeTo(short.height + offset, .01),
          );
          expect(
            tester.getTopLeft(card(35)).dy - tester.getTopLeft(card(32)).dy,
            closeTo(offset * 2, .01),
          );
        }
      }
      expect(reads, isNot(contains(2000)));
      expect(reads.length, lessThan(100));
    } finally {
      await unmountImagePreviews(tester);
    }
  });

  for (final searching in [false, true]) {
    testWidgets('${searching ? '搜索结果' : '全库浏览'}异步补齐页高时保留已显示的卡片', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorage(await SharedPreferences.getInstance());
      const chapter = PageColorChapter(
        id: 1,
        comicId: 1,
        path: '/book.cbz',
        revision: 'v1',
        pageCount: 10000,
        comicTitle: '漫画',
        chapterTitle: '第一话',
      );
      final delayed = Completer<Uint8List>();
      final reads = <int>[];
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageProvider.overrideWithValue(storage),
              pageColorBrowsePalettesProvider.overrideWith((_, _) async => {}),
              bookmarkThumbBytesProvider.overrideWith((_, key) async {
                reads.add(key.$2);
                if (key.$2 == 1) return delayed.future;
                return readerBookmarkPagePng;
              }),
            ],
            child: MaterialApp(
              builder: withForuiTheme,
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    if (searching)
                      PageColorGallery(
                        hits: List.generate(
                          chapter.pageCount,
                          chapter.browseHit,
                        ),
                        onOpen: (_, _) {},
                      )
                    else
                      PageColorBrowseGallery(
                        chapters: const [chapter],
                        onOpen: (_, _) {},
                        onImageColorSelected: (_) {},
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final first = find.byKey(const ValueKey(('page-color-hit', 1, 0)));
        final second = find.byKey(const ValueKey(('page-color-hit', 1, 1)));
        final original = tester.widget(first);
        final height = tester.getSize(second).height;
        delayed.complete(readerBookmarkPagePng);
        await tester.pumpAndSettle();
        expect(tester.getSize(second).height, lessThan(height));
        expect(tester.widget(first), same(original));
        expect(reads.length, lessThan(100));

        final container = ProviderScope.containerOf(tester.element(first));
        if (!searching) {
          container.invalidate(pageColorBrowsePalettesProvider);
          await tester.pumpAndSettle();
          expect(tester.widget(first), same(original));
        }
        await container
            .read(pageColorDisplayProvider.notifier)
            .update(layout: PageColorLayout.list);
        await tester.pumpAndSettle();
        final position = Scrollable.of(tester.element(first)).position;
        reads.clear();
        final moving = position.animateTo(
          6000,
          duration: const Duration(milliseconds: 300),
          curve: Curves.linear,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 50));
        expect(reads, isEmpty, reason: '快速滑过的列表项不应发起读页');
        await tester.pumpAndSettle();
        await moving;
        expect(reads, isNotEmpty);
        expect(reads.every((page) => page > 30), isTrue);
      } finally {
        await unmountImagePreviews(tester);
      }
    });
  }

  testWidgets('搜页回滚命中同版本同尺寸的预览时不再读取原图，内存压力和换版后重新读取', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final revision = 'sha256-file:${'a' * 64}';
    final updated = 'sha256-file:${'b' * 64}';
    final reads = <String?>[];
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    Future<void> mount(String version) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            pageColorBrowsePalettesProvider.overrideWith((_, _) async => {}),
            bookmarkThumbBytesProvider.overrideWith((_, key) async {
              if (key.$2 == 0) reads.add(key.$3);
              return readerBookmarkPagePng;
            }),
          ],
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: CustomScrollView(
                controller: scroll,
                slivers: [
                  PageColorBrowseGallery(
                    chapters: [
                      PageColorChapter(
                        id: 1,
                        comicId: 1,
                        path: '/book.cbz',
                        revision: version,
                        pageCount: 1000,
                        comicTitle: '漫画',
                        chapterTitle: '第一话',
                      ),
                    ],
                    onOpen: (_, _) {},
                    onImageColorSelected: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await drainImageRegionDecodes(tester);
    }

    final first = find.byKey(
      const ValueKey(('page-color-hit', 1, 0)),
      skipOffstage: false,
    );
    final bitmap = find.descendant(of: first, matching: find.byType(RawImage));
    Future<void> revisit({bool pressure = false}) async {
      scroll.jumpTo(5000);
      await tester.pumpAndSettle();
      expect(first, findsNothing);
      if (pressure) WidgetsBinding.instance.handleMemoryPressure();
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      await drainImageRegionDecodes(tester);
      expect(bitmap, findsOneWidget);
    }

    try {
      await mount(revision);
      expect(bitmap, findsOneWidget);
      await revisit();
      expect(reads, [revision]);
      await revisit(pressure: true);
      expect(reads, [revision, revision]);
      await mount(updated);
      expect(reads, [revision, revision, updated]);
    } finally {
      await unmountImagePreviews(tester);
    }
  });

  for (final layout in [PageColorLayout.list, PageColorLayout.grid]) {
    final layoutName = layout == PageColorLayout.list ? '窄列表' : '窄网格';
    testWidgets('$layoutName 的大字号台词省略显示，悬停浮框按需读取全文', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 360);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorage(await SharedPreferences.getInstance());
      await storage.setDouble(LibraryStorageKeys.pageColorThumbnailScale, .7);
      await storage.setString(LibraryStorageKeys.pageOcrView, layout.name);
      const title = '在月光和星辰之间寻找深夜未眠的故事';
      const chapter = '找回记忆的旅途与回家的第一步';
      final snippet = '月光照进那条熟悉的小巷，' * 5;
      final fullText = '$snippet\n${'余下台词\n' * 40}最后一句月\n光';
      final hit = PageOcrHit(
        comicId: 9,
        chapterId: 11,
        page: 2,
        comicTitle: title,
        chapterTitle: chapter,
        path: '',
        revision: '1',
        snippet: snippet,
      );
      final reads = <({int comicId, int chapterId, int page})>[];
      final recognized = StreamController<PageOcrPageText>.broadcast();
      addTearDown(recognized.close);
      final theme = layout == PageColorLayout.list
          ? AppTheme.light()
          : AppTheme.dark();
      PageOcrHit? opened;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            pageOcrSearchProvider.overrideWith((_, _) => Stream.value([hit])),
            pageOcrPageTextProvider.overrideWith((_, page) {
              reads.add(page);
              return recognized.stream;
            }),
          ],
          child: MaterialApp(
            theme: theme,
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
              body: Center(
                child: SizedBox(
                  width: 144,
                  height: 270,
                  child: CustomScrollView(
                    slivers: [
                      PageOcrResultsSliver(
                        query: '月光',
                        onOpenDialogue: (hit, _) => opened = hit,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(reads, isEmpty);
      expect(find.byType(PageColorGallery), findsOneWidget);
      expect(
        tester
            .widget<PageColorPageCard>(find.byType(PageColorPageCard))
            .display
            .layout,
        layout,
      );

      final tile = find.byKey(const ValueKey(('page-ocr-hit', 11, 2)));
      final caption = find.descendant(of: tile, matching: find.text(snippet));
      final source = '$title · $chapter · 第 3 页';
      final sourceLine = find.descendant(of: tile, matching: find.text(source));
      final highlight = theme.colorScheme.error;
      Iterable<String?> redText(Finder finder) =>
          (tester.widget<Text>(finder).textSpan as TextSpan).children!
              .whereType<TextSpan>()
              .where((span) => span.style?.color == highlight)
              .map((span) => span.text);

      expect(redText(caption), List.filled(5, '月光'));
      for (final line in [sourceLine, caption]) {
        expect(tester.widget<Text>(line).overflow, TextOverflow.ellipsis);
        expect(
          tester.renderObject<RenderParagraph>(line).didExceedMaxLines,
          isTrue,
        );
      }

      final mouse = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: tester.getCenter(caption));
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      final panel = find.byKey(const ValueKey('page-ocr-full-text'));
      expect(panel, findsOneWidget);
      expect(reads, [(comicId: 9, chapterId: 11, page: 2)]);
      final fallback = find.descendant(of: panel, matching: find.text(snippet));
      expect(fallback, findsOneWidget);
      expect(redText(fallback), List.filled(5, '月光'));
      expect(opened, isNull);

      recognized.add(
        PageOcrPageText(status: PageOcrPageStatus.recognized, text: fullText),
      );
      await tester.pumpAndSettle();
      final full = find.descendant(of: panel, matching: find.text(fullText));
      expect(full, findsOneWidget);
      expect(redText(full), [...List.filled(5, '月光'), '月\n光']);
      expect(
        find.descendant(of: panel, matching: find.text(source)),
        findsOneWidget,
      );
      final scroll = find.descendant(
        of: panel,
        matching: find.byType(Scrollable),
      );
      expect(
        tester.state<ScrollableState>(scroll).position.maxScrollExtent,
        greaterThan(0),
      );
      final bounds = tester.getRect(panel);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.top, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(tester.view.physicalSize.width));
      expect(bounds.bottom, lessThanOrEqualTo(tester.view.physicalSize.height));

      await mouse.moveTo(bounds.center);
      await tester.pump(const Duration(milliseconds: 150));
      expect(panel, findsOneWidget);
      await mouse.removePointer();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(opened, same(hit));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final searching in [false, true]) {
    testWidgets('${searching ? '颜色结果' : '全库浏览'}滚到末尾后保留末页位置', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(380, 650);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorage(await SharedPreferences.getInstance());
      final longPage = img.encodePng(img.Image(width: 40, height: 250));
      const chapter = PageColorChapter(
        id: 1,
        comicId: 1,
        path: '/mixed.cbz',
        revision: '1',
        pageCount: 120,
        comicTitle: '漫画',
        chapterTitle: '第一话',
      );
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageProvider.overrideWithValue(storage),
              bookmarkThumbBytesProvider.overrideWith(
                (_, key) async =>
                    key.$2 > 110 ? longPage : readerBookmarkPagePng,
              ),
              pageColorBrowsePalettesProvider.overrideWith((_, _) async => {}),
            ],
            child: MaterialApp(
              builder: withForuiTheme,
              home: Scaffold(
                body: CustomScrollView(
                  controller: scroll,
                  slivers: [
                    if (searching)
                      PageColorGallery(
                        hits: List.generate(
                          chapter.pageCount,
                          chapter.browseHit,
                        ),
                        onOpen: (_, _) {},
                      )
                    else
                      PageColorBrowseGallery(
                        chapters: const [chapter],
                        onOpen: (_, _) {},
                        onImageColorSelected: (_) {},
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 20)),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final initialExtent = scroll.position.maxScrollExtent;
        scroll.jumpTo(initialExtent);
        await tester.pumpAndSettle();

        expect(scroll.position.maxScrollExtent, greaterThan(initialExtent));
        expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, .01));
        expect(
          find.byKey(const ValueKey(('page-color-hit', 1, 119))).hitTestable(),
          findsOneWidget,
        );
      } finally {
        await unmountImagePreviews(tester);
      }
    });

    testWidgets('${searching ? '颜色结果' : '全库浏览'}可切换长图高度上限，重开后保留', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(searching ? 820 : 390, 740);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorage(await SharedPreferences.getInstance());
      await storage.setString(
        LibraryStorageKeys.pageColorDisplay,
        'masonry/grouped',
      );
      final longPage = searching
          ? _longPageWithExtendedJpegHeader()
          : img.encodePng(img.Image(width: 60, height: 600));
      if (searching) expect(readImageHeaderSize(longPage), isNull);
      const chapter = PageColorChapter(
        id: 1,
        comicId: 1,
        path: '/long.cbz',
        revision: '1',
        pageCount: 1,
        comicTitle: '长图漫画',
        chapterTitle: '第一话',
      );

      Future<void> mount() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageProvider.overrideWithValue(storage),
              bookmarkThumbBytesProvider.overrideWith((_, _) async => longPage),
              pageColorBrowsePalettesProvider.overrideWith((_, _) async => {}),
            ],
            child: MaterialApp(
              builder: withForuiTheme,
              home: Scaffold(
                body: Column(
                  children: [
                    PageColorDisplayControls(compact: !searching),
                    Expanded(
                      child: CustomScrollView(
                        slivers: [
                          if (searching)
                            PageColorGallery(
                              hits: [chapter.browseHit(0)],
                              onOpen: (_, _) {},
                            )
                          else
                            PageColorBrowseGallery(
                              chapters: const [chapter],
                              onOpen: (_, _) {},
                              onImageColorSelected: (_) {},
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
        await tester.pumpAndSettle();
        await drainImageRegionDecodes(tester);
      }

      final display = find.byKey(const ValueKey('page-color-display-options'));
      final limit = find.byKey(
        const ValueKey('page-color-limit-masonry-height'),
      );
      final preview = find.byType(ImageRegionPreview);
      double heightRatio() {
        final size = tester.getSize(preview);
        return size.height / size.width;
      }

      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      try {
        await mount();
        expect(heightRatio(), closeTo(1.85, .001));
        expect(
          tester.widget<ImageRegionPreview>(preview).coverAlignment,
          Alignment.topCenter,
        );
        await tap(display);
        expect(tester.widget<UiSwitch>(limit).value, isTrue);
        await tap(limit);
        expect(tester.widget<UiSwitch>(limit).value, isFalse);
        expect(heightRatio(), closeTo(10, .001));
        expect(
          tester.widget<ImageRegionPreview>(preview).coverAlignment,
          isNull,
        );
        await drainImageRegionDecodes(tester);
        final decoded = tester.widget<RawImage>(find.byType(RawImage));
        expect(decoded.fit, BoxFit.contain);
        expect(decoded.image!.height / decoded.image!.width, closeTo(10, .1));

        await tap(find.byKey(const ValueKey('page-color-layout-grid')));
        expect(limit, findsNothing);
        expect(heightRatio(), closeTo(1, .001));
        await tap(find.byKey(const ValueKey('page-color-layout-full')));
        expect(limit, findsNothing);
        expect(heightRatio(), closeTo(1.35, .001));
        await tap(find.byKey(const ValueKey('page-color-layout-masonry')));
        expect(tester.widget<UiSwitch>(limit).value, isFalse);
        expect(
          storage.getBool(LibraryStorageKeys.pageColorLimitMasonryHeight),
          isFalse,
        );
        expect(
          storage.getString(LibraryStorageKeys.pageColorDisplay),
          'masonry/grouped',
        );

        await unmountImagePreviews(tester);
        await mount();
        expect(heightRatio(), closeTo(10, .001));
        await tap(display);
        await tap(limit);
        expect(heightRatio(), closeTo(1.85, .001));
        expect(
          storage.getBool(LibraryStorageKeys.pageColorLimitMasonryHeight),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await unmountImagePreviews(tester);
      }
    });
  }

  testWidgets('不限高度的长图跨过多行时，颜色结果仍只读取视口附近的短图', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(550, 650);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setBool(
      LibraryStorageKeys.pageColorLimitMasonryHeight,
      false,
    );
    final reads = <int>{};
    final longPage = img.encodePng(img.Image(width: 6, height: 3600));
    const chapter = PageColorChapter(
      id: 1,
      comicId: 1,
      path: '/long.cbz',
      revision: '1',
      pageCount: 300,
      comicTitle: '长图漫画',
      chapterTitle: '第一话',
    );
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            bookmarkThumbBytesProvider.overrideWith((_, key) async {
              reads.add(key.$2);
              return key.$2 == 0 ? longPage : readerBookmarkPagePng;
            }),
          ],
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: CustomScrollView(
                controller: scroll,
                slivers: [
                  PageColorGallery(
                    hits: List.generate(chapter.pageCount, chapter.browseHit),
                    onOpen: (_, _) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final firstCard = tester.widget<PageColorPageCard>(
        find.byType(PageColorPageCard).first,
      );
      scroll.jumpTo(2);
      await tester.pump();
      expect(
        tester.widget<PageColorPageCard>(find.byType(PageColorPageCard).first),
        same(firstCard),
      );
      reads.clear();
      scroll.jumpTo(23000);
      await tester.pumpAndSettle();
      expect(reads.any((page) => page > 100), isTrue);
      expect(reads.length, lessThan(60));
      expect(tester.takeException(), isNull);
    } finally {
      await unmountImagePreviews(tester);
    }
  });

  testWidgets('浏览与按色搜索的普通黑白页缩小后保留网点灰阶', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(376, 650);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final bytes = _halftonePage();
    const chapter = PageColorChapter(
      id: 1,
      comicId: 1,
      path: '/halftone.cbz',
      revision: '1',
      pageCount: 1,
      comicTitle: '黑白漫画',
      chapterTitle: '第一话',
    );
    for (final searching in [false, true]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageProvider.overrideWithValue(storage),
            bookmarkThumbBytesProvider.overrideWith((_, _) async => bytes),
            pageColorBrowsePalettesProvider.overrideWith((_, _) async => {}),
          ],
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  if (searching)
                    PageColorGallery(
                      hits: [chapter.browseHit(0)],
                      onOpen: (_, _) {},
                    )
                  else
                    PageColorBrowseGallery(
                      chapters: const [chapter],
                      onOpen: (_, _) {},
                      onImageColorSelected: (_) {},
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      final tile = find.byKey(const ValueKey(('page-color-hit', 1, 0)));
      await tester.pumpAndSettle();
      final display = ProviderScope.containerOf(
        tester.element(tile),
      ).read(pageColorDisplayProvider.notifier);
      for (final layout in PageColorLayout.values) {
        await display.update(layout: layout);
        await tester.pumpAndSettle();
        await drainImageRegionDecodes(tester);
        final thumbnail = find.descendant(
          of: tile,
          matching: find.byType(RawImage),
        );
        expect(thumbnail, findsOneWidget);
        final image = tester.widget<RawImage>(thumbnail).image!;
        final pixels = (await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        ))!;
        final slot = tester.getSize(thumbnail);
        expect(image.width, lessThan(1024));
        expect(
          image.width / image.height,
          closeTo(
            layout == PageColorLayout.full ? 1024 / 1365 : slot.aspectRatio,
            .02,
          ),
        );
        // A grid of samples across the thumbnail catches false black and white
        // patches or a uniform tone with the wrong density.
        for (var row = 1; row < 8; row++) {
          for (var col = 1; col < 8; col++) {
            final x = image.width * col ~/ 8;
            final y = image.height * row ~/ 8;
            expect(
              pixels.getUint8((y * image.width + x) * 4),
              closeTo(127.5, 3),
            );
          }
        }
      }
      await unmountImagePreviews(tester);
    }
  });

  testWidgets('分组只读取视口附近的原图，跳到末尾也不加载途中各组', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setString(
      LibraryStorageKeys.pageColorDisplay,
      'masonry/grouped',
    );
    final hits = List.generate(
      240,
      (i) => PageColorHit(
        comicId: i,
        chapterId: 1000 + i,
        page: i,
        comicTitle: '书 $i',
        chapterTitle: i.isEven ? '书 $i' : '很长的章节名称' * 8,
        path: '/archive/$i.cbz',
        revision: '1',
        rgb: 0x63a7db,
        score: 1 / (i + 1),
      ),
    );
    final reads = <int>{};
    PageColorHit? opened;
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          bookmarkThumbBytesProvider.overrideWith((_, key) async {
            reads.add(key.$2);
            return readerBookmarkPagePng;
          }),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: CustomScrollView(
              controller: scroll,
              slivers: [
                PageColorGallery(hits: hits, onOpen: (hit, _) => opened = hit),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = find.byKey(const ValueKey(('page-color-hit', 1000, 0)));
    expect(
      find.descendant(of: first, matching: find.text('第 1 页')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: first, matching: find.text('书 0')),
      findsNothing,
    );
    expect(reads, contains(0));
    expect(reads.length, lessThan(15));
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, .01));
    expect(reads, contains(hits.last.page));
    expect(reads, isNot(contains(100)));
    expect(reads.length, lessThan(30));
    final last = find.byKey(
      ValueKey(('page-color-hit', hits.last.chapterId, hits.last.page)),
    );
    await tester.ensureVisible(last);
    await tester.tap(last);
    expect(opened, same(hits.last));
    expect(tester.takeException(), isNull);
    await unmountImagePreviews(tester);
    await tester.pumpAndSettle();
  });
}
