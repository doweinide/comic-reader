import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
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
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_gesture.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

/// ReaderController 进度流转测试（内存 DB + 真实临时图片目录）
///
/// 覆盖：打开恢复 → 翻页 → 跨章 → 退出保存 → 重新打开恢复。
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late Directory tempDir;

  final pngBytes = List<int>.filled(64, 0x89);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tempDir = await Directory.systemTemp.createTemp('reader_session_');

    // 两章漫画：第1话 3 页、第2话 2 页
    final chapter1 = Directory('${tempDir.path}/c1');
    final chapter2 = Directory('${tempDir.path}/c2');
    await chapter1.create();
    await chapter2.create();
    for (final name in ['1.png', '2.png', '3.png']) {
      await File('${chapter1.path}/$name').writeAsBytes(pngBytes);
    }
    for (final name in ['1.png', '2.png']) {
      await File('${chapter2.path}/$name').writeAsBytes(pngBytes);
    }

    final local = LibraryLocalDataSource(db);
    final comicRepo = ComicRepositoryImpl(local);
    final chapterRepo = ChapterRepositoryImpl(local);

    final comic = (await comicRepo.saveComic(
      Comic(id: 0, title: '测试漫画', sortKey: '测试漫画', sourcePath: tempDir.path),
    )).dataOrNull!;
    for (final (index, dir) in [chapter1, chapter2].indexed) {
      await chapterRepo.saveChapter(
        Chapter(
          id: 0,
          comicId: comic.id,
          title: '第${index + 1}话',
          path: dir.path,
          sortKey: 'c${index + 1}',
        ),
      );
    }

    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // Phase 9：comicRepository 传递依赖同步事件接收器 → 本机身份存储
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
      ],
    );
    // 保持订阅，避免 AutoDispose provider 在 await 间隙被回收
    container.listen(readerControllerProvider, (_, _) {});
    addTearDown(container.dispose);
    addTearDown(() => tempDir.delete(recursive: true));
  });

  tearDown(() async => db.close());

  ReaderController controller() =>
      container.read(readerControllerProvider.notifier);
  ReaderSession session() => container.read(readerControllerProvider);

  test('打开 → 首章首页；翻页推进；退出保存进度', () async {
    await controller().open(1);
    expect(session().chapterIndex, 0);
    expect(session().pageIndex, 0);
    expect(session().pages.length, 3);

    await controller().nextPage();
    await controller().nextPage();
    expect(session().pageIndex, 2);

    // 末页再翻 → 进入下一章
    await controller().nextPage();
    expect(session().chapterIndex, 1);
    expect(session().pageIndex, 0);
    expect(session().pages.length, 2);

    // 退出保存
    await controller().onExit();
    final progress =
        (await container.read(readingProgressRepositoryProvider).getProgress(1))
            .dataOrNull;
    expect(progress, isNotNull);
    expect(progress!.chapterId, session().chapters[1].id);
    expect(progress.page, 0);
  });

  test('保存进度后重新打开恢复位置', () async {
    await controller().open(1);
    await controller().nextPage(); // 第 1 话第 2 页（index 1）
    await controller().onExit();

    // 模拟重新进入阅读器
    await controller().open(1);
    expect(session().chapterIndex, 0);
    expect(session().pageIndex, 1);
  });

  test('打开跨页书签按保存的选区和当前裁边定位，旧书签沿用阅读锚点', () async {
    final short = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGPQLd7yHxkzkC4AANsoJTFFwfqKAAAAAElFTkSuQmCC',
    );
    final tall = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAoCAYAAADZn1szAAAAFklEQVR4nGPQLd7yHxkzjAqMCgw+AQAr23Pw3g45TAAAAABJRU5ErkJggg==',
    );
    await File('${tempDir.path}/c2/1.png').writeAsBytes(short);
    await File('${tempDir.path}/c2/2.png').writeAsBytes(tall);
    final reader = controller();
    await reader.open(1);
    final chapter = session().chapters[1];
    await reader.updateConfig(
      session().config.copyWith(
        mode: ReaderMode.continuous,
        fit: PageFit.width,
        margins: const CropMargins(top: .2),
      ),
    );
    final cropped = Bookmark(
      id: 1,
      comicId: 1,
      chapterId: chapter.id,
      page: 0,
      pageFraction: .1,
      viewportFraction: .4,
      coverCrop: const BookmarkCoverCrop(
        left: .1,
        top: .5,
        width: .8,
        height: .3,
        firstPage: 0,
        secondPage: 1,
      ),
    );
    await reader.navigateToBookmark(cropped);
    expect(session().currentChapter?.id, chapter.id);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, closeTo((.45 - .2) / .8, .00001));
    expect(session().viewportFraction, 0);
    await reader.returnToNavigationOrigin();
    expect(session().chapterIndex, 0);

    await reader.open(1, initialBookmark: cropped);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, closeTo((.45 - .2) / .8, .00001));
    expect(session().viewportFraction, 0);

    final legacy = Bookmark(
      id: 2,
      comicId: 1,
      chapterId: chapter.id,
      page: 1,
      pageFraction: .25,
      viewportFraction: .15,
    );
    await reader.navigateToBookmark(legacy);
    expect(session().pageFraction, .25);
    expect(session().viewportFraction, .15);
  });

  test('长按喜欢当前页 → 落库以书为单位 → 重开恢复', () async {
    await controller().open(1);
    await controller().nextPage(); // 第 1 话第 2 页（index 1）

    // 长按动作 → 收藏当前页
    final on = await controller().executeAction(ReaderAction.favoritePage);
    expect(on, isTrue);
    final chapterPath = session().currentChapter!.path;
    expect(session().favoritePages, contains((chapterPath, 1)));

    // DB 以 (chapterId, page) 落库
    final keys =
        (await container.read(comicRepositoryProvider).getFavoritePages(1))
            .dataOrNull!;
    final chapterId = session().currentChapter!.id;
    expect(keys, contains((chapterId, 1)));

    // 再次长按 → 取消
    final off = await controller().executeAction(ReaderAction.favoritePage);
    expect(off, isFalse);
    expect(session().favoritePages, isEmpty);

    // 标记后退出重进 → 从 DB 恢复（chapterPath ↔ chapterId 双向转换）
    await controller().executeAction(ReaderAction.favoritePage);
    await controller().onExit();
    await controller().open(1);
    expect(session().favoritePages, contains((chapterPath, 1)));
  });

  test('上一页跨章：回到上一章末页', () async {
    await controller().open(1);
    await controller().jumpToChapter(1);
    expect(session().chapterIndex, 1);
    expect(session().pageIndex, 0);

    // 第 2 话首页向前 → 第 1 话末页
    await controller().previousPage();
    expect(session().chapterIndex, 0);
    expect(session().pageIndex, 2);
  });

  test('压缩包章节可读（Phase 6 ArchiveComicSource）', () async {
    // 构造真实 CBZ：单页 PNG
    final cbzPath = '${tempDir.path}/packed.cbz';
    final archive = Archive()
      ..addFile(
        ArchiveFile('1.jpg', pngBytes.length, Uint8List.fromList(pngBytes)),
      )
      ..addFile(
        ArchiveFile('2.jpg', pngBytes.length, Uint8List.fromList(pngBytes)),
      );
    File(cbzPath).writeAsBytesSync(ZipEncoder().encode(archive));

    final local = LibraryLocalDataSource(db);
    final comic = (await local.getComic(1))!;
    await local.insertChapters(comic.id, [
      Chapter(
        id: 0,
        comicId: comic.id,
        title: '打包卷',
        path: cbzPath,
        sortKey: 'zz',
      ),
    ]);

    await controller().open(1);
    final lastIndex = session().chapters.length - 1;
    await controller().jumpToChapter(lastIndex);
    expect(session().error, isNull);
    expect(session().pages.length, 2);

    // 随机读取页面字节
    final bytes = await container.read(pageBytesProvider((cbzPath, 1)).future);
    expect(bytes.length, pngBytes.length);

    ArchiveComicSource.closeAll();
  });

  test('配置更新并持久化', () async {
    await controller().open(1);
    final config = session().config;
    await controller().updateConfig(
      config.copyWith(mode: ReaderMode.continuous, fit: PageFit.width),
    );

    // 重新加载验证持久化
    final reloaded = await container.read(readerConfigLocalProvider).load();
    expect(reloaded.mode, ReaderMode.continuous);
    expect(reloaded.fit, PageFit.width);
  });

  test('打开的阅读器接收单书偏好与重置，保留当前页', () async {
    await controller().open(1);
    controller().setPage(1);
    final store = container.read(readerConfigLocalProvider);
    final applied = Completer<void>();
    final reset = Completer<void>();
    final listener = container.listen(readerControllerProvider, (
      previous,
      next,
    ) {
      if (next.hasComicConfig && !applied.isCompleted) applied.complete();
      if (previous?.hasComicConfig == true &&
          !next.hasComicConfig &&
          !reset.isCompleted) {
        reset.complete();
      }
    });
    addTearDown(listener.close);

    await store.save(
      const ReaderConfig(
        mode: ReaderMode.continuous,
        fit: PageFit.height,
        shortcutZoomScale: 4,
      ),
      comicId: 1,
      emitEvent: false,
    );
    await applied.future.timeout(const Duration(seconds: 3));
    expect(session().config.mode, ReaderMode.continuous);
    expect(session().config.fit, PageFit.height);
    expect(session().config.shortcutZoomScale, 4);
    expect(session().pageIndex, 1);

    await db.appSettingDao.remove(ReaderConfigLocalDataSource.configKey(1));
    await reset.future.timeout(const Duration(seconds: 3));
    expect(session().config.mode, ReaderMode.single);
    expect(session().pageIndex, 1);
  });

  test('拖动预览与提交页码分离', () async {
    await controller().open(1);
    expect(session().pageIndex, 0);
    expect(session().displayPageIndex, 0);
    expect(session().isPreviewing, isFalse);

    controller().previewPage(2);
    expect(session().pageIndex, 0);
    expect(session().displayPageIndex, 2);
    expect(session().previewPageIndex, 2);
    expect(session().isPreviewing, isTrue);

    controller().commitCurrentPage();
    expect(session().pageIndex, 2);
    expect(session().displayPageIndex, 2);
    expect(session().previewPageIndex, isNull);
    expect(session().isPreviewing, isFalse);
  });

  test('预览态下视口同步不会提前提交真实页码', () async {
    await controller().open(1);
    controller().previewPage(1);

    controller().syncViewportPage(2);
    expect(session().pageIndex, 0);
    expect(session().displayPageIndex, 2);
    expect(session().previewPageIndex, 2);

    controller().commitCurrentPage();
    expect(session().pageIndex, 2);
    expect(session().previewPageIndex, isNull);
  });

  test('节流预览在提交时会落到最后一次拖动页码', () async {
    await controller().open(1);

    controller().previewPageThrottled(1);
    controller().previewPageThrottled(2);

    expect(session().pageIndex, 0);
    expect(session().previewPageIndex, isNull);

    controller().commitCurrentPage();
    expect(session().pageIndex, 2);
    expect(session().previewPageIndex, isNull);
  });

  test('连续模式会维护渲染窗口和预加载窗口', () async {
    await controller().open(1);
    await controller().updateConfig(
      session().config.copyWith(mode: ReaderMode.continuous),
    );

    expect(session().renderWindowStart, 0);
    expect(session().renderWindowEnd, greaterThanOrEqualTo(1));
    expect(session().preloadPages, isNotEmpty);

    controller().setPage(2);
    expect(session().renderWindowStart, lessThanOrEqualTo(2));
    expect(session().renderWindowEnd, greaterThanOrEqualTo(2));
    expect(session().preloadPages.first, 1);
  });

  group('双页真实会话与物理页进度', () {
    late ProviderContainer spreadContainer;
    late Map<(String, int), ui.Size> dimensions;
    late Map<(String, int), Completer<ui.Size>> pendingDimensions;

    setUp(() async {
      dimensions = {};
      pendingDimensions = {};
      // 仅这些用例覆写尺寸，保留真实目录读取、配置持久化和进度落库。
      // 原 fixture 的字节用于 IO 测试，并非可解码的 PNG。
      spreadContainer = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
          pageDimensionsProvider.overrideWith((ref, key) async {
            final pending = pendingDimensions[key];
            if (pending != null) return pending.future;
            return dimensions[key] ?? const ui.Size(800, 1200);
          }),
        ],
      );
      spreadContainer.listen(readerControllerProvider, (_, _) {});
      addTearDown(spreadContainer.dispose);
    });

    ReaderController spreadController() =>
        spreadContainer.read(readerControllerProvider.notifier);
    ReaderSession spreadSession() =>
        spreadContainer.read(readerControllerProvider);

    Future<void> openSpread({
      ReaderMode mode = ReaderMode.doublePage,
      bool coverAlone = true,
    }) async {
      await spreadContainer
          .read(readerConfigLocalProvider)
          .save(ReaderConfig(mode: mode, coverAlone: coverAlone));
      await spreadController().open(1);
      expect(spreadSession().error, isNull);
    }

    test('整组前后翻页，末组跨章且反向回到上一章末组', () async {
      await openSpread();
      expect(spreadSession().usesDoublePage, isTrue);
      expect(spreadSession().visiblePageIndices, [0]);

      await spreadController().nextPage();
      expect(spreadSession().pageIndex, 1);
      expect(spreadSession().visiblePageIndices, [1, 2]);
      expect(spreadSession().hasNextPage, isFalse);

      await spreadController().previousPage();
      expect(spreadSession().visiblePageIndices, [0]);
      await spreadController().nextPage();
      await spreadController().nextPage();
      expect(spreadSession().chapterIndex, 1);
      expect(spreadSession().visiblePageIndices, [0]);

      await spreadController().nextPage();
      expect(spreadSession().visiblePageIndices, [1]);
      await spreadController().previousPage();
      expect(spreadSession().visiblePageIndices, [0]);
      await spreadController().previousPage();
      expect(spreadSession().chapterIndex, 0);
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().visiblePageIndices, [1, 2]);
    });

    test('定位组内第二页，保存恢复仍保留物理页而非分组号', () async {
      await openSpread();
      spreadController().setPage(2);
      expect(spreadSession().visiblePageIndices, [1, 2]);
      expect(spreadSession().currentSpreadIndex, 1);
      await spreadController().onExit();

      final progress =
          (await spreadContainer
                  .read(readingProgressRepositoryProvider)
                  .getProgress(1))
              .dataOrNull!;
      expect(progress.page, 2);
      expect(progress.chapterId, spreadSession().chapters.first.id);

      await spreadController().open(1);
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().visiblePageIndices, [1, 2]);
      await spreadController().nextPage();
      expect(spreadSession().chapterIndex, 1);
      expect(spreadSession().visiblePageIndices, [0]);
    });

    test('双页预览不保存预览页，提交后才保存目标物理页', () async {
      await openSpread();
      spreadController().setPage(1);
      await spreadController().onExit();
      await spreadController().open(1);

      spreadController().previewPage(2);
      expect(spreadSession().pageIndex, 1);
      expect(spreadSession().displayPageIndex, 2);
      expect(spreadSession().visiblePageIndices, [1, 2]);
      await spreadController().onExit();
      final beforeCommit =
          (await spreadContainer
                  .read(readingProgressRepositoryProvider)
                  .getProgress(1))
              .dataOrNull!;
      expect(beforeCommit.page, 1);

      await spreadController().open(1);
      spreadController().previewPage(2);
      spreadController().commitCurrentPage();
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().isPreviewing, isFalse);
      await spreadController().onExit();
      final afterCommit =
          (await spreadContainer
                  .read(readingProgressRepositoryProvider)
                  .getProgress(1))
              .dataOrNull!;
      expect(afterCommit.page, 2);
    });

    test('自动版式宽窄切换保留组内物理锚点和待提交预览', () async {
      await openSpread(mode: ReaderMode.adaptive);
      spreadController().setPage(2);
      expect(spreadSession().usesDoublePage, isFalse);
      expect(spreadSession().visiblePageIndices, [2]);

      spreadController().setWideViewport(true);
      expect(spreadSession().usesDoublePage, isTrue);
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().visiblePageIndices, [1, 2]);

      spreadController().previewPage(1);
      spreadController().setWideViewport(false);
      expect(spreadSession().usesDoublePage, isFalse);
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().previewPageIndex, 1);
      expect(spreadSession().visiblePageIndices, [1]);
      spreadController().setWideViewport(true);
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().previewPageIndex, 1);
      expect(spreadSession().visiblePageIndices, [1, 2]);

      await spreadController().onExit();
      await spreadController().open(1);
      expect(spreadSession().pageIndex, 2);
    });

    test('封面独立开关重排但不改变物理页，配置可持久化', () async {
      await openSpread();
      spreadController().setPage(1);
      expect(spreadSession().visiblePageIndices, [1, 2]);

      await spreadController().updateConfig(
        spreadSession().config.copyWith(coverAlone: false),
      );
      expect(spreadSession().pageIndex, 1);
      expect(spreadSession().visiblePageIndices, [0, 1]);
      await spreadController().onExit();
      await spreadController().open(1);
      expect(spreadSession().config.coverAlone, isFalse);
      expect(spreadSession().pageIndex, 1);
      expect(spreadSession().visiblePageIndices, [0, 1]);

      await spreadController().updateConfig(
        spreadSession().config.copyWith(coverAlone: true),
      );
      expect(spreadSession().pageIndex, 1);
      expect(spreadSession().visiblePageIndices, [1, 2]);
    });

    test('删除漫画双页覆盖后回退全局单页，保留原物理锚点', () async {
      final store = spreadContainer.read(readerConfigLocalProvider);
      await store.save(const ReaderConfig(mode: ReaderMode.single));
      await store.save(
        const ReaderConfig(mode: ReaderMode.doublePage),
        comicId: 1,
      );
      await spreadController().open(1);
      spreadController().setPage(2);
      expect(spreadSession().hasComicConfig, isTrue);
      expect(spreadSession().visiblePageIndices, [1, 2]);

      await spreadController().resetToGlobalConfig();
      expect(spreadSession().hasComicConfig, isFalse);
      expect(spreadSession().config.mode, ReaderMode.single);
      expect(spreadSession().usesDoublePage, isFalse);
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().visiblePageIndices, [2]);
      expect(await store.hasComicOverride(1), isFalse);
      await spreadController().onExit();
      await spreadController().open(1);
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().visiblePageIndices, [2]);
    });

    test('同一会话旧章节请求迟到失败，不污染后来成功的新章', () async {
      final delayedPages = Completer<List<PageEntry>>();
      final delayedPath = '${tempDir.path}/c2';
      final engine = _DelayedChapterReaderEngine(
        spreadContainer.read(readerEngineProvider),
        delayedPath,
        delayedPages,
      );
      final raceContainer = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
          readerEngineProvider.overrideWithValue(engine),
          pageDimensionsProvider.overrideWith(
            (ref, key) async => const ui.Size(800, 1200),
          ),
        ],
      );
      raceContainer.listen(readerControllerProvider, (_, _) {});
      addTearDown(raceContainer.dispose);
      final reader = raceContainer.read(readerControllerProvider.notifier);
      ReaderSession raceSession() =>
          raceContainer.read(readerControllerProvider);
      await raceContainer
          .read(readerConfigLocalProvider)
          .save(const ReaderConfig(mode: ReaderMode.doublePage));
      await reader.open(1);

      final oldRequest = reader.jumpToChapter(1);
      await engine.listingStarted.future;
      expect(raceSession().loading, isTrue);
      expect(raceSession().currentChapter!.path, delayedPath);
      await reader.jumpToChapter(0);
      reader.setPage(2);
      expect(raceSession().error, isNull);
      expect(raceSession().loading, isFalse);
      expect(raceSession().visiblePageIndices, [1, 2]);

      delayedPages.completeError(
        FileSystemException('迟到的旧章节读取失败', delayedPath),
      );
      await oldRequest;
      expect(raceSession().error, isNull);
      expect(raceSession().loading, isFalse);
      expect(raceSession().chapterIndex, 0);
      expect(raceSession().pageIndex, 2);
      expect(raceSession().pages, hasLength(3));
      expect(raceSession().visiblePageIndices, [1, 2]);
    });

    test('已解析横图独占整组，前后翻页不会跳过相邻物理页', () async {
      dimensions[('${tempDir.path}/c1', 1)] = const ui.Size(1600, 800);
      await openSpread(coverAlone: false);
      expect(spreadSession().widePages, contains(1));
      expect(spreadSession().spreads, [
        [0],
        [1],
        [2],
      ]);

      await spreadController().nextPage();
      expect(spreadSession().pageIndex, 1);
      expect(spreadSession().visiblePageIndices, [1]);
      await spreadController().nextPage();
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().visiblePageIndices, [2]);
      await spreadController().previousPage();
      expect(spreadSession().visiblePageIndices, [1]);
      await spreadController().onExit();
      await spreadController().open(1);
      expect(spreadSession().pageIndex, 1);
      expect(spreadSession().visiblePageIndices, [1]);
    });

    test('后台发现横图后重排，保留当前物理锚点且下一页不被跳过', () async {
      final widePage = Completer<ui.Size>();
      pendingDimensions[('${tempDir.path}/c1', 2)] = widePage;
      await openSpread();
      spreadController().setPage(1);
      expect(spreadSession().visiblePageIndices, [1, 2]);

      widePage.complete(const ui.Size(1600, 800));
      await Future<void>.delayed(Duration.zero);
      expect(spreadSession().widePages, contains(2));
      expect(spreadSession().pageIndex, 1);
      expect(spreadSession().visiblePageIndices, [1]);

      await spreadController().nextPage();
      expect(spreadSession().pageIndex, 2);
      expect(spreadSession().visiblePageIndices, [2]);
    });
  });
}

class _DelayedChapterReaderEngine implements ReaderEngine {
  _DelayedChapterReaderEngine(
    this.delegate,
    this.delayedPath,
    this.delayedPages,
  );

  final ReaderEngine delegate;
  final String delayedPath;
  final Completer<List<PageEntry>> delayedPages;
  final listingStarted = Completer<void>();

  @override
  ComicSource sourceFor(String chapterPath) {
    final source = delegate.sourceFor(chapterPath);
    return chapterPath == delayedPath
        ? _DelayedChapterSource(source, delayedPages, listingStarted)
        : source;
  }
}

class _DelayedChapterSource implements ComicSource {
  _DelayedChapterSource(this.delegate, this.pages, this.started);

  final ComicSource delegate;
  final Completer<List<PageEntry>> pages;
  final Completer<void> started;

  @override
  Future<List<PageEntry>> getPages(String chapterPath) {
    if (!started.isCompleted) started.complete();
    return pages.future;
  }

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) =>
      delegate.readPage(chapterPath, pageIndex);

  @override
  Future<void> dispose() => delegate.dispose();
}
