import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/collection_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/tag_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/library/presentation/pages/collections_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/collection_view_mode.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_shelf_order.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  late AppDatabase db;
  late ComicRepositoryImpl comics;
  late CollectionRepositoryImpl collections;
  late TagRepositoryImpl tags;
  late LocalStorage storage;
  late GoRouter router;
  late int comicId;
  late int collectionId;
  const title = '喜欢 · 一个用于验证窄屏排版的长合集名称';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final local = LibraryLocalDataSource(db);
    comics = ComicRepositoryImpl(local);
    collections = CollectionRepositoryImpl(local);
    tags = TagRepositoryImpl(local);
    comicId = (await comics.saveComic(
      const Comic(id: 0, title: '测试漫画', sortKey: 'comic', sourcePath: '/comic'),
    )).dataOrNull!.id;
    final collection = (await collections.createCollection(title)).dataOrNull!;
    collectionId = collection.id;
    await collections.addComic(collection.id, comicId);
    router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const CollectionsPage()),
        GoRoute(
          path: AppRoutes.collectionComics,
          builder: (_, _) => const Scaffold(body: Text('已打开合集')),
        ),
      ],
    );
  });

  tearDown(() async {
    router.dispose();
    await db.close();
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localStorageProvider.overrideWithValue(storage),
          comicRepositoryProvider.overrideWithValue(comics),
          collectionRepositoryProvider.overrideWithValue(collections),
          tagRepositoryProvider.overrideWithValue(tags),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
          builder: (context, child) => withForuiTheme(
            context,
            MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
  }

  testWidgets('窄屏收藏夹标题、数量和操作同行，新建后更新自建夹数量', (tester) async {
    addTearDown(tester.view.reset);
    final create = find.byKey(const ValueKey('collection-overview-create'));
    final display = find.byKey(
      const ValueKey('collection-overview-display-options'),
    );
    try {
      for (final scale in [1.0, 2.0]) {
        await pumpPage(tester, width: 320, scale: scale);
        final heading = tester.getRect(find.text('我创建的  1'));
        final addButton = tester.getRect(create);
        final displayButton = tester.getRect(display);
        expect(heading.center.dy, closeTo(addButton.center.dy, 1));
        expect(addButton.center.dy, displayButton.center.dy);
        expect(heading.right, lessThanOrEqualTo(addButton.left));
        expect(addButton.right, lessThanOrEqualTo(displayButton.left));
        expect(addButton.size, const Size.square(44));
        expect(displayButton.size, const Size.square(44));
        expect(find.text('漫画合集'), findsNothing);
      }

      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(find.text('新建收藏夹'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), '待读');
      await tester.pump();
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();
      expect(find.text('我创建的  2'), findsOneWidget);
      expect(find.text('待读'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('封面跟随第一本可见成员，重新锁定、移除和清空后同步更新', (tester) async {
    addTearDown(tester.view.reset);
    final hidden = (await comics.saveComic(
      const Comic(
        id: 0,
        title: '隐私漫画',
        sortKey: 'a',
        sourcePath: '/private',
        isPrivate: true,
      ),
    )).dataOrNull!;
    final next = (await comics.saveComic(
      const Comic(id: 0, title: '另一本漫画', sortKey: 'z', sourcePath: '/next'),
    )).dataOrNull!;
    await collections.addComic(collectionId, next.id);
    await collections.addComic(collectionId, hidden.id);

    try {
      await pumpPage(tester);
      final card = find.byKey(ValueKey('collection-$collectionId'));
      final cover = find.descendant(
        of: card,
        matching: find.byType(ComicCover),
      );
      final container = ProviderScope.containerOf(tester.element(card));
      expect(tester.widget<ComicCover>(cover).comicId, comicId);
      expect(find.text('2 本'), findsOneWidget);

      container.read(privacyFolderUnlockedProvider.notifier).unlock();
      await tester.pumpAndSettle();
      expect(tester.widget<ComicCover>(cover).comicId, hidden.id);
      expect(find.text('3 本'), findsOneWidget);

      container.read(privacyFolderUnlockedProvider.notifier).lock();
      await tester.pump();
      expect(
        tester
            .widgetList<ComicCover>(cover)
            .any((image) => image.comicId == hidden.id),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<ComicCover>(cover).comicId, comicId);

      await collections.removeComic(collectionId, comicId);
      await tester.pumpAndSettle();
      expect(tester.widget<ComicCover>(cover).comicId, next.id);

      await collections.removeComic(collectionId, next.id);
      await tester.pumpAndSettle();
      expect(cover, findsNothing);
      expect(
        find.descendant(of: card, matching: find.byIcon(AppIcons.folderOpen)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('0 本')),
        findsOneWidget,
      );
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('窄屏合集本数紧贴名称，三点菜单与文字同行', (tester) async {
    addTearDown(tester.view.reset);
    const shortTitle = '读';
    final shortFolder = (await collections.createCollection(
      shortTitle,
    )).dataOrNull!;
    final longCard = find.byKey(ValueKey('collection-$collectionId'));
    final shortCard = find.byKey(ValueKey('collection-${shortFolder.id}'));

    void expectCaption(Finder card, String name, String count, bool list) {
      Finder inside(Finder item) => find.descendant(of: card, matching: item);
      final titleFinder = inside(find.text(name));
      final titleRect = tester.getRect(titleFinder);
      final countRect = tester.getRect(inside(find.text(count)));
      final more = find.byTooltip('「$name」的更多操作');
      final moreRect = tester.getRect(more);
      expect(moreRect.size, const Size.square(44));
      expect(more.hitTestable(), findsOneWidget);
      expect(titleRect.center.dy, closeTo(countRect.center.dy, 1));
      expect(titleRect.center.dy, closeTo(moreRect.center.dy, 1));
      expect(titleRect.right, lessThanOrEqualTo(countRect.left));
      expect(countRect.right, lessThanOrEqualTo(moreRect.left));
      if (name == shortTitle) {
        final text = tester.renderObject<RenderParagraph>(titleFinder);
        final textEnd =
            titleRect.left + text.getMaxIntrinsicWidth(double.infinity);
        expect(countRect.left - textEnd, inInclusiveRange(0, 6));
      }
      if (!list) {
        final coverRect = tester.getRect(inside(find.byType(AspectRatio)));
        expect(coverRect.bottom, lessThanOrEqualTo(moreRect.top));
      }
    }

    try {
      for (final width in [320.0, 390.0, 650.0]) {
        for (final scale in [1.0, 2.0]) {
          await pumpPage(tester, width: width, scale: scale);
          final container = ProviderScope.containerOf(tester.element(longCard));
          final view = container.read(collectionOverviewViewProvider.notifier);
          for (final mode in LibraryViewMode.values) {
            await view.setView(mode);
            await tester.pumpAndSettle();
            expectCaption(longCard, title, '1 本', mode == LibraryViewMode.list);
            expectCaption(
              shortCard,
              shortTitle,
              '0 本',
              mode == LibraryViewMode.list,
            );
            expect(find.byIcon(AppIcons.chevronRight), findsNothing);
            expect(find.byIcon(AppIcons.trash).hitTestable(), findsNothing);
            expect(tester.takeException(), isNull);
          }
        }
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('窄屏合集横滑让给分区导航，调整窗口后恢复桌面滑动删除', (tester) async {
    addTearDown(tester.view.reset);
    try {
      for (final width in [390.0, 650.0, 651.0, 390.0]) {
        await pumpPage(tester, width: width);
        final card = find.byKey(ValueKey('collection-$collectionId'));
        expect(
          tester.widget<Dismissible>(card).direction,
          width <= 650 ? DismissDirection.none : DismissDirection.endToStart,
          reason: 'width=$width',
        );
        if (width > 650) {
          final bounds = tester.getRect(card);
          await tester.dragFrom(
            bounds.centerRight - const Offset(12, 0),
            Offset(-bounds.width * .75, 0),
          );
          await tester.pumpAndSettle();
          expect(find.text('删除收藏夹「$title」？'), findsOneWidget);
          await tester.tap(find.text('取消'));
          await tester.pumpAndSettle();
        }
        final delete = width <= 650
            ? find.byTooltip('「$title」的更多操作')
            : find.byTooltip('删除收藏夹');
        expect(delete.hitTestable(), findsOneWidget);
        await tester.tap(delete);
        await tester.pumpAndSettle();
        if (width <= 650) {
          await tester.tap(find.text('删除收藏夹'));
          await tester.pumpAndSettle();
        }
        expect(find.text('删除收藏夹「$title」？'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(card, findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('全屏仅有两个合集时保持紧凑并靠左，封面不随窗口膨胀', (tester) async {
    addTearDown(tester.view.reset);
    try {
      for (final scale in [1.0, 2.0]) {
        for (final width in [1440.0, 1920.0, 2560.0, 3440.0]) {
          await pumpPage(tester, width: width, scale: scale);
          final favorite = find
              .ancestor(of: find.text('我的收藏'), matching: find.byType(ClipRRect))
              .first;
          final collection = find.byKey(ValueKey('collection-$collectionId'));
          final favoriteBounds = tester.getRect(favorite);
          final collectionBounds = tester.getRect(collection);
          for (final card in [favorite, collection]) {
            final bounds = tester.getRect(card);
            expect(
              bounds.width,
              lessThanOrEqualTo(scale == 1 ? 240.000001 : 384.000001),
            );
            expect(bounds.height, lessThan(300));
            final art = find.descendant(
              of: card,
              matching: find.byType(AspectRatio),
            );
            final size = tester.getSize(art);
            expect(size.aspectRatio, inInclusiveRange(1.8, 2.5));
            expect(size.height, lessThan(185));
          }
          expect(collectionBounds.top, favoriteBounds.top);
          expect(collectionBounds.left, greaterThan(favoriteBounds.right));
          expect(collectionBounds.right, lessThan(width / 2));
          expect(tester.takeException(), isNull, reason: '$width / $scale');
        }
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('多个合集在更宽窗口增加列数并换行，不扩大卡片或越界', (tester) async {
    addTearDown(tester.view.reset);
    for (var i = 0; i < 24; i++) {
      await collections.createCollection('合集 $i');
    }
    try {
      for (final scale in [1.0, 2.0]) {
        var previousColumns = 0;
        for (final width in [1440.0, 1920.0, 2560.0, 3440.0]) {
          await pumpPage(tester, width: width, scale: scale);
          final favorite = find
              .ancestor(of: find.text('我的收藏'), matching: find.byType(ClipRRect))
              .first;
          final bounds = [
            tester.getRect(favorite),
            for (final card in tester.widgetList(find.byType(Dismissible)))
              tester.getRect(find.byWidget(card)),
          ];
          final columns = bounds
              .where((rect) => rect.top == bounds.first.top)
              .length;
          expect(columns, greaterThan(previousColumns));
          expect(columns, greaterThan(3));
          expect(bounds.any((rect) => rect.top > bounds.first.top), isTrue);
          for (final rect in bounds) {
            expect(
              rect.width,
              lessThanOrEqualTo(scale == 1 ? 240.000001 : 384.000001),
            );
            expect(rect.left, greaterThanOrEqualTo(bounds.first.left));
            expect(rect.right, lessThanOrEqualTo(width));
          }
          previousColumns = columns;
          expect(tester.takeException(), isNull, reason: '$width / $scale');
        }
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('收藏夹总览切换三种布局并保留封面、删除与打开入口', (tester) async {
    addTearDown(tester.view.reset);
    final card = find.byKey(ValueKey('collection-$collectionId'));
    final cover = find.descendant(of: card, matching: find.byType(ComicCover));
    Future<void> select(String mode) async {
      final display = find.byKey(
        const ValueKey('collection-overview-display-options'),
      );
      await tester.tap(display);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey('collection-overview-layout-$mode')),
      );
      await tester.pumpAndSettle();
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(tester.widget<ComicCover>(cover).comicId, comicId);
    }

    try {
      for (final size in [(320.0, 1.0), (320.0, 2.0), (1024.0, 1.0)]) {
        final (width, scale) = size;
        await pumpPage(tester, width: width, scale: scale);
        await select('grid');
        final gridWidth = tester.getSize(card).width;
        await select('compact');
        expect(tester.getSize(card).width, lessThan(gridWidth));
        await select('list');
        expect(
          find.descendant(of: card, matching: find.byType(AppContentRow)),
          findsOneWidget,
        );
        expect(tester.getSize(card).width, greaterThanOrEqualTo(gridWidth));
        expect(tester.getSize(cover), const Size.square(40));
        expect(
          find.descendant(
            of: card,
            matching: find.text(width <= 650 ? '1 本' : '1 本漫画'),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.byTooltip(width <= 650 ? '「$title」的更多操作' : '删除收藏夹'),
        );
        await tester.pumpAndSettle();
        if (width <= 650) {
          await tester.tap(find.text('删除收藏夹'));
          await tester.pumpAndSettle();
        }
        expect(find.text('删除收藏夹「$title」？'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(find.text('已打开合集'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: card, matching: find.byType(AppContentRow)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await unmount(tester);
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('文件夹三态拖动共用顺序，固定收藏保持第一格并在重开后恢复', (tester) async {
    addTearDown(tester.view.reset);
    final folderIds = [collectionId];
    for (var n = 1; n <= 5; n++) {
      final created = await collections.createCollection('分组 $n');
      folderIds.add(created.dataOrNull!.id);
    }
    Finder folder(int id) => find.byKey(ValueKey('collection-$id'));
    List<int> visibleOrder() => folderIds.toList()
      ..sort((a, b) {
        final aa = tester.getTopLeft(folder(a));
        final bb = tester.getTopLeft(folder(b));
        final row = aa.dy.compareTo(bb.dy);
        return row == 0 ? aa.dx.compareTo(bb.dx) : row;
      });
    try {
      await pumpPage(tester, width: 800);
      final original = visibleOrder();
      final display = find.byKey(
        const ValueKey('collection-overview-display-options'),
      );
      for (final mode in ['grid', 'compact', 'list']) {
        await tester.tap(display);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(ValueKey('collection-overview-layout-$mode')),
        );
        await tester.pumpAndSettle();
        await tester.tap(display);
        await tester.pumpAndSettle();
        final order = visibleOrder();
        final from = folder(order.first);
        // 普通网格跨行换位，紧凑网格同一行水平移动，列表使用触屏长按。
        final targetIndex = mode == 'grid' ? 3 : 1;
        final to = folder(order[targetIndex]);
        final origin = tester.getTopLeft(from);
        final destination = tester.getTopLeft(to);
        final target = tester.getCenter(to);
        final pinned = tester.getTopLeft(find.text('我的收藏'));
        final drag = await tester.startGesture(
          tester.getCenter(from),
          kind: mode == 'list'
              ? PointerDeviceKind.touch
              : PointerDeviceKind.mouse,
        );
        if (mode == 'list') {
          await tester.pump(const Duration(milliseconds: 400));
        } else {
          await drag.moveBy(const Offset(24, 0));
          await tester.pump();
        }
        await drag.moveTo(target);
        await drag.moveBy(const Offset(1, 0));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final painted = tester.getTopLeft(to);
        expect((painted - origin).distance, greaterThan(.1));
        expect((painted - destination).distance, greaterThan(.1), reason: mode);
        await tester.pump(const Duration(milliseconds: 200));
        await drag.up();
        await tester.pumpAndSettle();
        final expected = order.toList()
          ..[0] = order[targetIndex]
          ..[targetIndex] = order.first;
        expect(visibleOrder(), expected, reason: mode);
        expect(tester.getTopLeft(find.text('我的收藏')), pinned);
        final saved = ProviderScope.containerOf(
          tester.element(to),
        ).read(libraryShelfOrderProvider)[LibraryShelfOrderScope.folders];
        expect(saved, expected);
        expect(tester.takeException(), isNull);
      }

      final saved = visibleOrder();
      expect(saved, isNot(original));
      await unmount(tester);
      await pumpPage(tester, width: 800);
      expect(visibleOrder(), saved);
      final pinned = find.text('我的收藏');
      final pinnedPosition = tester.getTopLeft(pinned);
      final dropOnPinned = await tester.startGesture(
        tester.getCenter(folder(saved.first)),
        kind: PointerDeviceKind.mouse,
      );
      await dropOnPinned.moveBy(const Offset(25, 0));
      await tester.pump();
      await dropOnPinned.moveTo(tester.getCenter(pinned));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      expect(tester.getTopLeft(pinned), pinnedPosition);
      await dropOnPinned.up();
      await tester.pumpAndSettle();
      expect(visibleOrder(), saved);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('整张合集卡片共用一个可激活的朗读入口', (tester) async {
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    try {
      await pumpPage(tester, width: 1024);
      final open = find.semantics.byLabel('$title，1 本漫画');
      expect(open, findsOne);
      expect(find.semantics.byLabel('删除收藏夹「$title」'), findsOne);
      tester.semantics.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('已打开合集'), findsOneWidget);
    } finally {
      semantics.dispose();
      await unmount(tester);
    }
  });

  testWidgets('移动端三点菜单可打开合集，删除需确认且保留书籍', (tester) async {
    addTearDown(tester.view.reset);
    try {
      await pumpPage(tester);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text('已打开合集'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      final more = find.byTooltip('「$title」的更多操作');
      await tester.tapAt(tester.getRect(more).topLeft + const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/');
      expect(find.text('重命名'), findsOneWidget);
      await tester.tap(find.text('打开收藏夹'));
      await tester.pumpAndSettle();
      expect(find.text('已打开合集'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除收藏夹'));
      await tester.pumpAndSettle();
      expect(find.text('删除收藏夹「$title」？'), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, '/');
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);

      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除收藏夹'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect((await comics.getComic(comicId)).dataOrNull, isNotNull);
      expect(router.routeInformationProvider.value.uri.path, '/');
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });
}
