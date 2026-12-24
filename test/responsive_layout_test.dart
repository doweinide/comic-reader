import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart' show FResizableRegion;
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/theme/theme_provider.dart';
import 'package:flutter_starter/app/widgets/library_search_surface.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/presentation/pages/bookmark_overview_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/desktop_collection_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/library_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_image_color_index.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_palette_cache_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_watch_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_favorite_action.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_grid_card.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/settings/domain/automatic_backup.dart';
import 'package:flutter_starter/features/settings/presentation/providers/backup_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/platform/window_chrome.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_navigation_icon.dart';
import 'package:image/image.dart' as img;

import 'helpers/image_region_decodes.dart';

void main() {
  const mac = TargetPlatformVariant({TargetPlatform.macOS});
  testWidgets('拖动桌面窗口跨越宽窄断点时保留分支导航和搜索输入', (tester) {
    return _withResizableApp(tester, (router) async {
      final shelf = find.byType(LibraryPage);
      final shelfState = tester.state(shelf);
      final branch = Navigator.of(tester.element(shelf));
      Element navigationParent() {
        late Element parent;
        tester
            .element(find.byType(StatefulNavigationShell))
            .visitAncestorElements((ancestor) {
              parent = ancestor;
              return false;
            });
        return parent;
      }

      final navigationHost = navigationParent();
      final searchBox = find.byKey(const ValueKey('desktop-search-box'));
      final anchorInput = find.descendant(
        of: searchBox,
        matching: find.byType(EditableText),
      );
      await tester.tap(anchorInput);
      await tester.enterText(anchorInput, '漫画');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('library-search-popup')),
        findsOneWidget,
      );

      await _dragWindow(tester);
      expect(navigationParent(), same(navigationHost));
      expect(tester.state(shelf), same(shelfState));
      expect(Navigator.of(tester.element(shelf)), same(branch));
      expect(find.byKey(const ValueKey('mobile-tabs')), findsOneWidget);

      // Open from the compact shelf, then resize while the route is animating in.
      unawaited(router.push<void>(AppRoutes.librarySearch));
      await tester.pump();
      await _dragWindow(tester, endWide: true);
      final search = find.byType(LibrarySearchPage);
      final searchInput = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      await tester.enterText(searchInput, '保留搜索词');
      final input = tester.widget<EditableText>(searchInput);
      final searchState = tester.state(search);

      await _dragWindow(tester);
      await _dragWindow(tester, endWide: true);
      expect(tester.state(search), same(searchState));
      expect(
        tester.widget<EditableText>(searchInput).controller,
        same(input.controller),
      );
      expect(input.controller.text, '保留搜索词');
      expect(Navigator.of(tester.element(search)), same(branch));
      expect(router.canPop(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.state(shelf), same(shelfState));
      expect(tester.takeException(), isNull);
    });
  }, variant: mac);

  testWidgets('同一书签路由随桌面窗口宽度更新界面并保留返回栈', (tester) {
    return _withResizableApp(tester, (router) async {
      await _dragWindow(tester);
      final shelfState = tester.state(find.byType(LibraryPage));
      unawaited(router.push<void>(AppRoutes.bookmarks));
      await tester.pumpAndSettle();
      final overview = find.byType(BookmarkOverviewPage);
      final desktopCollection = find.byType(DesktopCollectionPage);
      expect(overview, findsOneWidget);
      expect(desktopCollection, findsNothing);

      await _dragWindow(tester, endWide: true);
      expect(overview, findsOneWidget);
      expect(desktopCollection, findsOneWidget);
      expect(router.canPop(), isTrue);

      await _dragWindow(tester);
      expect(overview, findsOneWidget);
      expect(desktopCollection, findsNothing);
      expect(router.canPop(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(LibraryPage)), same(shelfState));
      router.go(AppRoutes.bookmarks);
      await tester.pumpAndSettle();
      final bookmarkRoute = ModalRoute.of(tester.element(overview));
      await _dragWindow(tester, endWide: true);
      expect(desktopCollection, findsOneWidget);
      expect(ModalRoute.of(tester.element(overview)), same(bookmarkRoute));
      expect(tester.takeException(), isNull);
    });
  }, variant: mac);

  testWidgets('书签右键菜单打开时跨断点并快速切页，新的书签卡片仍可操作', (tester) {
    final image = img.encodePng(img.Image(width: 24, height: 180));
    final entry = BookmarkOverviewEntry(
      comicTitle: '分镜漫画',
      bookmark: Bookmark(
        id: 1,
        comicId: 1,
        chapterId: 1,
        page: 0,
        snapshot: image,
      ),
      chapter: const Chapter(
        id: 1,
        comicId: 1,
        title: '第一话',
        path: '/fixture',
        sortKey: '1',
      ),
    );

    return _withResizableApp(tester, (router) async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(LibraryPage)),
      );
      final db = container.read(appDatabaseProvider);
      final comicId = await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: entry.comicTitle,
              sortKey: '1',
              sourcePath: '/fixture',
            ),
          );
      // 总览由测试数据驱动，详情页从数据库读取，只有存在书签时才显示分栏。
      await db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              id: Value(entry.chapter.id),
              comicId: comicId,
              title: entry.chapter.title,
              path: entry.chapter.path,
              sortKey: entry.chapter.sortKey,
            ),
          );
      final saved = await container
          .read(bookmarkRepositoryProvider)
          .save(entry.bookmark, emitEvent: false);
      expect(saved.isSuccess, isTrue);
      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await mouse.addPointer(location: Offset.zero);
      final card = find.byKey(ValueKey(entry.bookmark.identity));
      final action = find.text('打开书籍详情');

      Future<void> openMenu() async {
        final thumbnail = find.descendant(
          of: card,
          matching: find.byType(Image),
        );
        final position = tester.getCenter(thumbnail);
        await mouse.moveTo(position);
        await tester.pump(const Duration(seconds: 1));
        expect(
          find.byKey(const ValueKey('bookmark-hover-preview')),
          findsOneWidget,
        );
        await mouse.down(position);
        await mouse.up();
        for (var frame = 0; frame < 4 && action.evaluate().isEmpty; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(action, findsOneWidget);
      }

      try {
        router.go(AppRoutes.bookmarks);
        await tester.pumpAndSettle();
        await openMenu();
        // Leave through the live menu before its dismissal animation finishes.
        await tester.tap(action);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          router.routerDelegate.currentConfiguration.last.matchedLocation,
          AppRoutes.comicDetailPath(comicId),
        );
        await tester.pumpAndSettle();
        final handle = find.byKey(const ValueKey('comic-detail-split-handle'));
        final chapterRegion = find
            .descendant(
              of: handle,
              matching: find.byWidgetPredicate((w) => w is FResizableRegion),
            )
            .first;
        final beforeDrag = tester.getRect(chapterRegion);
        await tester.dragFrom(
          Offset(beforeDrag.right, tester.getCenter(handle).dy),
          const Offset(-100, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(
          tester.getSize(chapterRegion).width,
          lessThan(beforeDrag.width - 50),
        );
        for (final (width, tab, route) in [
          (650.0, 'shelf-page-search', AppRoutes.pageSearch),
          (651.0, 'desktop-nav-bookmarks', AppRoutes.bookmarks),
          (1051.0, 'desktop-nav-shelf', AppRoutes.library),
          (1050.0, 'desktop-nav-page-search', AppRoutes.pageSearch),
          (640.0, 'shelf-bookmarks', AppRoutes.bookmarks),
        ]) {
          tester.view.physicalSize = Size(width, 680);
          await tester.pump(const Duration(milliseconds: 8));
          await tester.tap(find.byKey(ValueKey(tab)));
          await tester.pump(const Duration(milliseconds: 8));
          expect(tester.takeException(), isNull, reason: '$tab at $width');
          expect(
            router.routerDelegate.currentConfiguration.last.matchedLocation,
            route,
          );
        }
        await tester.pumpAndSettle();
        expect(action, findsNothing);
        expect(find.byType(BookmarkOverviewPage), findsOneWidget);
        await openMenu();
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
        expect(action, findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await mouse.removePointer();
      }
    }, bookmarks: (entries: [entry], image: image));
  }, variant: mac);

  testWidgets('按书分组的书签在连续拖窗、滚动和加载色板时保持可用', (tester) {
    final snapshot = img.encodePng(
      img.Image(width: 20, height: 140)..clear(img.ColorRgb8(250, 80, 0)),
    );
    BookmarkOverviewEntry entry(int i) {
      final comicId = i == 0
          ? 1
          : i < 10
          ? 2
          : 3 + (i - 10) ~/ 12;
      return BookmarkOverviewEntry(
        bookmark: Bookmark(
          id: i + 1,
          comicId: comicId,
          chapterId: i + 1,
          page: 0,
          snapshot: snapshot,
          coverCrop: BookmarkCoverCrop(
            firstPage: 0,
            left: 0,
            top: 0,
            width: 1,
            height: 1,
            aspectRatio: const [3.5, .14, .8, 1.4, .2, 10.0, .6][i % 7],
          ),
          note: '这是备注${' 长 ' * (i % 8)}',
          category: (i % 5).toString(),
        ),
        comicTitle: '漫画 $comicId',
        chapter: Chapter(
          id: i + 1,
          comicId: comicId,
          title: '第一话',
          path: '/bookmarks-fixture/chapter-$i',
          sortKey: '1',
        ),
      );
    }

    return _withResizableApp(
      tester,
      (router) async {
        router.go(AppRoutes.bookmarks);
        await tester.pumpAndSettle();
        final overview = find.byType(BookmarkOverviewPage);
        final scroll = find.descendant(
          of: overview,
          matching: find.byType(CustomScrollView),
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        for (final scrollDuringResize in [false, true]) {
          final edit = find.byTooltip('编辑书签').first;
          if (edit.evaluate().isNotEmpty) {
            await mouse.moveTo(tester.getCenter(edit));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 700));
          }
          for (final size in [
            const Size(1150, 700),
            const Size(1051, 710),
            const Size(1050, 760),
            const Size(950, 770),
            const Size(820, 300),
            const Size(740, 460),
            const Size(680, 604),
            const Size(651, 650),
            const Size(650, 620),
            const Size(651, 670),
            const Size(600, 220),
            const Size(700, 280),
            const Size(760, 220),
            const Size(1030, 777),
            const Size(1701, 1159),
          ]) {
            if (scrollDuringResize) {
              final controller = tester
                  .widget<CustomScrollView>(scroll)
                  .controller!;
              controller.jumpTo(3 * size.width);
            }
            tester.view.physicalSize = size;
            await tester.pump(const Duration(milliseconds: 30));
            expect(tester.takeException(), isNull, reason: '$size');
          }
          await tester.pumpAndSettle();
        }
        await mouse.removePointer();

        final controller = tester.widget<CustomScrollView>(scroll).controller!;
        controller.jumpTo(640);
        await tester.pump();
        tester.view.physicalSize = const Size(1680, 970);
        await tester.pump(const Duration(milliseconds: 30));
        expect(
          tester.widget<CustomScrollView>(scroll).controller,
          same(controller),
        );
        expect(
          controller.offset,
          inInclusiveRange(1, controller.position.maxScrollExtent),
        );
        expect(tester.takeException(), isNull);
      },
      bookmarks: (entries: List.generate(132, entry), image: snapshot),
      initialSize: const Size(1701, 1159),
    );
  }, variant: mac);

  testWidgets('继续阅读仅展示公开漫画，桌面阅读条跟随真实阅读进度', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(840, 600);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final publicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '公开漫画',
            sortKey: 'public',
            sourcePath: '/test/public-comic',
          ),
        );
    final privateId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '隐私漫画',
            sortKey: 'private',
            sourcePath: '/test/private-comic',
            isPrivate: const Value(true),
          ),
        );
    final chapterId = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: publicId,
            title: '真实章节',
            path: '/test/public-comic/chapter',
            sortKey: 'chapter',
            pageCount: const Value(12),
          ),
        );
    final container = ProviderContainer(
      overrides: [
        syncSchedulerAutoStartProvider.overrideWith((ref) async {}),
        syncServiceAutoStartProvider.overrideWith((ref) async => false),
        libraryAutoRescanProvider.overrideWithValue(false),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        appDatabaseProvider.overrideWithValue(db),
      ],
    );
    final progress = container.read(readingProgressRepositoryProvider);
    await progress.saveProgress(
      ReadingProgress(
        comicId: publicId,
        chapterId: chapterId,
        page: 4,
        updatedAt: DateTime(2026, 1, 1),
      ),
    );
    await progress.saveProgress(
      ReadingProgress(
        comicId: privateId,
        chapterId: 0,
        page: 7,
        updatedAt: DateTime(2026, 1, 3),
      ),
    );
    container.read(privacyFolderUnlockedProvider.notifier).unlock();
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const App()),
    );
    await tester.pumpAndSettle();
    final hero = find.byKey(const ValueKey('shelf-continue-reading'));
    final dock = find.byKey(const ValueKey('desktop-continue-reading'));
    Finder within(Finder area, String label) =>
        find.descendant(of: area, matching: find.text(label));
    void expectPublicReading(Finder area) {
      expect(within(area, '公开漫画'), findsOneWidget);
      expect(within(area, '真实章节'), findsOneWidget);
      expect(within(area, '隐私漫画'), findsNothing);
      expect(within(area, '第 5 / 12 页'), findsOneWidget);
    }

    expect(dock, findsNothing);
    expectPublicReading(hero);
    container.read(goRouterProvider).go(AppRoutes.history);
    await tester.pumpAndSettle();
    expect(hero, findsNothing);
    expectPublicReading(dock);

    await progress.saveProgress(
      ReadingProgress(
        comicId: publicId,
        chapterId: chapterId,
        page: 6,
        updatedAt: DateTime(2026, 1, 2),
      ),
    );
    await tester.pumpAndSettle();
    expect(within(dock, '第 7 / 12 页'), findsOneWidget);
    container.read(goRouterProvider).go(AppRoutes.library);
    await tester.pumpAndSettle();
    expect(dock, findsNothing);
    expect(within(hero, '第 7 / 12 页'), findsOneWidget);

    for (final width in [320.0, 840.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      final backdrop = find.descendant(
        of: hero,
        matching: find.byType(ComicCoverBackdrop),
      );
      if (width == 320) {
        expect(backdrop, findsNothing);
        expect(within(hero, '继续阅读').hitTestable(), findsOneWidget);
        expect(find.byTooltip('漫画详情').hitTestable(), findsOneWidget);
      } else {
        expect(tester.widget<ComicCoverBackdrop>(backdrop).comicId, publicId);
      }
      final titleY = tester.getCenter(find.text('本地书库').last).dy;
      final filterY = tester.getCenter(find.text('未读').first).dy;
      expect(filterY, width == 320 ? greaterThan(titleY) : closeTo(titleY, 1));
      final originalBounds = tester.getRect(hero);
      final controlsTop = tester.getTopLeft(find.text('本地书库').last).dy;
      for (final filter in [
        ComicFilter.read,
        ComicFilter.unread,
        ComicFilter.favorites,
        ComicFilter.all,
      ]) {
        container.read(librarySettingsProvider.notifier).setFilter(filter);
        await tester.pumpAndSettle();
        expect(hero, findsOneWidget, reason: '$width / $filter');
        expect(tester.getRect(hero), originalBounds);
        expect(tester.getTopLeft(find.text('本地书库').last).dy, controlsTop);
        expect(within(hero, '公开漫画'), findsOneWidget);
        expect(within(hero, '隐私漫画'), findsNothing);
        expect(within(hero, '第 7 / 12 页'), findsOneWidget);
        final expectedCount = switch (filter) {
          ComicFilter.unread || ComicFilter.favorites => 0,
          _ => 2,
        };
        expect(
          container.read(libraryComicListProvider).requireValue.length,
          expectedCount,
        );
        expect(
          find.text('暂无符合筛选条件的漫画'),
          expectedCount == 0 ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    }

    final sidebar = find.byKey(const ValueKey('desktop-sidebar'));
    final shelfNavigation = find.byKey(const ValueKey('desktop-nav-shelf'));
    final historyNavigation = find.byKey(const ValueKey('desktop-nav-history'));
    final shelfGlyph = find.descendant(
      of: shelfNavigation,
      matching: find.byType(AppNavigationIcon),
    );
    expect(
      find.descendant(
        of: shelfGlyph,
        matching: find.byIcon(AppIcons.libraryFill),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: historyNavigation,
        matching: find.byIcon(AppIcons.historyFill),
      ),
      findsOneWidget,
    );
    final numericLabels = find.descendant(
      of: sidebar,
      matching: find.textContaining(RegExp(r'^\d+\+?$')),
    );
    expect(numericLabels, findsNothing);
    final dividers = find.descendant(
      of: sidebar,
      matching: find.byType(Divider),
    );
    expect(dividers, findsNWidgets(2));
    final personal = within(sidebar, '我的');
    final folders = within(sidebar, '创建的收藏夹');
    for (final (divider, preceding, caption) in [
      (dividers.first, '搜页', personal),
      (dividers.last, '页面书签', folders),
    ]) {
      final line = tester.getRect(divider);
      expect(line.width, greaterThan(tester.getSize(sidebar).width * .7));
      expect(
        line.center.dy,
        greaterThan(tester.getBottomLeft(within(sidebar, preceding)).dy),
      );
      expect(line.center.dy, lessThan(tester.getTopLeft(caption).dy));
    }
    expect(tester.getTopLeft(personal).dx, tester.getTopLeft(folders).dx);
    final shelfLabel = within(shelfNavigation, '书架');
    expect(
      tester.getTopLeft(shelfLabel).dx,
      tester.getTopLeft(within(historyNavigation, '最近浏览')).dx,
    );
    expect(
      tester.getTopLeft(shelfLabel).dx - tester.getRect(shelfGlyph).right,
      inInclusiveRange(8, 12),
    );

    tester.view.physicalSize = const Size(840, 900);
    await tester.pumpAndSettle();
    expect(shelfLabel, findsNothing);
    expect(dividers, findsNWidgets(2));
    expect(
      tester.getSize(dividers.first).width,
      lessThan(tester.getSize(sidebar).width / 2),
    );
    expect(numericLabels, findsNothing);
    final historyGlyph = find.descendant(
      of: historyNavigation,
      matching: find.byType(AppNavigationIcon),
    );
    expect(
      tester.getCenter(shelfGlyph).dx,
      closeTo(tester.getCenter(sidebar).dx, .1),
    );
    expect(
      tester.getCenter(historyGlyph).dx,
      closeTo(tester.getCenter(sidebar).dx, .1),
    );
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      container.read(themeModeProvider.notifier).setThemeMode(mode);
      await tester.pumpAndSettle();
      final details = within(hero, '漫画详情');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      try {
        await mouse.moveTo(tester.getCenter(details));
        await tester.pumpAndSettle();
        void expectReadableDetails() {
          final decoration = tester
              .widget<DecoratedBox>(
                find
                    .ancestor(of: details, matching: find.byType(DecoratedBox))
                    .first,
              )
              .decoration;
          final background = switch (decoration) {
            BoxDecoration(:final color) => color!,
            ShapeDecoration(:final color) => color!,
            _ => throw StateError('按钮缺少可检查的背景'),
          };
          final foreground = DefaultTextStyle.of(
            tester.element(details),
          ).style.color!;
          final gradient = tester
              .widgetList<DecoratedBox>(
                find.ancestor(of: hero, matching: find.byType(DecoratedBox)),
              )
              .map((box) => box.decoration)
              .whereType<BoxDecoration>()
              .map((box) => box.gradient)
              .whereType<LinearGradient>()
              .first;
          for (final color in gradient.colors) {
            final surface = Color.alphaBlend(background, color);
            final ink = foreground.computeLuminance();
            final paper = surface.computeLuminance();
            final contrast =
                (math.max(ink, paper) + .05) / (math.min(ink, paper) + .05);
            expect(contrast, greaterThanOrEqualTo(4.5), reason: '$mode');
          }
        }

        expectReadableDetails();
        await mouse.down(tester.getCenter(details));
        await tester.pumpAndSettle();
        expectReadableDetails();
        await mouse.cancel();
      } finally {
        await mouse.removePointer();
      }
      expect(tester.takeException(), isNull);
    }
    container.read(themeModeProvider.notifier).setThemeMode(ThemeMode.light);

    for (final width in [1440.0, 1920.0, 2560.0, 3440.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(hero).height,
        lessThanOrEqualTo(220),
        reason: '桌面续读横幅应保持紧凑，不随全屏宽度增高：$width',
      );
      final cover = find.descendant(
        of: hero,
        matching: find.byType(ComicCover),
      );
      final coverSize = tester.getSize(cover);
      expect(coverSize.width, lessThanOrEqualTo(150));
      expect(coverSize.height, lessThanOrEqualTo(190));
      expect(coverSize.aspectRatio, lessThan(.85), reason: '续读封面应保持竖图，不铺满宽屏横幅');
      final title = tester.widget<Text>(within(hero, '公开漫画'));
      expect(title.style!.fontSize, lessThanOrEqualTo(34));
      expect(tester.takeException(), isNull);
    }

    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    expect(dock, findsNothing);
    expect(within(hero, '第 7 / 12 页'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(
      find.descendant(of: hero, matching: find.byIcon(AppIcons.playFill)),
    );
    // The detail route mounts before it pushes the full-screen reader.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester.widget<ReaderPage>(find.byType(ReaderPage)).comicId,
      publicId,
    );

    final router = container.read(goRouterProvider);
    router.pop();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, AppRoutes.comicDetailPath(publicId));
    router.pop();
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    final card = find.widgetWithText(ComicGridCard, '公开漫画');
    final coverReader = find.descendant(
      of: card,
      matching: find.byTooltip('打开阅读器'),
    );
    await tester.ensureVisible(coverReader);
    await tester.pumpAndSettle();
    final cardHeight = tester.getSize(card).height;
    await tester.tap(coverReader);
    await tester.tap(coverReader);
    await tester.pump();
    final flight = find.byKey(const ValueKey('reader-cover-opening'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getSize(flight).height, greaterThan(cardHeight));
    await tester.pump(const Duration(milliseconds: 260));
    expect(flight, findsNothing);
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(router.state.uri.path, AppRoutes.readerPath(publicId));
    router.pop();
    await tester.pumpAndSettle();
    expect(router.state.uri.path, AppRoutes.library);
    expect(router.canPop(), isFalse);
    expect(coverReader.hitTestable(), findsOneWidget);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          disableAnimations: true,
          reduceMotion: true,
        );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    await tester.tap(coverReader);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(flight, findsNothing);
    expect(find.byType(ReaderPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
  });

  testWidgets('各页面在窄屏、侧栏断点与宽屏下均不溢出，收藏爱心同步状态（浅色 / 深色）', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    for (var i = 0; i < 24; i++) {
      await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: '漫画 $i · 一段足够长的标题用于验证两行布局',
              sortKey: '$i',
              sourcePath: '/test/comic-$i',
            ),
          );
    }
    final container = ProviderContainer(
      overrides: [
        syncSchedulerAutoStartProvider.overrideWith((ref) async {}),
        syncServiceAutoStartProvider.overrideWith((ref) async => false),
        libraryAutoRescanProvider.overrideWithValue(false),
        automaticBackupAutoStartProvider.overrideWith((ref) async {}),
        automaticBackupStateProvider.overrideWith(
          (ref) => Stream.value(const AutomaticBackupState()),
        ),
        localStorageProvider.overrideWithValue(storage),
        appDatabaseProvider.overrideWithValue(db),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const App()),
    );
    await tester.pumpAndSettle();
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      container.read(themeModeProvider.notifier).setThemeMode(mode);
      for (final size in [
        const Size(320, 568),
        const Size(320, 900),
        const Size(650, 840),
        const Size(651, 840),
        const Size(840, 600),
        const Size(840, 900),
        const Size(1050, 840),
        const Size(1051, 840),
        const Size(1100, 900),
        const Size(1440, 500),
        const Size(1920, 900),
      ]) {
        tester.view.physicalSize = size;
        for (final route in [
          AppRoutes.library,
          AppRoutes.librarySection('folders'),
          AppRoutes.files,
          AppRoutes.settings,
          AppRoutes.history,
          AppRoutes.collections,
          AppRoutes.favorites,
          AppRoutes.bookmarks,
          AppRoutes.pageSearch,
          AppRoutes.readingSettings,
          AppRoutes.backups,
          AppRoutes.devices,
          AppRoutes.sync,
          AppRoutes.comicDetailPath(1),
        ]) {
          container.read(goRouterProvider).go(route);
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$mode / $size / $route',
          );
        }
      }
    }
    container.read(goRouterProvider).go(AppRoutes.library);
    await tester.pumpAndSettle();
    final comicTile = find.byWidgetPredicate(
      (w) => w is ComicContextMenuArea && w.comicId == 1,
    );
    final heart = find.descendant(
      of: comicTile,
      matching: find.byType(AppHeartIcon),
    );
    expect(tester.widget<AppHeartIcon>(heart).filled, isFalse);
    await container.read(comicRepositoryProvider).setFavorite(1, true);
    await tester.pumpAndSettle();
    expect(tester.widget<AppHeartIcon>(heart).filled, isTrue);
    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(tester.widget<AppHeartIcon>(heart).filled, isFalse);
    expect(
      (await container.read(comicRepositoryProvider).getComic(1))
          .dataOrNull
          ?.favorite,
      isFalse,
    );
    var previousColumns = 0;
    for (final width in [1440.0, 1920.0, 2560.0, 3440.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      final tiles = find.byType(ComicContextMenuArea);
      final firstRowTop = tester.getTopLeft(tiles.first).dy;
      var columns = 0;
      for (var index = 0; index < tiles.evaluate().length; index++) {
        final tile = tiles.at(index);
        if ((tester.getTopLeft(tile).dy - firstRowTop).abs() < .5) {
          columns++;
          final cover = find.descendant(
            of: tile,
            matching: find.byType(ComicCover),
          );
          expect(
            tester.getSize(cover).width,
            inInclusiveRange(120, 180),
            reason: '全屏书架封面应保持适中大小：$width',
          );
          expect(tester.getSize(cover).height, lessThanOrEqualTo(260));
        }
      }
      expect(
        columns,
        greaterThan(previousColumns),
        reason: '更宽的窗口应增加列数，而不是放大封面：$width',
      );
      previousColumns = columns;
      expect(tester.takeException(), isNull);
    }
    for (final width in [320.0, 390.0]) {
      tester.view.physicalSize = Size(width, 844);
      await tester.pumpAndSettle();
      final tiles = find.byType(ComicContextMenuArea);
      final first = tester.getTopLeft(tiles.at(0));
      final second = tester.getTopLeft(tiles.at(1));
      final third = tester.getTopLeft(tiles.at(2));
      final groupHeader = find.byKey(const ValueKey('shelf-group-ungrouped'));
      expect(
        tester.getTopLeft(groupHeader).dy,
        lessThanOrEqualTo(190),
        reason: '手机首屏应尽早开始展示书架分组',
      );
      expect(
        first.dy,
        tester.getBottomLeft(groupHeader).dy,
        reason: '漫画紧接默认分组标题，不增加额外留白',
      );
      expect(second.dy, first.dy);
      if (width == 390) {
        expect(third.dy, first.dy, reason: '390px 手机应显示三列');
      } else {
        expect(third.dy, greaterThan(first.dy), reason: '320px 手机应保留两列');
      }
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
  });
}

Future<void> _withResizableApp(
  WidgetTester tester,
  Future<void> Function(GoRouter) run, {
  ({List<BookmarkOverviewEntry> entries, Uint8List image})? bookmarks,
  Size initialSize = const Size(1200, 800),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = initialSize;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    if (bookmarks != null) LibraryStorageKeys.bookmarkOverviewGrouped: true,
  });
  final storage = LocalStorage(await SharedPreferences.getInstance());
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final container = ProviderContainer(
    overrides: [
      unifiedMacTitleBarProvider.overrideWithValue(true),
      if (bookmarks != null) ...[
        bookmarkPaletteCacheProvider.overrideWithValue(null),
        bookmarkThumbBytesProvider.overrideWith(
          (_, _) async => bookmarks.image,
        ),
        bookmarkOverviewProvider.overrideWith(
          (_) => Stream.value(bookmarks.entries),
        ),
        bookmarkImageSampleLoaderProvider.overrideWithValue((
          entry,
          _,
          _,
        ) async {
          await Future<void>.delayed(
            Duration(milliseconds: 35 + 17 * (entry.bookmark.id % 20)),
          );
          return Uint8List.fromList([225, 70, 35, 255, 100, 51, 190, 255]);
        }),
      ],
      syncSchedulerAutoStartProvider.overrideWith((ref) async {}),
      syncServiceAutoStartProvider.overrideWith((ref) async => false),
      libraryAutoRescanProvider.overrideWithValue(false),
      automaticBackupAutoStartProvider.overrideWith((ref) async {}),
      automaticBackupStateProvider.overrideWith(
        (ref) => Stream.value(const AutomaticBackupState()),
      ),
      localStorageProvider.overrideWithValue(storage),
      appDatabaseProvider.overrideWithValue(db),
    ],
  );
  try {
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const App()),
    );
    await tester.pumpAndSettle();
    await run(container.read(goRouterProvider));
  } finally {
    await unmountImagePreviews(tester);
    container.dispose();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
  }
}

Future<void> _dragWindow(WidgetTester tester, {bool endWide = false}) async {
  for (final size in [
    const Size(1051, 660),
    const Size(1050, 370),
    const Size(1051, 360),
    const Size(650, 480),
    const Size(651, 330),
    const Size(640, 610),
    const Size(640, 360),
    const Size(390, 300),
    const Size(960, 220),
    const Size(1120, 360),
    const Size(640, 400),
    if (endWide) const Size(1200, 800),
  ]) {
    tester.view.physicalSize = size;
    await tester.pump(const Duration(milliseconds: 12));
    expect(tester.takeException(), isNull, reason: '$size');
  }
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}
