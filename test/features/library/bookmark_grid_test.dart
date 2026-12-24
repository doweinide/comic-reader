import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_bookmarks.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/image_region_decodes.dart';
import '../../helpers/reader_bookmark_cover.dart';

const _chapter = Chapter(
  id: 7,
  comicId: 1,
  title: '很长的章节名称与附加说明',
  path: '/grid/chapter',
  sortKey: '1',
);

BookmarkMasonryItem _item(int page, {bool source = false}) => (
  bookmark: Bookmark(
    id: page + 1,
    comicId: 1,
    chapterId: _chapter.id,
    page: page,
    snapshot: source ? null : readerBookmarkPagePng,
    coverCrop: source
        ? const BookmarkCoverCrop(
            left: .1,
            top: .1,
            width: .8,
            height: .8,
            aspectRatio: .25,
          )
        : null,
    note: page.isEven ? '这是一条很长的书签注释，应该在放大字体时也能完整占据两行。' : null,
    category: page.isEven ? '喜欢的画面' : null,
  ),
  chapter: _chapter,
  sourceRevision: null,
  comicTitle: page.isEven ? '漫画名称与附加信息' : null,
);

class _CountedNote extends Bookmark {
  _CountedNote(int page, this.onRead)
    : super(id: page, comicId: 1, chapterId: 7, page: page);

  final ValueChanged<int> onRead;

  @override
  String get note {
    onRead(page);
    return '书签 $page 的注释';
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  await tester.pump();
}

Future<void> _pump(
  WidgetTester tester,
  List<BookmarkMasonryItem> items, {
  double scale = 1,
  _Source? source,
  bool masonry = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (source != null)
          readerEngineProvider.overrideWithValue(_Engine(source)),
      ],
      child: MaterialApp(
        builder: (context, child) => withForuiTheme(
          context,
          MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
        home: Scaffold(
          body: LayoutBuilder(
            builder: (context, constraints) => CustomScrollView(
              slivers: [
                if (masonry)
                  BookmarkMasonry(
                    items: items,
                    viewportWidth: constraints.maxWidth,
                  )
                else
                  BookmarkGrid(
                    items: items,
                    viewportWidth: constraints.maxWidth,
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  testWidgets('卡片打开、编辑和删除各有可识别的读屏动作，悬停提示跟随按钮', (tester) async {
    await _pump(tester, [_item(0)]);

    final card = find.semantics.byLabel(RegExp('漫画名称与附加信息')).evaluate().single;
    expect(card.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);

    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    for (final message in ['编辑书签', '删除书签']) {
      final button = find.byTooltip(message);
      final action = tester.getSemantics(button);
      expect(action.id, isNot(card.id));
      final data = action.getSemanticsData();
      expect(data.tooltip, message);
      expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
      await mouse.moveTo(tester.getCenter(button));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final popup = tester.getSemantics(find.text(message, findRichText: true));
      expect(action.traversalParentIdentifier, isNotNull);
      expect(
        popup.parent?.traversalChildIdentifier,
        action.traversalParentIdentifier,
      );
    }
    tester.semantics.tap(
      find.semantics.byPredicate((n) => n.tooltip == '删除书签'),
    );
    await tester.pumpAndSettle();
    expect(find.text('删除'), findsOneWidget);
  });

  for (final width in [260.0, 390.0, 900.0]) {
    testWidgets('${width.toInt()} 宽的瀑布流按需分列与测量注释，跳至末尾可见最后一项', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 600);
      addTearDown(tester.view.reset);
      final reads = <int, int>{};
      final items = List<BookmarkMasonryItem>.generate(
        500,
        (i) => (
          bookmark: _CountedNote(i, (page) {
            reads.update(page, (count) => count + 1, ifAbsent: () => 1);
          }),
          chapter: null,
          sourceRevision: null,
          comicTitle: null,
        ),
      );
      await _pump(tester, items, masonry: true);
      // The first note is built once for its footer and only measured for
      // column assignment in multi-column mode. Media activation is separate.
      expect(reads[0], width == 260 ? 1 : 2);
      expect(reads, isNot(contains(499)));
      expect(reads.length, lessThan(50));
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      position.jumpTo(position.maxScrollExtent);
      await _settle(tester);
      // Lazy slivers refine their extent after seeing the final rows.
      position.jumpTo(position.maxScrollExtent);
      await _settle(tester);
      expect(
        find.byKey(ValueKey(items.last.bookmark.identity)),
        findsOneWidget,
      );
      await unmountImagePreviews(tester);
    });
  }

  testWidgets('连续拖窗时瀑布流重排列宽并复用未折行的注释测量', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 480);
    addTearDown(tester.view.reset);
    final items = [
      for (var page = 0; page < 240; page++)
        (
          bookmark: Bookmark(
            id: page + 1,
            comicId: 1,
            chapterId: _chapter.id,
            page: page,
            note: '注释 $page',
          ),
          chapter: null,
          sourceRevision: null,
          comicTitle: null,
        ),
    ];
    var textMeasurements = 0;
    final textScaler = _CountingTextScaler(() => textMeasurements++);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) => withForuiTheme(
            context,
            MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: textScaler),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: LayoutBuilder(
              builder: (context, constraints) => CustomScrollView(
                slivers: [
                  BookmarkMasonry(
                    items: items,
                    viewportWidth: constraints.maxWidth,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(textMeasurements, greaterThan(0));
    final firstCard = find.byKey(ValueKey(items.first.bookmark.identity));
    var width = tester.getSize(firstCard).width;

    for (final size in [const Size(1075, 460), const Size(1050, 490)]) {
      textMeasurements = 0;
      tester.view.physicalSize = size;
      await tester.pump();
      final newWidth = tester.getSize(firstCard).width;
      expect(newWidth, isNot(width));
      expect(textMeasurements, lessThan(100));
      width = newWidth;
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('书签快照跟手缩放，同档位复用解码尺寸，放大后覆盖新尺寸', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 450);
    addTearDown(tester.view.reset);
    final items = [for (var page = 0; page < 14; page++) _item(page)];
    await _pump(tester, items, masonry: true);
    final firstCard = find.byKey(ValueKey(items.first.bookmark.identity));
    final image = find.descendant(of: firstCard, matching: find.byType(Image));
    ResizeImage provider() => tester.widget<Image>(image).image as ResizeImage;
    final initialPixels = provider().width!;
    final initialWidth = tester.getSize(firstCard).width;

    tester.view.physicalSize = const Size(1112, 457);
    await tester.pump();
    expect(tester.getSize(firstCard).width, greaterThan(initialWidth));
    expect(provider().width, initialPixels);

    tester.view.physicalSize = const Size(1200, 465);
    await tester.pump();
    final finalPixels = provider().width!;
    expect(finalPixels, greaterThan(initialPixels));
    expect(finalPixels, greaterThanOrEqualTo(tester.getSize(firstCard).width));
    expect(tester.widget<Image>(image).gaplessPlayback, isTrue);
    expect(tester.takeException(), isNull);
    await unmountImagePreviews(tester);
  });

  testWidgets('三页倒序书签网格从章内逐页读取，封面显示中间页', (tester) async {
    final pages = [
      for (final color in [
        img.ColorRgb8(20, 30, 230),
        img.ColorRgb8(40, 210, 60),
        img.ColorRgb8(200, 10, 40),
      ])
        img.encodePng(img.Image(width: 32, height: 32)..clear(color)),
    ];
    final reads = <int>[];
    const bookmark = Bookmark(
      id: 8,
      comicId: 1,
      chapterId: 7,
      page: 2,
      coverCrop: BookmarkCoverCrop(
        firstPage: 2,
        secondPage: 0,
        left: 0,
        top: 0,
        width: 1,
        height: 1,
        aspectRatio: 1 / 3,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bookmarkThumbBytesProvider.overrideWith((_, key) async {
            reads.add(key.$2);
            return pages[key.$2];
          }),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                BookmarkGrid(
                  viewportWidth: 800,
                  items: [
                    (
                      bookmark: bookmark,
                      chapter: _chapter,
                      sourceRevision: null,
                      comicTitle: null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    await drainImageRegionDecodes(tester);
    expect(reads, [2, 1, 0]);
    final image = tester
        .widget<RawImage>(
          find.descendant(
            of: find.byType(ImageRegionPreview),
            matching: find.byType(RawImage),
          ),
        )
        .image!;
    final pixels = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!.buffer.asUint8List();
    List<int> sample(int slice) {
      final y = ((slice + .5) * image.height / 3).floor();
      final i = 4 * (y * image.width + image.width ~/ 2);
      return pixels.sublist(i, i + 3);
    }

    expect(sample(0), [200, 10, 40]);
    expect(sample(1), [40, 210, 60]);
    expect(sample(2), [20, 30, 230]);
    await unmountImagePreviews(tester);
  });

  testWidgets('网格预览完整显示，同排对齐且窄屏大字注释不重叠', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final items = [for (var page = 0; page < 4; page++) _item(page)];
    for (final scale in [1.0, 2.0]) {
      for (final width in [260.0, 390.0, 800.0]) {
        tester.view.physicalSize = Size(width, 1800);
        await _pump(tester, items, scale: scale);
        final tiles = [
          for (var page = 0; page < items.length; page++)
            tester.getRect(find.byKey(ValueKey(items[page].bookmark.identity))),
        ];
        final previews = [
          for (final image in find.byType(Image).evaluate()) ...[
            tester.getRect(find.byWidget(image.widget)),
          ],
        ];
        expect(previews, hasLength(items.length));
        for (var index = 0; index < tiles.length; index++) {
          expect(tiles[index].right, lessThanOrEqualTo(width));
          expect(previews[index].width, closeTo(previews[index].height, .01));
          for (var next = index + 1; next < tiles.length; next++) {
            expect(tiles[index].overlaps(tiles[next]), isFalse);
          }
        }
        if (width >= 390) {
          expect(previews[0].top, previews[1].top);
          expect(previews[0].bottom, previews[1].bottom);
        }
        expect(
          tester
              .widgetList<Image>(find.byType(Image))
              .map((image) => image.fit),
          everyElement(BoxFit.contain),
        );
        expect(tester.takeException(), isNull);
      }
    }
    await unmountImagePreviews(tester);
  });

  testWidgets('网格滚动只读取附近选区并卸载旧卡片', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 600);
    addTearDown(tester.view.reset);
    final source = _Source();
    final items = [
      for (var page = 0; page < 80; page++) _item(page, source: true),
    ];
    await _pump(tester, items, source: source);
    expect(source.pages, contains(0));
    expect(source.pages.toSet().length, lessThan(20));
    final preview = tester.widget<ImageRegionPreview>(
      find.byType(ImageRegionPreview).first,
    );
    expect(preview.crop, const Rect.fromLTWH(.1, .1, .8, .8));

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    source.pages.clear();
    position.jumpTo(position.maxScrollExtent);
    await _settle(tester);
    expect(find.byKey(ValueKey(items.first.bookmark.identity)), findsNothing);
    expect(source.pages, contains(79));
    expect(source.pages.toSet().length, lessThan(20));
    expect(tester.takeException(), isNull);
    await unmountImagePreviews(tester);
  });

  for (final masonry in [false, true]) {
    testWidgets('${masonry ? '瀑布流' : '网格'}按书分组只读取附近分组并释放离屏订阅', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 600);
      addTearDown(tester.view.reset);
      final source = _Source();
      final container = ProviderContainer(
        overrides: [readerEngineProvider.overrideWithValue(_Engine(source))],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  SliverMainAxisGroup(
                    slivers: [
                      for (var book = 0; book < 80; book++)
                        SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(child: Text('漫画 $book')),
                            if (masonry)
                              BookmarkMasonry(
                                viewportWidth: 390,
                                items: [_item(book, source: true)],
                              )
                            else
                              BookmarkGrid(
                                viewportWidth: 390,
                                items: [_item(book, source: true)],
                              ),
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 24),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(source.pages, contains(0));
      expect(source.pages.toSet().length, lessThan(10));
      expect(source.pages, isNot(contains(79)));
      source.pages.clear();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      position.jumpTo(position.maxScrollExtent);
      await _settle(tester);
      expect(source.pages, contains(79));
      expect(source.pages.toSet().length, lessThan(10));
      expect(
        container.exists(bookmarkThumbBytesProvider((_chapter.path, 0, null))),
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await unmountImagePreviews(tester);
    });
  }
}

class _CountingTextScaler extends TextScaler {
  const _CountingTextScaler(this.onMeasure);

  final VoidCallback onMeasure;

  @override
  double scale(double fontSize) {
    onMeasure();
    return fontSize;
  }

  @override
  double get textScaleFactor => 1;
}

class _Engine implements ReaderEngine {
  const _Engine(this.source);
  final ComicSource source;

  @override
  ComicSource sourceFor(String chapterPath) => source;
}

class _Source implements ComicSource {
  final pages = <int>[];

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    pages.add(pageIndex);
    return Uint8List.fromList(readerBookmarkPagePng);
  }

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => const [];

  @override
  Future<void> dispose() async {}
}
