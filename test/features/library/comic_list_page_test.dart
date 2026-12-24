import '../../helpers/forui_test_app.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/presentation/pages/comic_list_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_shelf_order.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_content_row.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_grid_card.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/collection_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/tag_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_collection.dart';

/// 漫画选择页（收藏 / 集合 / 标签列表）长按 / 右键收藏浮窗测试
///
/// 有限 pump（stream / SnackBar 均为持续源，pumpAndSettle 会超时）；
/// 结尾卸载页面消化 drift stream 关闭时的 pending timer。
void main() {
  late AppDatabase db;
  late LocalStorage storage;
  late ComicRepositoryImpl comicRepo;
  late CollectionRepositoryImpl collectionRepo;
  late Comic comic;
  late int collectionId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final local = LibraryLocalDataSource(db);
    comicRepo = ComicRepositoryImpl(local);
    collectionRepo = CollectionRepositoryImpl(local);

    comic = (await comicRepo.saveComic(
      Comic(id: 0, title: '测试漫画', sortKey: '测试漫画', sourcePath: '/root/测试漫画'),
    )).dataOrNull!;
    final collection = (await collectionRepo.createCollection(
      '周末看',
    )).dataOrNull!;
    collectionId = collection.id;
    await collectionRepo.addComic(collection.id, comic.id);
  });

  tearDown(() async => db.close());

  Future<void> pumpPage(
    WidgetTester tester, {
    String source = 'collection',
    int? tagId,
    int? folderId,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localStorageProvider.overrideWithValue(storage),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: ComicListPage(
            title: switch (source) {
              'favorites' => '我的收藏',
              'tag' => '标签结果',
              _ => '周末看',
            },
            source: source,
            id: source == 'collection' ? folderId ?? collectionId : tagId,
          ),
        ),
      ),
    );
    // 等 stream 首个事件到达并完成布局
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('测试漫画'), findsOneWidget);
  }

  Future<void> toggleDisplay(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('comic-list-display-options')));
    await tester.pumpAndSettle();
  }

  Future<void> chooseView(WidgetTester tester, String mode) async {
    await toggleDisplay(tester);
    await tester.tap(find.byKey(ValueKey('comic-list-layout-$mode')));
    await tester.pumpAndSettle();
    await toggleDisplay(tester);
  }

  Future<void> teardownPage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> holdBook(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('测试漫画')),
    );
    await tester.pump(const Duration(milliseconds: 1500));
    await gesture.up();
  }

  Future<Comic> addSecondBook() async {
    final second = (await comicRepo.saveComic(
      const Comic(
        id: 0,
        title: '测试漫画续篇',
        sortKey: '测试漫画续篇',
        sourcePath: '/root/续篇',
      ),
    )).dataOrNull!;
    await collectionRepo.addComic(collectionId, second.id);
    for (final id in [comic.id, second.id]) {
      await comicRepo.setFavorite(id, true);
    }
    return second;
  }

  Finder tile(String scope, int id) =>
      find.byKey(ValueKey('shelf-book-$scope-$id'));

  Future<TestGesture> dragTo(
    WidgetTester tester,
    Finder source,
    Finder target, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final destination = tester.getCenter(target);
    final gesture = await tester.startGesture(
      tester.getCenter(source),
      kind: kind,
    );
    if (kind == PointerDeviceKind.touch) {
      await tester.pump(const Duration(milliseconds: 600));
    } else {
      await gesture.moveBy(const Offset(24, 0));
      await tester.pump();
    }
    await gesture.moveTo(destination);
    await gesture.moveBy(const Offset(1, 0));
    await tester.pump();
    return gesture;
  }

  testWidgets('收藏夹桌面拖动以 FLIP 预览，放手保存排序并保留其他书架的顺序', (tester) async {
    final second = await addSecondBook();
    final other = (await collectionRepo.createCollection('旅行')).dataOrNull!;
    for (final id in [comic.id, second.id]) {
      await collectionRepo.addComic(other.id, id);
    }
    final folder = LibraryShelfOrderScope.folder(collectionId);
    final orderKey = LibraryStorageKeys.shelfOrder(folder);
    final firstTile = tile(folder, comic.id);
    final secondTile = tile(folder, second.id);
    try {
      await pumpPage(tester);
      final left = tester.getTopLeft(firstTile).dx;
      final right = tester.getTopLeft(secondTile).dx;
      expect(left, lessThan(right));
      final gesture = await dragTo(tester, firstTile, secondTile);
      await tester.pump(const Duration(milliseconds: 80));
      final between = tester.getTopLeft(secondTile).dx;
      expect(between, greaterThan(left));
      expect(between, lessThan(right));
      expect(storage.getStringList(orderKey), isNull);
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.getTopLeft(secondTile).dx, closeTo(left, .1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(storage.getStringList(orderKey), ['${second.id}', '${comic.id}']);
      expect(
        storage.getBool(LibraryStorageKeys.libraryManualOrder),
        isNot(true),
      );
      expect(
        storage.getStringList(
          LibraryStorageKeys.shelfOrder('collection_$collectionId'),
        ),
        isNull,
      );
      await teardownPage(tester);

      await pumpPage(tester, source: 'favorites');
      const favorites = LibraryShelfOrderScope.favorites;
      expect(
        tester.getTopLeft(tile(favorites, comic.id)).dx,
        lessThan(tester.getTopLeft(tile(favorites, second.id)).dx),
      );
      await teardownPage(tester);
      await pumpPage(tester, folderId: other.id);
      final otherScope = LibraryShelfOrderScope.folder(other.id);
      expect(
        tester.getTopLeft(tile(otherScope, comic.id)).dx,
        lessThan(tester.getTopLeft(tile(otherScope, second.id)).dx),
      );
      await teardownPage(tester);
      await pumpPage(tester);
      expect(
        tester.getTopLeft(secondTile).dx,
        lessThan(tester.getTopLeft(firstTile).dx),
      );
      final gridX = tester.getTopLeft(firstTile).dx;
      await toggleDisplay(tester);
      await tester.tap(find.byKey(const ValueKey('comic-list-layout-list')));
      await tester.pump();
      final listPosition = tester.getTopLeft(firstTile);
      final leadingPosition = tester.getTopLeft(secondTile);
      expect(listPosition.dx, lessThan(gridX));
      expect(listPosition.dx, leadingPosition.dx);
      expect(listPosition.dy, greaterThan(leadingPosition.dy));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(firstTile), listPosition);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('我的收藏长按后拖动可换位，拖出后取消，三种布局共用同一顺序', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    final second = await addSecondBook();
    const scope = LibraryShelfOrderScope.favorites;
    final key = LibraryStorageKeys.shelfOrder(scope);
    final firstTile = tile(scope, comic.id);
    final secondTile = tile(scope, second.id);
    try {
      await pumpPage(tester, source: 'favorites');
      await chooseView(tester, 'compact');
      final original = tester.getTopLeft(firstTile);
      final cancelled = await dragTo(
        tester,
        firstTile,
        secondTile,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 260));
      expect(tester.getTopLeft(secondTile), original);
      expect(find.text('加入收藏夹'), findsNothing);
      await cancelled.moveTo(const Offset(4, 4));
      await cancelled.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(firstTile), original);
      expect(storage.getStringList(key), isNull);

      await chooseView(tester, 'list');
      final saved = await dragTo(
        tester,
        firstTile,
        secondTile,
        kind: PointerDeviceKind.touch,
      );
      await saved.up();
      await tester.pumpAndSettle();
      expect(storage.getStringList(key), ['${second.id}', '${comic.id}']);
      expect(find.text('加入收藏夹'), findsNothing);
      await chooseView(tester, 'grid');
      expect(
        tester.getTopLeft(secondTile).dx,
        lessThan(tester.getTopLeft(firstTile).dx),
      );
      expect((await comicRepo.getComic(comic.id)).dataOrNull!.favorite, isTrue);
      expect(
        (await comicRepo.getComic(second.id)).dataOrNull!.favorite,
        isTrue,
      );
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('重新锁定隐私时撤下正在拖动的封面，松手不会写入旧顺序', (tester) async {
    final hidden = (await comicRepo.saveComic(
      const Comic(
        id: 0,
        title: '私有漫画',
        sortKey: 'private',
        sourcePath: '/private',
        isPrivate: true,
      ),
    )).dataOrNull!;
    await collectionRepo.addComic(collectionId, hidden.id);
    final scope = LibraryShelfOrderScope.folder(collectionId);
    try {
      await pumpPage(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ComicListPage)),
      );
      final privacy = container.read(privacyFolderUnlockedProvider.notifier);
      privacy.unlock();
      await tester.pumpAndSettle();
      final gesture = await dragTo(
        tester,
        tile(scope, hidden.id),
        tile(scope, comic.id),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text(hidden.displayTitle), findsWidgets);
      privacy.lock();
      await tester.pump();
      await tester.pump();
      expect(find.text(hidden.displayTitle), findsNothing);
      expect(
        tester
            .widgetList<ComicCover>(find.byType(ComicCover))
            .where((cover) => cover.comicId == hidden.id),
        isEmpty,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        storage.getStringList(LibraryStorageKeys.shelfOrder(scope)),
        isNull,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('我的收藏和夹内成员在宽窄屏都能切换封面密度与列表，锁定后立即隐藏隐私漫画', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hidden = (await comicRepo.saveComic(
      const Comic(
        id: 0,
        title: '隐私漫画样本',
        sortKey: 'private',
        sourcePath: '/private',
        isPrivate: true,
      ),
    )).dataOrNull!;
    await collectionRepo.addComic(collectionId, hidden.id);
    await comicRepo.setFavorite(hidden.id, true);
    await comicRepo.setFavorite(comic.id, true);
    final grid = find.byType(ComicGridCard);
    final rows = find.byType(ComicContentRow);
    final headers = find.byType(ComicContentListHeader);
    final privateTitle = find.text(hidden.displayTitle);
    try {
      for (final (source, width) in [
        ('favorites', 390.0),
        ('collection', 1180.0),
      ]) {
        tester.view.physicalSize = Size(width, 830);
        await pumpPage(tester, source: source);
        expect(grid, findsOneWidget);
        expect(headers, findsNothing);
        final gridWidth = tester.getSize(grid).width;
        expect(privateTitle, findsNothing);

        await chooseView(tester, 'compact');
        expect(grid, findsOneWidget);
        expect(tester.getSize(grid).width, lessThan(gridWidth));
        expect(headers, findsNothing);
        final container = ProviderScope.containerOf(tester.element(grid));
        container.read(privacyFolderUnlockedProvider.notifier).unlock();
        await tester.pumpAndSettle();
        expect(privateTitle, findsOneWidget);
        await chooseView(tester, 'list');
        expect(rows, findsNWidgets(2));
        expect(headers, findsOneWidget);
        expect(grid, findsNothing);
        container.read(privacyFolderUnlockedProvider.notifier).lock();
        await tester.pump();
        expect(privateTitle, findsNothing);
        await tester.pumpAndSettle();
        expect(rows, findsOneWidget);
        await chooseView(tester, 'grid');
        expect(tester.getSize(grid).width, gridWidth);
        expect(tester.takeException(), isNull);
        await teardownPage(tester);
      }
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('收藏沿用书架默认布局，收藏与标签分别记忆缩略图大小和布局', (tester) async {
    await storage.setString(LibraryStorageKeys.libraryViewMode, 'list');
    await comicRepo.setFavorite(comic.id, true);
    final tags = TagRepositoryImpl(LibraryLocalDataSource(db));
    final tag = (await tags.createTag('奇幻')).dataOrNull!;
    await tags.setComicTags(comic.id, [tag.id]);
    try {
      await pumpPage(tester);
      expect(find.byType(ComicContentRow), findsOneWidget);
      await chooseView(tester, 'compact');
      final originalWidth = tester.getSize(find.byType(ComicGridCard)).width;
      await toggleDisplay(tester);
      await tester.tap(find.byTooltip('放大缩略图'));
      await tester.pumpAndSettle();
      await toggleDisplay(tester);
      final compactWidth = tester.getSize(find.byType(ComicGridCard)).width;
      expect(compactWidth, greaterThan(originalWidth));
      await teardownPage(tester);

      await pumpPage(tester, source: 'favorites');
      expect(tester.getSize(find.byType(ComicGridCard)).width, compactWidth);
      expect(storage.getString(LibraryStorageKeys.libraryViewMode), 'list');
      await teardownPage(tester);

      await pumpPage(tester, source: 'tag', tagId: tag.id);
      expect(find.byType(ComicContentRow), findsOneWidget);
      final cover = find.byType(ComicCover);
      expect(tester.getSize(cover), const Size.square(40));
      await toggleDisplay(tester);
      await tester.tap(find.byTooltip('缩小缩略图'));
      await tester.pumpAndSettle();
      expect(tester.getSize(cover), const Size.square(30));
      await toggleDisplay(tester);
      await chooseView(tester, 'grid');
      expect(find.byType(ComicGridCard), findsOneWidget);
      expect(storage.getString(LibraryStorageKeys.tagComicsView), 'grid');
      expect(
        storage.getString(LibraryStorageKeys.collectionComicsView),
        'compact',
      );
      expect(
        storage.getDouble(LibraryStorageKeys.tagComicsThumbnailScale),
        .75,
      );
      expect(
        storage.getDouble(LibraryStorageKeys.collectionComicsThumbnailScale),
        1.25,
      );
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('收藏列表滚动视口占满宽度，漫画内容保留边距', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPage(tester);

    await chooseView(tester, 'list');
    final viewport = find
        .ancestor(
          of: find.byType(ComicContentRow),
          matching: find.byType(Scrollable),
        )
        .first;
    final row = find.byType(ComicContentRow);
    final cover = find.descendant(of: row, matching: find.byType(ComicCover));
    expect(tester.getRect(viewport).left, 0);
    expect(tester.getRect(viewport).right, 390);
    expect(tester.getRect(row).left, 16);
    expect(
      tester.getRect(cover).right,
      lessThan(tester.getRect(find.text('测试漫画')).left),
    );
    expect(find.text('0 章 · 未读'), findsOneWidget);
    tester.view.physicalSize = const Size(1200, 844);
    await tester.pump();
    expect(tester.getRect(viewport).right, 1200);
    expect(tester.getRect(row).left, 36);
    expect(find.text('阅读状态'), findsOneWidget);
    expect(find.text('最近阅读'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('章节')).dx,
      tester.getTopLeft(find.text('0 章')).dx,
    );
    expect(
      tester.getTopLeft(find.text('阅读状态')).dx,
      tester.getTopLeft(find.text('未读')).dx,
    );
    expect(tester.takeException(), isNull);
    await teardownPage(tester);
  });

  testWidgets('桌面行的加入收藏夹和窄屏长按菜单共用归档操作', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    final target = (await collectionRepo.createCollection('待读')).dataOrNull!;
    try {
      for (final width in [1100.0, 390.0, 840.0]) {
        tester.view.physicalSize = Size(width, 800);
        await pumpPage(tester);
        await chooseView(tester, 'list');
        if (width > 650) {
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer();
          await mouse.moveTo(tester.getCenter(find.text('测试漫画')));
          await tester.pumpAndSettle();
          if (width == 840) {
            final focus = Focus.of(
              tester.element(find.byIcon(AppIcons.folderPlus)),
            );
            focus.requestFocus();
            await tester.pumpAndSettle();
            await mouse.removePointer();
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          } else {
            await tester.tap(find.byTooltip('加入收藏夹'));
            await mouse.removePointer();
          }
        } else {
          await holdBook(tester);
          await tester.pumpAndSettle();
          await tester.tap(find.text('加入收藏夹'));
        }
        await tester.pumpAndSettle();
        if (width == 840) {
          await tester.tap(find.text('新建收藏夹…'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(EditableText), '长篇');
          await tester.testTextInput.receiveAction(TextInputAction.done);
        } else {
          await tester.tap(
            find.descendant(
              of: find.byType(UiDialog),
              matching: find.text('待读'),
            ),
          );
        }
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final id = width == 840
              ? (await collectionRepo.watchCollections().first)
                    .singleWhere((item) => item.collection.name == '长篇')
                    .collection
                    .id
              : target.id;
          final members = await collectionRepo
              .watchComicsInCollection(id)
              .first;
          expect(members.single.comic.id, comic.id);
        });
        expect(find.text('测试漫画'), findsOneWidget);
        await teardownPage(tester);
      }
    } finally {
      await teardownPage(tester);
    }
  });

  testWidgets('移动端长按 → 浮窗「喜欢」→ 选分类 → 收藏落库', (tester) async {
    await pumpPage(tester);

    await holdBook(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('喜欢'), findsOneWidget);

    // 点菜单「喜欢」→ 弹出分类对话框
    await tester.tap(find.text('喜欢'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('收藏到分类'), findsOneWidget);

    // 对话框里的默认分类「喜欢」（菜单退出动画期间文本可能重复，
    // 用 UiDialog 限定查找范围）
    await tester.tap(
      find.descendant(of: find.byType(UiDialog), matching: find.text('喜欢')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final updated = (await comicRepo.getComic(comic.id)).dataOrNull!;
    expect(updated.favorite, isTrue);

    // 收藏同时加入「喜欢」分类（watch 流的刷新靠 Timer 调度，
    // fake_async 内不推进 → runAsync 切真实事件循环）
    List<CollectionWithCount>? collections;
    await tester.runAsync(
      () async => collections = await collectionRepo.watchCollections().first,
    );
    final liked = collections!.singleWhere((c) => c.collection.name == '喜欢');
    expect(liked.comicCount, 1);

    await teardownPage(tester);
  });

  testWidgets('桌面端右键 → 浮窗「取消喜欢」→ 取消收藏', (tester) async {
    await pumpPage(tester);
    await comicRepo.setFavorite(comic.id, true);
    // 等列表 stream 推送新的收藏状态
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('测试漫画')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('取消喜欢'), findsOneWidget);
    await tester.tap(find.text('取消喜欢'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final updated = (await comicRepo.getComic(comic.id)).dataOrNull!;
    expect(updated.favorite, isFalse);

    await teardownPage(tester);
  });
}
