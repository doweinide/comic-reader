import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' hide Column, isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/bookmark_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_codec.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/bookmark_editor.dart'
    show createBookmarkSnapshot;
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_gesture.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_keyboard.dart';
import 'package:flutter_starter/features/reader/data/local/keys/reader_bookmark_display_keys.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_bottom_bar.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/keyboard_shortcuts.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/reader_image_utils.dart';
import 'package:flutter_starter/features/reader/presentation/reader_viewport_position.dart';
import 'package:flutter_starter/features/reader/presentation/views/single_page_view.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_bookmark_drag.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_bookmarks.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/tap_zones.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_artwork_button.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/image_region_picker.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';
import 'package:flutter_starter/shared/widgets/secondary_touch_gesture.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/image_region_decodes.dart';
import '../../helpers/reader_bookmark_cover.dart';

class _Controller extends ReaderController {
  Bookmark? jumped;
  void position({
    required ReaderMode mode,
    PageFit fit = PageFit.screen,
    GestureMapping gestures = const GestureMapping(),
    ReadingPagePart part = ReadingPagePart.full,
    double? fraction,
    double viewport = 0,
  }) {
    state = state.copyWith(
      config: ReaderConfig(mode: mode, fit: fit, gestures: gestures),
      pagePart: part,
      pageFraction: fraction,
      viewportFraction: viewport,
    );
  }

  void setContinuousPageCount(int count) {
    state = state.copyWith(
      chapters: [
        Chapter(
          id: 1,
          comicId: 1,
          title: '第一章',
          path: '/book/1',
          sortKey: '1',
          pageCount: count,
        ),
      ],
      pages: List.generate(count, (i) => PageEntry(index: i, name: '$i.png')),
      renderWindowEnd: count - 1,
      spreads: List.generate(count, (i) => [i]),
      spreadIndexByPage: List.generate(count, (i) => i),
    );
  }

  void keyboardBookmark({bool marked = true}) {
    state = state.copyWith(
      favoritePages: marked ? const {('/book/1', 0)} : const {},
      config: state.config.copyWith(
        keyboard: ReaderKeyboardMapping(
          overrides: [
            ReaderKeyBinding(
              keyId: LogicalKeyboardKey.keyB.keyId,
              action: ReaderAction.favoritePage,
            ),
          ],
        ),
      ),
    );
  }

  void showOtherChapter() {
    state = state.copyWith(
      chapters: [
        ...state.chapters,
        const Chapter(
          id: 2,
          comicId: 1,
          title: '第二章',
          path: '/book/2',
          sortKey: '2',
        ),
      ],
      chapterIndex: 1,
      config: const ReaderConfig(mode: ReaderMode.continuous),
      pagePart: ReadingPagePart.right,
      pageFraction: .7,
      viewportFraction: .2,
    );
  }

  @override
  ReaderSession build() => const ReaderSession(
    comic: Comic(id: 1, title: '书签测试', sortKey: '1', sourcePath: '/book'),
    chapters: [
      Chapter(
        id: 1,
        comicId: 1,
        title: '第一章',
        path: '/book/1',
        sortKey: '1',
        pageCount: 2,
      ),
    ],
    chapterIndex: 0,
    pages: [
      PageEntry(index: 0, name: '0.png'),
      PageEntry(index: 1, name: '1.png'),
    ],
    spreads: [
      [0, 1],
    ],
    spreadIndexByPage: [0, 0],
    renderWindowEnd: 1,
    pageIndex: 0,
    config: ReaderConfig(mode: ReaderMode.doublePage, coverAlone: false),
  );
  @override
  Future<void> navigateToBookmark(Bookmark bookmark) async {
    jumped = bookmark;
  }
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late BookmarkRepositoryImpl repository;
  late List<(String, int)> pageReads;
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
  );
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    pageReads = [];
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '书签测试',
            sortKey: '1',
            sourcePath: '/book',
          ),
        );
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: 1,
            title: '第一章',
            path: '/book/1',
            sortKey: '1',
            pageCount: const Value(2),
          ),
        );
    repository = BookmarkRepositoryImpl(BookmarkLocalStore(db));
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        libraryLocalDataSourceProvider.overrideWithValue(
          LibraryLocalDataSource(db),
        ),
        bookmarkRepositoryProvider.overrideWithValue(repository),
        readerControllerProvider.overrideWith(_Controller.new),
        pageDimensionsProvider.overrideWith((_, _) async => const Size(4, 2)),
        pageBytesProvider.overrideWith((ref, key) async {
          pageReads.add(key);
          return png;
        }),
      ],
    );
    container.listen(readerControllerProvider, (_, _) {});
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> waitForCoverPicker(WidgetTester tester) async {
    final viewport = find.byKey(const ValueKey('image-region-picker-viewport'));
    await tester.pump();
    // The sheet can finish its animation while an image decode is still
    // waiting on the engine. Let that work complete outside the fake clock.
    for (var i = 0; i < 12; i++) {
      await settle(tester);
      if (viewport.evaluate().isNotEmpty && !tester.binding.hasScheduledFrame) {
        break;
      }
    }
    expect(viewport, findsOneWidget);
    await tester.pumpAndSettle();
  }

  Future<void> confirmCover(WidgetTester tester) async {
    await waitForCoverPicker(tester);
    final confirm = find.text('保存书签');
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await settle(tester);
    await tester.pumpAndSettle();
  }

  Future<void> showEditorTab(WidgetTester tester, String tab) async {
    final button = find.byKey(ValueKey('image-region-editor-$tab-tab'));
    if (button.evaluate().isEmpty) return;
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester, Widget child) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(body: child),
      ),
    ),
  );

  Future<ScrollPosition> mountShortReader(
    WidgetTester tester, {
    int pageCount = 2,
  }) async {
    final controller =
        container.read(readerControllerProvider.notifier) as _Controller;
    controller.position(mode: ReaderMode.continuous, fit: PageFit.width);
    if (pageCount > 2) {
      controller.setContinuousPageCount(pageCount);
      await db
          .update(db.chapters)
          .write(ChaptersCompanion(pageCount: Value(pageCount)));
    }
    await mount(
      tester,
      const Align(
        alignment: Alignment.topCenter,
        child: RepaintBoundary(
          key: ValueKey('short-reader-pixels'),
          child: SizedBox(height: 240, child: ReaderContent()),
        ),
      ),
    );
    final images = find.byWidgetPredicate(
      (widget) => widget is RawImage && widget.image != null,
    );
    for (var i = 0; i < 30 && images.evaluate().isEmpty; i++) {
      await settle(tester);
    }
    expect(images, findsWidgets);
    return tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
  }

  Future<(int, int)> redChannelInsideAndOutside(
    WidgetTester tester,
    int y,
  ) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('short-reader-pixels')),
    );
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int redAt(double x) =>
            rgba.getUint8((y * image.width + (x * image.width).floor()) * 4);
        // The left half of this fixture is the same solid red across all pages.
        return (redAt(.31), redAt(.16));
      } finally {
        image.dispose();
      }
    }))!;
  }

  for (final (description, startIndex, endIndex, distance) in [
    ('单页选区超过一屏', 0, 0, 220.0),
    ('向下跨页且起点页离屏', 0, 1, 480.0),
    ('向上跨页且起点页离屏', 1, 0, -480.0),
    ('向下滚过三道页缝', 0, 3, 1250.0),
    ('从第四页反向滚回第一页', 3, 0, -1250.0),
  ]) {
    testWidgets('右键滚轮框选：$description，松手保存原图范围', (tester) async {
      final pageCount = 1 + (endIndex - startIndex).abs();
      final scroll = await mountShortReader(
        tester,
        pageCount: pageCount > 2 ? pageCount : 2,
      );
      final upwards = distance < 0;
      final paired = startIndex != endIndex;
      if (upwards || !paired) {
        scroll.jumpTo(scroll.pixels + (upwards ? -distance : 20));
        await tester.pumpAndSettle();
        if (pageCount > 2) await settle(tester);
      }
      Finder page(int index) => find.byWidgetPredicate(
        (widget) => widget is BookmarkSelectionPage && widget.page == index,
      );
      final viewport = tester.getRect(find.byType(ReaderContent));
      final startPage = tester.getRect(page(startIndex));
      final start = viewport.topLeft + Offset(viewport.width * .25, 80);
      final end = viewport.topLeft + Offset(viewport.width * .75, 140);
      final startFraction = (start.dy - startPage.top) / startPage.height;
      expect(startPage.contains(start), isTrue);
      final startViewport = container
          .read(readerControllerProvider.notifier)
          .currentViewportPosition;
      if (pageCount <= 2 && (upwards || !paired)) {
        expect(startViewport?.pageIndex, startIndex);
      }
      final drag = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await drag.moveTo(end);
      await tester.pump();
      final before = scroll.pixels;
      final wheelTicks = pageCount > 2 ? 12 : 4;
      for (var i = 0; i < wheelTicks; i++) {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: end,
            scrollDelta: Offset(0, distance / wheelTicks),
          ),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final delta = scroll.pixels - before;
      expect(viewport.contains(start - Offset(0, delta)), isFalse);
      if (paired) {
        expect(startPage.shift(Offset(0, -delta)).overlaps(viewport), isFalse);
      }
      final endPage = tester.getRect(page(endIndex));
      expect(endPage.contains(end), isTrue);
      final endFraction = (end.dy - endPage.top) / endPage.height;
      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.foregroundPainter)
          .whereType<ReaderBookmarkDragPainter>()
          .singleWhere((paint) => paint.drag.origin != null);
      final visiblePoint = Offset(viewport.width / 2, upwards ? 220 : 20);
      expect(
        painter.drag.highlights.any((rect) => rect.contains(visiblePoint)),
        isTrue,
      );
      if (pageCount > 2) {
        final (inside, outside) = await redChannelInsideAndOutside(
          tester,
          visiblePoint.dy.floor(),
        );
        expect(outside, closeTo(220, 3));
        expect(
          inside,
          inExclusiveRange(100, outside),
          reason: '选框应半透明绘制在当前漫画页上方',
        );
      }

      // No final pointer move: the wheel alone changed the physical endpoint.
      await drag.up();
      await waitForCoverPicker(tester);
      final editor = tester.widget<ImageRegionEditor>(
        find.byType(ImageRegionEditor),
      );
      expect(editor.page, startIndex);
      final selection = editor.initial!;
      final startY = (startIndex + startFraction) / pageCount;
      final endY = (endIndex + endFraction) / pageCount;
      final top = upwards ? endY : startY;
      final bottom = upwards ? startY : endY;
      expect(selection.axis, Axis.vertical);
      expect(selection.firstPage, 0);
      expect(selection.secondPage, paired ? pageCount - 1 : null);
      expect(selection.rect.left, closeTo(.25, .001));
      expect(selection.rect.right, closeTo(.75, .001));
      expect(selection.rect.top, closeTo(top, .001));
      expect(selection.rect.bottom, closeTo(bottom, .001));
      await confirmCover(tester);
      final saved = (await repository.getByComic(1)).dataOrNull!.single;
      expect(saved.page, editor.page);
      expect(saved.pageFraction, startViewport?.pageFraction);
      expect(saved.viewportFraction, startViewport?.viewportFraction ?? 0);
      expect(saved.coverCrop!.top, closeTo(top, .001));
      expect(saved.coverCrop!.height, closeTo(bottom - top, .001));
      if (pageCount > 2) {
        expect(saved.coverCrop!.firstPage, 0);
        expect(saved.coverCrop!.secondPage, pageCount - 1);
        await mount(tester, const ReaderBookmarksButton());
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(AppIcons.bookMarked));
        for (
          var i = 0;
          i < 20 && find.byType(ImageRegionPreview).evaluate().isEmpty;
          i++
        ) {
          await settle(tester);
        }
        final preview = tester.widget<ImageRegionPreview>(
          find.byType(ImageRegionPreview),
        );
        expect(preview.source?.pageCount ?? preview.pages.length, pageCount);
        await tester.tap(find.byIcon(AppIcons.edit));
        await waitForCoverPicker(tester);
        final reopened = tester.widget<ImageRegionEditor>(
          find.byType(ImageRegionEditor),
        );
        expect(reopened.initial, selection);
        final canvas = tester.getSize(
          find.byKey(const ValueKey('image-region-picker-viewport')),
        );
        expect(canvas.aspectRatio, closeTo(2 / pageCount, .01));
        await unmountImagePreviews(tester);
      } else {
        await tester.pumpWidget(const SizedBox.shrink());
      }
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('右键在边缘停留持续滚动，拖回中心或取消后停止', (tester) async {
    final scroll = await mountShortReader(tester);
    final viewport = tester.getRect(find.byType(ReaderContent));
    final before = scroll.pixels;
    final drag = await tester.startGesture(
      viewport.center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await drag.moveTo(viewport.bottomRight - const Offset(100, 3));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final first = scroll.pixels;
    expect(first, greaterThan(before));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.pixels, greaterThan(first));
    await drag.moveTo(viewport.center);
    await tester.pump(const Duration(milliseconds: 16));
    final centered = scroll.pixels;
    await tester.pump(const Duration(milliseconds: 80));
    expect(scroll.pixels, closeTo(centered, .01));

    await drag.moveTo(viewport.bottomRight - const Offset(100, 3));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.pixels, greaterThan(centered));
    await drag.cancel();
    final stopped = scroll.pixels;
    await tester.pump(const Duration(milliseconds: 200));
    expect(scroll.pixels, closeTo(stopped, .01));
    expect(find.byType(ImageRegionEditor), findsNothing);
    expect((await repository.getByComic(1)).dataOrNull, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('手机原地长按后拖到边缘，可跨过起点页选取并保存封面', (tester) async {
    final scroll = await mountShortReader(tester);
    final viewport = tester.getRect(find.byType(ReaderContent));
    final firstPage = tester.getRect(find.byType(BookmarkSelectionPage).first);
    final start = viewport.topLeft + Offset(viewport.width * .2, 120);
    final end = viewport.bottomRight - Offset(viewport.width * .2, 3);
    final before = scroll.pixels;
    final drag = await tester.startGesture(start);
    await tester.pump(secondaryTouchHoldDuration);
    await drag.moveTo(end);
    for (var i = 0; i < 60 && scroll.pixels - before < firstPage.height; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.pixels - before, greaterThanOrEqualTo(firstPage.height));
    await drag.up();
    await waitForCoverPicker(tester);
    final editor = tester.widget<ImageRegionEditor>(
      find.byType(ImageRegionEditor),
    );
    expect(editor.page, 0);
    expect(editor.initial!.firstPage, 0);
    expect(editor.initial!.secondPage, 1);
    expect(editor.initial!.axis, Axis.vertical);
    await confirmCover(tester);
    final saved = (await repository.getByComic(1)).dataOrNull!.single;
    expect(saved.coverCrop!.firstPage, 0);
    expect(saved.coverCrop!.secondPage, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    '手机在翻页触区双击后拖选，单击仍可正常翻页',
    (tester) async {
      final controller =
          container.read(readerControllerProvider.notifier) as _Controller;
      controller.setContinuousPageCount(3);
      controller.position(mode: ReaderMode.single);
      controller.setPage(1);
      await mount(tester, const ReaderContent());
      final image = find.byWidgetPredicate(
        (widget) => widget is RawImage && widget.image != null,
      );
      for (var i = 0; i < 30 && image.evaluate().isEmpty; i++) {
        await settle(tester);
      }
      expect(image, findsWidgets);
      final viewport = tester.getRect(find.byType(ReaderContent));
      for (final x in [.24, .76]) {
        final start = viewport.topLeft + Offset(viewport.width * x, 220);
        await tester.tapAt(start);
        await tester.pump(const Duration(milliseconds: 80));
        expect(container.read(readerControllerProvider).pageIndex, 1);

        final finger = await tester.startGesture(start);
        await finger.moveBy(Offset(x < .5 ? 140 : -140, 100));
        await tester.pump();
        expect(find.byType(ImageRegionEditor), findsNothing);
        await finger.up();
        await waitForCoverPicker(tester);
        final editor = tester.widget<ImageRegionEditor>(
          find.byType(ImageRegionEditor),
        );
        expect(editor.initial?.firstPage, 1);
        expect(container.read(readerControllerProvider).pageIndex, 1);
        await tester.tap(find.text('取消'));
        await settle(tester);
      }

      await tester.tapAt(viewport.topLeft + Offset(viewport.width * .76, 220));
      await tester.pump(const Duration(milliseconds: 350));
      expect(container.read(readerControllerProvider).pageIndex, 0);
      await tester.runAsync(controller.onExit);
      await unmountImagePreviews(tester);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    '连续阅读双击松手后可继续框选，拖动期间不滚动阅读列表',
    (tester) async {
      final scroll = await mountShortReader(tester);
      final before = scroll.pixels;
      final viewport = tester.getRect(find.byType(ReaderContent));
      final start = viewport.topLeft + Offset(viewport.width * .25, 85);
      await tester.tapAt(start);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(start);
      await tester.pump();
      expect(find.text('拖动划出书签选区'), findsOneWidget);
      expect(find.byType(ImageRegionEditor), findsNothing);

      final drag = await tester.startGesture(start);
      await drag.moveBy(Offset(viewport.width * .35, 95));
      await tester.pump();
      expect(scroll.pixels, before);
      await drag.up();
      await waitForCoverPicker(tester);
      expect(find.text('拖动划出书签选区'), findsNothing);
      final editor = tester.widget<ImageRegionEditor>(
        find.byType(ImageRegionEditor),
      );
      expect(editor.initial?.firstPage, 0);
      await tester.runAsync(
        container.read(readerControllerProvider.notifier).onExit,
      );
      await unmountImagePreviews(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    '双页三指下滑只开启框选，松开后可单指跨页选择',
    (tester) async {
      final controller =
          container.read(readerControllerProvider.notifier) as _Controller;
      controller.position(
        mode: ReaderMode.doublePage,
        gestures: const GestureMapping(longPressMenu: false),
      );
      controller.toggleMenu();
      await mount(tester, const ReaderContent());
      final images = find.byWidgetPredicate(
        (widget) => widget is RawImage && widget.image != null,
      );
      for (var i = 0; i < 30 && images.evaluate().length < 2; i++) {
        await settle(tester);
      }
      expect(images, findsNWidgets(2));

      final viewport = tester.getRect(find.byType(ReaderContent));
      final touches = [
        for (final fraction in [.2, .45, .75])
          await tester.startGesture(
            viewport.topLeft + Offset(viewport.width * fraction, 90),
          ),
      ];
      final hint = find.text('拖动划出书签选区');
      await touches[0].moveBy(const Offset(0, 70));
      await touches[1].moveBy(const Offset(0, 70));
      await tester.pump();
      expect(hint, findsNothing);
      await touches[2].moveBy(const Offset(0, 70));
      await tester.pump();
      expect(hint, findsOneWidget);
      expect(container.read(readerControllerProvider).menuVisible, isFalse);
      expect(find.byType(ImageRegionEditor), findsNothing);

      for (final touch in touches) {
        await touch.up();
      }
      await tester.pump();
      expect(hint, findsOneWidget);
      expect(find.byType(ImageRegionEditor), findsNothing);
      expect((await repository.getByComic(1)).dataOrNull, isEmpty);

      final start = viewport.center - const Offset(120, 55);
      final end = viewport.center + const Offset(130, 45);
      final drag = await tester.startGesture(start);
      await drag.moveTo(end);
      await tester.pump();
      expect(find.byType(ImageRegionEditor), findsNothing);
      await drag.up();
      await waitForCoverPicker(tester);
      expect(hint, findsNothing);
      final editor = tester.widget<ImageRegionEditor>(
        find.byType(ImageRegionEditor),
      );
      expect(editor.initial!.axis, Axis.horizontal);
      expect({editor.initial!.firstPage, editor.initial!.secondPage}, {0, 1});
      await confirmCover(tester);
      expect((await repository.getByComic(1)).dataOrNull, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    '连续阅读区分双指与三指下滑，可取消框选并恢复滚动',
    (tester) async {
      final scroll = await mountShortReader(tester);
      scroll.jumpTo(100);
      await settle(tester);
      final before = scroll.pixels;
      final viewport = tester.getRect(find.byType(ReaderContent));
      final hint = find.text('拖动划出书签选区');

      Future<void> swipe(int fingers, double distance) async {
        final touches = [
          for (var i = 0; i < fingers; i++)
            await tester.startGesture(
              viewport.center + Offset((i - 1) * 90, 0),
            ),
        ];
        for (final touch in touches) {
          await touch.moveBy(Offset(0, distance));
        }
        for (final touch in touches) {
          await touch.up();
        }
        await tester.pump();
      }

      await swipe(2, 55);
      expect(hint, findsNothing);
      await swipe(3, -55);
      expect(hint, findsNothing);
      await swipe(3, 55);
      expect(hint, findsOneWidget);
      expect(scroll.pixels, closeTo(before, .01));
      await tester.tapAt(viewport.center);
      await tester.pump();
      expect(hint, findsOneWidget);
      expect(find.byType(ImageRegionEditor), findsNothing);
      await tester.tap(find.text('取消框选'));
      await tester.pump();
      expect(hint, findsNothing);
      expect((await repository.getByComic(1)).dataOrNull, isEmpty);
      await tester.dragFrom(viewport.center, const Offset(0, -80));
      await tester.pumpAndSettle();
      expect(scroll.pixels, greaterThan(before));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  for (final upwards in [false, true]) {
    testWidgets('连续阅读中向${upwards ? '上' : '下'}跨页拖选，松手保存两张相邻原图', (tester) async {
      final controller =
          container.read(readerControllerProvider.notifier) as _Controller;
      controller.position(mode: ReaderMode.continuous, fit: PageFit.width);
      await mount(tester, const ReaderContent());
      final images = find.byWidgetPredicate(
        (w) => w is RawImage && w.image != null,
      );
      for (var i = 0; i < 30 && images.evaluate().length < 2; i++) {
        await settle(tester);
      }
      final rows = find.byType(BookmarkSelectionPage);
      expect(rows, findsNWidgets(2));
      expect(images, findsNWidgets(2));
      final first = tester.getRect(rows.first);
      final second = tester.getRect(rows.last);
      final top = first.topLeft + Offset(first.width * .2, first.height * .8);
      final bottom =
          second.topLeft + Offset(second.width * .8, second.height * .2);
      final gesture = await tester.startGesture(
        upwards ? bottom : top,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.moveTo(upwards ? top : bottom);
      await tester.pump();
      final active = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.foregroundPainter)
          .whereType<ReaderBookmarkDragPainter>()
          .singleWhere((p) => p.drag.origin != null);
      expect(active.drag.highlights, hasLength(2));
      expect(find.byType(ImageRegionEditor), findsNothing);
      await gesture.up();
      await waitForCoverPicker(tester);
      final editor = tester.widget<ImageRegionEditor>(
        find.byType(ImageRegionEditor),
      );
      expect(editor.page, upwards ? 1 : 0);
      expect(editor.initial!.axis, Axis.vertical);
      expect(editor.initial!.firstPage, 0);
      expect(editor.initial!.secondPage, 1);
      await confirmCover(tester);
      final saved = (await repository.getByComic(1)).dataOrNull!.single;
      expect(saved.page, upwards ? 1 : 0);
      final crop = saved.coverCrop!;
      expect(crop.firstPage, 0);
      expect(crop.secondPage, 1);
      expect(crop.layout, BookmarkCoverLayout.vertical);
      expect(crop.left, closeTo(.2, .001));
      expect(crop.top, closeTo(.4, .001));
      expect(crop.width, closeTo(.6, .001));
      expect(crop.height, closeTo(.2, .001));

      // A second selection on the same seam must leave the first crop intact.
      await tester.pumpAndSettle();
      final nextTop =
          first.topLeft + Offset(first.width * .45, first.height * .85);
      final nextBottom =
          second.topLeft + Offset(second.width * .75, second.height * .15);
      final nextDrag = await tester.startGesture(
        upwards ? nextBottom : nextTop,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await nextDrag.moveTo(upwards ? nextTop : nextBottom);
      await nextDrag.up();
      await confirmCover(tester);
      final onPage = (await repository.getAllAt(1, 1, saved.page)).dataOrNull!;
      expect(onPage, hasLength(2));
      expect(
        onPage.singleWhere((b) => b.entryId == saved.entryId).coverCrop,
        crop,
      );
      final other = onPage.singleWhere((b) => b.entryId != saved.entryId);
      expect(other.coverCrop!.left, closeTo(.45, .001));
      expect(other.coverCrop!.width, closeTo(.30, .001));
      expect(other.coverCrop!.layout, BookmarkCoverLayout.vertical);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
    });
  }

  for (final (description, kind, hold) in [
    ('右键立即拖动', PointerDeviceKind.mouse, const Duration(milliseconds: 8)),
    ('右键长按框选', PointerDeviceKind.mouse, kLongPressTimeout),
    ('手机原地长按框选', PointerDeviceKind.touch, secondaryTouchHoldDuration),
  ]) {
    testWidgets('在 RTL 跨页左侧$description，松手只打开一个书签编辑器', (tester) async {
      await mount(tester, const SinglePageView());
      await tester.pumpAndSettle();
      final paintedPages = find.byWidgetPredicate(
        (w) => w is RawImage && w.image != null,
      );
      for (var i = 0; i < 20 && paintedPages.evaluate().length < 2; i++) {
        await settle(tester);
      }
      expect(paintedPages, findsNWidgets(2));
      final reader = tester.getRect(find.byType(SinglePageView));
      // Both source pages are 4 × 2. In this RTL spread the left slot shows page 1.
      final width = reader.width / 2;
      final height = width / 2;
      final origin = reader.topLeft + Offset(0, (reader.height - height) / 2);
      final gesture = await tester.startGesture(
        origin + Offset(width * .2, height * .15),
        kind: kind,
        buttons: kind == PointerDeviceKind.mouse
            ? kSecondaryMouseButton
            : kPrimaryButton,
      );
      await tester.pump(hold);
      await gesture.moveTo(origin + Offset(width * .8, height * .75));
      await tester.pump(const Duration(milliseconds: 8));
      expect(find.byType(ImageRegionEditor), findsNothing);
      expect(find.text('添加第 2 页书签'), findsNothing);
      expect((await repository.getByComic(1)).dataOrNull, isEmpty);

      await gesture.up();
      await waitForCoverPicker(tester);
      expect(
        find.byType(ImageRegionEditor, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.text('添加第 2 页书签'), findsNothing);
      final editor = tester.widget<ImageRegionEditor>(
        find.byType(ImageRegionEditor),
      );
      expect(editor.page, 1);
      final initial = editor.initial!;
      expect(initial.firstPage, 1);
      expect(initial.secondPage, isNull);
      expect(initial.rect.left, closeTo(.2, .005));
      expect(initial.rect.top, closeTo(.15, .005));
      expect(initial.rect.width, closeTo(.6, .005));
      expect(initial.rect.height, closeTo(.6, .005));
      await confirmCover(tester);
      final saved = (await repository.getByComic(1)).dataOrNull!.single;
      expect(saved.page, 1);
      expect(saved.coverCrop!.left, closeTo(initial.rect.left, .005));
      expect(saved.coverCrop!.height, closeTo(initial.rect.height, .005));
      await tester.pumpAndSettle();
      expect(find.byType(ImageRegionEditor, skipOffstage: false), findsNothing);
      if (hold < kLongPressTimeout) {
        await tester.pump(const Duration(seconds: 3));
        // Losing the active mouse pointer must clear its drag without opening a dialog.
        final abandoned = await tester.startGesture(
          origin + Offset(width * .2, height * .15),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await abandoned.moveTo(origin + Offset(width * .7, height * .65));
        await tester.pump(const Duration(milliseconds: 8));
        await abandoned.cancel();
        await tester.pump(kLongPressTimeout);
        expect(
          find.byType(ImageRegionEditor, skipOffstage: false),
          findsNothing,
        );
        expect(find.text('编辑第 2 页书签'), findsNothing);
        expect(
          (await repository.getByComic(1)).dataOrNull!.single.updatedAt,
          saved.updatedAt,
        );
        // The same hit point still opens the page menu on a stationary short click.
        final click = await tester.startGesture(
          origin + Offset(width * .2, height * .15),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await tester.pump(const Duration(milliseconds: 8));
        await click.up();
        await settle(tester);
        expect(find.text('编辑第 2 页书签'), findsOneWidget);
        expect(find.byType(ImageRegionEditor), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('双页封面保存拼接顺序，跳转仍使用添加时的页和阅读锚点', (tester) async {
    final controller =
        container.read(readerControllerProvider.notifier) as _Controller;
    controller.position(
      mode: ReaderMode.continuous,
      fraction: .4,
      viewport: .2,
    );
    await mount(tester, const ReaderBookmarksButton());
    await tester.tap(find.byIcon(AppIcons.bookMarked));
    await settle(tester);
    await tester.tap(find.text('添加本页书签'));
    await waitForCoverPicker(tester);
    await selectBookmarkCoverSource(tester, 'next-horizontal');
    await waitForCoverPicker(tester);
    expect((await repository.getByComic(1)).dataOrNull, isEmpty);
    await confirmCover(tester);

    final saved = (await repository.getByComic(1)).dataOrNull!.single;
    expect(saved.page, 0);
    expect(saved.pageFraction, .4);
    expect(saved.viewportFraction, .2);
    expect(saved.coverCrop!.firstPage, 1);
    expect(saved.coverCrop!.secondPage, 0);
    expect(saved.coverCrop!.layout, BookmarkCoverLayout.horizontal);
    expect(saved.coverCrop!.aspectRatio, closeTo(4, .001));
    for (
      var i = 0;
      i < 10 && find.byType(ImageRegionPreview).evaluate().isEmpty;
      i++
    ) {
      await settle(tester);
    }
    expect(pageReads.toSet(), {('/book/1', 0), ('/book/1', 1)});
    final preview = tester.widget<ImageRegionPreview>(
      find.byType(ImageRegionPreview),
    );
    expect(preview.pages, hasLength(2));
    final current = find.byType(BookmarkRow);
    expect(tester.widget<BookmarkRow>(current).selected, isTrue);
    expect(
      find.descendant(of: current, matching: find.text('P1')),
      findsOneWidget,
    );
    await tester.tap(find.descendant(of: current, matching: find.text('第一章')));
    await settle(tester);
    expect(controller.jumped?.page, 0);
    expect(controller.jumped?.pageFraction, .4);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final keyboard in [false, true]) {
    testWidgets('${keyboard ? '快捷键' : '工具栏爱心'}确认封面后保存添加时的阅读位置', (tester) async {
      final controller =
          container.read(readerControllerProvider.notifier) as _Controller;
      controller.position(
        mode: ReaderMode.continuous,
        fraction: .65,
        viewport: .2,
      );
      if (keyboard) controller.keyboardBookmark(marked: false);
      await mount(
        tester,
        const KeyboardShortcuts(child: Stack(children: [ReaderBottomBar()])),
      );
      await settle(tester);
      if (keyboard) {
        await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      } else {
        await tester.tap(find.bySemanticsLabel('添加本页书签'));
      }
      await waitForCoverPicker(tester);
      expect((await repository.getByComic(1)).dataOrNull, isEmpty);
      expect(pageReads, [('/book/1', 0)]);

      controller.position(
        mode: ReaderMode.continuous,
        fraction: .9,
        viewport: .4,
      );
      await confirmCover(tester);
      final saved = (await repository.getByComic(1)).dataOrNull!.single;
      expect(saved.page, 0);
      expect(saved.pageFraction, .65);
      expect(saved.viewportFraction, .2);
      expect(saved.coverCrop, isNotNull);
      expect(saved.note, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('无快照书签按本机章节页号展示缩略图，不修改书签或写同步事件', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 844);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const bookmark = Bookmark(
      id: 2,
      comicId: 1,
      chapterId: 1,
      page: 1,
      note: '另一设备的书签',
      pagePart: ReadingPagePart.right,
      pageFraction: .7,
      viewportFraction: .2,
    );
    await repository.save(bookmark);
    final before = (await repository.getByComic(1)).dataOrNull!.single;
    final eventsBefore = await db.select(db.syncEvents).get();
    await mount(tester, const ReaderBookmarksButton());
    await tester.tap(find.byIcon(AppIcons.bookMarked));
    await settle(tester);
    await settle(tester);

    expect(pageReads, [('/book/1', 1)]);
    final row = find.byType(BookmarkRow);
    expect(tester.widget<BookmarkRow>(row).selected, isFalse);
    final chapterLabel = find.descendant(
      of: row,
      matching: find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == '第一章',
      ),
    );
    expect(
      tester.renderObject<RenderParagraph>(chapterLabel).didExceedMaxLines,
      isFalse,
    );
    expect(find.descendant(of: row, matching: find.text('P2')), findsOneWidget);
    final image = tester.widget<Image>(
      find.descendant(of: row, matching: find.byType(Image)),
    );
    final provider = image.image as ResizeImage;
    final dpr = MediaQuery.devicePixelRatioOf(tester.element(row));
    expect(provider.width, (42 * dpr).ceil());
    expect(provider.height, (58 * dpr).ceil());
    expect(provider.policy, ResizeImagePolicy.fit);
    expect(provider.allowUpscaling, isFalse);
    await tester.runAsync(() => precacheReaderImage(provider));
    await tester.pump();
    expect(
      tester
          .widget<RawImage>(
            find.descendant(of: row, matching: find.byType(RawImage)),
          )
          .image,
      isNotNull,
    );
    final after = (await repository.getByComic(1)).dataOrNull!.single;
    expect(BookmarkCodec.toJson(after), BookmarkCodec.toJson(before));
    expect(after.snapshot, isNull);
    expect(await db.select(db.syncEvents).get(), eventsBefore);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 1));
    expect(container.exists(pageBytesProvider(('/book/1', 1))), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('阅读器书签显示设置控制列表缩略图和网格，重开后仍可跳转', (tester) async {
    final bookmark = Bookmark(
      id: 2,
      comicId: 1,
      chapterId: 1,
      page: 1,
      note: '测试卡片',
      snapshot: png,
    );
    await repository.save(bookmark);
    await mount(tester, const ReaderBookmarksButton());
    await tester.tap(find.byIcon(AppIcons.bookMarked));
    await settle(tester);
    await settle(tester);
    final options = find.byKey(
      const ValueKey('reader-bookmarks-display-options'),
    );
    final image = find.descendant(
      of: find.byType(BookmarkRow),
      matching: find.byType(Image),
    );
    final originalWidth = tester.getSize(image).width;
    await tester.tap(options);
    await tester.pumpAndSettle();
    final fitWidth = find.byKey(
      const ValueKey('reader-bookmarks-fit-width-toggle'),
    );
    expect(fitWidth, findsNothing);
    await tester.tap(find.byTooltip('放大缩略图'));
    await tester.pumpAndSettle();
    expect(tester.getSize(image).width, greaterThan(originalWidth));
    await tester.tap(
      find.byKey(const ValueKey('reader-bookmarks-layout-grid')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BookmarkRow), findsNothing);
    final artwork = find.byType(AppArtworkButton);
    final fixedWidth = tester.getSize(artwork).width;
    await tester.tap(fitWidth);
    await tester.pumpAndSettle();
    final fittedWidth = tester.getSize(artwork).width;
    expect(fittedWidth, greaterThan(fixedWidth));
    // A lone bookmark still uses one column of a full row.
    expect(fittedWidth, lessThan(tester.getSize(find.byType(ListView)).width));
    final storage = LocalStorage(await SharedPreferences.getInstance());
    expect(storage.getString(ReaderBookmarkDisplayKeys.layout), 'grid');
    expect(storage.getDouble(ReaderBookmarkDisplayKeys.thumbnailScale), 1.25);
    await tester.tap(options);
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(AppIcons.bookMarked));
    await settle(tester);
    await settle(tester);
    expect(tester.getSize(artwork).width, fittedWidth);
    await tester.tap(artwork);
    await tester.pumpAndSettle();
    final controller =
        container.read(readerControllerProvider.notifier) as _Controller;
    expect(controller.jumped?.identity, bookmark.identity);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 20));
  });

  testWidgets('书签本地快照优先，缺失章节保留图标，均不读取漫画页', (tester) async {
    await mount(
      tester,
      Column(
        children: [
          BookmarkRow(
            bookmark: Bookmark(
              id: 1,
              comicId: 1,
              chapterId: 1,
              page: 0,
              snapshot: png,
            ),
            chapterPath: '/book/1',
            title: '本机快照',
            onJump: () {},
            onEdit: () {},
          ),
          BookmarkRow(
            bookmark: const Bookmark(id: 2, comicId: 1, chapterId: 99, page: 1),
            title: '章节已失效',
            onJump: () {},
            onEdit: () {},
          ),
        ],
      ),
    );
    await settle(tester);
    expect(pageReads, isEmpty);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(AppIcons.bookMarked), findsOneWidget);
    expect(await db.select(db.syncEvents).get(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('书签列表跳至远处只读取布局后存活条目的缩略图', (tester) async {
    final scroll = ScrollController(initialScrollOffset: 5000);
    await mount(
      tester,
      SizedBox(
        height: 250,
        child: ListView.builder(
          controller: scroll,
          itemCount: 100,
          itemBuilder: (_, index) => BookmarkRow(
            bookmark: Bookmark(
              id: index,
              comicId: 1,
              chapterId: 1,
              page: index,
            ),
            chapterPath: '/book/1',
            title: '第 $index 页',
            onJump: () {},
            onEdit: () {},
          ),
        ),
      ),
    );
    expect(pageReads, isEmpty, reason: '首帧布局测量不得启动页面读取');
    await settle(tester);
    expect(pageReads, isNotEmpty);
    expect(pageReads.length, lessThan(20));
    expect(pageReads.every((key) => key.$2 > 40), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    scroll.dispose();
  });

  test('真实PNG页面快照可解码且尺寸/字节受限，不修改源字节', () async {
    final original = List<int>.from(png);
    final snapshot = await createBookmarkSnapshot(png);
    expect(() => BookmarkCodec.validateSnapshot(snapshot), returnsNormally);
    expect(png, original);
  });

  test('爱心快捷书签与笔记共用位置，保存半页和长图锚点', () async {
    final controller =
        container.read(readerControllerProvider.notifier) as _Controller;
    controller.position(mode: ReaderMode.single, part: ReadingPagePart.right);
    await controller.setFavoritePageAt(
      comicId: 1,
      chapterId: 1,
      pageIndex: 0,
      favorite: true,
    );
    var saved = (await repository.getByComic(1)).dataOrNull!.single;
    expect(saved.pagePart, ReadingPagePart.right);
    expect(
      await db.comicFavoritePageDao.getByComic(1),
      isEmpty,
      reason:
          'New quick marks are canonical bookmarks, not another favorite record',
    );
    await controller.setFavoritePageAt(
      comicId: 1,
      chapterId: 1,
      pageIndex: 0,
      favorite: false,
    );
    controller.position(
      mode: ReaderMode.continuous,
      fraction: .65,
      viewport: .2,
    );
    await controller.setFavoritePageAt(
      comicId: 1,
      chapterId: 1,
      pageIndex: 0,
      favorite: true,
    );
    saved = (await repository.getByComic(1)).dataOrNull!.single;
    expect(saved.pageFraction, .65);
    expect(saved.viewportFraction, .2);
    expect(container.read(readerControllerProvider).favoritePages, {
      ('/book/1', 0),
    });
  });

  test('换章后旧目标标记不借用新章同页码的半页与长图锚点', () async {
    final controller =
        container.read(readerControllerProvider.notifier) as _Controller;
    controller.showOtherChapter();
    await controller.setFavoritePageAt(
      comicId: 1,
      chapterId: 1,
      pageIndex: 0,
      favorite: true,
    );
    final saved = (await repository.getByComic(1)).dataOrNull!.single;
    expect(saved.chapterId, 1);
    expect(saved.pagePart, ReadingPagePart.full);
    expect(saved.pageFraction, isNull);
    expect(saved.viewportFraction, 0);
  });

  test('阅读进度和无关设置不重发书签，笔记编辑不重发轻量位置集合', () async {
    await repository.save(
      const Bookmark(id: 1, comicId: 1, chapterId: 1, page: 0, note: '初稿'),
    );
    final lists = <List<Bookmark>>[];
    final locations = <Set<(int, int)>>[];
    final listSub = repository.watchByComic(1).listen(lists.add);
    final keysSub = BookmarkLocalStore(
      db,
    ).watchUnifiedLocations(1).listen(locations.add);
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 50 && !ready(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(ready(), isTrue);
    }

    try {
      await until(() => lists.length == 1 && locations.length == 1);
      await LibraryLocalDataSource(db).saveProgress(
        ReadingProgress(
          comicId: 1,
          chapterId: 1,
          page: 1,
          updatedAt: DateTime.now(),
        ),
      );
      await db.appSettingDao.set('unrelated_setting', 'changed');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(lists, hasLength(1));
      expect(locations, hasLength(1));
      await repository.save(
        const Bookmark(id: 1, comicId: 1, chapterId: 1, page: 0, note: '改稿'),
      );
      await until(() => lists.length == 2);
      expect(lists.last.single.note, '改稿');
      expect(locations, hasLength(1));
      await repository.remove(1, 1, 0);
      await until(() => lists.last.isEmpty && locations.last.isEmpty);
    } finally {
      await listSub.cancel();
      await keysSub.cancel();
    }
  });

  for (final keyboard in [false, true]) {
    testWidgets(keyboard ? '键盘取消仅有封面选区的书签先确认，撤销恢复' : '爱心取消有注释快照的书签先确认，撤销完整恢复', (
      tester,
    ) async {
      final original = Bookmark(
        id: 10,
        comicId: 1,
        chapterId: 1,
        page: 0,
        note: keyboard ? null : '保留这一幕',
        category: keyboard ? null : '分镜',
        color: keyboard ? null : BookmarkColor.yellow,
        snapshot: keyboard ? null : png,
        coverCrop: const BookmarkCoverCrop(
          left: .25,
          top: 0,
          width: .5,
          height: 1,
        ),
        pagePart: ReadingPagePart.right,
        pageFraction: .7,
        viewportFraction: .3,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await repository.save(original);
      await db.comicFavoritePageDao.addPage(comicId: 1, chapterId: 1, page: 0);
      final controller =
          container.read(readerControllerProvider.notifier) as _Controller;
      controller.keyboardBookmark();
      final action = Consumer(
        builder: (context, ref, _) => UiButton(
          onPressed: () => setReaderBookmarkWithUndo(
            context,
            ref,
            comicId: 1,
            chapterId: 1,
            page: 0,
            marked: false,
          ),
          child: const Text('快捷取消'),
        ),
      );
      await mount(tester, keyboard ? KeyboardShortcuts(child: action) : action);
      Future<void> cancelBookmark() => keyboard
          ? tester.sendKeyEvent(LogicalKeyboardKey.keyB)
          : tester.tap(find.text('快捷取消'));
      await cancelBookmark();
      await settle(tester);
      expect(find.text('移除书签'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await settle(tester);
      expect(
        (await repository.getByComic(1)).dataOrNull!.single.note,
        original.note,
      );
      await cancelBookmark();
      await settle(tester);
      await tester.tap(find.text('移除'));
      await settle(tester);
      expect((await repository.getByComic(1)).dataOrNull, isEmpty);
      expect(await db.comicFavoritePageDao.getByComic(1), isEmpty);
      await tester.tap(find.text('撤销'));
      await settle(tester);
      final restored = (await repository.getByComic(1)).dataOrNull!.single;
      expect(restored.note, original.note);
      expect(restored.category, original.category);
      expect(restored.color, original.color);
      expect(restored.snapshot, original.snapshot);
      expect(
        BookmarkCodec.toJson(restored)['coverCrop'],
        BookmarkCodec.toJson(original)['coverCrop'],
      );
      expect(restored.pagePart, original.pagePart);
      expect(restored.pageFraction, original.pageFraction);
      expect(restored.viewportFraction, original.viewportFraction);
      expect(restored.updatedAt!.isAfter(original.updatedAt!), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  testWidgets('书签面板保存封面选区、注释及快照，列表跳转保留章页', (tester) async {
    await mount(tester, const ReaderBookmarksButton());
    await tester.tap(find.byIcon(AppIcons.bookMarked));
    await settle(tester);
    await tester.tap(find.text('添加本页书签'));
    await waitForCoverPicker(tester);
    expect((await repository.getByComic(1)).dataOrNull, isEmpty);
    await tester.tap(find.text('取消'));
    await settle(tester);
    expect((await repository.getByComic(1)).dataOrNull, isEmpty);
    await tester.tap(find.text('添加本页书签'));
    await confirmCover(tester);
    expect(find.byType(ImageRegionEditor), findsNothing);
    expect(find.text('添加本页书签'), findsOneWidget);
    expect(
      tester.widget<AppContentRow>(find.byType(AppContentRow)).subtitle,
      isNull,
    );
    expect((await repository.getByComic(1)).dataOrNull!.single.note, isNull);
    expect(
      (await repository.getByComic(1)).dataOrNull!.single.coverCrop,
      isNotNull,
    );
    await tester.tap(find.text('关闭'));
    await settle(tester);
    await tester.tap(find.text('撤销'));
    await settle(tester);
    expect((await repository.getByComic(1)).dataOrNull, isEmpty);
    await tester.tap(find.byIcon(AppIcons.bookMarked));
    await settle(tester);
    await tester.tap(find.text('添加本页书签'));
    await confirmCover(tester);
    await tester.tap(find.byIcon(AppIcons.edit));
    await waitForCoverPicker(tester);
    expect(find.text('恢复默认封面'), findsOneWidget);
    await showEditorTab(tester, 'details');
    expect(find.text('注释'), findsOneWidget);
    final input = find.descendant(
      of: find.byKey(const ValueKey('bookmark-note')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(input, '收藏这一幕');
    final snapshot = find.text('保留页面快照');
    await tester.ensureVisible(snapshot);
    await tester.tap(snapshot);
    final save = find.text('保存书签');
    await tester.ensureVisible(save);
    await tester.tap(save);
    for (var i = 0; i < 10; i++) {
      await settle(tester);
      if (find.byType(ImageRegionEditor).evaluate().isEmpty) break;
    }
    expect(find.byType(ImageRegionEditor), findsNothing);
    final saved = (await repository.getByComic(1)).dataOrNull!.single;
    expect(saved.note, '收藏这一幕');
    expect(saved.snapshot, isNotNull);
    expect(saved.coverCrop, isNotNull);
    expect(find.text('收藏这一幕'), findsOneWidget);
    expect(find.byType(ImageRegionPreview), findsOneWidget);
    await tester.tap(find.text('收藏这一幕'));
    await settle(tester);
    expect(
      (container.read(readerControllerProvider.notifier) as _Controller)
          .jumped!
          .page,
      0,
    );
    await tester.tap(find.byIcon(AppIcons.bookMarked));
    await settle(tester);
    // 取消编辑不修改已有书签。
    await tester.tap(find.byIcon(AppIcons.edit));
    await waitForCoverPicker(tester);
    await showEditorTab(tester, 'details');
    await tester.enterText(input, '取消的更改');
    await showEditorTab(tester, 'cover');
    final reset = find.text('恢复默认封面');
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.tap(find.text('取消'));
    await settle(tester);
    final afterCancel = (await repository.getByComic(1)).dataOrNull!.single;
    expect(afterCancel.note, '收藏这一幕');
    expect(
      BookmarkCodec.toJson(afterCancel)['coverCrop'],
      BookmarkCodec.toJson(saved)['coverCrop'],
    );
    await tester.tap(
      find.byWidgetPredicate(
        (w) =>
            w is UiIconButton &&
            w.icon is Icon &&
            (w.icon as Icon).icon == AppIcons.trash,
      ),
    );
    await settle(tester);
    await tester.tap(find.text('删除'));
    await settle(tester);
    await settle(tester);
    expect((await repository.getByComic(1)).dataOrNull, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('手机新增书签一次保存选区、标签和注释，编辑可清除标签', (tester) async {
    tester.view.physicalSize = const Size(390, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final category = find.descendant(
      of: find.byKey(const ValueKey('bookmark-category')),
      matching: find.byType(EditableText),
    );
    await mount(tester, const ReaderBookmarksButton());
    await tester.tap(find.byIcon(AppIcons.bookMarked));
    await settle(tester);
    await tester.tap(find.text('添加本页书签'));
    await waitForCoverPicker(tester);
    expect(find.text('添加书签'), findsOneWidget);
    final editor = tester.element(find.byType(ImageRegionEditor));
    await showEditorTab(tester, 'details');
    expect(tester.element(find.byType(ImageRegionEditor)), same(editor));
    await tester.enterText(category, '  名场面  ');
    final note = find.descendant(
      of: find.byKey(const ValueKey('bookmark-note')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(note, '手机添加的注释');
    expect(find.byKey(const ValueKey('bookmark-color')), findsNothing);
    expect((await repository.getByComic(1)).dataOrNull, isEmpty);

    await showEditorTab(tester, 'cover');
    await confirmCover(tester);
    final saved = (await repository.getByComic(1)).dataOrNull!.single;
    expect(saved.category, '名场面');
    expect(saved.color, isNull);
    expect(saved.note, '手机添加的注释');
    expect(saved.coverCrop, isNotNull);
    expect(find.text('名场面'), findsOneWidget);

    await tester.tap(find.byIcon(AppIcons.edit));
    await waitForCoverPicker(tester);
    await showEditorTab(tester, 'details');
    expect(tester.widget<EditableText>(category).controller.text, '名场面');
    await tester.enterText(category, ' ');
    final save = find.text('保存书签');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await settle(tester);
    final edited = (await repository.getByComic(1)).dataOrNull!.single;
    expect(edited.category, isNull);
    expect(edited.color, isNull);
    expect(edited.note, saved.note);
    expect(edited.coverCrop, saved.coverCrop);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  Widget selectionButton(
    int page,
    ImageRegionSelection selection, {
    ReaderViewportPosition? startViewport,
  }) => Consumer(
    builder: (context, ref, _) => TextButton(
      onPressed: () => openReaderBookmarkSelection(
        ref,
        context,
        page: page,
        selection: selection,
        startViewport: startViewport,
      ),
      child: const Text('打开框选书签'),
    ),
  );

  testWidgets('阅读器反向双页框选保存后仍跳到按下的页', (tester) async {
    final controller =
        container.read(readerControllerProvider.notifier) as _Controller;
    controller.position(
      mode: ReaderMode.continuous,
      fraction: .65,
      viewport: .2,
    );
    const selection = (
      rect: Rect.fromLTWH(.25, .25, .5, .5),
      aspectRatio: 4.0,
      firstPage: 1,
      secondPage: 0,
      axis: Axis.horizontal,
    );
    final startViewport = controller.currentViewportPosition;
    controller.position(
      mode: ReaderMode.continuous,
      fraction: .8,
      viewport: .25,
    );
    await mount(
      tester,
      selectionButton(0, selection, startViewport: startViewport),
    );
    await tester.tap(find.text('打开框选书签'));
    await waitForCoverPicker(tester);
    expect(find.text('添加书签'), findsOneWidget);
    expect(
      tester.widget<ImageRegionEditor>(find.byType(ImageRegionEditor)).initial,
      selection,
    );
    expect((await repository.getAllAt(1, 1, 0)).dataOrNull, isEmpty);
    controller.position(
      mode: ReaderMode.continuous,
      fraction: .9,
      viewport: .3,
    );
    await confirmCover(tester);
    final saved = (await repository.getAllAt(1, 1, 0)).dataOrNull!.single;
    expect(saved.pageFraction, .65);
    expect(saved.viewportFraction, .2);
    expect(saved.page, 0);
    expect(
      saved.coverCrop,
      const BookmarkCoverCrop(
        left: .25,
        top: .25,
        width: .5,
        height: .5,
        firstPage: 1,
        secondPage: 0,
        layout: BookmarkCoverLayout.horizontal,
        aspectRatio: 4,
      ),
    );
    expect((await repository.getAllAt(1, 1, 1)).dataOrNull, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('同页框选可取消或另存选区，原书签和新书签可分别编辑与删除', (tester) async {
    final created = DateTime.utc(2024, 2, 10);
    const oldCrop = BookmarkCoverCrop(left: 0, top: 0, width: .5, height: .5);
    final original = (await repository.save(
      Bookmark(
        id: 902,
        comicId: 1,
        chapterId: 1,
        page: 1,
        pagePart: ReadingPagePart.right,
        pageFraction: .54,
        viewportFraction: .23,
        createdAt: created,
        updatedAt: created,
        note: '原笔记',
        category: '分镜',
        color: BookmarkColor.purple,
        snapshot: png,
        coverCrop: oldCrop,
      ),
    )).dataOrNull!;
    const selection = (
      rect: Rect.fromLTWH(.125, .25, .75, .5),
      aspectRatio: 3.0,
      firstPage: 1,
      secondPage: null,
      axis: Axis.vertical,
    );
    // The press had no viewport sample. The later position at release must
    // not become the new bookmark's jump target.
    final controller =
        container.read(readerControllerProvider.notifier) as _Controller;
    controller.position(mode: ReaderMode.continuous);
    controller.stageViewportPosition((
      pageIndex: 1,
      pageFraction: .8,
      viewportFraction: .1,
    ), chapterId: 1);
    await mount(
      tester,
      Column(
        children: [
          selectionButton(1, selection),
          const ReaderBookmarksButton(),
          Consumer(
            builder: (context, ref, _) => UiButton(
              onPressed: () => setReaderBookmarkWithUndo(
                context,
                ref,
                comicId: 1,
                chapterId: 1,
                page: 1,
                marked: false,
              ),
              child: const Text('快捷移除'),
            ),
          ),
        ],
      ),
    );
    await tester.tap(find.text('打开框选书签'));
    await waitForCoverPicker(tester);
    expect(find.text('添加书签'), findsOneWidget);
    expect(
      tester.widget<ImageRegionEditor>(find.byType(ImageRegionEditor)).initial,
      selection,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    final unchanged = (await repository.getAt(1, 1, 1)).dataOrNull!;
    expect(unchanged.coverCrop, original.coverCrop);
    expect(unchanged.updatedAt, original.updatedAt);
    await tester.tap(find.text('打开框选书签'));
    await waitForCoverPicker(tester);
    final bounds = tester.getRect(
      find.byKey(const ValueKey('image-region-picker-viewport')),
    );
    await tester.dragFrom(
      bounds.topLeft + Offset(bounds.width * .125, bounds.height * .25),
      Offset(bounds.width * .10, bounds.height * .10),
    );
    await tester.pump();
    await tester.tap(find.text('保存书签'));
    await settle(tester);
    Future<List<Bookmark>> siblings() async =>
        (await repository.getAllAt(1, 1, 1)).dataOrNull!;
    final entries = await siblings();
    expect(entries, hasLength(2));
    final saved = entries.singleWhere((b) => b.entryId != null);
    expect(saved.pageFraction, isNull);
    expect(saved.viewportFraction, 0);
    expect(saved.note, isNull);
    expect(saved.snapshot, isNull);
    final untouched = entries.singleWhere((b) => b.entryId == null);
    expect(untouched.id, original.id);
    expect(untouched.coverCrop, oldCrop);
    expect(untouched.createdAt, original.createdAt);
    expect(untouched.updatedAt, original.updatedAt);
    expect(untouched.pagePart, original.pagePart);
    expect(untouched.pageFraction, original.pageFraction);
    expect(untouched.viewportFraction, original.viewportFraction);
    expect(untouched.note, original.note);
    expect(untouched.category, original.category);
    expect(untouched.color, original.color);
    expect(untouched.snapshot, orderedEquals(png));
    final crop = saved.coverCrop!;
    expect(crop.left, closeTo(.225, .015));
    // The two-pixel-high fixture already has the minimum one-pixel crop height.
    expect(crop.top, closeTo(.25, .015));
    expect(crop.left + crop.width, closeTo(.875, .015));
    expect(crop.top + crop.height, closeTo(.75, .015));
    await tester.tap(find.byIcon(AppIcons.bookMarked));
    await settle(tester);
    final selectedRow = find.byKey(ValueKey(saved.identity));
    expect(selectedRow, findsOneWidget);
    expect(find.byKey(ValueKey(original.identity)), findsOneWidget);
    await tester.tap(
      find.descendant(of: selectedRow, matching: find.byIcon(AppIcons.edit)),
    );
    await waitForCoverPicker(tester);
    await showEditorTab(tester, 'details');
    final note = find.descendant(
      of: find.byKey(const ValueKey('bookmark-note')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(note, '第二格');
    await tester.tap(find.text('保存书签'));
    await settle(tester);
    expect(
      (await siblings()).singleWhere((b) => b.entryId == saved.entryId).note,
      '第二格',
    );
    expect(
      (await siblings()).singleWhere((b) => b.entryId == null).note,
      '原笔记',
    );
    await tester.tap(find.text('关闭'));
    await settle(tester);
    await tester.tap(find.text('快捷移除'));
    await settle(tester);
    expect(find.text('选择要移除的书签'), findsOneWidget);
    expect(await siblings(), hasLength(2));
    await tester.tap(find.text('第二格'));
    await settle(tester);
    await tester.tap(find.text('移除'));
    await settle(tester);
    expect((await siblings()).single.identity, original.identity);
    expect(
      container.read(readerControllerProvider).favoritePages,
      contains(('/book/1', 1)),
    );
    final removalToast = find.ancestor(
      of: find.text('已移除第 2 页书签'),
      matching: find.byType(FToast),
    );
    await tester.tap(
      find.descendant(of: removalToast, matching: find.text('撤销')),
    );
    await settle(tester);
    expect(await siblings(), hasLength(2));
    final restored = (await siblings()).singleWhere(
      (b) => b.identity == saved.identity,
    );
    expect(restored.note, '第二格');
    expect(restored.coverCrop, saved.coverCrop);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('双页右键取色使用命中图片的像素，并打开带颜色条件的搜页', (tester) async {
    int? rgb;
    final router = GoRouter(
      routes: [
        ShellRoute(
          builder: (_, _, child) => child,
          routes: [
            GoRoute(
              path: AppRoutes.library,
              builder: (_, _) => const SizedBox.shrink(),
            ),
            GoRoute(
              path: AppRoutes.pageSearch,
              builder: (_, state) {
                rgb = int.tryParse(
                  state.uri.queryParameters['rgb'] ?? '',
                  radix: 16,
                );
                return const Scaffold(body: Text('搜色结果'));
              },
            ),
          ],
        ),
        GoRoute(
          path: AppRoutes.reader,
          builder: (_, _) => const Scaffold(body: SinglePageView()),
        ),
      ],
      initialLocation: AppRoutes.library,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          builder: withForuiTheme,
        ),
      ),
    );
    unawaited(router.push(AppRoutes.readerPath(1)));
    final images = find.byWidgetPredicate(
      (widget) => widget is RawImage && widget.image != null,
    );
    for (var i = 0; i < 30 && images.evaluate().length < 2; i++) {
      await settle(tester);
    }
    expect(images, findsNWidgets(2));
    final page = tester.getRect(images.first);
    await tester.tapAt(
      Offset(page.left + page.width * .8, page.center.dy),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await settle(tester);
    expect(find.text('添加第 2 页书签'), findsOneWidget);
    await tester.tap(find.text('取色找图'));
    for (var i = 0; i < 30 && rgb == null; i++) {
      await settle(tester);
    }
    expect(rgb, 0x1446e6);
    await tester.pumpAndSettle();
    expect(find.text('搜色结果'), findsOneWidget);
    expect((await repository.getByComic(1)).dataOrNull, isEmpty);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(SinglePageView, skipOffstage: false), findsNothing);
  });

  testWidgets('双页右键命中第二张物理页保存书签', (tester) async {
    await mount(
      tester,
      TapZones(
        pageAtPosition: (offset, size) => offset.dx > size.width / 2 ? 1 : 0,
        child: const SizedBox.expand(),
      ),
    );
    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await mouse.down(const Offset(650, 250));
    await mouse.up();
    await settle(tester);
    expect(find.text('编辑第 2 页书签'), findsNothing);
    await tester.tap(find.text('添加第 2 页书签'));
    await confirmCover(tester);
    expect(find.byType(ImageRegionEditor), findsNothing);
    expect((await repository.getByComic(1)).dataOrNull!.single.page, 1);
    expect(
      (await repository.getByComic(1)).dataOrNull!.single.coverCrop,
      isNotNull,
    );
    await mouse.down(const Offset(650, 250));
    await mouse.up();
    await settle(tester);
    expect(find.text('编辑第 2 页书签'), findsOneWidget);
    await tester.tap(find.text('编辑第 2 页书签'));
    await waitForCoverPicker(tester);
    await showEditorTab(tester, 'details');
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('bookmark-note')),
        matching: find.byType(EditableText),
      ),
      '右页笔记',
    );
    await tester.tap(find.text('保存书签'));
    await settle(tester);
    final saved = (await repository.getByComic(1)).dataOrNull!.single;
    expect(saved.page, 1);
    expect(saved.note, '右页笔记');
    await mouse.down(const Offset(650, 250));
    await mouse.up();
    await settle(tester);
    await repository.remove(1, 1, 1, entryId: saved.entryId);
    await tester.tap(find.text('编辑第 2 页书签'));
    await settle(tester);
    expect(find.byType(ImageRegionEditor), findsNothing);
    expect((await repository.getByComic(1)).dataOrNull, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
