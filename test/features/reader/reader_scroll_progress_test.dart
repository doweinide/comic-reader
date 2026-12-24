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
import 'package:flutter_starter/features/reader/presentation/reader_viewport_position.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late Directory tempDir;
  late int comicId;
  late int firstChapterId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tempDir = await Directory.systemTemp.createTemp('reader_scroll_progress_');
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAF'
      'gAI/ScLbtAAAAABJRU5ErkJggg==',
    );
    final local = LibraryLocalDataSource(db);
    final comicRepo = ComicRepositoryImpl(local);
    final chapterRepo = ChapterRepositoryImpl(local);
    final comic = (await comicRepo.saveComic(
      Comic(id: 0, title: '长图续读', sortKey: '长图续读', sourcePath: tempDir.path),
    )).dataOrNull!;
    comicId = comic.id;
    for (var chapter = 0; chapter < 2; chapter++) {
      final directory = Directory('${tempDir.path}/c$chapter');
      await directory.create();
      for (var page = 0; page < 3; page++) {
        await File('${directory.path}/$page.png').writeAsBytes(png);
      }
      await chapterRepo.saveChapter(
        Chapter(
          id: 0,
          comicId: comicId,
          title: '第${chapter + 1}话',
          path: directory.path,
          sortKey: 'c$chapter',
        ),
      );
    }
    firstChapterId = (await chapterRepo.getChapters(
      comicId,
    )).dataOrNull!.first.id;
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        // 保留真实目录和进度存取，仅控制布局尺寸与裁边结果。
        pageDimensionsProvider.overrideWith(
          (ref, key) async => const ui.Size(800, 12000),
        ),
        autoCropRectProvider.overrideWith(
          (ref, key) async => RectNorm(0.05, 0.05, 0.95, 0.95),
        ),
      ],
    );
    container.listen(readerControllerProvider, (_, _) {});
    await container
        .read(readerConfigLocalProvider)
        .save(
          const ReaderConfig(mode: ReaderMode.continuous, fit: PageFit.width),
        );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    await tempDir.delete(recursive: true);
  });

  ReaderController controller() =>
      container.read(readerControllerProvider.notifier);
  ReaderSession session() => container.read(readerControllerProvider);

  Future<ReadingProgress> savedProgress() async {
    final result = await container
        .read(readingProgressRepositoryProvider)
        .getProgress(comicId);
    expect(result.isSuccess, isTrue);
    expect(result.dataOrNull, isNotNull);
    return result.dataOrNull!;
  }

  void syncPosition(ReaderViewportPosition position) => controller()
      .syncViewportPosition(position, chapterId: session().currentChapter!.id);

  void stagePosition(ReaderViewportPosition position) => controller()
      .stageViewportPosition(position, chapterId: session().currentChapter!.id);

  test('同一长图不同位置可真实保存并在重开时恢复', () async {
    await controller().open(comicId);
    syncPosition((pageIndex: 1, pageFraction: 0.25, viewportFraction: 0.0));
    await controller().onExit();
    final first = await savedProgress();
    expect(first.page, 1);
    expect(first.pageFraction, 0.25);
    expect(first.viewportFraction, 0);
    await controller().open(comicId);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, 0.25);

    syncPosition((pageIndex: 1, pageFraction: 0.73, viewportFraction: 0.15));
    await controller().onExit();
    final second = await savedProgress();
    expect(second.chapterId, first.chapterId);
    expect(second.page, first.page);
    expect(second.pageFraction, 0.73);
    expect(second.viewportFraction, 0.15);
    await controller().open(comicId);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, 0.73);
    expect(session().viewportFraction, 0.15);
  });

  test('同页位置回写也会自动落库，无需退出阅读器', () async {
    await controller().open(comicId);
    syncPosition((pageIndex: 1, pageFraction: 0.2, viewportFraction: 0.0));
    await controller().onExit();
    await controller().open(comicId);

    final persisted = db
        .select(db.readingProgresses)
        .watchSingle()
        .firstWhere((row) => row.pageFraction == 0.82)
        .timeout(const Duration(seconds: 3));
    syncPosition((pageIndex: 1, pageFraction: 0.82, viewportFraction: 0.2));
    final row = await persisted;
    expect(row.page, 1);
    expect(row.chapterId, firstChapterId);
    expect(row.viewportFraction, 0.2);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, 0.82);
  });

  test('跨物理页但图内及视口比例相同时仍触发自动保存', () async {
    await controller().open(comicId);
    final savedFirstPage = db
        .select(db.readingProgresses)
        .watchSingleOrNull()
        .firstWhere((row) => row?.page == 0 && row?.pageFraction == 0.5)
        .timeout(const Duration(seconds: 3));
    syncPosition((pageIndex: 0, pageFraction: 0.5, viewportFraction: 0.0));
    await savedFirstPage;

    // 等前一页保存完成后才滚到下一页，避免仍在途的旧定时器掩盖漏存。
    final savedNextPage = db
        .select(db.readingProgresses)
        .watchSingle()
        .firstWhere((row) => row.page == 1 && row.pageFraction == 0.5)
        .timeout(const Duration(seconds: 3));
    syncPosition((pageIndex: 1, pageFraction: 0.5, viewportFraction: 0.0));
    final row = await savedNextPage;
    expect(row.chapterId, firstChapterId);
    expect(row.viewportFraction, 0);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, 0.5);
  });

  test('草稿不通知Provider，未等回写即退出也保存最新可见位置', () async {
    await controller().open(comicId);
    var notifications = 0;
    final subscription = container.listen(readerControllerProvider, (_, _) {
      notifications++;
    });
    addTearDown(subscription.close);
    stagePosition((pageIndex: 1, pageFraction: 0.1, viewportFraction: 0.0));
    const latest = (pageIndex: 1, pageFraction: 0.9, viewportFraction: 0.2);
    stagePosition(latest);
    expect(notifications, 0);
    expect(session().pageIndex, 0);
    expect(session().pageFraction, isNull);
    expect(controller().currentViewportPosition, latest);

    // 不推进任何72ms回写窗口，模拟收到帧位置后立即退出。
    await controller().onExit();
    final saved = await savedProgress();
    expect(saved.page, 1);
    expect(saved.pageFraction, 0.9);
    expect(saved.viewportFraction, 0.2);
    await controller().open(comicId);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, 0.9);
    expect(session().viewportFraction, 0.2);
  });

  test('预览回调不会覆盖原位置，退出保存预览前的最新草稿', () async {
    await controller().open(comicId);
    syncPosition((pageIndex: 1, pageFraction: 0.45, viewportFraction: 0.0));
    const committed = (pageIndex: 1, pageFraction: 0.68, viewportFraction: 0.1);
    stagePosition(committed);
    controller().previewPage(2);
    stagePosition((pageIndex: 2, pageFraction: 0.3, viewportFraction: 0.0));
    syncPosition((pageIndex: 2, pageFraction: 0.5, viewportFraction: 0.0));
    expect(session().pageIndex, 1);
    expect(session().pageFraction, 0.45);
    expect(session().previewPageIndex, 2);
    expect(controller().currentViewportPosition, committed);

    await controller().onExit();
    final saved = await savedProgress();
    expect(saved.page, 1);
    expect(saved.pageFraction, 0.68);
    expect(saved.viewportFraction, 0.1);
    await controller().open(comicId);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, 0.68);
    expect(session().isPreviewing, isFalse);
  });

  for (final target in [1, 2]) {
    test('提交预览到物理页$target后清除旧长图锚点', () async {
      await controller().open(comicId);
      syncPosition((pageIndex: 1, pageFraction: 0.6, viewportFraction: 0.1));
      stagePosition((pageIndex: 1, pageFraction: 0.8, viewportFraction: 0.2));
      controller().previewPage(target);
      controller().commitCurrentPage();
      expect(session().pageIndex, target);
      expect(session().pageFraction, isNull);
      expect(session().viewportFraction, 0);
      expect(controller().currentViewportPosition, isNull);

      await controller().onExit();
      final saved = await savedProgress();
      expect(saved.page, target);
      expect(saved.pageFraction, isNull);
      expect(saved.viewportFraction, 0);
      await controller().open(comicId);
      expect(session().pageIndex, target);
      expect(session().pageFraction, isNull);
    });
  }

  test('显式定位同一物理页回到页首，并生成新的视口定位请求', () async {
    await controller().open(comicId);
    syncPosition((pageIndex: 1, pageFraction: 0.6, viewportFraction: 0.1));
    stagePosition((pageIndex: 1, pageFraction: 0.8, viewportFraction: 0.2));
    final revision = session().positionRevision;
    controller().setPage(1);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, isNull);
    expect(session().viewportFraction, 0);
    expect(session().positionRevision, greaterThan(revision));
    expect(controller().currentViewportPosition, isNull);
    await controller().onExit();
    expect((await savedProgress()).pageFraction, isNull);
  });

  test('换章清除图内锚点，并拒绝旧章迟到的位置回调', () async {
    await controller().open(comicId);
    syncPosition((pageIndex: 1, pageFraction: 0.6, viewportFraction: 0.1));
    stagePosition((pageIndex: 1, pageFraction: 0.8, viewportFraction: 0.2));
    await controller().nextChapter();
    final newChapterId = session().currentChapter!.id;
    expect(newChapterId, isNot(firstChapterId));
    expect(session().pageIndex, 0);
    expect(session().pageFraction, isNull);
    expect(controller().currentViewportPosition, isNull);
    controller().stageViewportPosition((
      pageIndex: 1,
      pageFraction: 0.9,
      viewportFraction: 0.0,
    ), chapterId: firstChapterId);
    controller().syncViewportPosition((
      pageIndex: 1,
      pageFraction: 0.9,
      viewportFraction: 0.0,
    ), chapterId: firstChapterId);
    expect(session().pageIndex, 0);
    expect(session().pageFraction, isNull);
    expect(controller().currentViewportPosition, isNull);
    await controller().onExit();
    final saved = await savedProgress();
    expect(saved.chapterId, newChapterId);
    expect(saved.page, 0);
    expect(saved.pageFraction, isNull);
  });

  test('外部指定章节页码时不沿用该页的历史图内位置', () async {
    final result = await container
        .read(readingProgressRepositoryProvider)
        .saveProgress(
          ReadingProgress(
            comicId: comicId,
            chapterId: firstChapterId,
            page: 1,
            pageFraction: 0.8,
            viewportFraction: 0.1,
          ),
        );
    expect(result.isSuccess, isTrue);
    await controller().open(
      comicId,
      initialChapterId: firstChapterId,
      initialPage: 1,
    );
    expect(session().pageIndex, 1);
    expect(session().pageFraction, isNull);
    expect(session().viewportFraction, 0);
    expect(controller().currentViewportPosition, isNull);
  });

  test('历史非零像素偏移不解释为缺失的页内比例', () async {
    final result = await container
        .read(readingProgressRepositoryProvider)
        .saveProgress(
          ReadingProgress(
            comicId: comicId,
            chapterId: firstChapterId,
            page: 1,
            scrollOffset: 15360,
          ),
        );
    expect(result.isSuccess, isTrue);
    expect((await savedProgress()).scrollOffset, 15360);
    await controller().open(comicId);
    expect(session().pageIndex, 1);
    expect(session().pageFraction, isNull);
    expect(session().viewportFraction, 0);
    expect(controller().currentViewportPosition, isNull);
  });

  final geometryChanges = <String, ReaderConfig Function(ReaderConfig)>{
    '模式': (config) => config.copyWith(mode: ReaderMode.single),
    '适配方式': (config) => config.copyWith(fit: PageFit.screen),
    '自动裁边': (config) => config.copyWith(autoCrop: true),
    '手动裁边': (config) => config.copyWith(margins: const CropMargins(left: 0.05)),
    '旋转': (config) => config.copyWith(rotateQuarterTurns: 1),
  };
  for (final change in geometryChanges.entries) {
    test('${change.key}改变时清除原图内锚点及未提交草稿', () async {
      await controller().open(comicId);
      syncPosition((pageIndex: 1, pageFraction: 0.6, viewportFraction: 0.1));
      stagePosition((pageIndex: 1, pageFraction: 0.8, viewportFraction: 0.2));
      final revision = session().positionRevision;
      await controller().updateConfig(change.value(session().config));
      expect(session().pageIndex, 1);
      expect(session().pageFraction, isNull);
      expect(session().viewportFraction, 0);
      expect(session().positionRevision, greaterThan(revision));
      expect(controller().currentViewportPosition, isNull);
      await controller().onExit();
      final saved = await savedProgress();
      expect(saved.page, 1);
      expect(saved.pageFraction, isNull);
      expect(saved.viewportFraction, 0);
      await controller().open(comicId);
      expect(session().pageFraction, isNull);
    });
  }

  test('非几何设置改变保留已提交位置与最新草稿', () async {
    await controller().open(comicId);
    syncPosition((pageIndex: 1, pageFraction: 0.6, viewportFraction: 0.1));
    const latest = (pageIndex: 1, pageFraction: 0.8, viewportFraction: 0.2);
    stagePosition(latest);
    final revision = session().positionRevision;
    await controller().updateConfig(
      session().config.copyWith(pageTurnAnimMs: 200),
    );
    expect(session().pageFraction, 0.6);
    expect(session().positionRevision, revision);
    expect(controller().currentViewportPosition, latest);
    await controller().onExit();
    final saved = await savedProgress();
    expect(saved.pageFraction, 0.8);
    expect(saved.viewportFraction, 0.2);
  });
}
