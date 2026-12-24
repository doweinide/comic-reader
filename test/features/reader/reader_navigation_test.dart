import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart'
    show comicByIdProvider;
import 'package:flutter_starter/features/reader/data/local/keys/reader_navigation_keys.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_navigation_panel.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_overview_grid_layout.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/image_region_decodes.dart';

class _NavigationSource implements ComicSource {
  final bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
  );
  Uint8List? longPageBytes;
  int pageCount = 4;
  final readPages = <int>{};
  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => [
    for (var i = 0; i < pageCount; i++) PageEntry(index: i, name: '$i.png'),
  ];
  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    readPages.add(pageIndex);
    return pageIndex == 1 ? longPageBytes ?? bytes : bytes;
  }

  @override
  Future<void> dispose() async {}
}

class _NavigationEngine implements ReaderEngine {
  final source = _NavigationSource();
  @override
  ComicSource sourceFor(String chapterPath) => source;
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late Directory directory;
  late int comicId;
  late List<Chapter> chapters;

  ReaderController controller() =>
      container.read(readerControllerProvider.notifier);
  ReaderSession session() => container.read(readerControllerProvider);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    directory = await Directory.systemTemp.createTemp('reader_navigation_');
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        pageDimensionsProvider.overrideWith(
          (ref, key) async => const ui.Size(800, 12000),
        ),
        readerEngineProvider.overrideWithValue(_NavigationEngine()),
      ],
    );
    container.listen(readerControllerProvider, (_, _) {});
    final comic =
        (await container
                .read(comicRepositoryProvider)
                .saveComic(
                  Comic(
                    id: 0,
                    title: '总览测试',
                    sortKey: '总览测试',
                    sourcePath: directory.path,
                  ),
                ))
            .dataOrNull!;
    comicId = comic.id;
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
    );
    for (var chapter = 0; chapter < 2; chapter++) {
      final dir = await Directory('${directory.path}/$chapter').create();
      for (var page = 0; page < 4; page++) {
        await File('${dir.path}/$page.png').writeAsBytes(png);
      }
      await container
          .read(chapterRepositoryProvider)
          .saveChapter(
            Chapter(
              id: 0,
              comicId: comicId,
              title: '章节$chapter',
              path: dir.path,
              sortKey: '$chapter',
            ),
          );
    }
    chapters =
        (await container.read(chapterRepositoryProvider).getChapters(comicId))
            .dataOrNull!;
    await controller().open(comicId);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    await directory.delete(recursive: true);
  });

  test('跨章总览跳转可返回长图内最新草稿，连续定位保留最初来源', () async {
    await controller().updateConfig(
      const ReaderConfig(mode: ReaderMode.continuous),
    );
    controller().stageViewportPosition((
      pageIndex: 1,
      pageFraction: 0.73,
      viewportFraction: 0.2,
    ), chapterId: chapters[0].id);
    await controller().navigateToPage(chapterId: chapters[1].id, page: 2);
    expect(session().chapterIndex, 1);
    expect(session().pageIndex, 2);
    expect(session().navigationOrigin!.pageFraction, 0.73);
    await controller().navigateToPage(chapterId: chapters[1].id, page: 3);
    await controller().returnToNavigationOrigin();
    expect(session().currentChapter!.id, chapters[0].id);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, 0.73);
    expect(session().viewportFraction, 0.2);
    expect(session().navigationOrigin, isNull);
    await controller().onExit();
    final saved =
        (await container
                .read(readingProgressRepositoryProvider)
                .getProgress(comicId))
            .dataOrNull!;
    expect(saved.pageFraction, 0.73);
  });

  test('同章返回保留原始半页，重新打开会话清理返回点', () async {
    controller().setPagePart(1, ReadingPagePart.right);
    await controller().navigateToPage(chapterId: chapters[0].id, page: 3);
    expect(session().pageIndex, 3);
    await controller().returnToNavigationOrigin();
    expect(session().pageIndex, 1);
    expect(session().pagePart, ReadingPagePart.right);
    await controller().navigateToPage(chapterId: chapters[0].id, page: 2);
    await controller().open(comicId);
    expect(session().navigationOrigin, isNull);
  });

  test('无效章/页请求保持当前进度和返回点', () async {
    await controller().navigateToPage(chapterId: -1, page: 2);
    await controller().navigateToPage(chapterId: chapters[0].id, page: -1);
    await controller().navigateToPage(chapterId: chapters[0].id, page: 99);
    expect(session().pageIndex, 0);
    expect(session().navigationOrigin, isNull);
  });

  test('只改输入设置保留返回点，改变阅读几何设置后清理旧锚点', () async {
    await controller().navigateToPage(chapterId: chapters[0].id, page: 2);
    await controller().updateConfig(
      session().config.copyWith(pageTurnAnimMs: 150),
    );
    expect(session().navigationOrigin, isNotNull);
    await controller().updateConfig(
      session().config.copyWith(fit: PageFit.width),
    );
    expect(session().navigationOrigin, isNull);
    await controller().navigateToPage(chapterId: chapters[0].id, page: 1);
    await controller().updateConfig(
      session().config.copyWith(fit: PageFit.height),
      scope: ConfigScope.comic,
    );
    await controller().navigateToPage(chapterId: chapters[0].id, page: 2);
    expect(session().navigationOrigin, isNotNull);
    await controller().resetToGlobalConfig();
    expect(session().navigationOrigin, isNull);
  });

  Future<void> showPanel(WidgetTester tester, {bool pageOnly = false}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => UiButton(
                onPressed: () =>
                    showReaderNavigation(context, ref, pageOnly: pageOnly),
                child: const Text('总览'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('总览'));
    if (pageOnly) {
      await tester.pumpAndSettle();
      return;
    }
    // 文件读取在真实异步队列执行，等待首批缩略图。
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('关闭总览保持正式位置，页码越界可纠正后提交', (tester) async {
    await showPanel(tester);
    expect(find.byKey(const ValueKey('reader-thumbnail-0')), findsOneWidget);
    expect(session().navigationOrigin, isNull);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(session().pageIndex, 0);
    await tester.tap(find.text('总览'));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
    final pageInput = find.descendant(
      of: find.byKey(const ValueKey('reader-page-number')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(pageInput, '9');
    await tester.tap(find.text('跳转'));
    await tester.pump();
    expect(find.text('请输入 1–4 的页码'), findsOneWidget);
    expect(session().pageIndex, 0);
    await tester.enterText(pageInput, '3');
    await tester.tap(find.text('跳转'));
    await tester.pumpAndSettle();
    expect(session().pageIndex, 2);
    expect(session().navigationOrigin, isNotNull);
    await tester.runAsync(controller().onExit);
    await unmountImagePreviews(tester);
  });

  group('已验证公共章节', () {
    final revision = 'sha256-pages:${'a' * 64}';

    setUp(() async {
      await controller().onExit();
      final updated =
          await (db.update(db.fileReferences)
                ..where((row) => row.chapterId.equals(chapters.first.id)))
              .write(FileReferencesCompanion(fileHash: Value(revision)));
      expect(updated, 1);
      await controller().open(comicId);
      final comic = comicByIdProvider(comicId);
      container.listen(comic, (_, _) {});
      await container.read(comic.future);
    });

    testWidgets('已打开的总览随隐私归档切换为仅会话内共享缩略图', (tester) async {
      final path = chapters.first.path;
      try {
        await showPanel(tester);
        final reusable = bookmarkThumbBytesProvider((path, 0, revision));
        final transient = bookmarkThumbBytesProvider((path, 0, null));
        expect(container.exists(reusable), isTrue);
        await tester.runAsync(() async {
          final visibility = container
              .read(comicRepositoryProvider)
              .watchComic(comicId)
              .firstWhere((comic) => comic?.isPrivate == true);
          final result = await container
              .read(comicRepositoryProvider)
              .setComicPrivate(comicId, true);
          expect(result.isSuccess, isTrue);
          await visibility.timeout(const Duration(seconds: 2));
        });
        await tester.pump();
        await tester.pumpAndSettle();
        expect(container.exists(transient), isTrue);
        expect(container.exists(reusable), isFalse);
      } finally {
        await tester.runAsync(controller().onExit);
        await unmountImagePreviews(tester);
      }
    });
  });

  testWidgets('瀑布流长图可限制高度，悬停显示整页且缩窗后保留原页', (tester) async {
    final source =
        (container.read(readerEngineProvider) as _NavigationEngine).source;
    source.pageCount = 16;
    source.longPageBytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
        ..drawRect(
          const Rect.fromLTWH(0, 0, 320, 1920),
          ui.Paint()..color = Colors.red,
        )
        ..drawRect(
          const Rect.fromLTWH(0, 1920, 320, 1920),
          ui.Paint()..color = Colors.blue,
        );
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(320, 3840);
        try {
          return (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    });

    try {
      await tester.runAsync(() => controller().open(comicId));
      await showPanel(tester);
      final regular = find.byKey(const ValueKey('reader-thumbnail-0'));
      final tall = find.byKey(const ValueKey('reader-thumbnail-1'));
      Finder rawImage(Finder tile) =>
          find.descendant(of: tile, matching: find.byType(RawImage));

      Future<RawImage> waitForImage(Finder image) async {
        for (
          var attempt = 0;
          attempt < 30 && image.evaluate().isEmpty;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        return tester.widget<RawImage>(image);
      }

      final preview = await waitForImage(rawImage(tall));
      await waitForImage(rawImage(regular));
      expect(
        find.descendant(of: tall, matching: find.text('2 · 长图')),
        findsOne,
      );
      final longSize = tester.getSize(rawImage(tall));
      final regularSize = tester.getSize(rawImage(regular));
      expect(longSize.height / longSize.width, closeTo(12, .01));
      expect(preview.fit, BoxFit.contain);
      expect(longSize.height, greaterThan(regularSize.height * 1.5));
      expect(longSize.width, closeTo(tester.getSize(tall).width, 2.1));
      final display = find.byKey(
        const ValueKey('reader-page-overview-display-options'),
      );
      final limit = find.byKey(
        const ValueKey('reader-page-overview-limit-masonry-height'),
      );
      final hoverToggle = find.byKey(
        const ValueKey('reader-page-overview-show-hover-preview'),
      );
      final hover = find.byKey(const ValueKey('reader-overview-hover-preview'));
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(limit, findsOneWidget);
      expect(hoverToggle, findsOneWidget);
      await tester.tap(limit);
      await tester.pumpAndSettle();
      expect(tester.getSize(tall).height, lessThan(longSize.height));
      final storage = container.read(localStorageProvider);
      expect(
        storage.getBool(ReaderNavigationKeys.pageOverviewLimitMasonryHeight),
        isTrue,
      );
      await tester.tap(
        find.byKey(const ValueKey('reader-page-overview-layout-grid')),
      );
      await tester.pumpAndSettle();
      expect(limit, findsNothing);
      expect(hoverToggle, findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('reader-page-overview-layout-masonry')),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(tall).height, lessThan(longSize.height));

      await tester.tap(hoverToggle);
      await tester.pumpAndSettle();
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(
        storage.getBool(ReaderNavigationKeys.pageOverviewShowHoverPreview),
        isFalse,
      );
      final mouse = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: tester.getCenter(tall));
      await tester.pump(const Duration(seconds: 1));
      expect(hover, findsNothing);
      await mouse.removePointer();

      await tester.tap(display);
      await tester.pumpAndSettle();
      await tester.tap(hoverToggle);
      await tester.pumpAndSettle();
      await tester.tap(display);
      await tester.pumpAndSettle();
      await mouse.addPointer(location: tester.getCenter(tall));
      await tester.pump(const Duration(seconds: 1));
      expect(hover, findsOneWidget);
      final whole = await waitForImage(rawImage(hover));
      expect(whole.fit, BoxFit.contain);
      expect(whole.image!.height / whole.image!.width, closeTo(12, .3));
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(hover, findsNothing);

      await tester.tap(display);
      await tester.pumpAndSettle();
      await tester.tap(limit);
      await tester.pumpAndSettle();
      await tester.tap(display);
      await tester.pumpAndSettle();
      await drainImageRegionDecodes(tester);
      final restored = await waitForImage(rawImage(tall));
      expect(restored.fit, BoxFit.contain);
      expect(
        tester.getSize(rawImage(tall)).height,
        closeTo(longSize.height, 1),
      );
      final image = restored.image!;
      expect(image.height / image.width, closeTo(12, .3));
      final pixels = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      final bottomPixel =
          ((image.height * 3 ~/ 4) * image.width + image.width ~/ 2) * 4;
      expect(pixels.getUint8(bottomPixel + 2), greaterThan(240));
      expect(tester.getTopLeft(tall).dy, tester.getTopLeft(regular).dy);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('reader-thumbnail-3'))).dy,
        lessThan(tester.getBottomLeft(tall).dy),
      );

      final grid = find.byType(GridView);
      GridView gridWidget() => tester.widget<GridView>(grid);
      ReaderOverviewGridLayout layout() =>
          (gridWidget().gridDelegate as ReaderOverviewGridDelegate).layout;
      final scroll = gridWidget().controller!;
      scroll.jumpTo(tester.getSize(regular).height + 16);
      await tester.pumpAndSettle();
      expect(layout().firstVisiblePage(scroll.offset), 1);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 560);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpAndSettle();
      expect(layout().firstVisiblePage(scroll.offset), 1);
      final visible = tester.getRect(tall).intersect(tester.getRect(grid));
      expect(visible.isEmpty, isFalse);
      await tester.tapAt(visible.center);
      await tester.pumpAndSettle();
      expect(session().pageIndex, 1);
    } finally {
      await tester.runAsync(controller().onExit);
      await unmountImagePreviews(tester);
    }
  });

  testWidgets('点缩略图使用物理页码，返回恢复原页', (tester) async {
    controller().setPage(1);
    await showPanel(tester);
    await tester.tap(find.byKey(const ValueKey('reader-thumbnail-3')));
    await tester.pumpAndSettle();
    expect(session().pageIndex, 3);
    await controller().returnToNavigationOrigin();
    expect(session().pageIndex, 1);
    await tester.runAsync(controller().onExit);
    await unmountImagePreviews(tester);
  });

  testWidgets(
    '桌面总览占用可视空间，窗口缩小时保留深页附近的网格位置',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(2000, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final source =
          (container.read(readerEngineProvider) as _NavigationEngine).source;
      source.pageCount = 6541;
      await tester.runAsync(() => controller().open(comicId));
      controller().setPage(3796);
      await showPanel(tester);

      final grid = find.byType(GridView);
      GridView gridWidget() => tester.widget<GridView>(grid);
      ReaderOverviewGridLayout layout() =>
          (gridWidget().gridDelegate as ReaderOverviewGridDelegate).layout;
      Finder tile(int page) => find.byKey(ValueKey('reader-thumbnail-$page'));

      final wide = tester.getSize(grid);
      final wideColumns = layout().columns;
      expect(wide.width, greaterThan(1600));
      expect(wide.height, greaterThan(1050));
      expect(wideColumns, greaterThan(6));
      expect(tile(3796).hitTestable(), findsOne);
      expect(source.readPages, contains(3796));
      final scroll = gridWidget().controller!;
      final previousScreen = layout().firstVisiblePage(
        scroll.offset - wide.height * .5,
      );
      final nextScreen = layout().firstVisiblePage(
        scroll.offset + wide.height * 1.5,
      );
      final visible = layout().firstVisiblePage(
        scroll.offset + wide.height * .25,
      );
      final readOrder = source.readPages.toList();
      expect(readOrder, contains(visible));
      expect(
        readOrder.indexOf(visible),
        lessThan(readOrder.indexOf(previousScreen)),
        reason:
            'Open the deep visible rows before reading the screen above them',
      );
      expect(source.readPages, containsAll([previousScreen, nextScreen]));
      expect(tile(previousScreen).hitTestable(), findsNothing);
      expect(tile(nextScreen).hitTestable(), findsNothing);
      final cachedStart = layout().firstVisiblePage(
        scroll.offset - wide.height,
      );
      final cachedEnd = layout().getMaxChildIndexForScrollOffset(
        scroll.offset + wide.height * 2,
      );
      // Aspect discovery can reflow some rows outside the eventual three screens.
      expect(
        source.readPages.length,
        lessThan(cachedEnd - cachedStart + 1 + wideColumns * 7),
      );

      final stride =
          layout()
              .getGeometryForChildIndex(
                layout().firstVisiblePage(scroll.offset),
              )
              .mainAxisExtent +
          12;
      scroll.jumpTo(scroll.offset + stride * 2.25);
      await tester.pumpAndSettle();
      final anchor = layout().firstVisiblePage(scroll.offset);
      expect(tile(anchor).hitTestable(), findsOne);

      tester.view.physicalSize = const Size(950, 720);
      await tester.pumpAndSettle();
      expect(layout().columns, lessThan(wideColumns));
      expect(tile(anchor).hitTestable(), findsOne);
      expect(session().pageIndex, 3796);

      await tester.tap(tile(anchor));
      await tester.pumpAndSettle();
      expect(session().pageIndex, anchor);
      await tester.runAsync(controller().onExit);
      await unmountImagePreviews(tester);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('总览共用显示设置重排缩略图、保留位置并记忆偏好', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(560, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final source =
        (container.read(readerEngineProvider) as _NavigationEngine).source;
    source.pageCount = 80;
    await tester.runAsync(() => controller().open(comicId));
    controller().setPage(24);
    final storage = container.read(localStorageProvider);
    await storage.setString(
      ReaderNavigationKeys.pageOverviewLayout,
      'fullPage',
    );
    await showPanel(tester);

    final grid = find.byType(GridView);
    final display = find.byKey(
      const ValueKey('reader-page-overview-display-options'),
    );
    GridView gridWidget() => tester.widget<GridView>(grid);
    ReaderOverviewGridLayout layout() =>
        (gridWidget().gridDelegate as ReaderOverviewGridDelegate).layout;
    Finder tile(int page) => find.byKey(ValueKey('reader-thumbnail-$page'));

    try {
      final columns = layout().columns;
      final anchor = layout().firstVisiblePage(gridWidget().controller!.offset);
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(find.text('瀑布流'), findsOneWidget);
      expect(find.text('自适应'), findsNothing);
      expect(find.text('整页'), findsNothing);
      await tester.tap(find.byTooltip('放大缩略图'));
      await tester.pumpAndSettle();
      expect(layout().columns, lessThan(columns));
      expect(tile(anchor).hitTestable(), findsOne);
      expect(
        storage.getDouble(ReaderNavigationKeys.pageOverviewThumbnailScale),
        1.25,
      );

      final fixedWidth = layout().tileWidth;
      final scaledColumns = layout().columns;
      await tester.tap(
        find.byKey(const ValueKey('reader-page-overview-fit-width-toggle')),
      );
      await tester.pumpAndSettle();
      expect(layout().columns, scaledColumns);
      expect(layout().tileWidth, greaterThan(fixedWidth));
      expect(layout().crossAxisInset, closeTo(0, .001));
      final fittedWidth = layout().tileWidth;
      await tester.tap(
        find.byKey(const ValueKey('reader-page-overview-layout-grid')),
      );
      await tester.pumpAndSettle();
      expect(layout().tileWidth, fittedWidth);
      expect(
        storage.getString(ReaderNavigationKeys.pageOverviewLayout),
        'grid',
      );
      await tester.tap(
        find.byKey(const ValueKey('reader-page-overview-layout-masonry')),
      );
      await tester.pumpAndSettle();
      expect(tile(anchor).hitTestable(), findsOne);
      expect(
        storage.getString(ReaderNavigationKeys.pageOverviewLayout),
        'masonry',
      );
      expect(session().pageIndex, 24);

      await tester.tap(display);
      await tester.pumpAndSettle();
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await showPanel(tester);
      expect(layout().tileWidth, fittedWidth);
      final currentPage = tile(24);
      expect(currentPage.hitTestable(), findsOne);
      await tester.tap(currentPage);
      await tester.pumpAndSettle();
      expect(session().pageIndex, 24);
    } finally {
      await tester.runAsync(controller().onExit);
      await unmountImagePreviews(tester);
    }
  });

  testWidgets('窄屏总览避开安全区和键盘，仍可跳转', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);
    await showPanel(tester);

    final heading = find.text('目录与页面总览');
    final grid = find.byType(GridView);
    expect(tester.getTopLeft(heading).dy, greaterThan(24));
    expect(tester.getBottomRight(grid).dy, lessThan(568 - 16));
    expect(tester.getSize(grid).width, lessThan(320));

    final display = find.byKey(
      const ValueKey('reader-page-overview-display-options'),
    );
    await tester.tap(display);
    await tester.pumpAndSettle();
    expect(find.text('布局方式').hitTestable(), findsOne);
    expect(find.byTooltip('放大缩略图').hitTestable(), findsOne);
    await tester.tap(display);
    await tester.pumpAndSettle();

    final pageInput = find.descendant(
      of: find.byKey(const ValueKey('reader-page-number')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(pageInput, '3');
    tester.view.padding = const FakeViewPadding(top: 24);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    final jump = find.text('跳转');
    expect(jump.hitTestable(), findsOne);
    expect(tester.getBottomRight(jump).dy, lessThan(568 - 280));
    expect(find.text('关闭').hitTestable(), findsOne);

    tester.view.viewInsets = const FakeViewPadding(bottom: 360);
    await tester.pumpAndSettle();
    await tester.drag(heading, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(jump.hitTestable(), findsOne);
    expect(tester.getBottomRight(jump).dy, lessThan(568 - 360));
    expect(tester.takeException(), isNull);
    await tester.tap(jump);
    await tester.pumpAndSettle();
    expect(session().pageIndex, 2);
    await tester.runAsync(controller().onExit);
    await unmountImagePreviews(tester);
  });

  testWidgets('直接页码跳转无需加载缩略图，可返回原物理页', (tester) async {
    controller().setPage(1);
    await showPanel(tester, pageOnly: true);
    expect(find.text('跳转页码'), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-thumbnail-0')), findsNothing);
    final pageInput = find.descendant(
      of: find.byKey(const ValueKey('reader-page-number')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(pageInput, '0');
    await tester.tap(find.text('跳转'));
    await tester.pump();
    expect(find.text('请输入 1–4 的页码'), findsOneWidget);
    expect(session().pageIndex, 1);
    await tester.enterText(pageInput, '4');
    await tester.tap(find.text('跳转'));
    await tester.pumpAndSettle();
    expect(session().pageIndex, 3);
    await controller().returnToNavigationOrigin();
    expect(session().pageIndex, 1);
    await tester.runAsync(controller().onExit);
    await unmountImagePreviews(tester);
  });
}
