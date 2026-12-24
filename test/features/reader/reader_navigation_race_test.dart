import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

class _RaceSource implements ComicSource, ReaderEngine {
  final bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
  );
  final failures = <String>{};
  final gates = <String, Completer<List<PageEntry>>>{};
  static List<PageEntry> pages() => [
    for (var i = 0; i < 5; i++) PageEntry(index: i, name: '$i.png'),
  ];

  @override
  ComicSource sourceFor(String chapterPath) => this;

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async {
    if (failures.contains(chapterPath)) throw StateError('模拟读取失败');
    return gates[chapterPath]?.future ?? pages();
  }

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async => bytes;

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late ProviderContainer container;
  late _RaceSource source;
  late int firstComic;
  late int secondComic;
  late List<Chapter> firstChapters;
  late List<Chapter> secondChapters;

  ReaderController controller() =>
      container.read(readerControllerProvider.notifier);
  ReaderSession session() => container.read(readerControllerProvider);

  Future<(int, List<Chapter>)> createComic(String path) async {
    final comic =
        (await container
                .read(comicRepositoryProvider)
                .saveComic(
                  Comic(id: 0, title: path, sortKey: path, sourcePath: path),
                ))
            .dataOrNull!;
    for (var i = 0; i < 2; i++) {
      await container
          .read(chapterRepositoryProvider)
          .saveChapter(
            Chapter(
              id: 0,
              comicId: comic.id,
              title: '章节$i',
              sortKey: '$i',
              path: '$path/$i',
            ),
          );
    }
    return (
      comic.id,
      (await container.read(chapterRepositoryProvider).getChapters(comic.id))
          .dataOrNull!,
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    source = _RaceSource();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        readerEngineProvider.overrideWithValue(source),
        pageDimensionsProvider.overrideWith(
          (ref, key) async => const Size(800, 12000),
        ),
      ],
    );
    container.listen(readerControllerProvider, (_, _) {});
    (firstComic, firstChapters) = await createComic('/navigation-race-one');
    (secondComic, secondChapters) = await createComic('/navigation-race-two');
    await controller().open(firstComic);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('同章导航返回最新长图草稿并使迟到的视口回调失效', () async {
    await controller().updateConfig(
      const ReaderConfig(mode: ReaderMode.continuous),
    );
    controller().stageViewportPosition((
      pageIndex: 2,
      pageFraction: 0.71,
      viewportFraction: 0.18,
    ), chapterId: firstChapters[0].id);
    await controller().navigateToPage(chapterId: firstChapters[0].id, page: 4);
    final jumpRevision = session().positionRevision;
    expect(session().pageIndex, 4);
    await controller().returnToNavigationOrigin();
    expect(session().pageIndex, 2);
    expect(session().pageFraction, 0.71);
    expect(session().viewportFraction, 0.18);
    expect(session().positionRevision, greaterThan(jumpRevision));
    expect(session().navigationOrigin, isNull);
    await controller().onExit();
    final saved =
        (await container
                .read(readingProgressRepositoryProvider)
                .getProgress(firstComic))
            .dataOrNull!;
    expect(saved.page, 2);
    expect(saved.pageFraction, 0.71);
  });

  test('目标章加载失败保留返回点，可返回原页而不清掉阅读能力', () async {
    controller().setPage(2);
    source.failures.add(firstChapters[1].path);
    await controller().navigateToPage(chapterId: firstChapters[1].id, page: 3);
    expect(session().error, isNotNull);
    expect(session().navigationOrigin?.page, 2);
    await controller().returnToNavigationOrigin();
    expect(session().currentChapter?.id, firstChapters[0].id);
    expect(session().pageIndex, 2);
    expect(session().loading, isFalse);
    expect(session().error, isNull);
    expect(session().navigationOrigin, isNull);
  });

  test('跨章加载未完成时打开另一本书，旧跳转完成不回写新会话', () async {
    final gate = Completer<List<PageEntry>>();
    source.gates[firstChapters[1].path] = gate;
    final navigating = controller().navigateToPage(
      chapterId: firstChapters[1].id,
      page: 3,
    );
    await Future<void>.delayed(Duration.zero);
    expect(session().loading, isTrue);
    await controller().open(
      secondComic,
      initialChapterId: secondChapters[1].id,
      initialPage: 1,
    );
    expect(session().comic?.id, secondComic);
    expect(session().navigationOrigin, isNull);
    gate.complete(_RaceSource.pages());
    await navigating;
    expect(session().comic?.id, secondComic);
    expect(session().currentChapter?.id, secondChapters[1].id);
    expect(session().pageIndex, 1);
    expect(session().navigationOrigin, isNull);
    expect(session().error, isNull);
  });

  test('同章总览定位和返回均取消未发出的节流预览', () async {
    controller().setPage(1);
    controller().previewPageThrottled(4);
    await controller().navigateToPage(chapterId: firstChapters[0].id, page: 2);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(session().isPreviewing, isFalse);
    expect(session().pageIndex, 2);
    controller().previewPageThrottled(3);
    await controller().returnToNavigationOrigin();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(session().isPreviewing, isFalse);
    expect(session().pageIndex, 1);
    expect(session().navigationOrigin, isNull);
  });
}
