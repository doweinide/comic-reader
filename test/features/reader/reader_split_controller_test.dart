import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

void main() {
  late AppDatabase db;
  late Directory directory;
  late ProviderContainer container;
  late int comicId;
  late List<Chapter> chapters;
  late Map<(String, int), Completer<ui.Size>> pendingDimensions;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    directory = await Directory.systemTemp.createTemp('reader_split_');
    pendingDimensions = {};
    chapters = [];
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAF'
      'gAI/ScLbtAAAAABJRU5ErkJggg==',
    );
    final local = LibraryLocalDataSource(db);
    final comicRepo = ComicRepositoryImpl(local);
    final chapterRepo = ChapterRepositoryImpl(local);
    final comic = (await comicRepo.saveComic(
      Comic(id: 0, title: '横图拆分', sortKey: '横图拆分', sourcePath: directory.path),
    )).dataOrNull!;
    comicId = comic.id;
    for (var chapter = 0; chapter < 2; chapter++) {
      final chapterDirectory = Directory('${directory.path}/c$chapter');
      await chapterDirectory.create();
      for (var page = 0; page < 5; page++) {
        await File('${chapterDirectory.path}/$page.png').writeAsBytes(png);
      }
      chapters.add(
        (await chapterRepo.saveChapter(
          Chapter(
            id: 0,
            comicId: comicId,
            title: '第${chapter + 1}话',
            path: chapterDirectory.path,
            sortKey: '$chapter',
          ),
        )).dataOrNull!,
      );
    }
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        pageDimensionsProvider.overrideWith((ref, key) async {
          final pending = pendingDimensions[key];
          if (pending != null) return pending.future;
          // 两章的首、中、末页为横图，其余为竖图。
          return key.$2.isEven
              ? const ui.Size(1600, 800)
              : const ui.Size(800, 1200);
        }),
      ],
    );
    container.listen(readerControllerProvider, (_, _) {});
    await container
        .read(readerConfigLocalProvider)
        .save(const ReaderConfig(splitWidePages: true));
  });

  tearDown(() async {
    for (final pending in pendingDimensions.values) {
      if (!pending.isCompleted) pending.complete(const ui.Size(1600, 800));
    }
    container.dispose();
    await db.close();
    await directory.delete(recursive: true);
  });

  ReaderController controller() =>
      container.read(readerControllerProvider.notifier);
  ReaderSession session() => container.read(readerControllerProvider);

  Future<void> open({ReadingDirection direction = ReadingDirection.rtl}) async {
    await container
        .read(readerConfigLocalProvider)
        .save(ReaderConfig(direction: direction, splitWidePages: true));
    await controller().open(comicId);
    expect(session().error, isNull);
  }

  /// 显式浏览以准备已知横图场景，不依赖后台IO完成先后。
  Future<void> revealWidePages() async {
    for (final page in [0, 2, 4]) {
      controller().setPage(page);
      await container.read(
        pageDimensionsProvider((session().currentChapter!.path, page)).future,
      );
      await Future<void>.delayed(Duration.zero);
    }
    controller().setPage(0);
  }

  void expectFrame(int page, ReadingPagePart part) {
    expect(session().pageIndex, page);
    expect(session().visiblePageIndices, [page]);
    expect(session().visiblePagePart, part);
  }

  Future<ReadingProgress> savedProgress() async {
    final result = await container
        .read(readingProgressRepositoryProvider)
        .getProgress(comicId);
    expect(result.isSuccess, isTrue);
    expect(result.dataOrNull, isNotNull);
    return result.dataOrNull!;
  }

  for (final direction in [ReadingDirection.rtl, ReadingDirection.ltr]) {
    test('${direction.name}逐屏读完首中末横图两半，跨章及反向均不跳半页', () async {
      await open(direction: direction);
      await revealWidePages();
      final first = direction == ReadingDirection.rtl
          ? ReadingPagePart.right
          : ReadingPagePart.left;
      final second = direction == ReadingDirection.rtl
          ? ReadingPagePart.left
          : ReadingPagePart.right;
      final frames = [
        (0, first),
        (0, second),
        (1, ReadingPagePart.full),
        (2, first),
        (2, second),
        (3, ReadingPagePart.full),
        (4, first),
        (4, second),
      ];
      for (final frame in frames) {
        expectFrame(frame.$1, frame.$2);
        await controller().nextPage();
      }
      expect(session().chapterIndex, 1);
      expectFrame(0, first);
      await controller().previousPage();
      expect(session().chapterIndex, 0);
      expectFrame(4, second);
      await revealWidePages();
      controller().setPagePart(4, second);
      for (final frame in frames.reversed) {
        expectFrame(frame.$1, frame.$2);
        await controller().previousPage();
      }
      expect(session().chapterIndex, 0);
      expectFrame(0, first);
    });
  }

  test('同一物理页第二半会自动落库，未退出也可重开恢复', () async {
    await open();
    controller().setPagePart(0, ReadingPagePart.right);
    final firstSaved = db
        .select(db.readingProgresses)
        .watchSingleOrNull()
        .firstWhere((row) => row?.page == 0 && row?.pagePart == 'right')
        .timeout(const Duration(seconds: 3));
    await firstSaved;
    final secondSaved = db
        .select(db.readingProgresses)
        .watchSingle()
        .firstWhere((row) => row.page == 0 && row.pagePart == 'left')
        .timeout(const Duration(seconds: 3));
    controller().syncViewportFrame(0, ReadingPagePart.left);
    await secondSaved;
    expect(session().pagePart, ReadingPagePart.left);

    // 不调用onExit，验证恢复来自刚才的自动保存。
    await controller().open(comicId);
    expectFrame(0, ReadingPagePart.left);
    expect(session().pagePart, ReadingPagePart.left);
  });

  test('预览拖到另一横图第二半不覆盖正式半页，退出仍保存原位置', () async {
    await open();
    await revealWidePages();
    controller().setPagePart(2, ReadingPagePart.left);
    controller().previewPage(4);
    expect(session().visiblePagePart, ReadingPagePart.right);
    controller().syncViewportFrame(4, ReadingPagePart.left);
    expect(session().pageIndex, 2);
    expect(session().pagePart, ReadingPagePart.left);
    expect(session().previewPageIndex, 4);
    expect(session().displayPagePart, ReadingPagePart.left);
    await controller().onExit();
    final saved = await savedProgress();
    expect(saved.page, 2);
    expect(saved.pagePart, ReadingPagePart.left);
    await controller().open(comicId);
    expectFrame(2, ReadingPagePart.left);
  });

  test('提交已拖到第二半的预览后，保存物理页和部位而非虚拟屏号', () async {
    await open();
    await revealWidePages();
    controller().setPagePart(2, ReadingPagePart.left);
    controller().previewPage(4);
    controller().syncViewportFrame(4, ReadingPagePart.left);
    controller().commitCurrentPage();
    expect(session().isPreviewing, isFalse);
    expectFrame(4, ReadingPagePart.left);
    expect(session().currentSpreadIndex, greaterThan(4));
    await controller().onExit();
    final saved = await savedProgress();
    expect(saved.page, 4);
    expect(saved.pagePart, ReadingPagePart.left);
    await controller().open(comicId);
    expectFrame(4, ReadingPagePart.left);
  });

  for (final target in [2, 4]) {
    test('进度条指定物理页$target时默认阅读顺序首半，不继承当前第二半', () async {
      await open();
      await revealWidePages();
      controller().setPagePart(2, ReadingPagePart.left);
      controller().previewPage(target);
      expect(session().visiblePagePart, ReadingPagePart.right);
      controller().commitCurrentPage();
      expectFrame(target, ReadingPagePart.right);
      await controller().onExit();
      final saved = await savedProgress();
      expect(saved.page, target);
      expect(saved.pagePart, ReadingPagePart.right);
    });
  }

  test('显式setPage定位同一横图回到首半', () async {
    await open();
    await revealWidePages();
    controller().setPagePart(2, ReadingPagePart.left);
    expectFrame(2, ReadingPagePart.left);
    final revision = session().positionRevision;
    controller().setPage(2);
    expectFrame(2, ReadingPagePart.right);
    expect(session().positionRevision, greaterThan(revision));
  });

  test('自动双页宽窗合图保留逻辑半页，窄窗及重开恢复相同实体部位', () async {
    await container
        .read(readerConfigLocalProvider)
        .save(
          const ReaderConfig(mode: ReaderMode.adaptive, splitWidePages: true),
        );
    await controller().open(comicId);
    controller().setPagePart(0, ReadingPagePart.left);
    expectFrame(0, ReadingPagePart.left);
    controller().setWideViewport(true);
    expect(session().usesDoublePage, isTrue);
    expectFrame(0, ReadingPagePart.full);
    expect(session().pagePart, ReadingPagePart.left);
    controller().setWideViewport(false);
    expectFrame(0, ReadingPagePart.left);
    controller().setWideViewport(true);
    await controller().onExit();
    expect((await savedProgress()).pagePart, ReadingPagePart.left);
    await controller().open(comicId);
    expectFrame(0, ReadingPagePart.left);
  });

  test('阅读方向改变保留左右实体，下一屏使用新方向顺序', () async {
    await open();
    await revealWidePages();
    controller().setPagePart(2, ReadingPagePart.left);
    await controller().updateConfig(
      session().config.copyWith(direction: ReadingDirection.ltr),
    );
    expectFrame(2, ReadingPagePart.left);
    expect(session().pagePart, ReadingPagePart.left);
    await controller().nextPage();
    expectFrame(2, ReadingPagePart.right);
    await controller().updateConfig(
      session().config.copyWith(direction: ReadingDirection.rtl),
    );
    expectFrame(2, ReadingPagePart.right);
    await controller().nextPage();
    expectFrame(2, ReadingPagePart.left);
  });

  test('初始full首半请求在改变方向或自动合图时物化，保留实际右半内容', () async {
    await open();
    expect(session().pagePart, ReadingPagePart.full);
    expectFrame(0, ReadingPagePart.right);
    expect(session().currentSpreadIndex, 0);
    await controller().updateConfig(
      session().config.copyWith(direction: ReadingDirection.ltr),
    );
    expectFrame(0, ReadingPagePart.right);
    expect(session().pagePart, ReadingPagePart.right);
    expect(session().currentSpreadIndex, 1);

    await container
        .read(readerConfigLocalProvider)
        .save(
          const ReaderConfig(mode: ReaderMode.adaptive, splitWidePages: true),
        );
    await controller().open(
      comicId,
      initialChapterId: chapters.first.id,
      initialPage: 0,
    );
    expect(session().pagePart, ReadingPagePart.full);
    expectFrame(0, ReadingPagePart.right);
    controller().setWideViewport(true);
    expectFrame(0, ReadingPagePart.full);
    expect(session().pagePart, ReadingPagePart.right);
    controller().setWideViewport(false);
    expectFrame(0, ReadingPagePart.right);
    expect(session().pagePart, ReadingPagePart.right);
  });

  final suppressingChanges = <String, ReaderConfig Function(ReaderConfig)>{
    '关闭拆分': (config) => config.copyWith(splitWidePages: false),
    '连续滚动': (config) => config.copyWith(mode: ReaderMode.continuous),
    '旋转': (config) => config.copyWith(rotateQuarterTurns: 1),
  };
  for (final change in suppressingChanges.entries) {
    test('${change.key}时按整图显示及保存，重新启用拆分不跳回旧第二半', () async {
      await open();
      await revealWidePages();
      controller().setPagePart(2, ReadingPagePart.left);
      await controller().updateConfig(change.value(session().config));
      expectFrame(2, ReadingPagePart.full);
      expect(session().pagePart, ReadingPagePart.full);
      await controller().onExit();
      expect((await savedProgress()).pagePart, ReadingPagePart.full);
      await controller().open(comicId);
      expectFrame(2, ReadingPagePart.full);
      await controller().updateConfig(const ReaderConfig(splitWidePages: true));
      expectFrame(2, ReadingPagePart.right);
    });
  }

  test('当前横图尺寸异步就绪后拆分，不改变物理页且不跳过第二半', () async {
    final pending = Completer<ui.Size>();
    pendingDimensions[(chapters.first.path, 2)] = pending;
    await open();
    controller().setPage(2);
    expectFrame(2, ReadingPagePart.full);
    expect(session().widePages, isNot(contains(2)));
    pending.complete(const ui.Size(1600, 800));
    await Future<void>.delayed(Duration.zero);
    expect(session().widePages, contains(2));
    expectFrame(2, ReadingPagePart.right);
    await controller().nextPage();
    expectFrame(2, ReadingPagePart.left);
  });

  test('漫画拆分覆盖独立于全局设置，重置后显示整图并清除半页部位', () async {
    final store = container.read(readerConfigLocalProvider);
    await store.save(const ReaderConfig());
    await store.save(
      const ReaderConfig(splitWidePages: true),
      comicId: comicId,
    );
    await controller().open(comicId);
    controller().setPagePart(0, ReadingPagePart.left);
    expect(session().hasComicConfig, isTrue);
    expect((await store.load()).splitWidePages, isFalse);
    await controller().resetToGlobalConfig();
    expect(session().hasComicConfig, isFalse);
    expectFrame(0, ReadingPagePart.full);
    expect(session().pagePart, ReadingPagePart.full);
    await controller().onExit();
    expect((await savedProgress()).pagePart, ReadingPagePart.full);
  });

  test('旧进度未指定半页时从横图阅读顺序首半开始', () async {
    final result = await container
        .read(readingProgressRepositoryProvider)
        .saveProgress(
          ReadingProgress(
            comicId: comicId,
            chapterId: chapters.first.id,
            page: 2,
          ),
        );
    expect(result.isSuccess, isTrue);
    await controller().open(comicId);
    expectFrame(2, ReadingPagePart.right);
  });

  test('外部定位同一横图时不沿用历史第二半', () async {
    await container
        .read(readingProgressRepositoryProvider)
        .saveProgress(
          ReadingProgress(
            comicId: comicId,
            chapterId: chapters.first.id,
            page: 2,
            pagePart: ReadingPagePart.left,
          ),
        );
    await controller().open(
      comicId,
      initialChapterId: chapters.first.id,
      initialPage: 2,
    );
    expectFrame(2, ReadingPagePart.right);
  });
}
