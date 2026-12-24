import '../../helpers/forui_test_app.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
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
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart'
    show readingProgressRepositoryProvider;
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// 滚动模式回看跳动回归测试：
/// 1. 滚动回写产生的页码变化不得触发程序跳转（视口弹回）
/// 2. 滚动趋势预热：回看方向提前解码前方页面尺寸
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late Directory tempDir;
  late _FakeComicSource fakeSource;
  late int chapterId;
  late int chapter2Id;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tempDir = await Directory.systemTemp.createTemp('scroll_jump_regression_');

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
      Comic(id: 0, title: '回看回归', sortKey: '回看回归', sourcePath: tempDir.path),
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

    // 第二本书：仅 1 章 3 页（跨书重开时残留 chapterIndex 越界场景）
    final chapter2 = Directory('${tempDir.path}/chapter-short');
    await chapter2.create();
    for (var i = 1; i <= 3; i++) {
      await File(
        '${chapter2.path}/$i.png',
      ).writeAsBytes(List<int>.filled(64, 0x89));
    }
    final comic2 = (await comicRepo.saveComic(
      Comic(id: 0, title: '短篇', sortKey: '短篇', sourcePath: tempDir.path),
    )).dataOrNull!;
    final savedChapter2 = (await chapterRepo.saveChapter(
      Chapter(
        id: 0,
        comicId: comic2.id,
        title: '唯一话',
        path: chapter2.path,
        sortKey: 'c1',
      ),
    )).dataOrNull!;
    chapter2Id = savedChapter2.id;

    fakeSource = _FakeComicSource();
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

  // Drain real database stream cancellation before WidgetTester checks timers.
  void testReaderWidget(String name, WidgetTesterCallback body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.runAsync(
          container.read(readerControllerProvider.notifier).onExit,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }
    });
  }

  testReaderWidget('滚动回写页码后视口不得跳转（不弹回）', (tester) async {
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

    // fit=screen 的连续模式：行高 = 视口高（1200），布局确定
    await container
        .read(readerControllerProvider.notifier)
        .updateConfig(const ReaderConfig(mode: ReaderMode.continuous));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    // 程序翻页到第 8 页（行 8），等待跳转完成
    container.read(readerControllerProvider.notifier).setPage(8);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(container.read(readerControllerProvider).pageIndex, 8);

    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(ScrollablePositionedList),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    // 模拟用户向上慢滚一行（内容向下拖 1200px，慢速拖拽惯性很小）
    await tester.timedDragFrom(
      const Offset(400, 600),
      const Offset(0, 1200),
      const Duration(milliseconds: 1200),
    );
    // 充分消化残余惯性 + 越过 72ms 防抖阈值（flush 提交页码）
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    final settledPixels = scrollable.position.pixels;
    final settledPage = container.read(readerControllerProvider).pageIndex;

    // 回写已提交：页码离开 8（最佳行翻转发生过）
    expect(settledPage, lessThan(8), reason: '向上慢滚一行后页码应通过回写离开第 8 页');
    expect(settledPixels, lessThan(9 * 1200.0), reason: '视口应已向上回看（滚动偏移减小）');

    // 关键断言：回写完成后再等一段时间，视口不得被任何程序跳转
    // 拉回（旧行为会把行首/下一行弹回视口，即「跳回后一页」）
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(
      scrollable.position.pixels,
      closeTo(settledPixels, 1),
      reason: '滚动回写产生的页码变化不得触发程序跳转（视口弹回）',
    );
    expect(
      container.read(readerControllerProvider).pageIndex,
      settledPage,
      reason: '停稳后页码应保持稳定',
    );
  });

  testReaderWidget('点击左右翻页：目标页顶部对齐视口顶部', (tester) async {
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

    // fit=screen 连续模式：行高 = 视口高（1200）；LTR：左 = 上一页
    await container
        .read(readerControllerProvider.notifier)
        .updateConfig(
          const ReaderConfig(
            mode: ReaderMode.continuous,
            direction: ReadingDirection.ltr,
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    container.read(readerControllerProvider.notifier).setPage(5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(container.read(readerControllerProvider).pageIndex, 5);

    // 单击需等待双击判定，之后再逐帧推进 800ms 翻页动画。
    // 滚动动画尚未结束时，Scrollable 会拦截下一次按下。
    Future<void> turnAt(Offset point) async {
      await tester.tapAt(point);
      await tester.pump(kDoubleTapTimeout);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await turnAt(const Offset(700, 600));
    expect(
      container.read(readerControllerProvider).pageIndex,
      6,
      reason: '点击右侧应翻到下一页',
    );
    // 左右点击带动画滚动（scrollTo），不再 jumpTo 重锚定归零；
    // fit=screen 行高=视口高，下一页后主列表应前进约一个视口。
    // ScrollablePositionedList 有主/副两套列表，取已产生位移的那套。
    final maxPixels = tester
        .stateList<ScrollableState>(
          find.descendant(
            of: find.byType(ScrollablePositionedList),
            matching: find.byType(Scrollable),
          ),
        )
        .map((s) => s.position.pixels)
        .fold<double>(0, (a, b) => a > b ? a : b);
    expect(maxPixels, greaterThan(600), reason: '下一页应动画滚动离开当前页（pixels 未推进）');

    // 点击左侧（LTR：上一页）→ 第 5 页顶部对齐视口顶部
    await turnAt(const Offset(100, 600));
    expect(
      container.read(readerControllerProvider).pageIndex,
      5,
      reason: '点击左侧应翻到上一页',
    );
    // 回到上一页后，可见内容应再次对齐：目标页顶部贴近视口顶。
    final topAligned = tester
        .stateList<ScrollableState>(
          find.descendant(
            of: find.byType(ScrollablePositionedList),
            matching: find.byType(Scrollable),
          ),
        )
        .map((s) => s.position.pixels)
        .any((p) => p < 2 || (p - 1200).abs() < 2);
    expect(topAligned, isTrue, reason: '上一页顶部应滚动到视口顶部');
  });

  testReaderWidget('连续滚动回滚：占位符与真实行高一致，不得弹回后一页', (tester) async {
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

    // 连续滚动 + 手动边距：真实渲染为裁切后高度（800×0.6/0.8=600），
    // 占位符若用未裁切尺寸（800），行在「占位符 ↔ 真图」间切换时
    // 视口上方行高突变 → 内容被弹回后面的页（155→154→153 跳回 155）
    await container
        .read(readerControllerProvider.notifier)
        .updateConfig(
          const ReaderConfig(
            mode: ReaderMode.continuous,
            margins: CropMargins(left: 0.1, top: 0.2, right: 0.1, bottom: 0.2),
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    container.read(readerControllerProvider.notifier).setPage(8);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(ScrollablePositionedList),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    // 多段慢速向上回滚（每次约 1.5 行），逐段检查停稳后视口
    // 不得出现「向前（往后页方向）弹跳」
    for (var round = 0; round < 4; round++) {
      await tester.timedDragFrom(
        const Offset(400, 600),
        const Offset(0, 900),
        const Duration(milliseconds: 1200),
      );
      // 消化惯性 + 72ms 防抖提交 + 迟到的尺寸/字节解码落地
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      final settledPixels = scrollable.position.pixels;

      // 关键断言：停稳后再等一段时间（模拟异步高度就绪 / 窗口重算），
      // 视口不得向前弹回（只允许向下继续回看方向的微小惯性）
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(
        scrollable.position.pixels,
        lessThanOrEqualTo(settledPixels + 1),
        reason:
            '第 $round 段回滚停稳后视口被弹回后面的页面'
            '（占位符行高 ≠ 裁切后真实行高）',
      );
    }

    // 整体必须真正向上回看（页码显著离开 8）
    expect(
      container.read(readerControllerProvider).pageIndex,
      lessThan(6),
      reason: '连续回滚后应已回看到第 6 页之前',
    );
  });

  test('滚动趋势预热：light 只补最近页，停稳后可补齐前方尺寸', () async {
    await container.read(readerControllerProvider.notifier).open(1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await container
        .read(readerControllerProvider.notifier)
        .updateConfig(const ReaderConfig(mode: ReaderMode.continuous));
    await Future<void>.delayed(const Duration(milliseconds: 80));

    final chapterPath = container
        .read(readerControllerProvider)
        .currentChapter!
        .path;

    // 直接落到第 6 页（不走 setPage 的整窗预热，隔离 warmScrollAhead 行为）
    container.read(readerControllerProvider.notifier).syncViewportPage(6);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // 拖动中 light 预热：只补回看方向最近 2 页（5、4）
    container
        .read(readerControllerProvider.notifier)
        .warmScrollAhead(6, backward: true);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(
      container.read(pageDimensionsProvider((chapterPath, 5))).hasValue,
      isTrue,
      reason: 'light 预热应覆盖最近的第 5 页',
    );
    expect(
      container.read(pageDimensionsProvider((chapterPath, 4))).hasValue,
      isTrue,
      reason: 'light 预热应覆盖最近的第 4 页',
    );

    // 停稳后补齐：前方更远的页也应就绪
    container
        .read(readerControllerProvider.notifier)
        .warmViewportAhead(6, backward: true);
    await Future<void>.delayed(const Duration(milliseconds: 300));

    for (var i = 1; i <= 5; i++) {
      final state = container.read(pageDimensionsProvider((chapterPath, i)));
      expect(state.hasValue, isTrue, reason: '回看方向前方第 $i 页尺寸应已完成预热解码');
    }
  });

  test('open 定位跳转：指定章节页码优先于历史进度', () async {
    // 历史进度：第 3 页
    await container
        .read(readingProgressRepositoryProvider)
        .saveProgress(
          ReadingProgress(comicId: 1, chapterId: chapterId, page: 3),
        );

    // 无定位参数：恢复历史进度
    await container.read(readerControllerProvider.notifier).open(1);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(container.read(readerControllerProvider).pageIndex, 3);

    // 定位跳转：同章节第 7 页（详情页喜欢页缩略图点击）
    await container
        .read(readerControllerProvider.notifier)
        .open(1, initialChapterId: chapterId, initialPage: 7);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final session = container.read(readerControllerProvider);
    expect(session.currentChapter!.id, chapterId);
    expect(session.pageIndex, 7);
  });

  test('慢解码时定位跳转只阻塞中心页尺寸，不串行等待整窗', () async {
    // 先以默认配置打开并切连续模式（缓存前段页面尺寸）
    await container.read(readerControllerProvider.notifier).open(1);
    await container
        .read(readerControllerProvider.notifier)
        .updateConfig(const ReaderConfig(mode: ReaderMode.continuous));

    // 每页读取 100ms：若串行等待整个预热窗口（约 12 页）将远超 1s
    fakeSource.readDelay = const Duration(milliseconds: 100);

    // 定位到第 9 页（避开前面 open 已预热的 0~7 页，强制真实解码）
    final sw = Stopwatch()..start();
    await container
        .read(readerControllerProvider.notifier)
        .open(1, initialChapterId: chapterId, initialPage: 9);
    sw.stop();
    fakeSource.readDelay = null;

    // open 正常返回（慢解码不挂起），且总耗时只含中心页一次等待
    expect(
      sw.elapsed,
      lessThan(const Duration(milliseconds: 1200)),
      reason:
          '定位跳转只应阻塞等待中心页尺寸（~100ms），'
          '串行等待整窗预热会造成数秒黑屏假死',
    );

    final session = container.read(readerControllerProvider);
    expect(session.pageIndex, 9);
    expect(session.pages.length, 10);
    // 中心页尺寸在 open 返回前已就绪（防 jumpTo 行高跳变）
    final chapterPath = session.currentChapter!.path;
    expect(
      container.read(pageDimensionsProvider((chapterPath, 9))).hasValue,
      isTrue,
      reason: '中心页尺寸应已阻塞解码完成',
    );
  });

  test('open 重置上一会话残留：跨书重开期间不渲染旧数据', () async {
    // 第一次：打开书 1（10 页，chapterIndex = 0）
    await container.read(readerControllerProvider.notifier).open(1);
    expect(container.read(readerControllerProvider).pages.length, 10);

    // 第二次：跨书打开书 2（仅 1 章），章节扫描放慢以观察加载中状态
    fakeSource.getPagesDelay = const Duration(milliseconds: 150);
    final opening = container
        .read(readerControllerProvider.notifier)
        .open(2, initialChapterId: chapter2Id, initialPage: 2);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    final midSession = container.read(readerControllerProvider);
    // 旧会话残留已清空：否则 UI 渲染旧 pages（跨书时 currentChapter
    // 越界为 null → 纯黑屏零尺寸盒子 → 鼠标 hit test 断言连发）
    expect(midSession.pages, isEmpty, reason: '重开时旧 pages 必须被清空');
    expect(midSession.loading, isTrue, reason: '加载中应处于 loading 态');

    await opening;
    fakeSource.getPagesDelay = null;

    final session = container.read(readerControllerProvider);
    expect(session.currentChapter!.id, chapter2Id);
    expect(session.pageIndex, 2);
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

  /// 模拟大图慢读取（真实大文件 IO / 尺寸解码耗时）
  Duration? readDelay;

  /// 模拟大章节慢扫描（目录 / 压缩包条目枚举耗时）
  Duration? getPagesDelay;

  @override
  Future<void> dispose() async {}

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async {
    if (getPagesDelay != null) {
      await Future<void>.delayed(getPagesDelay!);
    }
    return [
      for (var i = 0; i < 10; i++)
        PageEntry(index: i, name: '$i.png', size: _pngBytes.length),
    ];
  }

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    readCount++;
    if (readDelay != null) {
      await Future<void>.delayed(readDelay!);
    }
    return _pngBytes;
  }
}
