import 'dart:ui' show Tristate;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/widgets/library_search_surface.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/presentation/pages/bookmark_overview_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/page_search_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_watch_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart'
    show collectionsProvider, libraryComicListProvider, librarySettingsProvider;
import 'package:flutter_starter/features/library/presentation/widgets/library_shelf.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_grid_card.dart';
import 'package:flutter_starter/features/library/presentation/widgets/gallery_display_controls.dart'
    show MobileGalleryBackButton;
import 'package:flutter_starter/features/library/presentation/widgets/collection_artwork.dart';
import 'package:flutter_starter/features/library/presentation/pages/comic_detail_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/comic_list_page.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_content_row.dart';
import 'package:flutter_starter/features/settings/presentation/pages/reader_profile_page.dart';
import 'package:flutter_starter/features/settings/presentation/pages/settings_page.dart';
import 'package:flutter_starter/features/settings/presentation/providers/backup_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';

import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_navigation_icon.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart' show UiDialog;

import '../../helpers/forui_test_app.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late GoRouter router;
  late PlatformCapabilities capabilities;
  late int collectionId;
  late int coverChecks;
  late bool coverRepairComplete;
  final pager = find.byKey(const ValueKey('library-section-pager'));

  setUp(() async {
    capabilities = const DesktopCapabilities();
    coverChecks = 0;
    coverRepairComplete = true;
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        platformCapabilitiesProvider.overrideWith((ref) => capabilities),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        libraryAutoRescanProvider.overrideWithValue(false),
        automaticBackupAutoStartProvider.overrideWith((ref) async {}),
        syncServiceAutoStartProvider.overrideWith((ref) async => false),
        syncSchedulerAutoStartProvider.overrideWith((ref) async {}),
        ensureMissingThumbnailsProvider.overrideWith((ref) async {
          coverChecks++;
          if (coverRepairComplete) ref.keepAlive();
        }),
      ],
    );
    collectionId =
        (await container
                .read(collectionRepositoryProvider)
                .createCollection('测试合集'))
            .dataOrNull!
            .id;
    router = container.read(goRouterProvider);
  });

  tearDown(() async => db.close());

  Future<void> mount(WidgetTester tester, {int books = 0}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    for (var i = 0; i < books; i++) {
      await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: '漫画 $i',
              sortKey: '$i',
              sourcePath: '/test/comic-$i',
            ),
          );
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const App()),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
  }

  void expectSection(WidgetTester tester, String section, int index) {
    final uri = router.routeInformationProvider.value.uri;
    expect(uri, Uri.parse(AppRoutes.librarySection(section)));
    expect(
      tester.widget<PageView>(pager).controller!.page,
      closeTo(index, .001),
    );
    for (final name in ['all', 'collections', 'history']) {
      final tab = find.byKey(ValueKey('shelf-section-$name'));
      final semantics = tester.widget<Semantics>(
        find.ancestor(of: tab, matching: find.byType(Semantics)).first,
      );
      expect(semantics.properties.selected, name == section);
    }
    expect(tester.takeException(), isNull);
  }

  Future<void> swipe(WidgetTester tester, double dx) async {
    await tester.drag(pager, Offset(dx, 0));
    await tester.pumpAndSettle();
  }

  testWidgets(
    '底栏按标签顺序从相应一侧入场，保留书架返回栈并尊重减少动态效果',
    (tester) async {
      try {
        router.go(AppRoutes.history);
        await mount(tester);
        final tabs = find.byKey(const ValueKey('mobile-tabs'));
        final tabBounds = tester.getRect(tabs);
        final search = find.byType(PageSearchPage);
        final bookmarks = find.byType(BookmarkOverviewPage);
        final profile = find.byType(ReaderProfilePage);
        for (final (tab, page, direction) in [
          ('shelf-page-search', search, 1),
          ('shelf-bookmarks', bookmarks, 1),
          ('mobile-nav-profile', profile, 1),
          ('shelf-bookmarks', bookmarks, -1),
          ('shelf-page-search', search, -1),
          ('mobile-nav-library', pager, -1),
        ]) {
          await tester.tap(find.byKey(ValueKey(tab)));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 32));
          expect(page.hitTestable(), findsOneWidget);
          expect(
            tester.getTopLeft(page).dx * direction,
            greaterThan(0),
            reason: tab,
          );
          expect(tester.getRect(tabs), tabBounds);
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(page).dx, closeTo(0, .01));
          final icons = find.descendant(
            of: tabs,
            matching: find.byType(AppNavigationIcon),
          );
          expect(icons, findsNWidgets(4));
          for (final element in icons.evaluate()) {
            final icon = element.widget as AppNavigationIcon;
            final glyph = icon.glyph;
            expect(icon.filled, isFalse, reason: glyph.name);
            expect(
              find.descendant(
                of: find.byWidget(icon),
                matching: find.byIcon(glyph.outline),
              ),
              findsOneWidget,
            );
          }
          final active = tester
              .widgetList<AppNavigationIcon>(icons)
              .where(
                (icon) =>
                    icon.color ==
                    Theme.of(tester.element(tabs)).colorScheme.primary,
              )
              .single;
          final entry = find.byKey(ValueKey(tab));
          expect(
            find.descendant(of: entry, matching: find.byWidget(active)),
            findsOneWidget,
          );
          expect(
            active.color,
            Theme.of(tester.element(entry)).colorScheme.primary,
          );
          expect(tester.getSize(entry).height, greaterThanOrEqualTo(48));
        }
        expectSection(tester, 'history', 2);
        expect(router.canPop(), isFalse);

        router.go(AppRoutes.profile);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('shelf-page-search')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        expect(search.hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(search).dx, lessThan(0));
        await tester.pumpAndSettle();

        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('shelf-bookmarks')));
        await tester.pump();
        expect(bookmarks.hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(bookmarks).dx, closeTo(0, .01));
      } finally {
        await unmount(tester);
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('窄屏从阅读足迹进入书签，仅首次打开全部时读取书架并检查封面', (tester) async {
    try {
      router.go(AppRoutes.librarySection('history'));
      await mount(tester, books: 1);
      expectSection(tester, 'history', 2);
      expect(container.exists(libraryComicListProvider), isFalse);
      expect(coverChecks, 0);

      await tester.tap(find.byKey(const ValueKey('shelf-bookmarks')));
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkOverviewPage), findsOneWidget);
      expect(container.exists(libraryComicListProvider), isFalse);
      expect(coverChecks, 0);

      await tester.tap(find.byKey(const ValueKey('mobile-nav-library')));
      await tester.pumpAndSettle();
      expectSection(tester, 'history', 2);
      await tester.tap(find.byKey(const ValueKey('shelf-section-all')));
      await tester.pumpAndSettle();
      expectSection(tester, 'all', 0);
      expect(find.text('漫画 0'), findsOneWidget);
      expect(container.exists(libraryComicListProvider), isTrue);
      expect(coverChecks, 1);

      await tester.tap(find.byKey(const ValueKey('shelf-bookmarks')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mobile-nav-library')));
      await tester.pumpAndSettle();
      expectSection(tester, 'all', 0);
      expect(coverChecks, 1);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('书架保留在栈中时，返回可重试未完成的封面补查', (tester) async {
    try {
      coverRepairComplete = false;
      await mount(tester);
      expect(coverChecks, 1);

      final bookmarks = find.byKey(const ValueKey('shelf-bookmarks'));
      final shelf = find.byKey(const ValueKey('mobile-nav-library'));
      await tester.tap(bookmarks);
      await tester.pumpAndSettle();
      expect(coverChecks, 1);
      coverRepairComplete = true;
      await tester.tap(shelf);
      await tester.pumpAndSettle();
      expect(coverChecks, 2);
      await tester.tap(bookmarks);
      await tester.pumpAndSettle();
      await tester.tap(shelf);
      await tester.pumpAndSettle();
      expect(coverChecks, 2);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('侧栏跟随真实合集与路由，缩窄后可以返回收藏分区', (tester) async {
    try {
      await mount(tester);
      tester.view.physicalSize = const Size(1200, 844);
      await tester.pumpAndSettle();
      Finder folder(int id) => find.byKey(ValueKey('desktop-nav-folder-$id'));
      final first = folder(collectionId);
      for (final (row, label) in [
        (first, '测试合集'),
        (find.byKey(const ValueKey('desktop-nav-collections')), '创建的收藏夹'),
      ]) {
        final labels = tester.widgetList<Text>(
          find.descendant(of: row, matching: find.byType(Text)),
        );
        expect(labels.map((text) => text.data), [label]);
      }
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.collectionPath(collectionId),
      );
      expect(
        tester.getSemantics(first).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(find.widgetWithText(ComicListPage, '测试合集'), findsOneWidget);

      final repo = container.read(collectionRepositoryProvider);
      final create = find.byKey(const ValueKey('desktop-create-folder'));
      final toggle = find.byKey(const ValueKey('desktop-toggle-folders'));
      final current = router.routeInformationProvider.value.uri;
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(first, findsNothing);
      expect(router.routeInformationProvider.value.uri, current);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(create));
      await tester.pumpAndSettle();
      final addSurface = find.descendant(
        of: create,
        matching: find.byWidgetPredicate(
          (w) => w is AnimatedContainer && w.decoration is BoxDecoration,
        ),
      );
      BoxDecoration addDecoration() =>
          tester.widget<AnimatedContainer>(addSurface).decoration!
              as BoxDecoration;
      expect(addDecoration().shape, BoxShape.circle);
      expect(addDecoration().boxShadow, isNotEmpty);
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(addDecoration().boxShadow, isNull);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(find.text('新建收藏夹'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(container.read(collectionsProvider).requireValue, hasLength(1));
      expect(first, findsNothing);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(first).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      await tester.tap(create);
      await tester.pumpAndSettle();
      final input = find.descendant(
        of: find.byType(UiDialog),
        matching: find.byType(EditableText),
      );
      await tester.enterText(input, '雨 & 漫画');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final second = container
          .read(collectionsProvider)
          .requireValue
          .singleWhere((item) => item.collection.name == '雨 & 漫画')
          .collection;
      await tester.tap(folder(second.id));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(first).flagsCollection.isSelected,
        Tristate.isFalse,
      );
      expect(
        tester.getSemantics(folder(second.id)).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(find.widgetWithText(ComicListPage, second.name), findsOneWidget);
      await repo.deleteCollection(collectionId);
      await tester.pumpAndSettle();
      expect(first, findsNothing);

      tester.view.physicalSize = const Size(650, 844);
      await tester.pumpAndSettle();
      expect(folder(second.id), findsNothing);
      expect(find.widgetWithText(ComicListPage, second.name), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expectSection(tester, 'collections', 1);

      router.go('/library/bookmarks');
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.bookmarks,
      );
      expect(find.byType(BookmarkOverviewPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('标题旁改名会预选旧名，取消保留原名，保存后同步更新侧栏且保留成员', (tester) async {
    try {
      await mount(tester, books: 1);
      final repo = container.read(collectionRepositoryProvider);
      final comic = await db.select(db.comics).getSingle();
      await repo.addComic(collectionId, comic.id);
      await repo.createCollection('已有收藏夹');
      tester.view.physicalSize = const Size(1200, 844);
      router.go(AppRoutes.collectionPath(collectionId, '旧链接的名称'));
      await tester.pumpAndSettle();
      final page = find.byType(ComicListPage);
      final sidebar = find.byKey(ValueKey('desktop-nav-folder-$collectionId'));
      final thumbnail = find.descendant(
        of: sidebar,
        matching: find.byType(CollectionArtwork),
      );
      expect(tester.getSize(thumbnail), const Size.square(32));
      final folderText = find.descendant(
        of: sidebar,
        matching: find.text('测试合集'),
      );
      expect(
        tester.getTopLeft(folderText).dx - tester.getTopRight(thumbnail).dx,
        8,
      );
      final edit = find.byTooltip('编辑收藏夹名称');
      final input = find.descendant(
        of: find.byType(UiDialog),
        matching: find.byType(EditableText),
      );
      await tester.tap(edit);
      await tester.pumpAndSettle();
      final dialogContext = tester.element(find.byType(UiDialog));
      expect(
        Navigator.of(dialogContext),
        Navigator.of(dialogContext, rootNavigator: true),
      );
      final controller = tester.widget<EditableText>(input).controller;
      expect(controller.text, '测试合集');
      expect(controller.selection.textInside(controller.text), '测试合集');
      await tester.enterText(input, '放弃的新名');
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: page, matching: find.text('测试合集')),
        findsOneWidget,
      );
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.enterText(input, '    ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(input, findsOneWidget);
      await tester.enterText(input, '已有收藏夹');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(input, findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(UiDialog),
          matching: find.textContaining('已存在'),
        ),
        findsOneWidget,
      );
      const newName = '雨夜 & 科幻';
      await tester.enterText(input, ' $newName ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(UiDialog), findsNothing);
      expect(
        find.descendant(of: page, matching: find.text(newName)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text(newName)),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(sidebar).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(
        find.descendant(of: page, matching: find.text(comic.title)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets(
    'Android 系统返回关闭搜页并回到原书架分区，直达搜索也可返回书架',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      bool? frameworkHandlesBack;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          frameworkHandlesBack = call.arguments as bool;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await messenger.handlePlatformMessage(
        'flutter/lifecycle',
        const StringCodec().encodeMessage(AppLifecycleState.resumed.toString()),
        (_) {},
      );
      try {
        await mount(tester);
        router.go(AppRoutes.history);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('shelf-page-search')));
        await tester.pumpAndSettle();
        expect(find.byType(PageSearchPage), findsOneWidget);
        expect(frameworkHandlesBack, isTrue);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expectSection(tester, 'history', 2);

        router.go(AppRoutes.pageSearchPath(rgb: 0x00aabb));
        await tester.pumpAndSettle();
        expect(find.byType(PageSearchPage), findsOneWidget);
        const NavigationNotification(
          canHandlePop: false,
        ).dispatch(tester.element(find.byType(PageSearchPage)));
        await tester.pump();
        expect(frameworkHandlesBack, isTrue);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expectSection(tester, 'history', 2);

        router.go(AppRoutes.librarySearchPath('漫画'));
        await tester.pumpAndSettle();
        expect(find.byType(LibrarySearchPage), findsOneWidget);
        expect(frameworkHandlesBack, isTrue);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expectSection(tester, 'history', 2);
      } finally {
        await unmount(tester);
      }
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('手机底栏和桌面侧栏都能进入同一个全库搜页', (tester) async {
    try {
      await mount(tester);
      await tester.tap(find.byKey(const ValueKey('shelf-page-search')));
      await tester.pumpAndSettle();
      final search = find.byType(PageSearchPage);
      expect(search, findsOneWidget);
      expect(
        find.byKey(const ValueKey('page-search-text-filter')),
        findsOneWidget,
      );
      expect(find.byType(MobileGalleryBackButton), findsNothing);
      expect(
        GoRouterState.of(tester.element(search)).uri.path,
        AppRoutes.pageSearch,
      );
      router.pop();
      await tester.pumpAndSettle();
      expectSection(tester, 'all', 0);

      final returned = router.push<void>(AppRoutes.pageSearch);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: search,
          matching: find.byType(MobileGalleryBackButton),
        ),
      );
      await tester.pumpAndSettle();
      await returned;
      expectSection(tester, 'all', 0);

      tester.view.physicalSize = const Size(1200, 844);
      await tester.pumpAndSettle();
      final item = find.byKey(const ValueKey('desktop-nav-page-search'));
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.pageSearch,
      );
      expect(search, findsOneWidget);
      expect(
        tester.getSemantics(item).flagsCollection.isSelected,
        Tristate.isTrue,
      );

      router.go(AppRoutes.pageColors, extra: 0x00aabb);
      await tester.pumpAndSettle();
      final legacyColor = GoRouterState.of(tester.element(search)).uri;
      expect(legacyColor.path, AppRoutes.pageSearch);
      expect(legacyColor.queryParameters['rgb'], '00aabb');
      expect(find.byTooltip('图片颜色 #00AABB'), findsOneWidget);

      const phrase = '明天 & 雨停了？';
      router.go(
        Uri(
          path: AppRoutes.pageText,
          queryParameters: {'q': phrase},
        ).toString(),
        extra: 0x00aabb,
      );
      await tester.pumpAndSettle();
      final librarySearch = find.byType(LibrarySearchPage);
      final legacyText = GoRouterState.of(tester.element(librarySearch)).uri;
      expect(legacyText.path, AppRoutes.librarySearch);
      expect(legacyText.queryParameters['q'], phrase);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        phrase,
      );
      router.go(
        Uri(
          path: AppRoutes.pageSearch,
          queryParameters: {'q': phrase},
        ).toString(),
      );
      await tester.pumpAndSettle();
      expect(librarySearch, findsOneWidget);
      expect(
        GoRouterState.of(
          tester.element(librarySearch),
        ).uri.queryParameters['q'],
        phrase,
      );
      router.go(AppRoutes.pageSearchPath(rgb: 0x00aabb));
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      expect(find.byTooltip('图片颜色 #00AABB'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('page-search-text-filter')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('窄屏侧滑视口占满安全区，内容保留间距', (tester) async {
    try {
      await mount(tester);
      final viewport = tester.getRect(pager);
      expect(viewport.left, 0);
      expect(viewport.right, 390);
      expect(
        tester
            .getTopLeft(
              find.descendant(
                of: find.byKey(const ValueKey('shelf-section-all')),
                matching: find.byType(Text),
              ),
            )
            .dx,
        16,
      );

      final gesture = await tester.startGesture(tester.getCenter(pager));
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump();
      final collectionHeading = find.textContaining('我创建的');
      final incoming = tester.getTopLeft(collectionHeading).dx;
      // 目标页的内容可以进入原先 16dp 的裁剪范围。
      expect(incoming, greaterThan(viewport.right - 16));
      expect(incoming, lessThan(viewport.right));
      await gesture.moveBy(const Offset(-260, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expectSection(tester, 'collections', 1);
      expect(tester.getTopLeft(collectionHeading).dx, 16);
      await swipe(tester, -290);
      expect(tester.getTopLeft(find.text('0 条记录')).dx, 16);
      await swipe(tester, -290);
      expectSection(tester, 'history', 2);
      expect(find.text('文件夹'), findsNothing);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('窄屏三页跟手左右切换，同步标签和路由，合集卡片不抢横滑', (tester) async {
    try {
      await mount(tester);
      expectSection(tester, 'all', 0);
      // Content follows the finger before release, rather than changing only
      // after a swipe detector fires.
      final empty = find.text('书架为空');
      final originalX = tester.getTopLeft(empty).dx;
      final gesture = await tester.startGesture(tester.getCenter(pager));
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-80, 0));
      await tester.pump();
      expect(tester.getTopLeft(empty).dx, lessThan(originalX - 60));
      await gesture.moveBy(const Offset(-180, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expectSection(tester, 'collections', 1);

      final card = find.byKey(ValueKey('collection-$collectionId'));
      await tester.drag(card, const Offset(-290, 0));
      await tester.pumpAndSettle();
      expectSection(tester, 'history', 2);
      expect(find.text('删除收藏夹「测试合集」？'), findsNothing);
      expect(
        container
            .read(collectionsProvider)
            .requireValue
            .map((item) => item.collection.id),
        contains(collectionId),
      );

      container.read(privacyFolderUnlockedProvider.notifier).unlock();
      await swipe(tester, 290);
      expectSection(tester, 'collections', 1);
      expect(container.read(privacyFolderUnlockedProvider), isFalse);
      await swipe(tester, 290);
      expectSection(tester, 'all', 0);
      await swipe(tester, 290);
      expectSection(tester, 'all', 0);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('点击跨页、外部路由、子页返回和宽窄切换保持当前分区', (tester) async {
    try {
      await mount(tester);
      await tester.tap(find.byKey(const ValueKey('shelf-section-history')));
      await tester.pumpAndSettle();
      expectSection(tester, 'history', 2);
      router.go(AppRoutes.history);
      await tester.pumpAndSettle();
      expectSection(tester, 'history', 2);
      await swipe(tester, 290);
      expectSection(tester, 'collections', 1);
      await tester.tap(find.text('我的收藏').hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(ComicListPage), findsOneWidget);
      expect(router.canPop(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expectSection(tester, 'collections', 1);
      await tester.tap(find.byKey(const ValueKey('shelf-bookmarks')));
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkOverviewPage), findsOneWidget);
      expect(router.canPop(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expectSection(tester, 'collections', 1);
      await tester.tap(find.byKey(const ValueKey('mobile-nav-profile')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-settings')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mobile-nav-library')));
      await tester.pumpAndSettle();
      expectSection(tester, 'collections', 1);

      tester.view.physicalSize = const Size(651, 844);
      await tester.pumpAndSettle();
      expect(pager, findsNothing);
      final bookmarkNav = find.byKey(const ValueKey('desktop-nav-bookmarks'));
      await tester.tap(bookmarkNav);
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkOverviewPage), findsOneWidget);
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.bookmarks,
      );
      final collectionNav = bookmarkNav;
      expect(
        tester.getSemantics(collectionNav).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      router.go(AppRoutes.librarySection('folders'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(650, 844);
      await tester.pumpAndSettle();
      expect(pager, findsNothing);
      expect(find.text('管理目录'), findsOneWidget);
      await tester.tap(
        find
            .descendant(
              of: find.byType(AppBar),
              matching: find.byType(IconButton),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expectSection(tester, 'all', 0);
      // A narrow desktop window also accepts dragging with a mouse.
      await tester.drag(
        pager,
        const Offset(-480, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expectSection(tester, 'collections', 1);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('离开独立搜索页释放输入焦点，返回书架后仍可横滑', (tester) async {
    try {
      await mount(tester);
      await tester.tap(findForuiTooltip(tester, '搜索漫画'));
      await tester.pumpAndSettle();
      final search = find.byType(EditableText);
      final focus = tester.widget<EditableText>(search).focusNode;
      expect(focus.hasFocus, isTrue);
      router.go(AppRoutes.librarySection('history'));
      await tester.pumpAndSettle();
      expectSection(tester, 'history', 2);
      expect(focus.hasFocus, isFalse);
      await swipe(tester, 290);
      expectSection(tester, 'collections', 1);
      await swipe(tester, 290);
      expect(focus.hasFocus, isFalse);
      expectSection(tester, 'all', 0);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('桌面书架在子页之间恢复滚动，搜索只更新浮层', (tester) async {
    try {
      await mount(tester, books: 36);
      tester.view.physicalSize = const Size(1200, 844);
      await tester.pumpAndSettle();
      final scrollable = find
          .descendant(
            of: find.byType(LibraryShelf),
            matching: find.byType(Scrollable),
          )
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(240);
      await tester.pumpAndSettle();
      final offset = position.pixels;
      expect(offset, greaterThan(0));

      Future<void> openSection(String section) async {
        if (section == 'history' || section == 'all') {
          await tester.tap(
            find.byKey(
              ValueKey(
                section == 'history'
                    ? 'desktop-nav-history'
                    : 'desktop-nav-shelf',
              ),
            ),
          );
        } else {
          if (find
              .byKey(ValueKey('shelf-section-$section'))
              .evaluate()
              .isEmpty) {
            await tester.tap(find.byKey(const ValueKey('desktop-nav-shelf')));
            await tester.pumpAndSettle();
          }
          await tester.tap(find.byKey(ValueKey('shelf-section-$section')));
        }
        await tester.pumpAndSettle();
      }

      await openSection('history');
      await openSection('folders');
      await openSection('all');
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(offset, .01),
      );

      final search = find.byType(EditableText);
      const query = '漫画 1';
      final panel = find.byKey(const ValueKey('library-search-popup'));
      await tester.tap(search);
      await tester.enterText(search, query);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(position.pixels, closeTo(offset, .01));
      expect(find.byType(LibraryShelf), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('desktop-nav-history')));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      await openSection('all');
      expect(tester.widget<EditableText>(search).controller.text, isEmpty);
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(offset, .01),
      );
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('桌面收藏与合集左侧对齐顶栏，合集标题和编辑操作紧邻封面', (tester) async {
    try {
      await mount(tester, books: 1);
      final comic = await db.select(db.comics).getSingle();
      await container.read(comicRepositoryProvider).setFavorite(comic.id, true);
      await container
          .read(collectionRepositoryProvider)
          .addComic(collectionId, comic.id);
      for (final width in [840.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 844);
        for (final (path, title) in [
          (AppRoutes.favorites, '我的收藏'),
          (AppRoutes.collectionPath(collectionId), '测试合集'),
        ]) {
          router.go(path);
          await tester.pumpAndSettle();
          final left = tester
              .getTopLeft(
                find.descendant(
                  of: find.byKey(const ValueKey('desktop-toolbar')),
                  matching: find.byTooltip('返回'),
                ),
              )
              .dx;
          final page = find.byType(ComicListPage);
          Finder inside(Finder child) =>
              find.descendant(of: page, matching: child);
          await tester.tap(
            inside(find.byKey(const ValueKey('comic-list-display-options'))),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('comic-list-layout-list')),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            inside(find.byKey(const ValueKey('comic-list-display-options'))),
          );
          await tester.pumpAndSettle();
          final listRow = inside(find.byType(ComicContentRow));
          expect(tester.getTopLeft(listRow).dx, closeTo(left, .01));
          final titleRect = tester.getRect(inside(find.text(title)));
          final countRect = tester.getRect(inside(find.text('1 本漫画')));
          if (path == AppRoutes.favorites) {
            expect(titleRect.left, closeTo(left, .01));
            expect(countRect.left, closeTo(left, .01));
            expect(inside(find.byTooltip('编辑收藏夹名称')), findsNothing);
          } else {
            final cover = tester.getRect(
              inside(find.byType(CollectionArtwork)),
            );
            final edit = tester.getRect(inside(find.byTooltip('编辑收藏夹名称')));
            expect(cover.left, closeTo(left, .01));
            expect(cover.width, cover.height);
            expect(titleRect.left, greaterThan(cover.right));
            expect(countRect.left, titleRect.left);
            expect(edit.left, closeTo(titleRect.right, .01));
          }
        }
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('桌面顶栏只显示操作图标，渐变搜索框与按钮等高', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    try {
      await mount(tester, books: 2);
      tester.view.physicalSize = const Size(1200, 844);
      await tester.pumpAndSettle();
      final editable = find.byType(EditableText);
      final add = find.byKey(const ValueKey('add-comics'));
      final theme = findForuiTooltip(tester, '切换外观');
      final settings = find.byKey(const ValueKey('desktop-nav-settings'));
      final toolbar = find.byKey(const ValueKey('desktop-toolbar'));

      Rect searchBorder() =>
          tester.getRect(find.byKey(const ValueKey('desktop-search-box')));

      final searchBox = find.byKey(const ValueKey('desktop-search-box'));
      void expectGlyphs(IconData themeIcon) {
        for (final glyph in [
          AppIcons.chevronLeft,
          AppIcons.search,
          AppIcons.plus,
          themeIcon,
          AppIcons.settings,
        ]) {
          final icon = find.descendant(
            of: toolbar,
            matching: find.byIcon(glyph),
          );
          expect(icon, findsOneWidget);
          final bounds = tester.getRect(icon);
          expect(bounds.size, const Size.square(18));
          expect(bounds.center.dy, closeTo(searchBorder().center.dy, .01));
        }
      }

      final field = find.descendant(of: searchBox, matching: editable);
      final hint = find.descendant(
        of: searchBox,
        matching: find.text('搜索漫画或台词'),
      );
      final hintLeft = tester.getTopLeft(hint).dx;
      expect(field, findsOneWidget);
      for (final item in [
        find.text('添加漫画'),
        find.text('本地读者'),
        find.byType(CircleAvatar),
        find.byIcon(AppIcons.person),
      ]) {
        expect(find.descendant(of: toolbar, matching: item), findsNothing);
      }
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text('导入漫画文件'), findsOneWidget);
      final bottom = tester.getBottomLeft(add).dy;
      expect(
        tester.getTopLeft(find.text('导入漫画文件')).dy,
        inInclusiveRange(bottom, bottom + 64),
      );
      await tester.tapAt(const Offset(480, 680));
      await tester.pumpAndSettle();
      expect(find.text('导入漫画文件'), findsNothing);

      LinearGradient searchGradient() {
        final fill = find.descendant(
          of: searchBox,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is ShapeDecoration &&
                (widget.decoration as ShapeDecoration).gradient
                    is LinearGradient,
          ),
        );
        final decoration =
            tester.widget<DecoratedBox>(fill).decoration as ShapeDecoration;
        expect(decoration.shape, isA<StadiumBorder>());
        return decoration.gradient! as LinearGradient;
      }

      expect(
        tester.getCenter(theme).dx,
        lessThan(tester.getCenter(settings).dx),
      );
      expect(tester.getCenter(settings).dx, lessThan(tester.getCenter(add).dx));
      final lightGradient = searchGradient();
      final shelfBounds = searchBorder();
      router.go(AppRoutes.pageSearch);
      await tester.pumpAndSettle();
      expect(searchBorder(), shelfBounds);
      expect(tester.getTopLeft(hint).dx, closeTo(hintLeft, .01));
      router.go(AppRoutes.library);
      await tester.pumpAndSettle();
      for (final query in ['', '漫画']) {
        await tester.enterText(editable, query);
        await tester.pumpAndSettle();
        final search = searchBorder();
        expectGlyphs(AppIcons.moon);
        expect(searchGradient(), lightGradient);
        for (final action in [add, theme, settings]) {
          final bounds = tester.getRect(action);
          expect(search.height, closeTo(bounds.height, .01));
          expect(search.center.dy, closeTo(bounds.center.dy, .01));
        }
      }
      router.go(AppRoutes.settings);
      tester.view.physicalSize = const Size(800, 844);
      await tester.pumpAndSettle();
      await tester.tap(theme);
      await tester.pumpAndSettle();
      expectGlyphs(AppIcons.sun);
      expect(searchGradient(), isNot(lightGradient));

      final standardHeight = searchBorder().height;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      await tester.pumpAndSettle();
      final scaled = searchBorder();
      expect(scaled.height, greaterThan(standardHeight));
      expect(scaled.center.dy, closeTo(tester.getCenter(add).dy, .01));
      expectGlyphs(AppIcons.sun);
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('窄屏大字下可打开书签总览，退出独立搜索后恢复书架入口', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    try {
      await mount(tester);
      final entry = find.byKey(const ValueKey('shelf-bookmarks'));
      final label = find.descendant(of: entry, matching: find.text('书签'));
      for (final scale in [1.0, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        for (final width in [320.0, 390.0, 650.0]) {
          tester.view.physicalSize = Size(width, 844);
          await tester.pumpAndSettle();
          expect(entry.hitTestable(), findsOneWidget);
          expect(label.hitTestable(), findsOneWidget);
          final bounds = tester.getRect(entry);
          final labelBounds = tester.getRect(label);
          expect(bounds.left, greaterThanOrEqualTo(16));
          expect(bounds.right, lessThanOrEqualTo(width - 16));
          expect(bounds.contains(labelBounds.topLeft), isTrue);
          expect(labelBounds.bottom, lessThanOrEqualTo(bounds.bottom));
          expect(labelBounds.right, lessThanOrEqualTo(bounds.right));
          expect(tester.takeException(), isNull);

          await tester.tap(entry);
          await tester.pumpAndSettle();
          expect(find.byType(BookmarkOverviewPage), findsOneWidget);
          expect(router.canPop(), isTrue);
          router.pop();
          await tester.pumpAndSettle();
          expectSection(tester, 'all', 0);

          await tester.tap(findForuiTooltip(tester, '搜索漫画'));
          await tester.pumpAndSettle();
          expect(
            GoRouterState.of(
              tester.element(find.byType(LibrarySearchPage)),
            ).uri.path,
            AppRoutes.librarySearch,
          );
          expect(label.hitTestable(), findsNothing);
          expect(find.byType(EditableText).hitTestable(), findsOneWidget);
          router.pop();
          await tester.pumpAndSettle();
          expect(label.hitTestable(), findsOneWidget);
          expectSection(tester, 'all', 0);
        }
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('桌面续读条在顶部卡片滚出后横跨侧栏和书架，末排可完整滚出', (tester) async {
    try {
      await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: '上次阅读',
              sortKey: 'resume',
              sourcePath: '/test/resume',
              lastReadAt: Value(DateTime(2026, 1, 1)),
            ),
          );
      await mount(tester, books: 42);
      tester.view.physicalSize = const Size(1400, 800);
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('shelf-continue-reading'));
      final bar = find.byKey(const ValueKey('desktop-continue-reading'));
      final shelf = find.byType(LibraryShelf);
      final scrollable = find
          .descendant(of: shelf, matching: find.byType(Scrollable))
          .first;
      final viewport = tester.getRect(scrollable);
      final position = tester.state<ScrollableState>(scrollable).position;
      final cardEnd = tester.getBottomLeft(card).dy - viewport.top;
      expect(bar, findsNothing);
      position.jumpTo(cardEnd - 1);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      position.jumpTo(cardEnd + 1);
      await tester.pump();
      await tester.pump();
      final start = tester.getRect(bar);
      expect(tester.getRect(scrollable), viewport);
      expect(start.top, viewport.bottom);
      expect(start.width, viewport.right);
      expect(bar.hitTestable(), findsNothing);
      await tester.pump(const Duration(milliseconds: 60));
      final entering = tester.getRect(bar);
      expect(
        entering.top,
        inExclusiveRange(start.top - start.height, start.top),
      );
      expect(entering.width, start.width);
      expect(tester.getRect(scrollable), viewport);
      await tester.pumpAndSettle();
      final bounds = tester.getRect(bar);
      final sidebar = find.byKey(const ValueKey('desktop-sidebar'));
      expect(bounds, const Rect.fromLTWH(0, 732, 1400, 68));
      expect(tester.getBottomLeft(sidebar).dy, bounds.top);
      expect(tester.getBottomLeft(scrollable).dy, bounds.top);
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      final last = find
          .descendant(of: shelf, matching: find.byType(ComicGridCard))
          .last;
      expect(last.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(last).dy, lessThan(bounds.top));
      position.jumpTo(0);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final leaving = tester.getRect(bar);
      expect(leaving.top, inExclusiveRange(bounds.top, start.top));
      expect(leaving.width, start.width);
      expect(tester.getRect(scrollable), viewport);
      expect(bar.hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(bar, findsNothing);
      expect(tester.getRect(scrollable), viewport);
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });

  for (final (disabled, reduced) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets(
      'Android 书架详情与续读条入场（禁用窗口动画 $disabled，减少动态效果 $reduced）',
      (tester) async {
        try {
          capabilities = const MobileCapabilities();
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(
                disableAnimations: disabled,
                reduceMotion: reduced,
              );
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
          await db
              .into(db.comics)
              .insert(
                ComicsCompanion.insert(
                  title: '上次阅读',
                  sortKey: 'resume',
                  sourcePath: '/test/resume',
                  lastReadAt: Value(DateTime(2026, 1, 1)),
                ),
              );
          await mount(tester);
          final detail = find.byType(ComicDetailPage);
          final bar = find.byKey(const ValueKey('mobile-continue-reading'));
          expect(bar, findsNothing);
          await tester.tap(find.text('漫画详情'));
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          final left = tester.getTopLeft(detail).dx;
          final top = tester.getTopLeft(bar).dy;
          if (!reduced) {
            await tester.pump(const Duration(milliseconds: 50));
            expect(tester.getTopLeft(detail).dx, inExclusiveRange(0, left));
            expect(tester.getTopLeft(bar).dy, lessThan(top));
          }
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(detail).dx, closeTo(0, .01));
          final settled = tester.getTopLeft(bar).dy;
          if (reduced) {
            expect(left, closeTo(0, .01));
            expect(top, closeTo(settled, .01));
          } else {
            expect(left, inExclusiveRange(0, 390));
            expect(top, inExclusiveRange(settled, 844));
          }
          expect(await tester.binding.handlePopRoute(), isTrue);
          await tester.pump();
          // The shelf reports its header visibility after layout.
          await tester.pump();
          await tester.pump();
          if (!reduced) {
            await tester.pump(const Duration(milliseconds: 80));
            expect(tester.getTopLeft(detail).dx, inExclusiveRange(0, 390));
            expect(tester.getTopLeft(bar).dy, greaterThan(settled));
          }
          await tester.pumpAndSettle();
          expectSection(tester, 'all', 0);
          expect(bar, findsNothing);
        } finally {
          await unmount(tester);
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets('手机底部续读条跟随书架顶部卡片的可见范围与当前页面', (tester) async {
    try {
      await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: '上次阅读',
              sortKey: 'resume',
              sourcePath: '/test/resume',
              lastReadAt: Value(DateTime(2026, 1, 1)),
            ),
          );
      await mount(tester, books: 24);
      final card = find.byKey(const ValueKey('shelf-continue-reading'));
      final bar = find.byKey(const ValueKey('mobile-continue-reading'));
      final gradient = find.byKey(const ValueKey('mobile-continue-gradient'));
      final tabs = find.byKey(const ValueKey('mobile-tabs'));
      final initialTabs = tester.getRect(tabs);
      expect(gradient, findsNothing);
      final scrollable = find
          .descendant(
            of: find.byType(LibraryShelf),
            matching: find.byType(Scrollable),
          )
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      final cardEnd =
          tester.getBottomLeft(card).dy - tester.getTopLeft(scrollable).dy;
      expect(bar, findsNothing);

      Future<void> scrollTo(double offset) async {
        position.jumpTo(offset);
        await tester.pump(); // Measure the card after layout.
        await tester.pump(); // Apply the new visibility to the navigation bar.
      }

      double gradientOpacity() => tester
          .widget<Opacity>(
            find.ancestor(of: gradient, matching: find.byType(Opacity)).first,
          )
          .opacity;

      position.jumpTo(cardEnd - 2);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      final hiddenBottom = tester.getBottomLeft(scrollable).dy;
      await scrollTo(cardEnd + 2);
      expect(tester.getBottomLeft(scrollable).dy, hiddenBottom);
      final initialFloating = tester.getRect(bar);
      final backdrop = tester.getRect(gradient);
      await tester.pump(const Duration(milliseconds: 110));
      final rising = tester.getRect(bar);
      expect(rising.top, lessThan(initialFloating.top));
      expect(rising.width, greaterThan(initialFloating.width));
      expect(rising.center.dx, closeTo(initialFloating.center.dx, .01));
      expect(tester.getRect(gradient), backdrop);
      expect(bar, findsOneWidget);
      expect(gradient, findsOneWidget);
      expect(tester.getRect(tabs), initialTabs);
      final play = find.descendant(of: bar, matching: find.byTooltip('继续阅读'));
      expect(play.hitTestable(), findsOneWidget);
      final fadingIn = gradientOpacity();
      expect(fadingIn, allOf(greaterThan(0), lessThan(1)));
      expect(tester.getBottomLeft(scrollable).dy, closeTo(hiddenBottom, .01));

      await scrollTo(cardEnd - 2);
      expect(bar, findsOneWidget);
      expect(gradientOpacity(), closeTo(fadingIn, .001));
      expect(tester.getRect(bar), rising);
      expect(tester.getBottomLeft(scrollable).dy, closeTo(hiddenBottom, .01));
      expect(play, findsOneWidget);
      expect(play.hitTestable(), findsNothing);
      expect(
        find
            .byType(LibraryShelf)
            .hitTestable(
              at: FractionalOffset.fromOffsetAndRect(
                tester.getCenter(play),
                tester.getRect(find.byType(LibraryShelf)),
              ),
            ),
        findsNothing,
        reason: '收起时触摸浮条不能点开下面的书',
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(gradientOpacity(), allOf(greaterThan(0), lessThan(fadingIn)));
      final falling = tester.getRect(bar);
      expect(falling.top, greaterThan(rising.top));
      expect(falling.width, lessThan(rising.width));
      expect(tester.getRect(gradient), backdrop);
      await scrollTo(cardEnd + 2);
      expect(tester.getRect(bar), falling);
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.getTopLeft(bar).dy, lessThan(falling.top));
      expect(tester.getRect(tabs), initialTabs);
      await scrollTo(cardEnd - 2);
      expect(tester.getBottomLeft(scrollable).dy, closeTo(hiddenBottom, .01));
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(tester.getBottomLeft(scrollable).dy, hiddenBottom);
      expect(tester.getRect(tabs), initialTabs);
      expect(gradient, findsNothing);

      await scrollTo(cardEnd + 2);
      await tester.pumpAndSettle();
      expect(bar, findsOneWidget);
      final settled = tester.getRect(bar);
      expect(settled.top, lessThan(rising.top));
      expect(settled.width, greaterThan(rising.width));
      expect(gradientOpacity(), 1);
      expect(play.hitTestable(), findsOneWidget);
      final shownBottom = tester.getBottomLeft(scrollable).dy;
      expect(shownBottom, lessThan(hiddenBottom));
      expect(shownBottom, backdrop.bottom);

      final profile = find.byKey(const ValueKey('mobile-nav-profile'));
      final library = find.byKey(const ValueKey('mobile-nav-library'));
      await tester.tap(profile);
      await tester.pumpAndSettle();
      expect(bar, findsOneWidget);
      await tester.tap(library);
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(cardEnd + 2, .01));
      expect(bar, findsOneWidget);

      position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);

      for (final (tab, page) in [
        ('shelf-page-search', PageSearchPage),
        ('shelf-bookmarks', BookmarkOverviewPage),
      ]) {
        await tester.tap(find.byKey(ValueKey(tab)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        final gallery = find.byType(page);
        final galleryHeight = tester.getSize(gallery).height;
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(tester.getSize(gallery).height, galleryHeight);
        }
        await tester.pumpAndSettle();
        expect(bar, findsOneWidget);
        await tester.tap(library);
        await tester.pumpAndSettle();
        expect(bar, findsNothing);
      }

      await swipe(tester, -290);
      expectSection(tester, 'collections', 1);
      expect(bar, findsOneWidget);
      await swipe(tester, 290);
      expectSection(tester, 'all', 0);
      expect(bar, findsNothing);
      await tester.tap(profile);
      await tester.pumpAndSettle();
      expect(bar, findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expectSection(tester, 'all', 0);
      expect(bar, findsNothing);

      await scrollTo(cardEnd + 2);
      await tester.pump(const Duration(milliseconds: 50));
      expect(gradientOpacity(), inExclusiveRange(0, 1));
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(
            disableAnimations: true,
            reduceMotion: true,
          );
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      expect(gradientOpacity(), 1);
      expect(tester.getRect(bar), settled);
      await scrollTo(0);
      expect(bar, findsNothing);
      await scrollTo(cardEnd + 2);
      expect(tester.getRect(bar), settled);
      await scrollTo(0);

      final settings = container.read(librarySettingsProvider.notifier);
      settings.setSearch('没有匹配的漫画');
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(bar, findsOneWidget);
      settings.setSearch(null);
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(bar, findsNothing);

      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('竖向滚动与长按整理保留，切换分区后恢复书架滚动位置', (tester) async {
    try {
      await mount(tester, books: 36);
      final shelf = find.byType(LibraryShelf);
      final scrollable = find
          .descendant(of: shelf, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      await tester.drag(shelf, const Offset(0, -360));
      await tester.pumpAndSettle();
      expectSection(tester, 'all', 0);
      expect(position.pixels, greaterThan(100));
      final savedOffset = position.pixels;
      await tester.tap(find.byKey(const ValueKey('shelf-open-search')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '漫画 1');
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(savedOffset, .01),
      );
      await swipe(tester, -290);
      expectSection(tester, 'collections', 1);
      await swipe(tester, 290);
      expectSection(tester, 'all', 0);
      expect(
        tester.state<ScrollableState>(scrollable).position,
        same(position),
      );
      expect(position.pixels, closeTo(savedOffset, .01));

      position.jumpTo(0);
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('shelf-book-ungrouped-1'));
      final gesture = await tester.startGesture(tester.getCenter(first));
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.up();
      await tester.pumpAndSettle();
      expectSection(tester, 'all', 0);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('书架侧滑中落下第二指可缩放封面，松手后仍停在书架', (tester) async {
    final binding = tester.binding;
    final previousResampling = binding.resamplingEnabled;
    final previousOffset = binding.samplingOffset;
    try {
      await mount(tester, books: 20);
      binding.resamplingEnabled = true;
      binding.samplingOffset = const Duration(milliseconds: -8);
      final shelf = find.byType(LibraryShelf);
      final pageController = tester.widget<PageView>(pager).controller!;
      final center = tester.getCenter(shelf);
      // Flutter resamples each touch contact under its own device identifier.
      TestGesture finger(int id) => TestGesture(
        dispatcher: tester.sendEventToBinding,
        pointer: id,
        device: id,
      );
      final first = finger(101);
      final second = finger(102);
      await first.down(center - const Offset(30, 0));
      await first.moveBy(const Offset(-44, 0));
      await first.moveBy(const Offset(-36, 0));
      await tester.pump();
      expect(pageController.page, inExclusiveRange(0, .5));
      final scrollBeforePinch = pageController.offset;

      await second.down(center + const Offset(50, 0));
      await first.moveBy(const Offset(-35, -10));
      await second.moveBy(const Offset(35, 10));
      await tester.pump();
      final scale = tester.widget<LibraryShelf>(shelf).thumbnailScale;
      expect(scale, greaterThan(1.25));
      expect(pageController.offset, scrollBeforePinch);
      final storage = container.read(localStorageProvider);
      expect(
        storage.getDouble(LibraryStorageKeys.libraryThumbnailScale),
        isNull,
      );

      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      expectSection(tester, 'all', 0);
      expect(
        storage.getDouble(LibraryStorageKeys.libraryThumbnailScale),
        scale,
      );
      await swipe(tester, -290);
      expectSection(tester, 'collections', 1);
    } finally {
      binding.resamplingEnabled = previousResampling;
      binding.samplingOffset = previousOffset;
      if (!previousResampling) {
        binding.handlePointerEvent(const PointerRemovedEvent(pointer: 99));
      }
      await unmount(tester);
    }
  });
}
