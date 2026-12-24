import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_list_item.dart';
import 'package:flutter_starter/features/library/presentation/pages/directory_content_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/history_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_content_row.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_grid_card.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  late AppDatabase db;
  late LocalStorage storage;
  final public = ComicListItem(
    comic: Comic(
      id: 1,
      title: '公开漫画',
      sortKey: 'public',
      sourcePath: '/public',
      lastReadAt: DateTime(2024, 6, 15, 12),
    ),
    chapterCount: 1,
  );
  const private = ComicListItem(
    comic: Comic(
      id: 2,
      title: '隐私漫画',
      sortKey: 'private',
      sourcePath: '/private',
      isPrivate: true,
    ),
    chapterCount: 1,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() async => db.close());

  Future<void> mount(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localStorageProvider.overrideWithValue(storage),
          historyProvider.overrideWith((_) => Stream.value([public])),
          libraryRootsProvider.overrideWith((_) => Stream.value(const [])),
          comicsByRootProvider(1).overrideWith((_) => Stream.value([public])),
          privacyComicsProvider.overrideWith((_) => Stream.value([private])),
        ],
        child: MaterialApp(builder: withForuiTheme, home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<void> toggle(WidgetTester tester, String prefix) async {
    await tester.tap(find.byKey(ValueKey('$prefix-display-options')));
    await tester.pumpAndSettle();
  }

  testWidgets('历史列表切换封面布局并保留日期分组，重开沿用布局和缩略图大小', (tester) async {
    const prefix = 'reading-history';
    final date = find.text('2024 年 6 月 15 日');
    try {
      await mount(tester, const HistoryPage());
      expect(date, findsOneWidget);
      expect(find.byType(ComicContentRow), findsOneWidget);
      expect(find.text('清空记录'), findsOneWidget);
      await toggle(tester, prefix);
      await tester.tap(find.byTooltip('放大缩略图'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(ComicCover)), const Size.square(50));
      await tester.tap(find.byKey(const ValueKey('$prefix-layout-grid')));
      await tester.pumpAndSettle();
      expect(date, findsOneWidget);
      expect(find.byType(ComicGridCard), findsOneWidget);
      expect(storage.getString(LibraryStorageKeys.historyView), 'grid');
      expect(storage.getDouble(LibraryStorageKeys.historyThumbnailScale), 1.25);
      await unmount(tester);

      await mount(tester, const Scaffold(body: HistoryPage(embedded: true)));
      expect(date, findsOneWidget);
      expect(find.byType(ComicGridCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('公开与隐私目录各自保存展示偏好，锁定立即隐藏私有封面', (tester) async {
    const prefix = 'directory-comics';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    try {
      await mount(tester, const DirectoryContentPage(title: '公开目录', rootId: 1));
      expect(find.byType(ComicContentRow), findsOneWidget);
      await toggle(tester, prefix);
      await tester.tap(find.byKey(const ValueKey('$prefix-layout-grid')));
      await tester.pumpAndSettle();
      expect(find.byType(ComicGridCard), findsOneWidget);
      expect(storage.getString(LibraryStorageKeys.directoryComicsView), 'grid');
      await unmount(tester);

      await mount(
        tester,
        const DirectoryContentPage(title: '隐私目录', privacy: true),
      );
      final trigger = find.byKey(const ValueKey('$prefix-display-options'));
      expect(trigger, findsNothing);
      final access = ProviderScope.containerOf(
        tester.element(find.byType(DirectoryContentPage)),
      ).read(privacyFolderUnlockedProvider.notifier);
      access.unlock();
      await tester.pumpAndSettle();
      expect(find.byType(ComicCover), findsOneWidget);
      await toggle(tester, prefix);
      await tester.tap(find.byKey(const ValueKey('$prefix-layout-list')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ComicContentRow>(find.byType(ComicContentRow))
            .showActions,
        isFalse,
      );
      await tester.tap(find.byTooltip('缩小缩略图'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(ComicCover)), const Size.square(30));
      expect(
        storage.getString(LibraryStorageKeys.privateDirectoryComicsView),
        'list',
      );
      expect(
        storage.getDouble(
          LibraryStorageKeys.privateDirectoryComicsThumbnailScale,
        ),
        .75,
      );
      access.lock();
      await tester.pumpAndSettle();
      expect(find.byType(ComicCover), findsNothing);
      expect(trigger, findsNothing);
      expect(storage.getString(LibraryStorageKeys.directoryComicsView), 'grid');
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });
}
