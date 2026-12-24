import 'package:flutter_starter/shared/widgets/app_slider.dart';
import '../../helpers/forui_test_app.dart';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/reader/presentation/views/continuous_scroll.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late Directory tempDir;
  late _FakeComicSource fakeSource;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tempDir = await Directory.systemTemp.createTemp('reader_perf_regression_');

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
      Comic(id: 0, title: '性能回归', sortKey: '性能回归', sourcePath: tempDir.path),
    )).dataOrNull!;
    await chapterRepo.saveChapter(
      Chapter(
        id: 0,
        comicId: comic.id,
        title: '第1话',
        path: chapter.path,
        sortKey: 'c1',
      ),
    );

    fakeSource = _FakeComicSource();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        readerEngineProvider.overrideWithValue(_FakeReaderEngine(fakeSource)),
        // Phase 9：comicRepository 传递依赖同步事件接收器 → 本机身份存储
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
      ],
    );
    container.listen(readerControllerProvider, (_, _) {});
    addTearDown(container.dispose);
    addTearDown(() => tempDir.delete(recursive: true));
  });

  test('Android 高像素密度屏幕应按实际像素密度解码', () {
    expect(readerImageDecodePixelRatio(3), 3);
  });

  tearDown(() async {
    await db.close();
  });

  // Exit while the test body can still drain Drift's zero-duration stream
  // cancellation. Widget binding invariant checks run before addTearDown.
  void testReaderWidget(String name, WidgetTesterCallback body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.runAsync(
          container.read(readerControllerProvider.notifier).onExit,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });
  }

  test('连续模式翻到下一页时不应让远处页面 render hint 全量刷新', () async {
    await container.read(readerControllerProvider.notifier).open(1);
    await container
        .read(readerControllerProvider.notifier)
        .updateConfig(const ReaderConfig(mode: ReaderMode.continuous));

    final notifications = <int, int>{for (var i = 0; i < 10; i++) i: 0};
    final subs = <ProviderSubscription<ReaderPageRenderHint>>[];
    for (var i = 0; i < 10; i++) {
      subs.add(
        container.listen(
          pageRenderHintProvider(('chapter', i)),
          (_, _) => notifications[i] = notifications[i]! + 1,
          fireImmediately: false,
        ),
      );
    }
    addTearDown(() {
      for (final sub in subs) {
        sub.close();
      }
    });

    container.read(readerControllerProvider.notifier).setPage(1);

    final changedPages = notifications.entries
        .where((entry) => entry.value > 0)
        .map((entry) => entry.key)
        .toList();

    expect(
      changedPages.length,
      lessThanOrEqualTo(6),
      reason: '翻一页不应该让全部页面 render hint 一起失效',
    );
  });

  test('连续模式中当前页前后的可见页必须以正常清晰度解码', () {
    const session = ReaderSession(
      config: ReaderConfig(mode: ReaderMode.continuous),
      pageIndex: 3,
      renderWindowStart: 2,
      renderWindowEnd: 6,
      preloadPages: [4, 2, 5, 1],
    );

    for (final pageIndex in [2, 3, 4, 5, 6]) {
      expect(
        session.renderHintForPage(pageIndex).quality,
        PageDecodeQuality.normal,
        reason: '可见页 $pageIndex 不应以低清预览尺寸解码',
      );
    }
  });

  test('拖动预览不应触发页面字节读取', () async {
    await container.read(readerControllerProvider.notifier).open(1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    fakeSource.readCount = 0;

    container.read(readerControllerProvider.notifier).previewPage(1);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(fakeSource.readCount, 0, reason: '预览态应该只更新本地位置，不应在拖动过程中读取页面字节');
  });

  test('预览停顿后应跟随预览页更新渲染窗口并预加载前后页', () async {
    await container.read(readerControllerProvider.notifier).open(1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    fakeSource.readCount = 0;
    // 初始窗口以第 0 页为中心（单页模式：before 1 / after 2）
    expect(container.read(readerControllerProvider).renderWindowEnd, 2);

    container.read(readerControllerProvider.notifier).previewPage(5);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // 快速拖动阶段：窗口不移动、不读盘
    expect(
      container.read(readerControllerProvider).renderWindowEnd,
      2,
      reason: '拖动瞬间渲染窗口不应移动',
    );
    expect(fakeSource.readCount, 0);

    // 停顿后：渲染窗口跟随预览页，前后页开始加载
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final session = container.read(readerControllerProvider);
    expect(session.renderWindowStart, lessThanOrEqualTo(5));
    expect(session.renderWindowEnd, greaterThanOrEqualTo(5));
    expect(fakeSource.readCount, greaterThan(0), reason: '停顿后应预加载预览页附近页面');

    container.read(readerControllerProvider.notifier).commitCurrentPage();
  });

  test('连续滚动同步视口时不应立刻触发预热和预加载', () async {
    await container.read(readerControllerProvider.notifier).open(1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await container
        .read(readerControllerProvider.notifier)
        .updateConfig(const ReaderConfig(mode: ReaderMode.continuous));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    fakeSource.readCount = 0;

    container.read(readerControllerProvider.notifier).syncViewportPage(1);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(fakeSource.readCount, 0, reason: '连续滚动中的页码同步应当轻量，正式预热应延后到停下后再做');
  });

  testReaderWidget('进度条预览不应触发原图读取', (tester) async {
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
    await tester.pump(const Duration(milliseconds: 200));

    container.read(readerControllerProvider.notifier).toggleMenu();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    fakeSource.readCount = 0;
    container.read(readerControllerProvider.notifier).previewPage(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(fakeSource.readCount, 0, reason: '进度条预览应该走低成本缩略图，而不是读取原图 bytes');
  });

  testReaderWidget('拖动进度条时应实时预览对应页且不读取原图', (tester) async {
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
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(container.read(readerControllerProvider).pages, isNotEmpty);

    container.read(readerControllerProvider.notifier).toggleMenu();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final slider = find.byType(AppSlider);
    expect(slider, findsOneWidget);
    final previewedPages = <int>[];
    final subscription = container.listen(readerControllerProvider, (_, next) {
      if (next.isPreviewing) previewedPages.add(next.displayPageIndex);
    });
    addTearDown(subscription.close);

    final sliderWidget = tester.widget<AppSlider>(slider);
    sliderWidget.onChanged!(6);
    await tester.pump(const Duration(milliseconds: 60));

    expect(previewedPages, isNotEmpty, reason: '松手前就应更新预览页');
    expect(previewedPages.last, greaterThan(0));
    sliderWidget.onChangeEnd!(6);
    await tester.pump();
    expect(
      container.read(readerControllerProvider).isPreviewing,
      isFalse,
      reason: '松手后应提交最后一个预览页',
    );
  });

  testReaderWidget('分页阅读实时缩窗，图片只在停稳后更新解码尺寸', (tester) async {
    const initialSize = Size(850, 1020);
    const finalSize = Size(1040, 460);
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = initialSize * 2;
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
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();

    final pageView = find.byType(PageView);
    final currentImage = find.byWidgetPredicate(
      (widget) => widget is PageImage && widget.pageIndex == 0,
    );
    final controller = tester.widget<PageView>(pageView).controller;
    expect(tester.widget<PageImage>(currentImage).layoutSize, initialSize);

    for (final size in [
      const Size(1240, 1020),
      const Size(1240, 580),
      const Size(1040, 580),
      finalSize,
    ]) {
      tester.view.physicalSize = (size + const Offset(16, 8)) * 2;
      tester.view.physicalSize = size * 2;
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getSize(pageView), size);
      expect(tester.widget<PageView>(pageView).controller, same(controller));
      expect(tester.widget<PageImage>(currentImage).layoutSize, initialSize);
      expect(tester.takeException(), isNull);
    }
    await tester.pump(const Duration(milliseconds: 251));
    expect(tester.widget<PageImage>(currentImage).layoutSize, finalSize);
    expect(tester.takeException(), isNull);
  });

  testReaderWidget('连续模式窗口尺寸变化不应崩溃且应保持当前页', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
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
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();

      // fit=screen 的连续模式：每行固定为视口高度，行高不依赖图片加载，
      // 布局完全确定（避免占位符行高漂移干扰）。
      // 占位符含无限旋转动画，pumpAndSettle 永不 settle，用固定时长推进。
      final reader = container.read(readerControllerProvider.notifier);
      const config = ReaderConfig(
        mode: ReaderMode.continuous,
        fit: PageFit.screen,
      );
      await reader.updateConfig(config);
      await reader.updateConfig(config); // 切换模式先应用该模式的默认适配。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final scroll = find.byType(ContinuousScroll);
      final listState = tester.state<ContinuousScrollState>(scroll);
      final scrollable = find.descendant(
        of: scroll,
        matching: find.byType(Scrollable),
      );
      reader.setPage(8);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final position = tester.state<ScrollableState>(scrollable).position;
      // 用真实像素偏移停在第 9 页中部，验证缩窗后保留页内位置。
      position.jumpTo(position.viewportDimension * .3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(container.read(readerControllerProvider).pageIndex, 8);
      expect(reader.currentViewportPosition?.pageFraction, closeTo(.3, .01));
      final pageImages = find.descendant(
        of: scroll,
        matching: find.byType(PageImage),
      );
      final anchorImage = find.byWidgetPredicate(
        (widget) => widget is PageImage && widget.pageIndex == 8,
      );
      final beforeResize = tester.widget<ContinuousScroll>(scroll).viewportSize;

      for (final size in [
        const Size(400, 700),
        const Size(920, 700),
        const Size(920, 510),
        const Size(430, 340),
      ]) {
        // Native window notifications can arrive several times before a frame.
        tester.view.physicalSize = Size(size.width + 12, size.height + 8);
        tester.view.physicalSize = size;
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.state<ContinuousScrollState>(scroll), same(listState));
        expect(
          tester.state<ScrollableState>(scrollable).position,
          same(position),
        );
        expect(container.read(readerControllerProvider).pageIndex, 8);
        expect(tester.widget<ContinuousScroll>(scroll).viewportSize, size);
        expect(
          tester.getTopLeft(anchorImage).dy - tester.getTopLeft(scroll).dy,
          closeTo(-size.height * .3, 1),
        );
        expect(
          tester.widget<PageImage>(pageImages.first).layoutSize,
          beforeResize,
        );
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 80));
      }
      // 越过 250ms 尺寸稳定阈值，让位置监听恢复并同步页码
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(container.read(readerControllerProvider).pageIndex, 8);
      expect(reader.currentViewportPosition?.pageFraction, closeTo(.3, .01));
      expect(
        tester.widget<PageImage>(pageImages.first).layoutSize,
        const Size(430, 340),
      );
    } finally {
      // invariant 校验先于 tearDown 执行，必须在测试体内重置。
      debugDefaultTargetPlatformOverride = null;
    }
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

  int readCount = 0;

  @override
  Future<void> dispose() async {}

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => [
    for (var i = 0; i < 10; i++)
      PageEntry(index: i, name: '$i.png', size: _pngBytes.length),
  ];

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    readCount++;
    return _pngBytes;
  }
}
