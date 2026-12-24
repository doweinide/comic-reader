import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_starter/app.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/widgets/library_search_surface.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/presentation/pages/bookmark_overview_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/comic_detail_page.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_display.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_ocr_provider.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/presentation/online_page.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_watch_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_grid_card.dart';
import 'package:flutter_starter/features/library/presentation/widgets/gallery_image_card.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_color_gallery.dart';
import 'package:flutter_starter/features/settings/presentation/providers/backup_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/shared/shortcuts/app_shortcuts.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import 'helpers/forui_test_app.dart';

class _NavigationReader extends ReaderController {
  @override
  ReaderSession build() => const ReaderSession(error: '测试阅读跳转');

  @override
  Future<void> open(
    int comicId, {
    int? initialChapterId,
    int? initialPage,
    Bookmark? initialBookmark,
  }) async {}

  @override
  Future<void> onExit() async {}
}

Future<void> _androidBackGesture(
  WidgetTester tester, {
  bool cancel = false,
}) async {
  Future<void> send(MethodCall call) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.backGesture.name,
        SystemChannels.backGesture.codec.encodeMethodCall(call),
        (_) {},
      );

  await send(
    const MethodCall('startBackGesture', {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    }),
  );
  await tester.pump();
  await send(
    const MethodCall('updateBackGestureProgress', {
      'touchOffset': [100.0, 300.0],
      'progress': .35,
      'swipeEdge': 0,
    }),
  );
  await tester.pump();
  await send(MethodCall(cancel ? 'cancelBackGesture' : 'commitBackGesture'));
  await tester.pumpAndSettle();
}

void main() {
  final anchor = find.byKey(const ValueKey('desktop-search-box'));
  final popup = find.byKey(const ValueKey('library-search-popup'));
  final coverFlight = find.byKey(const ValueKey('reader-cover-opening'));
  final page = find.byType(LibrarySearchPage);
  final openShelfSearch = find.byKey(const ValueKey('shelf-open-search'));
  const title = '明月照江南';
  const dialogue = '終於看見明月。';

  Future<void> withApp(
    WidgetTester tester,
    PlatformCapabilities platform,
    Size size,
    Future<void> Function(GoRouter) check, {
    int dialoguePages = 1,
    Future<bool> Function(PageOcrHit)? checkDialogue,
    bool withProgress = false,
    bool withBookmark = false,
    List<String> history = const [],
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    if (history.isNotEmpty) {
      await storage.setStringList(LibraryStorageKeys.searchHistory, history);
    }
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final comic = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: title,
            sortKey: 'moon',
            sourcePath: '/books/moon',
          ),
        );
    final chapter = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comic,
            title: '第一话',
            sortKey: '1',
            path: '/books/moon/1.cbz',
          ),
        );
    await db.customStatement(
      'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
      [chapter, '/books/moon/1.cbz', 'sha256-file:${'a' * 64}'],
    );
    final store = PageOcrStore(db);
    final source = (await store.pendingChaptersAfter(0)).single;
    await store.beginChapter(source, dialoguePages);
    for (var i = 0; i < dialoguePages; i++) {
      await store.savePage(source, i, i == 0 ? dialogue : '明月 · 第 ${i + 1} 页');
    }
    final container = ProviderContainer(
      overrides: [
        platformCapabilitiesProvider.overrideWithValue(platform),
        localStorageProvider.overrideWithValue(storage),
        appDatabaseProvider.overrideWithValue(db),
        readerControllerProvider.overrideWith(_NavigationReader.new),
        onlineLibraryProvider.overrideWith((ref) {
          final online = OnlineDatabase.inMemory();
          ref.onDispose(online.close);
          return OnlineLibrary(online);
        }),
        onlineHistoryProvider.overrideWith((_) => Stream.value([])),
        onlineSourceFactoryProvider.overrideWithValue(
          (site) => fail('未提交搜索就访问了 ${site.name}'),
        ),
        if (checkDialogue != null)
          pageOcrHitCurrentProvider.overrideWithValue(checkDialogue),
        libraryAutoRescanProvider.overrideWithValue(false),
        automaticBackupAutoStartProvider.overrideWith((_) async {}),
        syncServiceAutoStartProvider.overrideWith((_) async => false),
        syncSchedulerAutoStartProvider.overrideWith((_) async {}),
      ],
    );
    try {
      if (withBookmark) {
        await container
            .read(bookmarkRepositoryProvider)
            .save(Bookmark(id: 0, comicId: comic, chapterId: chapter, page: 0));
      }
      if (withProgress) {
        await container
            .read(readingProgressRepositoryProvider)
            .saveProgress(
              ReadingProgress(comicId: comic, chapterId: chapter, page: 0),
            );
      }
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const App()),
      );
      await tester.pumpAndSettle();
      await check(container.read(goRouterProvider));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await db.close();
    }
  }

  for (final desktop in [true, false]) {
    testWidgets('${desktop ? '桌面' : '手机'}加号与本地搜索可进入在线漫画，未提交时不联网', (
      tester,
    ) async {
      await withApp(
        tester,
        desktop ? const DesktopCapabilities() : const MobileCapabilities(),
        desktop ? const Size(1200, 780) : const Size(390, 844),
        (router) async {
          final online = find.byType(OnlinePage);
          final onlineInput = find.descendant(
            of: online,
            matching: find.byType(EditableText),
          );
          await tester.tap(find.byKey(const ValueKey('add-comics')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('在线漫画'));
          await tester.pumpAndSettle();
          expect(
            tester.widget<EditableText>(onlineInput).controller.text,
            isEmpty,
          );
          router.pop();
          await tester.pumpAndSettle();
          await tester.tap(desktop ? anchor : openShelfSearch);
          await tester.pumpAndSettle();
          final input = find.descendant(
            of: desktop ? anchor : page,
            matching: find.byType(EditableText),
          );
          await tester.enterText(input, '明月');
          await tester.pumpAndSettle();
          await tester.tap(find.text('去在线漫画搜索'));
          await tester.pumpAndSettle();
          expect(
            tester.widget<EditableText>(onlineInput).controller.text,
            '明月',
          );
          expect(find.text('最近在线阅读'), findsOneWidget);
          router.pop();
          await tester.pumpAndSettle();
          // Closing the desktop popup clears it. A mobile search page keeps its query.
          expect(
            tester.widget<EditableText>(input).controller.text,
            desktop ? '' : '明月',
          );
        },
      );
    });
  }

  for (final (label, platform, size) in [
    ('手机', const MobileCapabilities(), const Size(390, 844)),
    ('横屏平板', const MobileCapabilities(), const Size(1180, 820)),
    ('窄桌面', const DesktopCapabilities(), const Size(600, 780)),
  ]) {
    testWidgets('$label从首页打开独立搜索，详情与台词原页返回保留关键词', (tester) async {
      await withApp(tester, platform, size, (router) async {
        await tester.tap(size.width > 650 ? anchor : openShelfSearch);
        await tester.pumpAndSettle();
        expect(page, findsOneWidget);
        expect(popup, findsNothing);
        expect(router.state.name, AppRoutes.librarySearchName);
        expect(find.byKey(const ValueKey('mobile-tabs')), findsNothing);
        final input = find.descendant(
          of: page,
          matching: find.byType(EditableText),
        );
        expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
        await tester.enterText(input, '明月');
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: page, matching: find.text(title)));
        await tester.pumpAndSettle();
        expect(find.byType(ComicDetailPage), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(tester.widget<EditableText>(input).controller.text, '明月');
        final snippet = find.descendant(
          of: page,
          matching: find.text(dialogue),
        );
        await tester.ensureVisible(snippet);
        await tester.tap(snippet);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(coverFlight, findsOneWidget);
        await tester.pumpAndSettle();
        expect(
          tester.widget<ReaderPage>(find.byType(ReaderPage)).initialPage,
          0,
        );
        router.pop();
        await tester.pumpAndSettle();
        expect(tester.widget<EditableText>(input).controller.text, '明月');
        await tester.tap(
          find.descendant(of: page, matching: find.byType(BackButton)),
        );
        await tester.pumpAndSettle();
        expect(page, findsNothing);
        expect(router.state.name, AppRoutes.libraryName);
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('手机从漫画详情开始阅读后，系统返回保留原详情页和书架', (tester) async {
    await withApp(tester, const MobileCapabilities(), const Size(390, 844), (
      router,
    ) async {
      await tester.tap(find.widgetWithText(ComicGridCard, title));
      await tester.pumpAndSettle();
      final detail = find.byType(ComicDetailPage);
      final original = tester.state(detail);
      await tester.tap(find.text('开始阅读').hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(ReaderPage), findsOneWidget);

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(router.state.name, AppRoutes.comicDetailName);
      expect(tester.state(detail), same(original));
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(router.state.name, AppRoutes.libraryName);
    });
  });

  testWidgets(
    'Android 侧滑提交只退出阅读器，返回原漫画详情',
    (tester) async {
      await withApp(tester, const MobileCapabilities(), const Size(390, 844), (
        router,
      ) async {
        await tester.tap(find.widgetWithText(ComicGridCard, title));
        await tester.pumpAndSettle();
        final detail = find.byType(ComicDetailPage);
        final original = tester.state(detail);
        await tester.tap(find.text('开始阅读').hitTestable());
        await tester.pumpAndSettle();

        await _androidBackGesture(tester, cancel: true);
        expect(find.byType(ReaderPage), findsOneWidget);
        await _androidBackGesture(tester);
        expect(tester.state(detail), same(original));
        expect(router.state.name, AppRoutes.comicDetailName);
        await _androidBackGesture(tester);
        expect(router.state.name, AppRoutes.libraryName);
      });
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'Android 从书签阅读后侧滑回原书签并保留筛选',
    (tester) async {
      await withApp(tester, const MobileCapabilities(), const Size(390, 844), (
        router,
      ) async {
        await tester.tap(find.byKey(const ValueKey('shelf-bookmarks')));
        await tester.pumpAndSettle();
        final overview = find.byType(BookmarkOverviewPage);
        final query = find.descendant(
          of: overview,
          matching: find.byType(EditableText),
        );
        await tester.enterText(query, '明月');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(find.byType(GalleryImageCard));
        await tester.pumpAndSettle();
        expect(find.byType(ReaderPage), findsOneWidget);

        await _androidBackGesture(tester);
        expect(router.state.name, AppRoutes.bookmarksName);
        expect(tester.widget<EditableText>(query).controller.text, '明月');
      }, withBookmark: true);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('手机续读浮条的系统返回先到对应详情，再回原书架分区', (tester) async {
    await withApp(tester, const MobileCapabilities(), const Size(390, 844), (
      router,
    ) async {
      final history = AppRoutes.librarySection('history');
      router.go(history);
      await tester.pumpAndSettle();
      final detail = find.byType(ComicDetailPage);
      final reader = find.byType(ReaderPage);
      final play = find.descendant(
        of: find.byKey(const ValueKey('mobile-continue-reading')),
        matching: find.byTooltip('继续阅读'),
      );
      await tester.tap(play);
      await tester.pumpAndSettle();
      final comicId = tester.widget<ReaderPage>(reader).comicId;
      expect(comicId, isNotNull);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(tester.widget<ComicDetailPage>(detail).comicId, comicId);
      final original = tester.state(detail);

      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(tester.widget<ReaderPage>(reader).comicId, comicId);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(tester.state(detail), same(original));
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(router.state.uri, Uri.parse(history));
      expect(detail, findsNothing);
    }, withProgress: true);
  });

  testWidgets('从书架进入全屏阅读器后可快捷搜索并逐层返回', (tester) async {
    await withApp(tester, const DesktopCapabilities(), const Size(1200, 780), (
      router,
    ) async {
      router.push<void>(AppRoutes.readerPath(77));
      await tester.pumpAndSettle();
      final originalReader = tester.state(find.byType(ReaderPage));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
      final input = find.descendant(
        of: page,
        matching: find.byType(EditableText),
      );
      await tester.enterText(input, '明月');
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: page, matching: find.text(title)));
      await tester.pumpAndSettle();
      expect(find.byType(ComicDetailPage), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(input).controller.text, '明月');
      await tester.tap(
        find.descendant(of: page, matching: find.text(dialogue)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(coverFlight, findsOneWidget);
      expect(page, findsNothing);
      await tester.pumpAndSettle();
      expect(tester.widget<ReaderPage>(find.byType(ReaderPage)).initialPage, 0);
      expect(tester.state(find.byType(ReaderPage)), same(originalReader));
      expect(page, findsNothing);
      expect(router.state.name, AppRoutes.readerName);
      router.pop();
      await tester.pumpAndSettle();
      expect(router.state.name, AppRoutes.libraryName);
    });
  });

  testWidgets(
    '关闭系统窗口过渡时，台词打开和阅读器内换页仍展开',
    (tester) async {
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      await withApp(tester, const MobileCapabilities(), const Size(390, 844), (
        router,
      ) async {
        Future<void> selectDialogue() async {
          await tester.tap(
            find.descendant(of: page, matching: find.text(dialogue)),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(coverFlight, findsOneWidget);
          final width = tester.getSize(coverFlight).width;
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.getSize(coverFlight).width, greaterThan(width));
          await tester.pumpAndSettle();
          expect(coverFlight, findsNothing);
        }

        router.push<void>(AppRoutes.librarySearchPath('明月'));
        await tester.pumpAndSettle();
        expect(MediaQuery.disableAnimationsOf(tester.element(page)), isTrue);
        await selectDialogue();
        final reader = find.byType(ReaderPage);
        final original = tester.state(reader);
        final comicId = tester.widget<ReaderPage>(reader).comicId;
        router.push<void>(
          AppRoutes.librarySearchPath('明月', readerId: '$comicId'),
        );
        await tester.pumpAndSettle();
        await selectDialogue();
        expect(tester.state(reader), same(original));
        expect(tester.widget<ReaderPage>(reader).initialPage, 0);
      });
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('桌面浮层收起后，台词缩略图仍从原位置展开', (tester) async {
    await withApp(tester, const DesktopCapabilities(), const Size(1200, 780), (
      router,
    ) async {
      final input = find.descendant(
        of: anchor,
        matching: find.byType(EditableText),
      );
      await tester.tap(input);
      await tester.enterText(input, '明月');
      await tester.pumpAndSettle();
      final row = find.widgetWithText(AppContentRow, dialogue);
      final thumb = find.byWidget(tester.widget<AppContentRow>(row).leading!);
      final origin = tester.getRect(thumb);
      await tester.tap(find.text(dialogue));
      await tester.pump();
      await tester.pump();
      expect(coverFlight, findsOneWidget);
      expect(tester.getTopLeft(coverFlight).dx, closeTo(origin.left, .1));
      await tester.pump(const Duration(milliseconds: 180));
      expect(tester.getSize(coverFlight).height, greaterThan(origin.height));
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      expect(router.state.name, AppRoutes.readerName);
      expect(tester.widget<ReaderPage>(find.byType(ReaderPage)).initialPage, 0);
      router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(coverFlight, findsNothing);
      await tester.pumpAndSettle();
    });
  });

  testWidgets('重新绑定全局搜索、结果焦点和关闭键后立即生效', (tester) async {
    await withApp(tester, const DesktopCapabilities(), const Size(1200, 780), (
      _,
    ) async {
      final container = ProviderScope.containerOf(tester.element(anchor));
      final shortcuts = container.read(appShortcutsProvider.notifier);
      await shortcuts.setBinding(
        AppShortcut.openSearch,
        const AppShortcutBinding(key: LogicalKeyboardKey.keyJ, control: true),
      );
      await shortcuts.setBinding(
        AppShortcut.searchMoveDown,
        const AppShortcutBinding(key: LogicalKeyboardKey.f2),
      );
      await shortcuts.setBinding(
        AppShortcut.closeSearch,
        const AppShortcutBinding(key: LogicalKeyboardKey.f4),
      );
      await tester.pumpAndSettle();

      Future<void> controlKey(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      await controlKey(LogicalKeyboardKey.keyK);
      expect(popup, findsNothing);
      await controlKey(LogicalKeyboardKey.keyJ);
      expect(popup, findsOneWidget);
      final input = find.descendant(
        of: anchor,
        matching: find.byType(EditableText),
      );
      await tester.enterText(input, '明月');
      await tester.pumpAndSettle();
      final focus = tester.widget<EditableText>(input).focusNode;
      expect(focus.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popup, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.f4);
      await tester.pumpAndSettle();
      expect(popup, findsNothing);

      await shortcuts.reset();
      await tester.pumpAndSettle();
      await controlKey(LogicalKeyboardKey.keyK);
      expect(popup, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
    '浮层快捷键、滚轮及滑杆同时调整书名与台词列表缩略图',
    (tester) async {
      final platform = defaultTargetPlatform;
      final modifier = platform == TargetPlatform.macOS
          ? LogicalKeyboardKey.altLeft
          : LogicalKeyboardKey.controlLeft;
      await withApp(
        tester,
        const DesktopCapabilities(),
        const Size(1200, 780),
        (router) async {
          final input = find.descendant(
            of: anchor,
            matching: find.byType(EditableText),
          );
          await tester.tap(input);
          await tester.enterText(input, '明月');
          await tester.pumpAndSettle();
          final book = find.descendant(
            of: popup,
            matching: find.widgetWithText(AppContentRow, title),
          );
          final ocr = find.widgetWithText(AppContentRow, dialogue);
          double width(Finder row) => tester
              .getSize(
                find.byWidget(tester.widget<AppContentRow>(row).leading!),
              )
              .width;

          final bookWidth = width(book);
          final ocrWidth = width(ocr);
          expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
          final minus = platform == TargetPlatform.macOS
              ? const LogicalKeyboardKey(0x2013)
              : LogicalKeyboardKey.minus;
          await tester.sendKeyDownEvent(modifier);
          await tester.sendKeyDownEvent(
            minus,
            physicalKey: PhysicalKeyboardKey.minus,
          );
          await tester.sendKeyUpEvent(
            minus,
            physicalKey: PhysicalKeyboardKey.minus,
          );
          await tester.sendKeyUpEvent(modifier);
          await tester.pumpAndSettle();

          expect(width(book), lessThan(bookWidth));
          expect(width(ocr), lessThan(ocrWidth));
          final smaller = width(ocr);
          final stored = LocalStorage(await SharedPreferences.getInstance());
          expect(
            stored.getDouble(LibraryStorageKeys.searchBookThumbnailScale),
            .75,
          );
          await tester.sendKeyDownEvent(modifier);
          await tester.sendEventToBinding(
            PointerScrollEvent(
              kind: PointerDeviceKind.mouse,
              position: tester.getCenter(ocr),
              scrollDelta: const Offset(0, -100),
            ),
          );
          await tester.sendKeyUpEvent(modifier);
          await tester.pumpAndSettle(const Duration(milliseconds: 200));
          expect(width(ocr), greaterThan(smaller));
          expect(
            stored.getDouble(LibraryStorageKeys.searchBookThumbnailScale),
            greaterThan(.75),
          );
          expect(
            stored.getDouble(LibraryStorageKeys.pageColorThumbnailScale),
            isNull,
          );

          final display = find.byKey(
            const ValueKey('page-ocr-display-options'),
          );
          await tester.tap(display);
          await tester.pumpAndSettle();
          final slider = find.byKey(const ValueKey('page-ocr-thumbnail-size'));
          expect(slider, findsOneWidget);
          final beforePlus = width(ocr);
          await tester.tap(
            find.descendant(of: slider, matching: find.byTooltip('放大缩略图')),
          );
          await tester.pumpAndSettle();
          expect(width(ocr), greaterThan(beforePlus));
        },
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('桌面台词默认列表，独立切换布局并滚动追加', (tester) async {
    await withApp(tester, const DesktopCapabilities(), const Size(1200, 780), (
      router,
    ) async {
      final input = find.descendant(
        of: anchor,
        matching: find.byType(EditableText),
      );
      final container = ProviderScope.containerOf(tester.element(input));
      await container
          .read(pageColorDisplayProvider.notifier)
          .update(layout: PageColorLayout.full);
      await tester.tap(input);
      await tester.enterText(input, '明月');
      await tester.pumpAndSettle();
      expect(find.text('漫画书名'), findsOneWidget);
      expect(find.text('台词'), findsOneWidget);
      expect(container.read(pageOcrLayoutProvider), PageColorLayout.list);
      expect(find.widgetWithText(AppContentRow, dialogue), findsOneWidget);
      expect(find.widgetWithText(PageColorPageCard, dialogue), findsOneWidget);
      expect(
        tester
            .getTopLeft(find.descendant(of: popup, matching: find.text(title)))
            .dy,
        lessThan(tester.getTopLeft(find.text('台词')).dy),
      );
      final display = find.byKey(const ValueKey('page-ocr-display-options'));
      await tester.tap(display);
      await tester.pumpAndSettle();
      for (final layout in PageColorLayout.values) {
        expect(
          find.byKey(ValueKey('page-ocr-layout-${layout.name}')),
          findsOneWidget,
        );
      }
      await tester.tap(find.byKey(const ValueKey('page-ocr-layout-masonry')));
      await tester.pumpAndSettle();
      expect(container.read(pageOcrLayoutProvider), PageColorLayout.masonry);
      expect(
        find.byKey(const ValueKey('page-ocr-limit-masonry-height')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('page-ocr-layout-grid')));
      await tester.pumpAndSettle();
      expect(container.read(pageOcrLayoutProvider), PageColorLayout.grid);
      expect(
        container.read(pageColorDisplayProvider).layout,
        PageColorLayout.full,
      );
      expect(popup, findsOneWidget);
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(find.byType(PageColorPageCard), findsWidgets);
      await tester.tap(display);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('page-ocr-layout-list')));
      await tester.pumpAndSettle();
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppContentRow, dialogue), findsOneWidget);
      expect(find.widgetWithText(PageColorPageCard, dialogue), findsOneWidget);
      expect(find.text('显示更多台词'), findsNothing);
      final last = find.text('明月 · 第 7 页').hitTestable();
      await tester.scrollUntilVisible(
        last,
        150,
        scrollable: find.descendant(
          of: popup,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(last);
      await tester.pumpAndSettle();
      final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
      expect(reader.initialPage, 6);
      expect(reader.initialChapterId, isNotNull);
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(input);
      await tester.enterText(input, '终 于');
      await tester.pumpAndSettle();
      final span =
          tester.widget<Text>(find.text(dialogue)).textSpan! as TextSpan;
      expect(
        span.children!.whereType<TextSpan>().any(
          (part) => part.text == '終於' && part.style?.backgroundColor != null,
        ),
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(tester.widget<ReaderPage>(find.byType(ReaderPage)).initialPage, 0);
    }, dialoguePages: 7);
  });

  testWidgets('点击失效的台词命中时保留搜索浮层', (tester) async {
    var checked = false;
    await withApp(
      tester,
      const DesktopCapabilities(),
      const Size(1200, 780),
      (router) async {
        final input = find.descendant(
          of: anchor,
          matching: find.byType(EditableText),
        );
        await tester.tap(input);
        await tester.enterText(input, '终 于');
        await tester.pumpAndSettle();
        await tester.tap(find.text(dialogue));
        await tester.pumpAndSettle();
        expect(checked, isTrue);
        expect(router.state.name, AppRoutes.libraryName);
        expect(popup, findsOneWidget);
        expect(find.text('此页已移除或内容已变更'), findsOneWidget);
      },
      checkDialogue: (_) async {
        checked = true;
        return false;
      },
    );
  });

  testWidgets(
    '桌面历史词悬停或聚焦才显示移除，删除不搜索，清空后收起分隔线',
    (tester) async {
      await withApp(
        tester,
        const DesktopCapabilities(),
        const Size(1200, 780),
        (_) async {
          final input = find.descendant(
            of: anchor,
            matching: find.byType(EditableText),
          );
          await tester.tap(input);
          await tester.pumpAndSettle();
          final rule = find.descendant(
            of: popup,
            matching: find.byType(Divider),
          );
          final moon = find.descendant(of: popup, matching: find.text('月光'));
          final other = find.descendant(of: popup, matching: find.text('江南'));
          expect(rule, findsOneWidget);
          expect(findForuiTooltip(tester, '移除搜索历史 月光'), findsNothing);
          final before = tester.getRect(other);
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: Offset.zero);
          await mouse.moveTo(tester.getCenter(moon));
          await tester.pumpAndSettle();
          expect(tester.getRect(other), before);
          expect(findForuiTooltip(tester, '移除搜索历史 江南'), findsNothing);
          final remove = findForuiTooltip(tester, '移除搜索历史 月光');
          await mouse.moveTo(tester.getCenter(remove));
          await tester.pumpAndSettle();
          await tester.tap(remove);
          await mouse.removePointer();
          await tester.pumpAndSettle();
          expect(moon, findsNothing);
          expect(tester.widget<EditableText>(input).controller.text, isEmpty);
          await tester.tap(input);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pumpAndSettle();
          expect(findForuiTooltip(tester, '移除搜索历史 江南'), findsOneWidget);
          await tester.tap(findForuiTooltip(tester, '清空搜索历史'));
          await tester.pumpAndSettle();
          expect(rule, findsNothing);
          expect(other, findsNothing);
          expect(popup, findsOneWidget);
        },
        history: ['月光', '江南'],
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('搜索浮框退场期间保留结果与高度，再次打开从空词开始', (tester) async {
    await withApp(tester, const DesktopCapabilities(), const Size(1200, 780), (
      _,
    ) async {
      final input = find.descendant(
        of: anchor,
        matching: find.byType(EditableText),
      );
      final noMatches = find.descendant(
        of: popup,
        matching: find.text('没有匹配的漫画'),
      );
      final recent = find.descendant(of: popup, matching: find.text('最近加入'));
      await tester.tap(input);
      for (final reopenEarly in [true, false]) {
        await tester.enterText(input, '没有这本书');
        await tester.pumpAndSettle();
        expect(noMatches, findsOneWidget);
        final size = tester.getSize(popup);
        if (reopenEarly) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await tester.tapAt(const Offset(5, 8));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 35));
        expect(noMatches, findsOneWidget);
        expect(recent, findsNothing);
        expect(tester.getSize(popup), size);
        if (!reopenEarly) {
          await tester.pumpAndSettle();
          expect(popup, findsNothing);
        }
        await tester.tap(input);
        await tester.pumpAndSettle();
        expect(tester.widget<EditableText>(input).controller.text, isEmpty);
        expect(recent, findsOneWidget);
        expect(noMatches, findsNothing);
      }
    });
  });

  testWidgets('桌面搜索复用公共浮框，输入法、清除按钮和框外点击各自生效', (tester) async {
    await withApp(tester, const DesktopCapabilities(), const Size(1200, 780), (
      _,
    ) async {
      final input = find.descendant(
        of: anchor,
        matching: find.byType(EditableText),
      );
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(
        find.ancestor(of: anchor, matching: find.byType(UiPanelPopover)),
        findsOneWidget,
      );
      expect(
        find.ancestor(of: popup, matching: find.byType(UiPanelPopover)),
        findsOneWidget,
      );
      final editable = tester.widget<EditableText>(input);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'ming',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 0, end: 4),
        ),
      );
      await tester.pump();
      for (final key in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.escape,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(popup, findsOneWidget);
        expect(editable.focusNode.hasFocus, isTrue);
        expect(
          editable.controller.value.composing,
          const TextRange(start: 0, end: 4),
        );
      }
      await tester.enterText(input, '明月');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pumpAndSettle();
      expect(editable.controller.text, isEmpty);
      expect(editable.focusNode.hasFocus, isTrue);
      expect(popup, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(editable.focusNode.hasFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      await tester.tap(input);
      await tester.pumpAndSettle();
      final brightness = Theme.of(tester.element(anchor)).brightness;
      final toolbar = find.byKey(const ValueKey('desktop-toolbar'));
      await tester.tap(
        find.descendant(
          of: toolbar,
          matching: findForuiTooltip(tester, '切换外观'),
        ),
      );
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(anchor)).brightness, isNot(brightness));
      expect(popup, findsNothing);
      expect(editable.focusNode.hasFocus, isFalse);
    });
  });

  testWidgets(
    '桌面快捷键调整搜索浮层封面，返回后调整书架封面',
    (tester) async {
      await withApp(tester, const DesktopCapabilities(), const Size(1200, 780), (
        router,
      ) async {
        final input = find.descendant(
          of: anchor,
          matching: find.byType(EditableText),
        );
        await tester.tap(input);
        await tester.enterText(input, '明月');
        await tester.pumpAndSettle();
        final display = find.byKey(
          const ValueKey('search-book-display-options'),
        );
        final grid = find.byKey(const ValueKey('search-book-layout-grid'));
        await tester.tap(display);
        await tester.pumpAndSettle();
        await tester.tap(grid);
        await tester.pumpAndSettle();
        expect(popup, findsOneWidget);
        expect(grid, findsOneWidget);

        final cover = find.descendant(
          of: find.descendant(of: popup, matching: find.byType(ComicGridCard)),
          matching: find.byType(ComicCover),
        );
        final before = tester.getSize(cover).width;
        await tester.tap(find.byTooltip('放大缩略图'));
        await tester.pumpAndSettle();
        expect(tester.getSize(cover).width, greaterThan(before));
        expect(popup, findsOneWidget);
        expect(tester.widget<EditableText>(input).controller.text, '明月');

        await tester.tap(display);
        await tester.pumpAndSettle();
        expect(grid, findsNothing);
        await tester.tap(input);
        Future<void> resize({required bool increase}) async {
          final macOS = defaultTargetPlatform == TargetPlatform.macOS;
          final modifier = macOS
              ? LogicalKeyboardKey.altLeft
              : LogicalKeyboardKey.controlLeft;
          final physicalKey = increase
              ? PhysicalKeyboardKey.equal
              : PhysicalKeyboardKey.minus;
          // Option with these ANSI keys can arrive with a different logical key.
          final logicalKey = macOS
              ? LogicalKeyboardKey(increase ? 0x00b1 : 0x2013)
              : increase
              ? LogicalKeyboardKey.equal
              : LogicalKeyboardKey.minus;
          await tester.sendKeyDownEvent(modifier);
          if (macOS && increase) {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          }
          await tester.sendKeyDownEvent(logicalKey, physicalKey: physicalKey);
          await tester.sendKeyUpEvent(logicalKey, physicalKey: physicalKey);
          if (macOS && increase) {
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          }
          await tester.sendKeyUpEvent(modifier);
          await tester.pumpAndSettle();
        }

        await resize(increase: false);
        expect(tester.getSize(cover).width, before);
        final stored = LocalStorage(await SharedPreferences.getInstance());
        expect(
          stored.getDouble(LibraryStorageKeys.searchBookThumbnailScale),
          1,
        );
        expect(
          stored.getDouble(LibraryStorageKeys.libraryThumbnailScale),
          isNull,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await resize(increase: true);
        expect(tester.getSize(cover).width, greaterThan(before));
        final beforeWheel = tester.getSize(cover).width;
        final wheelModifier = defaultTargetPlatform == TargetPlatform.macOS
            ? LogicalKeyboardKey.altLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(wheelModifier);
        await tester.sendEventToBinding(
          PointerScrollEvent(
            kind: PointerDeviceKind.mouse,
            position: tester.getCenter(cover),
            scrollDelta: const Offset(0, -120),
          ),
        );
        await tester.sendKeyUpEvent(wheelModifier);
        await tester.pumpAndSettle(const Duration(milliseconds: 200));
        expect(tester.getSize(cover).width, greaterThan(beforeWheel));
        final searchScaleAfterWheel = stored.getDouble(
          LibraryStorageKeys.searchBookThumbnailScale,
        )!;
        expect(searchScaleAfterWheel, greaterThan(1.25));
        expect(
          stored.getDouble(LibraryStorageKeys.libraryThumbnailScale),
          isNull,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(ComicDetailPage), findsOneWidget);
        expect(popup, findsNothing);
        router.pop();
        await tester.pumpAndSettle();
        await resize(increase: true);
        expect(
          stored.getDouble(LibraryStorageKeys.libraryThumbnailScale),
          1.25,
        );

        router.push<void>(AppRoutes.librarySearchPath('明月'));
        await tester.pumpAndSettle();
        final pageInput = tester.widget<EditableText>(
          find.descendant(of: page, matching: find.byType(EditableText)),
        );
        pageInput.focusNode.unfocus();
        await tester.pumpAndSettle();
        expect(pageInput.focusNode.hasFocus, isFalse);
        await resize(increase: false);
        expect(
          stored.getDouble(LibraryStorageKeys.searchBookThumbnailScale),
          searchScaleAfterWheel - .25,
        );
        expect(
          stored.getDouble(LibraryStorageKeys.libraryThumbnailScale),
          1.25,
        );
        expect(tester.takeException(), isNull);
      });
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('桌面搜索右下角可拖动宽高，保留输入、滚动和再次打开时的尺寸', (tester) async {
    await withApp(tester, const DesktopCapabilities(), const Size(1600, 1000), (
      _,
    ) async {
      final handle = find.byKey(const ValueKey('library-search-resize-handle'));
      final input = find.descendant(
        of: anchor,
        matching: find.byType(EditableText),
      );
      await tester.tap(input);
      await tester.enterText(input, '明月');
      await tester.pumpAndSettle();
      final original = tester.getRect(popup);
      final scroll = find
          .descendant(of: popup, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scroll).position;
      position.jumpTo(20);
      await tester.pumpAndSettle();
      expect(position.pixels, 20);

      await tester.drag(
        handle,
        const Offset(155, 135),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final expanded = tester.getRect(popup);
      expect(expanded.topLeft, original.topLeft);
      expect(expanded.width, greaterThan(original.width + 100));
      expect(expanded.height, greaterThan(original.height + 90));
      expect(tester.state<ScrollableState>(scroll).position, same(position));
      expect(position.pixels, 20);
      final editable = tester.widget<EditableText>(input);
      expect(editable.focusNode.hasFocus, isTrue);
      expect(editable.controller.text, '明月');

      tester.view.physicalSize = const Size(830, 520);
      await tester.pumpAndSettle();
      final clamped = tester.getRect(popup);
      expect(clamped.right, lessThanOrEqualTo(818));
      expect(clamped.bottom, lessThanOrEqualTo(508));
      expect(clamped.left, closeTo(tester.getRect(anchor).left, 1));

      tester.view.physicalSize = const Size(1600, 1000);
      await tester.pumpAndSettle();
      expect(tester.getSize(popup), expanded.size);
      await tester.drag(
        handle,
        const Offset(-75, -65),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final reduced = tester.getRect(popup);
      expect(reduced.topLeft, original.topLeft);
      expect(reduced.width, lessThan(expanded.width));
      expect(reduced.height, lessThan(expanded.height));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(tester.getSize(popup), reduced.size);
      expect(tester.takeException(), isNull);
    }, dialoguePages: 60);
  });

  testWidgets(
    '桌面拖宽搜索浮层后在显示设置展开期间缩窗并连续切页',
    (tester) async {
      await withApp(
        tester,
        const DesktopCapabilities(),
        const Size(1400, 900),
        (router) async {
          final input = find.descendant(
            of: anchor,
            matching: find.byType(EditableText),
          );
          await tester.tap(input);
          await tester.enterText(input, '明月');
          await tester.pumpAndSettle();
          final width = tester.getSize(popup).width;
          await tester.drag(
            find.byKey(const ValueKey('library-search-resize-handle')),
            const Offset(100, 24),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          expect(tester.getSize(popup).width, greaterThan(width));
          await tester.tap(
            find.byKey(const ValueKey('page-ocr-display-options')),
          );
          await tester.pump();
          final options = find.byKey(const ValueKey('page-ocr-thumbnail-size'));
          expect(options, findsOneWidget);

          // Replace the toolbar while the nested panel is still animating in.
          tester.view.physicalSize = const Size(880, 760);
          await tester.pump();
          tester.view.physicalSize = const Size(640, 760);
          router.go(AppRoutes.pageSearch);
          await tester.pump();
          router.go(AppRoutes.bookmarks);
          await tester.pump();
          tester.view.physicalSize = const Size(1100, 760);
          router.go(AppRoutes.library);
          await tester.pumpAndSettle();
          expect(router.state.name, AppRoutes.libraryName);
          expect(popup, findsNothing);
          expect(options, findsNothing);
          expect(tester.takeException(), isNull);
          await tester.tap(anchor);
          await tester.pumpAndSettle();
          expect(popup, findsOneWidget);
        },
      );
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('桌面浮层紧贴输入框，缩放后仍可键盘选书，点外或 Escape 关闭', (tester) async {
    await withApp(tester, const DesktopCapabilities(), const Size(1400, 900), (
      router,
    ) async {
      final input = find.descendant(
        of: anchor,
        matching: find.byType(EditableText),
      );
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(router.state.name, AppRoutes.libraryName);
      for (final width in [1400.0, 860.0]) {
        tester.view.physicalSize = Size(width, 550);
        await tester.pumpAndSettle();
        final field = tester.getRect(anchor);
        final panel = tester.getRect(popup);
        expect(panel.left, closeTo(field.left, 1));
        expect(panel.top, closeTo(field.bottom + 8, 1));
        expect(panel.right, lessThanOrEqualTo(width - 12));
        expect(panel.bottom, lessThanOrEqualTo(550 - 12));
        expect(panel.width, greaterThan(field.width));
      }
      await tester.enterText(input, '明月');
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 8));
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      expect(tester.widget<EditableText>(input).controller.text, isEmpty);
      await tester.tap(input);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      await tester.tap(input);
      await tester.enterText(input, '明月');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isFalse);
      expect(popup, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(ComicDetailPage), findsOneWidget);
      expect(popup, findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      expect(router.state.name, AppRoutes.libraryName);
      await tester.tap(input);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(580, 780);
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      await tester.tap(openShelfSearch);
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
