import 'dart:io';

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
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_gesture.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

/// 滚动模式翻页 / 缩放进回归测试：
/// 1. pageChangeFromViewport：滚动回写与程序翻页来源可区分
///    （程序翻页不受在途滚动回写阻塞 = 左右点击翻页生效）
/// 2. 双击缩放已移除：默认 / 存量配置的双击均迁移为 none（防误触）
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tempDir = await Directory.systemTemp.createTemp('reader_zoom_');

    final chapter = Directory('${tempDir.path}/c1');
    await chapter.create();
    for (final name in ['1.png', '2.png', '3.png']) {
      await File('${chapter.path}/$name').writeAsBytes(List<int>.filled(64, 1));
    }

    final local = LibraryLocalDataSource(db);
    final comicRepo = ComicRepositoryImpl(local);
    final chapterRepo = ChapterRepositoryImpl(local);
    final comic = (await comicRepo.saveComic(
      Comic(id: 0, title: '测试', sortKey: '测试', sourcePath: tempDir.path),
    )).dataOrNull!;
    await chapterRepo.saveChapter(Chapter(
      id: 0,
      comicId: comic.id,
      title: '第1话',
      path: chapter.path,
      sortKey: 'c1',
    ));

    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
      ],
    );
    container.listen(readerControllerProvider, (_, _) {});
    addTearDown(container.dispose);
    addTearDown(() => tempDir.delete(recursive: true));
  });

  tearDown(() async => db.close());

  ReaderController controller() =>
      container.read(readerControllerProvider.notifier);

  test('程序翻页 vs 滚动回写：来源标记正确切换', () async {
    await controller().open(1);
    expect(container.read(readerControllerProvider).pages.length, 3);
    // 滚动模式：视口回写走轻量路径，不落 setPage
    await controller().updateConfig(const ReaderConfig(mode: ReaderMode.continuous));

    // 初始（open 内部走 setPage）→ 非滚动回写
    expect(controller().pageChangeFromViewport, isFalse);

    // 滚动回写 → 标记为滚动来源（不得触发程序跳转）
    controller().syncViewportPage(1);
    expect(controller().pageChangeFromViewport, isTrue);
    expect(container.read(readerControllerProvider).pageIndex, 1);

    // 程序翻页（左右点击 / 进度条）→ 标记为程序来源（必须立即跳转）
    await controller().nextPage();
    expect(controller().pageChangeFromViewport, isFalse);
    expect(container.read(readerControllerProvider).pageIndex, 2);
  });

  test('进度条拖动预览：重置滚动来源标记，跳转不被阻塞', () async {
    await controller().open(1);
    await controller().updateConfig(const ReaderConfig(mode: ReaderMode.continuous));

    // 用户滚动过 → 标记为滚动来源（视口回写不跳转）
    controller().syncViewportPage(2);
    expect(controller().pageChangeFromViewport, isTrue);

    // 拖动进度条 → 预览页，必须重置为程序来源（否则跳转被跳过）
    controller().previewPage(0);
    expect(controller().pageChangeFromViewport, isFalse);
    expect(container.read(readerControllerProvider).isPreviewing, isTrue);
    expect(container.read(readerControllerProvider).displayPageIndex, 0);

    // 松手提交 → 页面落到预览页
    controller().commitCurrentPage();
    expect(container.read(readerControllerProvider).isPreviewing, isFalse);
    expect(container.read(readerControllerProvider).pageIndex, 0);
  });

  test('双击缩放已移除：默认映射为 none', () {
    const mapping = GestureMapping();
    expect(mapping.doubleTap, ReaderAction.none);
  });

  test('双击缩放已移除：存量 toggleZoom 配置迁移为 none', () {
    final migrated = GestureMapping.fromJson({'doubleTap': 'toggleZoom'});
    expect(migrated.doubleTap, ReaderAction.none);
  });
}
