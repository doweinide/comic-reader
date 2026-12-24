import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/widgets/library_search_content.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_content_row.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_grid_card.dart';
import 'package:flutter_starter/shared/widgets/app_tag.dart';

import 'helpers/forui_test_app.dart';

class _BookQueryRecorder extends QueryInterceptor {
  final resultSizes = <int>[];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await super.runSelect(executor, statement, args);
    if (args.contains('%长标题%')) resultSizes.add(rows.length);
    return rows;
  }
}

void main() {
  testWidgets('空查询支持管理本机历史，最近加入和键盘匹配结果只包含公开漫画', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setStringList(LibraryStorageKeys.searchHistory, [
      ' MOON ',
      'moon',
      '',
      '星',
      '云',
    ]);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    Future<int> seed(String title, int day, {bool hidden = false}) => db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: title,
            sortKey: title,
            sourcePath: '/test/$title',
            isPrivate: Value(hidden),
            createdAt: Value(DateTime(2026, 10, day)),
          ),
        );
    await seed('Oldest', 1);
    await seed('Second', 2);
    await seed('Third', 3);
    await seed('Fourth', 4);
    final latest = await seed('Moon 最新', 5);
    await seed('Moon 私密', 6, hidden: true);
    for (var i = 1; i <= 2; i++) {
      await db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: latest,
              title: '第 $i 章',
              sortKey: '$i',
              path: '/test/moon/$i',
            ),
          );
    }
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(storage),
        libraryLocalDataSourceProvider.overrideWithValue(
          LibraryLocalDataSource(db),
        ),
        comicThumbnailProvider.overrideWith((ref, id) async => null),
      ],
    );
    container.read(privacyFolderUnlockedProvider.notifier).unlock();
    final query = ValueNotifier('');
    final key = GlobalKey<LibrarySearchContentState>();
    int? opened;
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: ValueListenableBuilder(
                valueListenable: query,
                builder: (_, value, _) => LibrarySearchContent(
                  key: key,
                  query: value,
                  onQuerySelected: (term) => query.value = term,
                  onOpenComic: (id) => opened = id,
                  onOpenDialogue: (_, _) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('搜索历史'), findsOneWidget);
      expect(find.byType(AppTag), findsNWidgets(3));
      await tester.tap(findForuiTooltip(tester, '移除搜索历史 云'));
      await tester.pumpAndSettle();
      expect(find.byType(AppTag), findsNWidgets(2));
      expect(container.read(searchHistoryProvider), ['MOON', '星']);
      expect(find.text('最近加入'), findsOneWidget);
      expect(find.byType(ComicContentRow), findsNWidgets(4));
      final recent = tester.widget<ComicContentRow>(
        find.byType(ComicContentRow).first,
      );
      expect(recent.item.comic.id, latest);
      expect(recent.item.chapterCount, 2);
      expect(find.byType(SliverGrid), findsNothing);
      expect(find.text('台词'), findsNothing);

      expect(find.text('Moon 最新'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('Oldest'), findsNothing);
      expect(find.text('Moon 私密'), findsNothing);
      key.currentState!.focusFirstResult();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(query.value, 'MOON');
      expect(
        find.descendant(
          of: find.byType(LibrarySearchContent),
          matching: find.byType(Divider),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<ComicContentRow>(find.byType(ComicContentRow))
            .item
            .chapterCount,
        2,
      );

      expect(find.text('最近加入'), findsNothing);
      expect(find.text('Moon 最新'), findsOneWidget);
      expect(find.text('Moon 私密'), findsNothing);
      query.value = '  moon  ';
      await tester.pumpAndSettle();
      expect(container.read(searchHistoryProvider), ['MOON', '星']);
      key.currentState!.focusFirstResult();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, latest);
      expect(container.read(searchHistoryProvider), ['MOON', '星']);
      query.value = '不存在';
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的漫画'), findsOneWidget);
      expect(find.text('已识别的页面中没有匹配的台词'), findsOneWidget);
      expect(container.read(searchHistoryProvider), ['MOON', '星']);
      query.value = '';
      await tester.pumpAndSettle();
      await tester.tap(findForuiTooltip(tester, '清空搜索历史'));
      await tester.pumpAndSettle();
      expect(find.text('搜索历史'), findsNothing);
      expect(storage.getStringList(LibraryStorageKeys.searchHistory), isNull);
      await tester.tap(find.text('Moon 最新'));
      await tester.pumpAndSettle();
      expect(container.read(searchHistoryProvider), isEmpty);

      final display = find.byKey(const ValueKey('search-book-display-options'));
      final recentCover = find.descendant(
        of: find.byType(ComicContentRow).first,
        matching: find.byType(ComicCover),
      );
      final initialSize = tester.getSize(recentCover);
      await tester.tap(display);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('放大缩略图'));
      await tester.pumpAndSettle();
      expect(tester.getSize(recentCover).width, greaterThan(initialSize.width));
      expect(
        storage.getDouble(LibraryStorageKeys.searchBookThumbnailScale),
        1.25,
      );
      await tester.tap(find.byKey(const ValueKey('search-book-layout-grid')));
      await tester.pumpAndSettle();
      expect(find.byType(SliverGrid), findsOneWidget);
      expect(find.byType(ComicContentRow), findsNothing);
      expect(storage.getString(LibraryStorageKeys.searchBookView), 'grid');
      await tester.tap(display);
      await tester.pumpAndSettle();

      opened = null;
      query.value = 'moon';
      await tester.pumpAndSettle();
      final result = tester.widget<ComicGridCard>(find.byType(ComicGridCard));
      expect(result.titleSpan!.children![1].toPlainText(), 'Moon');
      expect(find.text('Moon 私密'), findsNothing);
      key.currentState!.focusFirstResult();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, latest);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pumpAndSettle();
      query.dispose();
      await db.close();
    }
  });

  testWidgets('小屏与放大文字时连续滚动自动追加，可打开末尾长标题', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final queries = _BookQueryRecorder();
    final db = AppDatabase.forTesting(
      NativeDatabase.memory().interceptWith(queries),
    );
    final titles = List.generate(
      52,
      (i) =>
          '长标题 ${i.toString().padLeft(2, '0')} · 用于验证搜索结果在窄屏和放大文字下保持两行并可滚动打开的漫画名称',
    );
    var lastId = 0;
    for (final title in titles) {
      lastId = await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: title,
              sortKey: '同一排序键',
              sourcePath: '/test/$title',
            ),
          );
    }
    var opened = 0;
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            localStorageProvider.overrideWithValue(storage),
            libraryLocalDataSourceProvider.overrideWithValue(
              LibraryLocalDataSource(db),
            ),
            comicThumbnailProvider.overrideWith((ref, id) async => null),
          ],
          child: MaterialApp(
            builder: withForuiTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(2)),
                  child: LibrarySearchContent(
                    query: '长标题',
                    onQuerySelected: (_) {},
                    onOpenComic: (id) => opened = id,
                    onOpenDialogue: (_, _) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(queries.resultSizes, [6]);
      expect(tester.widget<Text>(find.text(titles.first)).maxLines, 2);
      expect(
        tester.widget<Text>(find.text(titles.first)).overflow,
        TextOverflow.ellipsis,
      );
      expect(
        tester.getRect(find.byType(CustomScrollView)).bottom,
        lessThanOrEqualTo(328),
      );
      expect(find.textContaining('显示全部'), findsNothing);
      expect(find.text(titles.last).hitTestable(), findsNothing);
      await tester.scrollUntilVisible(
        find.text(titles.last).hitTestable(),
        160,
        maxScrolls: 100,
      );
      await tester.pumpAndSettle();
      expect(queries.resultSizes, [6, 21, 41, 52]);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(-1, -1));
      await mouse.moveTo(
        tester.getCenter(find.text(titles.last).hitTestable()),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final lastTitle = find.text(titles.last);
      expect(lastTitle, findsNWidgets(2));
      for (final element in lastTitle.evaluate()) {
        final title = element.widget as Text;
        final match = (title.textSpan as TextSpan).children!
            .whereType<TextSpan>()
            .singleWhere((span) => span.text == '长标题');
        expect(match.style?.color, Theme.of(element).colorScheme.error);
      }
      await mouse.removePointer();
      await tester.pumpAndSettle();
      await tester.tap(find.text(titles.last));
      await tester.pumpAndSettle();
      expect(opened, lastId);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    }
  });
}
