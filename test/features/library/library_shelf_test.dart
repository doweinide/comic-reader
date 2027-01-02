import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/shells/shell_canvas.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/repositories/collection_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_list_item.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_shelf_order.dart';
import 'package:flutter_starter/features/library/presentation/widgets/library_shelf.dart';
import 'package:flutter_starter/features/library/presentation/widgets/reorderable_shelf.dart';
import 'package:flutter_starter/features/library/presentation/pages/library_page.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart'
    show ensureMissingThumbnailsProvider;
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_content_row.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  late AppDatabase db;
  late ComicRepositoryImpl comics;
  late CollectionRepositoryImpl collections;
  late LocalStorage storage;
  late List<ComicListItem> items;
  late int firstGroup;
  late int emptyGroup;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final local = LibraryLocalDataSource(db);
    comics = ComicRepositoryImpl(local);
    collections = CollectionRepositoryImpl(local);
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
    items = [];
    for (var i = 0; i < 3; i++) {
      final comic = (await comics.saveComic(
        Comic(
          id: 0,
          title: '漫画$i',
          sortKey: '$i',
          sourcePath: '/library/book$i',
        ),
      )).dataOrNull!;
      items.add(ComicListItem(comic: comic, chapterCount: 1));
    }
    firstGroup = (await collections.createCollection('正在阅读')).dataOrNull!.id;
    emptyGroup = (await collections.createCollection('待读')).dataOrNull!.id;
    await collections.addComic(firstGroup, items[0].comic.id);
    await collections.addComic(firstGroup, items[1].comic.id);
    container = null;
  });

  tearDown(() async {
    container?.dispose();
    await db.close();
  });

  Finder book(int index, {String? scope}) => find.byKey(
    ValueKey(
      'shelf-book-${scope ?? 'collection_$firstGroup'}-${items[index].comic.id}',
    ),
  );

  Future<void> frames(WidgetTester tester, [int count = 8]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> mount(
    WidgetTester tester, {
    bool list = false,
    bool flat = false,
    double horizontalPadding = 0,
    void Function(int, String)? onOpenCollection,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(storage),
        collectionRepositoryProvider.overrideWithValue(collections),
        comicRepositoryProvider.overrideWithValue(comics),
      ],
    );
    if (list) {
      await container!
          .read(librarySettingsProvider.notifier)
          .setView(LibraryViewMode.list);
    }
    if (flat) {
      await container!.read(librarySettingsProvider.notifier).setGrouped(false);
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container!,
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: Consumer(
                builder: (context, ref, _) {
                  Widget card(ComicListItem item) => ColoredBox(
                    color: Colors.blueGrey,
                    child: SizedBox.expand(
                      child: Center(child: Text(item.comic.title)),
                    ),
                  );
                  return LibraryShelf(
                    items: items,
                    settings: ref.watch(librarySettingsProvider),
                    cardBuilder: card,
                    tileBuilder: (item, index) => card(item),
                    horizontalPadding: horizontalPadding,
                    onOpenCollection: onOpenCollection,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await frames(tester);
  }

  Future<GoRouter> mountActual(
    WidgetTester tester, {
    double width = 1000,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(storage),
        collectionRepositoryProvider.overrideWithValue(collections),
        comicRepositoryProvider.overrideWithValue(comics),
        ensureMissingThumbnailsProvider.overrideWith((ref) async {}),
        comicThumbnailProvider.overrideWith((ref, id) async => null),
        missingComicSourcesProvider.overrideWith(
          (ref) => Stream.value(<int>{}),
        ),
      ],
    );
    final router = GoRouter(
      initialLocation: '/library',
      routes: [
        GoRoute(
          path: '/library',
          builder: (context, state) =>
              const ShellPageSurface(child: LibraryPage()),
        ),
        GoRoute(
          path: '/comic/:id',
          builder: (context, state) => const Scaffold(body: Text('漫画详情')),
        ),
        GoRoute(
          path: '/reader/:id',
          builder: (context, state) =>
              Scaffold(body: Text('阅读器 ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container!,
        child: MaterialApp.router(
          builder: withForuiTheme,
          routerConfig: router,
        ),
      ),
    );
    await frames(tester);
    return router;
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 120));
  }

  testWidgets(
    '桌面拖选书架书名可以复制，封面顺序和当前页面保持稳定',
    (tester) async {
      final router = await mountActual(tester);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        },
      );
      try {
        final title = find
            .descendant(
              of: book(0),
              matching: find.text('漫画0', findRichText: true),
            )
            .first;
        final rect = tester.getRect(title);
        final mouse = await tester.startGesture(
          rect.centerLeft + const Offset(1, 0),
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveBy(const Offset(22, 0));
        await mouse.moveTo(rect.centerRight);
        await mouse.up();
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pump();
        await frames(tester);
        expect(copied, '漫画0');
        final rightClick = await tester.startGesture(
          rect.center,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await tester.pump(kPressTimeout * 2);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
        await rightClick.up();
        await frames(tester);
        expect(find.text('复制书名'), findsOneWidget);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
        expect(container!.read(libraryShelfOrderProvider), isEmpty);
        expect(router.routeInformationProvider.value.uri.path, '/library');
      } finally {
        await unmount(tester);
        router.dispose();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    '手机长按书名超过浮框阈值仍可选择并复制文字',
    (tester) async {
      await (db.update(db.comics)
            ..where((row) => row.id.equals(items.first.comic.id)))
          .write(const ComicsCompanion(title: Value('Comic Title')));
      final router = await mountActual(tester, width: 390);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        },
      );
      try {
        final title = find.descendant(
          of: book(0),
          matching: find.text('Comic Title', findRichText: true),
        );
        final rect = tester.getRect(title);
        final finger = await tester.startGesture(
          rect.centerLeft + const Offset(4, 0),
        );
        await tester.pump(const Duration(milliseconds: 1600));
        await finger.up();
        await tester.pump();
        final selection = tester.state<SelectableRegionState>(
          find.ancestor(of: title, matching: find.byType(SelectableRegion)),
        );
        selection.contextMenuButtonItems
            .singleWhere((item) => item.type == ContextMenuButtonType.copy)
            .onPressed!();
        await tester.pump();
        expect(copied, 'Comic');
        expect(find.text('复制书名'), findsNothing);
        expect(router.routeInformationProvider.value.uri.path, '/library');
      } finally {
        await unmount(tester);
        router.dispose();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('宽窄书架三种布局对齐分区、工具栏和已读未读进度条', (tester) async {
    final id = items.first.comic.id;
    final chapter = await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: id,
            title: '第一章',
            path: '/library/book0/chapter',
            sortKey: '01',
            pageCount: const Value(20),
          ),
        );
    await LibraryLocalDataSource(
      db,
    ).saveProgress(ReadingProgress(comicId: id, chapterId: chapter, page: 4));
    final router = await mountActual(tester);
    try {
      for (final width in [1000.0, 390.0]) {
        tester.view.physicalSize = Size(width, 1000);
        for (final mode in LibraryViewMode.values) {
          await container!.read(librarySettingsProvider.notifier).setView(mode);
          await frames(tester);
          final readBar = find.descendant(
            of: book(0),
            matching: find.byType(LinearProgressIndicator),
          );
          final unreadBar = find.descendant(
            of: book(1),
            matching: find.byType(LinearProgressIndicator),
          );
          expect(tester.widget<LinearProgressIndicator>(readBar).value, .25);
          expect(tester.widget<LinearProgressIndicator>(unreadBar).value, 0);
          expect(
            tester.getSize(unreadBar).width,
            closeTo(tester.getSize(readBar).width, .01),
          );
          final tab = find.descendant(
            of: find.byKey(const ValueKey('shelf-section-all')),
            matching: find.byType(Text),
          );
          final left = tester.getTopLeft(find.text('本地书库')).dx;
          expect(tester.getTopLeft(tab).dx, closeTo(left, .01));
          expect(
            tester
                .getTopLeft(
                  find.byKey(const ValueKey('shelf-continue-reading')),
                )
                .dx,
            closeTo(left, .01),
          );
          if (width == 390) {
            double centerX(String key) =>
                tester.getCenter(find.byKey(ValueKey(key))).dx;
            expect(
              centerX('shelf-ai-organization'),
              centerX('shelf-open-search'),
            );
            expect(centerX('shelf-display-options'), centerX('add-comics'));
            final sort = find.byWidgetPredicate(
              (widget) =>
                  widget is Icon &&
                  {
                    AppIcons.manualOrder,
                    AppIcons.sortAscending,
                    AppIcons.sortDescending,
                  }.contains(widget.icon),
            );
            expect(tester.getCenter(sort).dx, centerX('add-comics'));
            if (mode == LibraryViewMode.list) {
              final heart = find.descendant(
                of: book(0),
                matching: find.byType(AppHeartIcon),
              );
              expect(tester.getCenter(heart).dx, centerX('add-comics'));
            }
          }
          expect(
            find.descendant(of: book(0), matching: find.text('25%')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      }
    } finally {
      await unmount(tester);
      router.dispose();
    }
  });

  testWidgets('书架只为可见范围和前后相邻一屏请求封面', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 600);
    addTearDown(tester.view.reset);
    final requested = <int>{};
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          comicThumbnailProvider.overrideWith((ref, id) async {
            requested.add(id);
            return null;
          }),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: ReorderableShelf.flat(
              scope: 'covers',
              ids: List.generate(100, (i) => i),
              view: LibraryViewMode.list,
              itemBuilder: (id, _) =>
                  ComicCover(comicId: id, showMissingSourceBadge: false),
              onReorder: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The visible window holds nine rows. The next screen is ready to paint.
    expect(requested, contains(15));
    expect(requested, isNot(contains(25)));

    requested.clear();
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(30 * 67);
    await tester.pumpAndSettle();
    expect(requested, containsAll([24, 35, 45]));
    expect(requested, isNot(contains(60)));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('桌面窗口变宽或变窄时封面直接对齐新网格', (tester) async {
    await mount(tester, flat: true);
    final tile = book(1, scope: 'all');
    var previous = tester.getTopLeft(tile);
    for (final size in [const Size(1140, 720), const Size(905, 610)]) {
      tester.view.physicalSize = size;
      await tester.pump();
      final firstFrame = tester.getTopLeft(tile);
      await tester.pump(const Duration(milliseconds: 300));
      expect(firstFrame, tester.getTopLeft(tile));
      expect(firstFrame.dx, isNot(previous.dx));
      previous = firstFrame;
      expect(tester.takeException(), isNull);
    }
    await unmount(tester);
  });

  Future<TestGesture> startMouse(WidgetTester tester, Finder finder) async {
    final gesture = await tester.startGesture(
      tester.getCenter(finder),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    return gesture;
  }

  testWidgets('切页取消正在拖动的漫画，后续切页复用书架卡片', (tester) async {
    var builds = 0;
    var drops = 0;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: Scaffold(
          body: ReorderableShelf.flat(
            scope: 'books',
            ids: const [1, 2, 3],
            view: LibraryViewMode.list,
            itemBuilder: (id, _) {
              builds++;
              return Text('漫画 $id');
            },
            onReorder: (_) async {
              drops++;
            },
          ),
        ),
      ),
    );
    void coverShelf() => navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold()),
    );
    final drag = await startMouse(
      tester,
      find.byKey(const ValueKey('shelf-book-books-1')),
    );
    await drag.moveTo(
      tester.getCenter(find.byKey(const ValueKey('shelf-book-books-2'))),
    );
    await tester.pump();
    final placeholder = find.byWidgetPredicate(
      (widget) => widget is Opacity && widget.opacity == 0.2,
      skipOffstage: false,
    );
    expect(placeholder, findsOneWidget);
    coverShelf();
    await tester.pumpAndSettle();
    expect(placeholder, findsNothing);
    await drag.up();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(drops, 0);

    final before = builds;
    coverShelf();
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(builds, before);
  });

  Future<Map<int, Set<int>>> memberships(WidgetTester tester) async {
    Map<int, Set<int>>? value;
    await tester.runAsync(
      () async => value = await collections.watchMemberships().first,
    );
    return value!;
  }

  testWidgets('书架空组的查看全部贴齐右侧并保留文字内距', (tester) async {
    (int, String)? opened;
    await mount(tester, onOpenCollection: (id, name) => opened = (id, name));
    try {
      final header = find.byKey(ValueKey('shelf-group-collection_$emptyGroup'));
      final empty = find.byKey(ValueKey('shelf-empty-collection_$emptyGroup'));
      final button = find.descendant(
        of: header,
        matching: find.byType(UiButton),
      );
      final label = find.descendant(of: button, matching: find.text('查看全部'));
      final headerRect = tester.getRect(header);
      final buttonRect = tester.getRect(button);

      expect(tester.getRect(empty).width, headerRect.width);
      expect(headerRect.right - buttonRect.right, inInclusiveRange(8, 16));
      expect(
        tester.getRect(label).left - buttonRect.left,
        greaterThanOrEqualTo(8),
      );

      await tester.tap(button);
      await frames(tester, 3);
      expect(opened, (emptyGroup, '待读'));
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('书架视口占满宽度，内容两侧保留内边距', (tester) async {
    await mount(tester, horizontalPadding: 30);
    try {
      final viewport = tester.getRect(find.byType(CustomScrollView));
      final header = tester.getRect(
        find.byKey(ValueKey('shelf-group-collection_$firstGroup')),
      );
      expect(viewport.left, 20);
      expect(viewport.right, 980);
      expect(header.left - viewport.left, 30);
      expect(viewport.right - header.right, 30);
      expect(tester.getRect(book(0)).left, header.left);
    } finally {
      await unmount(tester);
    }
  });

  for (final view in LibraryViewMode.values) {
    testWidgets('实际书架 ${view.name} 布局可长按拖动，收藏浮窗不抢手势', (tester) async {
      final router = await mountActual(tester);
      try {
        final display = find.byKey(const ValueKey('shelf-display-options'));
        await tester.tap(display);
        await frames(tester);
        await tester.tap(find.byKey(ValueKey('shelf-layout-${view.name}')));
        await frames(tester);
        await tester.tap(display);
        await frames(tester);
        expect(container!.read(librarySettingsProvider).view, view);
        final target = tester.getCenter(book(1));
        final gesture = await tester.startGesture(tester.getCenter(book(0)));
        await tester.pump(const Duration(milliseconds: 400));
        await gesture.moveTo(target);
        await tester.pump();
        await gesture.moveBy(const Offset(1, 0));
        await frames(tester);
        await gesture.up();
        await frames(tester);
        expect(
          container!.read(libraryShelfOrderProvider)['collection_$firstGroup'],
          [items[1].comic.id, items[0].comic.id],
        );
        if (view == LibraryViewMode.list) {
          final first = find.descendant(
            of: book(1),
            matching: find.byType(ComicContentRow),
          );
          final second = find.descendant(
            of: book(0),
            matching: find.byType(ComicContentRow),
          );
          expect(tester.widget<ComicContentRow>(first).index, 0);
          expect(tester.widget<ComicContentRow>(second).index, 1);
        }
        expect(find.text('取消喜欢'), findsNothing);
        expect(router.routeInformationProvider.value.uri.path, '/library');
      } finally {
        await unmount(tester);
        router.dispose();
      }
    });

    testWidgets('手机书架 ${view.name} 布局原地长按 1.5 秒打开操作菜单', (tester) async {
      final router = await mountActual(tester);
      try {
        tester.view.physicalSize = const Size(390, 900);
        await container!.read(librarySettingsProvider.notifier).setView(view);
        await frames(tester);

        final cover = find.descendant(
          of: book(0),
          matching: find.byType(ComicCover),
        );
        final gesture = await tester.startGesture(tester.getCenter(cover));
        await tester.pump(const Duration(milliseconds: 1499));
        expect(find.text('取消喜欢'), findsNothing);

        await tester.pump(const Duration(milliseconds: 1));
        await frames(tester);
        expect(find.text('取消喜欢'), findsOneWidget);
        expect(find.text('加入收藏夹'), findsOneWidget);

        await gesture.moveTo(tester.getCenter(book(1)));
        await gesture.up();
        await frames(tester);
        expect(find.text('取消喜欢'), findsOneWidget);
        expect(container!.read(libraryShelfOrderProvider), isEmpty);
        expect(router.routeInformationProvider.value.uri.path, '/library');
      } finally {
        await unmount(tester);
        router.dispose();
      }
    });
  }

  testWidgets('手机书架在移动、抬手或多指触摸后取消未满时的长按', (tester) async {
    final router = await mountActual(tester);
    try {
      tester.view.physicalSize = const Size(390, 900);
      await frames(tester);

      final moving = await tester.startGesture(tester.getCenter(book(0)));
      await moving.moveBy(const Offset(0, -12));
      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.text('取消喜欢'), findsNothing);
      await moving.up();

      final released = await tester.startGesture(tester.getCenter(book(0)));
      await tester.pump(const Duration(milliseconds: 1000));
      await released.up();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('取消喜欢'), findsNothing);

      final first = await tester.startGesture(tester.getCenter(book(0)));
      final second = await tester.startGesture(tester.getCenter(book(1)));
      await tester.pump(const Duration(milliseconds: 1000));
      await second.up();
      await tester.pump(const Duration(milliseconds: 600));
      await first.up();
      await frames(tester);
      expect(find.text('取消喜欢'), findsNothing);
      expect(container!.read(libraryShelfOrderProvider), isEmpty);
      expect(router.routeInformationProvider.value.uri.path, '/library');
    } finally {
      await unmount(tester);
      router.dispose();
    }
  });

  testWidgets('启用触摸重采样时书架长按在指尖位置结束拖动', (tester) async {
    final router = await mountActual(tester);
    final binding = tester.binding;
    final previousResampling = binding.resamplingEnabled;
    final cancelledPositions = <Offset>[];
    void onPointerEvent(PointerEvent event) {
      if (event is PointerCancelEvent) cancelledPositions.add(event.position);
    }

    binding.resamplingEnabled = true;
    binding.pointerRouter.addGlobalRoute(onPointerEvent);
    try {
      final point = tester.getCenter(book(0));
      final gesture = await tester.startGesture(point);
      await tester.pump(const Duration(milliseconds: 1500));
      await frames(tester);
      expect(find.text('取消喜欢'), findsOneWidget);
      expect(cancelledPositions, [point]);

      await gesture.up();
      await frames(tester);
      expect(container!.read(libraryShelfOrderProvider), isEmpty);
    } finally {
      binding.pointerRouter.removeGlobalRoute(onPointerEvent);
      binding.resamplingEnabled = previousResampling;
      await unmount(tester);
      router.dispose();
    }
  });

  testWidgets('首页兼容已保存的列表，新选布局独立于分组并按窗口宽度调整封面大小', (tester) async {
    await storage.setString(LibraryStorageKeys.libraryViewMode, 'list');
    final router = await mountActual(tester);
    final display = find.byKey(const ValueKey('shelf-display-options'));
    Future<void> select(LibraryViewMode view) async {
      await tester.tap(display);
      await frames(tester);
      await tester.tap(
        find.byKey(ValueKey('shelf-layout-${view.name}')).hitTestable(),
      );
      await frames(tester);
      await tester.tap(display);
      await frames(tester);
      expect(container!.read(librarySettingsProvider).view, view);
      expect(storage.getString(LibraryStorageKeys.libraryViewMode), view.name);
    }

    try {
      expect(
        container!.read(librarySettingsProvider).view,
        LibraryViewMode.list,
      );
      expect(find.byType(ComicContentRow), findsWidgets);
      final cover = find.descendant(
        of: book(0),
        matching: find.byType(ComicCover),
      );
      expect(tester.getSize(cover), const Size.square(40));
      await tester.tap(display);
      await frames(tester);
      await tester.tap(find.byTooltip('放大缩略图'));
      await frames(tester);
      expect(tester.getSize(cover), const Size.square(50));
      expect(storage.getDouble(LibraryStorageKeys.libraryThumbnailScale), 1.25);
      await tester.tap(find.byTooltip('缩小缩略图'));
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('shelf-grouping-toggle')));
      await frames(tester);
      await tester.tap(display);
      await frames(tester);
      for (final width in [1000.0, 320.0]) {
        tester.view.physicalSize = Size(width, 900);
        await frames(tester);
        await select(LibraryViewMode.grid);
        final tile = book(0, scope: 'all');
        final normal = tester.getSize(tile);
        await select(LibraryViewMode.compact);
        final compact = tester.getSize(tile);
        expect(compact.width, lessThan(normal.width));
        expect(compact.height, lessThan(normal.height));
        expect(container!.read(librarySettingsProvider).grouped, isFalse);
        expect(find.byType(ComicContentRow), findsNothing);
        expect(tester.takeException(), isNull);
      }
      await select(LibraryViewMode.grid);
      final tile = book(0, scope: 'all');
      final gridWidth = tester.getSize(tile).width;
      await tester.tap(display);
      await frames(tester);
      await tester.tap(find.byTooltip('缩小缩略图'));
      await frames(tester);
      expect(tester.getSize(tile).width, lessThan(gridWidth));
      expect(storage.getDouble(LibraryStorageKeys.libraryThumbnailScale), .75);
      await tester.tap(display);
      await frames(tester);
      await select(LibraryViewMode.compact);
      container!.invalidate(librarySettingsProvider);
      await frames(tester);
      final restored = container!.read(librarySettingsProvider);
      expect(restored.view, LibraryViewMode.compact);
      expect(restored.grouped, isFalse);
    } finally {
      await unmount(tester);
      router.dispose();
    }
  });

  testWidgets('窄屏书架缩略图大小变化时，即使列数相同也会改变封面宽度', (tester) async {
    await storage.setString(LibraryStorageKeys.libraryViewMode, 'grid');
    await storage.setDouble(LibraryStorageKeys.libraryThumbnailScale, 1.25);
    final router = await mountActual(tester);
    try {
      tester.view.physicalSize = const Size(390, 900);
      await frames(tester);
      final first = book(0);
      final second = book(1);
      final width = tester.getSize(first).width;
      expect(tester.getTopLeft(second).dy, tester.getTopLeft(first).dy);
      await tester.tap(find.byKey(const ValueKey('shelf-display-options')));
      await frames(tester);
      await tester.tap(find.byTooltip('放大缩略图'));
      await frames(tester);
      expect(storage.getDouble(LibraryStorageKeys.libraryThumbnailScale), 1.5);
      expect(tester.getTopLeft(second).dy, tester.getTopLeft(first).dy);
      expect(tester.getSize(first).width, closeTo(width * 1.2, .1));
    } finally {
      await unmount(tester);
      router.dispose();
    }
  });

  testWidgets('书架自动填满宽度保留分组间距，新扩展的封面区域可拖入换位', (tester) async {
    await storage.setString(LibraryStorageKeys.libraryViewMode, 'grid');
    await storage.setDouble(LibraryStorageKeys.libraryThumbnailScale, 1.25);
    final router = await mountActual(tester);
    try {
      tester.view.physicalSize = const Size(390, 900);
      await frames(tester);
      final first = book(0);
      final second = book(1);
      final before = tester.getRect(first);
      final secondBefore = tester.getRect(second);
      final gap = secondBefore.left - before.right;
      final display = find.byKey(const ValueKey('shelf-display-options'));
      await tester.tap(display);
      await frames(tester);
      await tester.tap(find.byKey(const ValueKey('shelf-fit-width-toggle')));
      await frames(tester);
      await tester.tap(display);
      await frames(tester);

      final fitted = tester.getRect(first);
      final secondFitted = tester.getRect(second);
      expect(fitted.width, greaterThan(before.width));
      expect(secondFitted.left - fitted.right, closeTo(gap, .001));
      expect(secondFitted.right, closeTo(390 - fitted.left, .001));
      expect(tester.getSize(book(2, scope: 'ungrouped')).width, fitted.width);
      final target = Offset(secondFitted.right - 4, secondFitted.center.dy);
      expect(target.dx, greaterThan(secondBefore.right));
      final gesture = await startMouse(tester, first);
      await gesture.moveTo(target);
      await gesture.moveBy(const Offset(1, 0));
      await frames(tester);
      await gesture.up();
      await frames(tester);
      expect(
        container!.read(libraryShelfOrderProvider)['collection_$firstGroup'],
        [items[1].comic.id, items[0].comic.id],
      );
    } finally {
      await unmount(tester);
      router.dispose();
    }
  });

  testWidgets('实际卡片保留右键、收藏按钮和点击详情', (tester) async {
    final router = await mountActual(tester);
    try {
      final mouse = await tester.startGesture(
        tester.getCenter(book(0)),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await mouse.up();
      await frames(tester);
      expect(find.text('取消喜欢'), findsOneWidget);
      await tester.tapAt(const Offset(950, 900));
      await frames(tester);
      final heart = find.descendant(
        of: book(0),
        matching: find.byType(AppHeartIcon),
      );
      await tester.tap(heart);
      await frames(tester);
      expect(find.text('收藏到分类'), findsOneWidget);
      await tester.tap(find.text('喜欢').last);
      await frames(tester);
      final comic = (await comics.getComic(items[0].comic.id)).dataOrNull!;
      expect(comic.favorite, isTrue);
      await tester.tap(
        find.descendant(
          of: book(1),
          matching: find.text(items[1].comic.displayTitle),
        ),
      );
      await frames(tester);
      expect(find.text('漫画详情'), findsOneWidget);
    } finally {
      await unmount(tester);
      router.dispose();
    }
  });

  testWidgets('默认按集合显示，空组及未分组可投放', (tester) async {
    await mount(tester);
    try {
      expect(find.text('正在阅读'), findsOneWidget);
      expect(find.text('待读'), findsOneWidget);
      expect(find.text('未分组'), findsOneWidget);
      expect(
        find.byKey(ValueKey('shelf-empty-collection_$emptyGroup')),
        findsOneWidget,
      );
      expect(book(0), findsOneWidget);
      expect(book(2, scope: 'ungrouped'), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  for (final width in [320.0, 840.0]) {
    testWidgets('实际列表在 ${width.toInt()}dp 保留独立收藏与详情点击区域', (tester) async {
      final router = await mountActual(tester);
      try {
        tester.view.physicalSize = Size(width, 800);
        await container!
            .read(librarySettingsProvider.notifier)
            .setView(LibraryViewMode.list);
        await frames(tester);
        final row = book(0);
        final favorite = find.ancestor(
          of: find.descendant(of: row, matching: find.byType(AppHeartIcon)),
          matching: find.byType(UiIconButton),
        );
        final title = find.descendant(
          of: row,
          matching: find.text(items[0].comic.title),
        );
        final rowBounds = tester.getRect(row);
        final favoriteBounds = tester.getRect(favorite);
        final titleBounds = tester.getRect(title);
        expect(rowBounds.contains(favoriteBounds.topLeft), isTrue);
        expect(rowBounds.contains(favoriteBounds.bottomRight), isTrue);
        expect(rowBounds.contains(titleBounds.bottomRight), isTrue);
        expect(favoriteBounds.overlaps(titleBounds), isFalse);
        expect(tester.takeException(), isNull);

        // 按收藏按钮边缘，验证留白仍属于收藏操作，不能穿透到详情。
        await tester.tapAt(
          Offset(favoriteBounds.left + 2, favoriteBounds.center.dy),
        );
        await frames(tester);
        expect(find.text('收藏到分类'), findsOneWidget);
        expect(router.routeInformationProvider.value.uri.path, '/library');
        await tester.tap(find.text('喜欢').last);
        await frames(tester);
        expect(
          (await comics.getComic(items[0].comic.id)).dataOrNull!.favorite,
          isTrue,
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(title));
        await frames(tester);
        await tester.tap(
          find.descendant(of: row, matching: find.byTooltip('开始阅读')),
        );
        await frames(tester);
        if (width == 320) {
          expect(router.state.extra, AppRouteOrigin.quickRead);
          expect(find.text('漫画详情'), findsOneWidget);
        } else {
          expect(find.text('阅读器 ${items[0].comic.id}'), findsOneWidget);
        }
        await mouse.removePointer();
        router.pop();
        await tester.pumpAndSettle();
        await tester.tap(title.hitTestable());
        await frames(tester);
        expect(find.text('漫画详情'), findsOneWidget);
      } finally {
        await unmount(tester);
        router.dispose();
      }
    });
  }

  testWidgets('鼠标首次按下直接拖动，换位逐帧平移并保存', (tester) async {
    await mount(tester, horizontalPadding: 30);
    try {
      final a = tester.getTopLeft(book(0));
      final b = tester.getTopLeft(book(1));
      final target = tester.getCenter(book(1));
      final gesture = await startMouse(tester, book(0));
      await gesture.moveTo(target);
      await gesture.moveBy(const Offset(1, 0));
      await tester.pump();
      final start = tester.getTopLeft(book(1));
      await tester.pump(const Duration(milliseconds: 80));
      final middle = tester.getTopLeft(book(1));
      expect(start.dx, closeTo(b.dx, 0.1));
      expect(middle.dx, greaterThan(a.dx));
      expect(middle.dx, lessThan(b.dx));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getTopLeft(book(1)).dx, closeTo(a.dx, 0.1));
      await gesture.up();
      await frames(tester);
      expect(container!.read(librarySettingsProvider).manualOrder, isTrue);
      expect(
        container!.read(libraryShelfOrderProvider)['collection_$firstGroup'],
        [items[1].comic.id, items[0].comic.id],
      );
      container!.invalidate(libraryShelfOrderProvider);
      await tester.pump();
      expect(
        tester.getTopLeft(book(1)).dx,
        lessThan(tester.getTopLeft(book(0)).dx),
      );
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('拖出书架取消，预览恢复且不写入顺序', (tester) async {
    await mount(tester);
    try {
      final before = tester.getTopLeft(book(0));
      final gesture = await startMouse(tester, book(0));
      await gesture.moveTo(tester.getCenter(book(1)));
      await gesture.moveBy(const Offset(1, 0));
      await frames(tester);
      await gesture.moveTo(const Offset(5, 5));
      await gesture.up();
      await frames(tester);
      expect(container!.read(libraryShelfOrderProvider), isEmpty);
      expect(container!.read(librarySettingsProvider).manualOrder, isFalse);
      expect(tester.getTopLeft(book(0)), before);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('连续换位可再次命中已移动的漫画，取消还原，再拖动可保存', (tester) async {
    await mount(tester, flat: true, list: true);
    Finder tile(int index) => book(index, scope: 'all');
    final slots = [
      for (var i = 0; i < items.length; i++) tester.getCenter(tile(i)),
    ];
    try {
      for (final cancel in [true, false]) {
        final gesture = await startMouse(tester, tile(0));
        for (final position in [slots[1], slots[2], slots[0]]) {
          await gesture.moveTo(position);
          await gesture.moveBy(const Offset(0, 1));
          await frames(tester);
        }
        // 0 -> 1 -> 2 -> 0: the dragged book returns to its original slot
        // while the other two have changed places.
        expect(tester.getCenter(tile(2)), slots[1]);
        expect(tester.getCenter(tile(1)), slots[2]);
        if (cancel) await gesture.moveTo(const Offset(5, 5));
        await gesture.up();
        await frames(tester);
        final saved = container!.read(libraryShelfOrderProvider)['all'];
        if (cancel) {
          expect(saved, isNull);
          for (var i = 0; i < items.length; i++) {
            expect(tester.getCenter(tile(i)), slots[i]);
          }
        } else {
          expect(saved, [
            items[0].comic.id,
            items[2].comic.id,
            items[1].comic.id,
          ]);
        }
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('跨组拖动整组高亮，包含标题、卡片及末行空位，移出时清除', (tester) async {
    await mount(tester);
    try {
      final header = find.byKey(const ValueKey('shelf-group-ungrouped'));
      final card = book(2, scope: 'ungrouped');
      final group = find.byKey(const ValueKey('ungrouped'));
      Border? outline() =>
          (tester.widget<DecoratedSliver>(group).decoration as BoxDecoration)
                  .border
              as Border?;
      final start = tester.getRect(card);
      final drag = await startMouse(tester, book(0));
      for (final point in [
        tester.getCenter(header),
        start.center,
        start.center + Offset(start.width + 16, 0),
      ]) {
        await drag.moveTo(point);
        await tester.pump();
        expect(outline(), isNotNull);
        expect(find.descendant(of: group, matching: header), findsOneWidget);
        expect(find.descendant(of: group, matching: card), findsOneWidget);
        expect(tester.getRect(card), start);
      }
      await drag.moveTo(const Offset(5, 5));
      await tester.pump();
      expect(outline(), isNull);
      await drag.up();
      await frames(tester);
      expect(book(0), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  for (final empty in [false, true]) {
    testWidgets('拖到${empty ? '空白区域' : '分组标题'}修改分组并保留其他归属', (tester) async {
      final extra = (await collections.createCollection('保留归属')).dataOrNull!;
      await collections.addComic(extra.id, items[0].comic.id);
      await mount(tester, list: true);
      try {
        final gesture = await startMouse(tester, book(0));
        final target = find.byKey(
          ValueKey(
            '${empty ? 'shelf-empty' : 'shelf-group'}-collection_$emptyGroup',
          ),
        );
        await gesture.moveTo(tester.getCenter(target));
        await tester.pump();
        final section = find.byKey(ValueKey('collection_$emptyGroup'));
        final decoration =
            tester.widget<DecoratedSliver>(section).decoration as BoxDecoration;
        expect(decoration.border, isNotNull);
        for (final part in ['shelf-group', 'shelf-empty']) {
          expect(
            find.descendant(
              of: section,
              matching: find.byKey(ValueKey('$part-collection_$emptyGroup')),
            ),
            findsOneWidget,
          );
        }
        await gesture.up();
        await frames(tester);
        final value = await memberships(tester);
        expect(value[items[0].comic.id], {emptyGroup, extra.id});
        expect(book(0, scope: 'collection_$emptyGroup'), findsOneWidget);
        expect(book(0), findsNothing);
      } finally {
        await unmount(tester);
      }
    });
  }

  testWidgets('拖到未分组移除归属，不改变收藏和源文件', (tester) async {
    await comics.setFavorite(items[0].comic.id, true);
    await mount(tester, list: true);
    try {
      final gesture = await startMouse(tester, book(0));
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('shelf-group-ungrouped'))),
      );
      await tester.pump();
      await gesture.up();
      await frames(tester);
      expect((await memberships(tester))[items[0].comic.id], isNull);
      final comic = (await comics.getComic(items[0].comic.id)).dataOrNull!;
      expect(comic.favorite, isTrue);
      expect(comic.sourcePath, items[0].comic.sourcePath);
      expect(book(0, scope: 'ungrouped'), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('触摸长按后可以拖动换位', (tester) async {
    await mount(tester, list: true);
    try {
      final target = tester.getCenter(book(1));
      final gesture = await tester.startGesture(tester.getCenter(book(0)));
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.moveTo(target);
      await gesture.moveBy(const Offset(0, 1));
      await frames(tester);
      await gesture.up();
      await frames(tester);
      expect(
        container!.read(libraryShelfOrderProvider)['collection_$firstGroup'],
        [items[1].comic.id, items[0].comic.id],
      );
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('首次在筛选子集换位保留隐藏书原位置', (tester) async {
    await collections.addComic(firstGroup, items[2].comic.id);
    final original = List<ComicListItem>.of(items);
    await mount(tester, list: true);
    try {
      items = items.skip(1).toList();
      container!.read(librarySettingsProvider.notifier).setSearch('漫画');
      await frames(tester);
      final target = tester.getCenter(book(1));
      final gesture = await startMouse(tester, book(0));
      await gesture.moveTo(target);
      await gesture.moveBy(const Offset(0, 1));
      await frames(tester);
      await gesture.up();
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
      });
      await frames(tester);
      expect(
        container!.read(libraryShelfOrderProvider)['collection_$firstGroup'],
        [original[0].comic.id, original[2].comic.id, original[1].comic.id],
      );
      items = original;
      container!.read(librarySettingsProvider.notifier).setSearch(null);
      await frames(tester);
      expect(
        tester.getTopLeft(book(0)).dy,
        lessThan(tester.getTopLeft(book(2)).dy),
      );
      expect(
        tester.getTopLeft(book(2)).dy,
        lessThan(tester.getTopLeft(book(1)).dy),
      );
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('手动书序跳过失效编号，新增漫画保持自然顺序并响应更新', (tester) async {
    await collections.addComic(firstGroup, items[2].comic.id);
    final scope = 'collection_$firstGroup';
    await storage.setBool(LibraryStorageKeys.libraryManualOrder, true);
    await storage.setStringList(LibraryStorageKeys.shelfOrder(scope), [
      '999999',
      '${items[2].comic.id}',
    ]);
    await mount(tester, list: true);
    double top(int index) => tester.getTopLeft(book(index)).dy;

    try {
      expect(top(2), lessThan(top(0)));
      expect(top(0), lessThan(top(1)));

      await container!.read(libraryShelfOrderProvider.notifier).saveOrder(
        scope,
        [items[1].comic.id, items[2].comic.id],
      );
      await frames(tester);
      expect(top(1), lessThan(top(2)));
      expect(top(2), lessThan(top(0)));
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('普通触摸滑动只滚动列表，不重排', (tester) async {
    for (var i = 3; i < 35; i++) {
      final comic = (await comics.saveComic(
        Comic(
          id: 0,
          title: '漫画$i',
          sortKey: '$i',
          sourcePath: '/library/book$i',
        ),
      )).dataOrNull!;
      items.add(ComicListItem(comic: comic, chapterCount: 1));
      await collections.addComic(firstGroup, comic.id);
    }
    await mount(tester, list: true);
    try {
      final before = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      await tester.drag(book(1), const Offset(0, -350));
      await frames(tester);
      final after = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      expect(after, greaterThan(before));
      expect(container!.read(libraryShelfOrderProvider), isEmpty);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('平铺列表也能拖动重排', (tester) async {
    await mount(tester, list: true, flat: true);
    try {
      expect(find.text('未分组'), findsNothing);
      final target = tester.getCenter(book(1, scope: 'all'));
      final gesture = await startMouse(tester, book(0, scope: 'all'));
      await gesture.moveTo(target);
      await gesture.moveBy(const Offset(0, 1));
      await frames(tester);
      await gesture.up();
      await frames(tester);
      expect(container!.read(libraryShelfOrderProvider)['all'], [
        items[1].comic.id,
        items[0].comic.id,
        items[2].comic.id,
      ]);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('拖至视口边缘自动滚动并在结束后停止', (tester) async {
    for (var i = 3; i < 35; i++) {
      final comic = (await comics.saveComic(
        Comic(
          id: 0,
          title: '漫画$i',
          sortKey: '$i',
          sourcePath: '/library/book$i',
        ),
      )).dataOrNull!;
      items.add(ComicListItem(comic: comic, chapterCount: 1));
      await collections.addComic(firstGroup, comic.id);
    }
    await mount(tester, list: true);
    try {
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      final gesture = await startMouse(tester, book(0));
      await gesture.moveTo(const Offset(500, 970));
      await frames(tester, 55);
      expect(scroll.pixels, greaterThan(1000));
      await gesture.moveTo(const Offset(5, 5));
      await gesture.up();
      await frames(tester);
      final stopped = scroll.pixels;
      await frames(tester, 5);
      expect(scroll.pixels, stopped);
      // 首本漫画已离开缓存，取消后新书仍可继续拖放。
      final visibleBooks = find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            key.value.startsWith('shelf-book-collection_$firstGroup-');
      }).hitTestable();
      expect(visibleBooks, findsAtLeastNWidgets(2));
      final target = tester.getCenter(visibleBooks.at(1));
      final next = await startMouse(tester, visibleBooks.first);
      await next.moveTo(target);
      await next.moveBy(const Offset(0, 1));
      await frames(tester);
      await next.up();
      await frames(tester);
      expect(
        container!.read(libraryShelfOrderProvider)['collection_$firstGroup'],
        isNotEmpty,
      );
    } finally {
      await unmount(tester);
    }
  });
}
