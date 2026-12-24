import '../../helpers/forui_test_app.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';

/// 喜欢页角标回归测试：
/// 连续滚动适应宽度等模式下行高由内容决定（高度无界），
/// 角标 Stack 若把内容包成 Positioned.fill（全定位子节点），
/// Stack 会取 constraints.biggest 作为自身尺寸 → 高度无穷 →
/// 触发 RenderStack 的 size.isFinite 断言，页面消失并连发布局异常。
/// 喜欢状态与阅读进度都会持久化，重开书籍首屏即复现。
void main() {
  group('FavoritePageOverlay 布局契约', () {
    Finder badgeFinder() => find.byWidgetPredicate(
      (w) => w is AppHeartIcon && w.filled && w.size == 14,
    );

    testWidgets('无界高度（滚动模式行）：尺寸跟随内容，无断言异常', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            backgroundColor: Colors.black,
            // 滚动模式：行高由内容决定，主轴高度无界
            body: ListView(
              children: [
                FavoritePageOverlay(
                  child: const SizedBox(
                    width: double.infinity,
                    height: 400,
                    child: ColoredBox(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(badgeFinder(), findsOneWidget);
      // Stack 尺寸 = 内容尺寸（不是视口/无穷大）
      expect(
        tester.getSize(find.byType(FavoritePageOverlay)),
        const Size(800, 400),
      );
    });

    testWidgets('有界约束（翻页模式行）：撑满约束，无断言异常', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            backgroundColor: Colors.black,
            body: SizedBox(
              width: 800,
              height: 600,
              child: FavoritePageOverlay(
                child: SizedBox(
                  width: double.infinity,
                  height: double.infinity,
                  child: ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(badgeFinder(), findsOneWidget);
      expect(
        tester.getSize(find.byType(FavoritePageOverlay)),
        const Size(800, 600),
      );
    });
  });

  group('阅读器集成（连续滚动模式）', () {
    late AppDatabase db;
    late ProviderContainer container;
    late Directory tempDir;
    late int chapterId;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting(NativeDatabase.memory());
      tempDir = await Directory.systemTemp.createTemp(
        'favorite_badge_regress_',
      );

      // 全局默认配置 = 连续滚动（行高由内容决定，高度无界）
      await db.appSettingDao.set(
        'reader_config',
        jsonEncode(
          const ReaderConfig(
            mode: ReaderMode.continuous,
            fit: PageFit.width,
          ).toJson(),
        ),
      );

      final chapter = Directory('${tempDir.path}/chapter');
      await chapter.create();
      for (var i = 1; i <= 10; i++) {
        await File(
          '${chapter.path}/$i.png',
        ).writeAsBytes(List<int>.filled(64, 0x89));
      }

      final local = LibraryLocalDataSource(db);
      final comicRepo = ComicRepositoryImpl(local);
      final chapterRepo = ChapterRepositoryImpl(local);
      final comic = (await comicRepo.saveComic(
        Comic(id: 0, title: '角标回归', sortKey: '角标回归', sourcePath: tempDir.path),
      )).dataOrNull!;
      final savedChapter = (await chapterRepo.saveChapter(
        Chapter(
          id: 0,
          comicId: comic.id,
          title: '第1话',
          path: chapter.path,
          sortKey: 'c1',
        ),
      )).dataOrNull!;
      chapterId = savedChapter.id;

      final fakeSource = _FakeComicSource();
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          readerEngineProvider.overrideWithValue(_FakeReaderEngine(fakeSource)),
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
        ],
      );
      container.listen(readerControllerProvider, (_, _) {});
      addTearDown(container.dispose);
      addTearDown(() => tempDir.delete(recursive: true));
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> pumpReader(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            builder: withForuiTheme,
            home: ReaderPage(comicId: 1),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('已喜欢页成为当前页：不触发布局异常', (tester) async {
      // 上次会话已喜欢第 0 页（持久化到 DB），open 时一次性读入
      await ComicRepositoryImpl(
        LibraryLocalDataSource(db),
      ).setFavoritePage(1, chapterId, 0, true);

      await pumpReader(tester);
      // 持久化的喜欢页已恢复到会话状态
      final session = container.read(readerControllerProvider);
      expect(
        session.favoritePages,
        contains((session.currentChapter!.path, 0)),
      );

      // 程序翻页回到第 0 页：已喜欢页成为当前页并进入渲染窗口，
      // 旧实现的角标 Stack 以无界高度触发 size.isFinite 断言
      container.read(readerControllerProvider.notifier).setPage(0);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(tester.takeException(), isNull);
      expect(container.read(readerControllerProvider).displayPageIndex, 0);
      // 干净卸载阅读器，避免下一测试卸载时读到已销毁的容器
      await tester.runAsync(
        container.read(readerControllerProvider.notifier).onExit,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    });

    testWidgets('喜欢当前页：状态更新且不触发布局异常', (tester) async {
      await pumpReader(tester);
      final session = container.read(readerControllerProvider);
      expect(session.config.mode, ReaderMode.continuous);
      final page = session.displayPageIndex;

      final toggled = await container
          .read(readerControllerProvider.notifier)
          .toggleFavoritePage();
      expect(toggled, isTrue);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(tester.takeException(), isNull);
      expect(
        container.read(readerControllerProvider).favoritePages,
        contains((session.currentChapter!.path, page)),
      );
      // 干净卸载阅读器，避免下一测试卸载时读到已销毁的容器
      await tester.runAsync(
        container.read(readerControllerProvider.notifier).onExit,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    });
  });
}

class _FakeReaderEngine implements ReaderEngine {
  const _FakeReaderEngine(this.source);

  final ComicSource source;

  @override
  ComicSource sourceFor(String chapterPath) => source;
}

class _FakeComicSource implements ComicSource {
  static final Uint8List _pngBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
  );

  @override
  Future<void> dispose() async {}

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async {
    return [
      for (var i = 0; i < 10; i++)
        PageEntry(index: i, name: '$i.png', size: _pngBytes.length),
    ];
  }

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    return _pngBytes;
  }
}
