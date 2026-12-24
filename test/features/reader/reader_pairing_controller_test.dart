import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

void main() {
  late AppDatabase db;
  late Directory directory;
  late SharedPreferences preferences;
  late ReaderConfigLocalDataSource store;
  late ProviderContainer container;
  late List<ProviderContainer> containers;
  late List<Comic> comics;
  late List<List<Chapter>> chapters;
  late Map<(String, int), ui.Size> dimensions;
  late Uint8List png;

  ProviderContainer makeContainer({ReaderEngine? engine}) {
    final result = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(LocalStorage(preferences)),
        readerConfigLocalProvider.overrideWithValue(store),
        if (engine != null) readerEngineProvider.overrideWithValue(engine),
        pageDimensionsProvider.overrideWith(
          (ref, key) async => dimensions[key] ?? const ui.Size(800, 1200),
        ),
      ],
    );
    result.listen(readerControllerProvider, (_, _) {});
    containers.add(result);
    return result;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    directory = await Directory.systemTemp.createTemp('reader_pairing_');
    containers = [];
    comics = [];
    chapters = [];
    dimensions = {};
    png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAF'
      'gAI/ScLbtAAAAABJRU5ErkJggg==',
    );
    final local = LibraryLocalDataSource(db);
    final comicRepo = ComicRepositoryImpl(local);
    final chapterRepo = ChapterRepositoryImpl(local);
    for (var book = 0; book < 2; book++) {
      final path = '${directory.path}/book$book';
      final comic = (await comicRepo.saveComic(
        Comic(id: 0, title: '漫画$book', sortKey: '$book', sourcePath: path),
      )).dataOrNull!;
      comics.add(comic);
      final bookChapters = <Chapter>[];
      for (var chapter = 0; chapter < 2; chapter++) {
        final chapterDirectory = Directory('$path/chapter$chapter');
        await chapterDirectory.create(recursive: true);
        for (var page = 1; page <= 9; page++) {
          final name = '${page.toString().padLeft(2, '0')}.png';
          await File('${chapterDirectory.path}/$name').writeAsBytes(png);
        }
        bookChapters.add(
          (await chapterRepo.saveChapter(
            Chapter(
              id: 0,
              comicId: comic.id,
              title: '章节$chapter',
              path: chapterDirectory.path,
              sortKey: '$chapter',
            ),
          )).dataOrNull!,
        );
      }
      chapters.add(bookChapters);
    }
    store = ReaderConfigLocalDataSource(db);
    await store.save(const ReaderConfig(mode: ReaderMode.doublePage));
    container = makeContainer();
  });

  tearDown(() async {
    for (final owned in containers.reversed) {
      owned.dispose();
    }
    await db.close();
    await directory.delete(recursive: true);
  });

  ReaderController controller() =>
      container.read(readerControllerProvider.notifier);
  ReaderSession session() => container.read(readerControllerProvider);

  Future<void> openFirst({int page = 0}) => controller().open(
    comics.first.id,
    initialChapterId: chapters.first.first.id,
    initialPage: page,
  );

  Future<void> correct(int page, {bool enabled = true}) =>
      controller().setPairingStartAt(
        comicId: session().comic!.id,
        chapterId: session().currentChapter!.id,
        sourceKey: session().pages[page].sourceKey,
        enabled: enabled,
      );

  Future<void> resetCurrent() => controller().resetChapterPairing(
    comicId: session().comic!.id,
    chapterId: session().currentChapter!.id,
  );

  Future<_MutablePagesSource> replaceFirstSource() async {
    final engine = container.read(readerEngineProvider);
    final path = chapters.first.first.path;
    final original = await engine.sourceFor(path).getPages(path);
    final source = _MutablePagesSource([...original], png);
    container = makeContainer(
      engine: _ChapterSourceEngine(engine, path, source),
    );
    return source;
  }

  test('已打开章节收到双页校正后按来源重排并保留预览', () async {
    await openFirst(page: 3);
    controller().previewPage(4);
    final changed = Completer<void>();
    final listener = container.listen(readerControllerProvider, (_, next) {
      if (next.pairingStartPages.contains(2) && !changed.isCompleted) {
        changed.complete();
      }
    });
    addTearDown(listener.close);
    await store.savePairingStarts(comics.first.id, chapters.first.first.id, {
      session().pages[2].sourceKey,
    }, emitEvent: false);
    await changed.future.timeout(const Duration(seconds: 3));
    expect(session().pageIndex, 3);
    expect(session().previewPageIndex, 4);
    expect(session().visiblePageIndices, [4, 5]);
  });

  test('落库成功后才重排，保留物理页和保存期间新开始的预览', () async {
    final gated = _GatedPairingStore(db);
    store = gated;
    container = makeContainer();
    await openFirst(page: 3);
    final previousGroups = session().spreads;
    final sourceKey = session().pages[2].sourceKey;
    final gate = gated.blockNext();
    final writing = correct(2);
    expect(session().spreads, previousGroups);
    expect(session().pairingStartPages, isEmpty);
    expect(
      await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
      isEmpty,
    );

    controller().previewPage(4);
    gate.complete();
    await writing;
    expect(session().pageIndex, 3);
    expect(session().previewPageIndex, 4);
    expect(session().visiblePageIndices, [4, 5]);
    expect(session().pairingStartPages, {2});
    expect(session().pairingCorrectionCount, 1);
    expect(
      await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
      {sourceKey},
    );
    await controller().onExit();
    await controller().open(comics.first.id);
    expect(session().pageIndex, 3);
    expect(session().visiblePageIndices, [2, 3]);
  });

  test('保存失败不产生界面上的校正，之后仍可重试', () async {
    final gated = _GatedPairingStore(db);
    store = gated;
    container = makeContainer();
    await openFirst(page: 3);
    final groups = session().spreads;
    final gate = gated.blockNext(failure: StateError('模拟写入失败'));
    final failed = expectLater(correct(2), throwsStateError);
    expect(session().spreads, groups);
    gate.complete();
    await failed;
    expect(session().pairingStartPages, isEmpty);
    expect(session().pairingCorrectionCount, 0);
    expect(session().pageIndex, 3);
    expect(session().spreads, groups);
    expect(
      await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
      isEmpty,
    );

    await correct(2);
    expect(session().pairingStartPages, {2});
    expect(session().visiblePageIndices, [2, 3]);
  });

  test('多个校正可保存重开，按校正后的整组前后翻页且支持取消', () async {
    await openFirst(page: 3);
    await correct(2);
    await correct(5);
    expect(session().spreads, [
      [0],
      [1],
      [2, 3],
      [4],
      [5, 6],
      [7, 8],
    ]);
    expect(session().pageIndex, 3);
    await controller().onExit();
    await controller().open(comics.first.id);
    expect(session().pairingStartPages, {2, 5});
    expect(session().pageIndex, 3);
    await controller().nextPage();
    expect(session().visiblePageIndices, [4]);
    await controller().nextPage();
    expect(session().visiblePageIndices, [5, 6]);
    await controller().previousPage();
    expect(session().visiblePageIndices, [4]);
    await correct(2, enabled: false);
    expect(session().pairingStartPages, {5});
    expect(session().pairingCorrectionCount, 1);
    await resetCurrent();
    expect(session().pairingStartPages, isEmpty);
    expect(session().pairingCorrectionCount, 0);
    expect(session().pageIndex, 4);
    await controller().onExit();
    await controller().open(comics.first.id);
    expect(session().pairingCorrectionCount, 0);
    expect(session().visiblePageIndices, [3, 4]);
  });

  test('同名页校正按书和章节隔离，重置仅清理当前章节', () async {
    await openFirst();
    await correct(2);
    await controller().jumpToChapter(1);
    expect(session().pairingCorrectionCount, 0);
    await correct(4);
    await controller().open(comics[1].id);
    expect(session().pairingCorrectionCount, 0);
    await correct(6);

    await openFirst();
    expect(session().pairingStartPages, {2});
    await resetCurrent();
    await controller().jumpToChapter(1);
    expect(session().pairingStartPages, {4});
    await controller().open(comics[1].id);
    expect(session().pairingStartPages, {6});
    expect(
      await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
      isEmpty,
    );
  });

  for (final comicOverride in [false, true]) {
    test('设置和重置校正不改变阅读配置，漫画覆盖=$comicOverride', () async {
      const global = ReaderConfig(
        mode: ReaderMode.doublePage,
        pageTurnAnimMs: 200,
      );
      const specific = ReaderConfig(
        mode: ReaderMode.doublePage,
        direction: ReadingDirection.ltr,
        pageTurnAnimMs: 400,
      );
      await store.save(global);
      if (comicOverride) await store.save(specific, comicId: comics.first.id);
      await openFirst(page: 3);
      await correct(2);
      expect(session().hasComicConfig, comicOverride);
      expect((await store.load()).toJson(), global.toJson());
      expect(
        (await store.load(comicId: comics.first.id)).toJson(),
        (comicOverride ? specific : global).toJson(),
      );
      await resetCurrent();
      expect(session().hasComicConfig, comicOverride);
      expect(await store.hasComicOverride(comics.first.id), comicOverride);
      expect(
        session().config.toJson(),
        (comicOverride ? specific : global).toJson(),
      );
      expect((await store.load()).toJson(), global.toJson());
    });
  }

  test('自动双页切到窄窗保留校正，恢复宽窗和重开后再次生效', () async {
    await store.save(const ReaderConfig(mode: ReaderMode.adaptive));
    await openFirst(page: 3);
    controller().setWideViewport(true);
    await correct(2);
    expect(session().visiblePageIndices, [2, 3]);
    controller().setWideViewport(false);
    expect(session().visiblePageIndices, [3]);
    expect(session().pairingStartPages, {2});
    controller().setWideViewport(true);
    expect(session().pageIndex, 3);
    expect(session().visiblePageIndices, [2, 3]);
    await controller().onExit();
    await controller().open(comics.first.id);
    expect(session().pairingStartPages, {2});
    controller().setWideViewport(true);
    expect(session().visiblePageIndices, [2, 3]);
  });

  test('横图优先独占，多处手动边界继续生效且可移除旧横图标记', () async {
    await openFirst();
    await correct(2);
    await correct(6);
    await controller().onExit();
    final key = (chapters.first.first.path, 2);
    dimensions[key] = const ui.Size(1600, 800);
    container.invalidate(pageDimensionsProvider(key));
    await openFirst(page: 2);
    expect(session().widePages, contains(2));
    expect(session().pairingStartPages, {2, 6});
    expect(session().spreads, [
      [0],
      [1],
      [2],
      [3, 4],
      [5],
      [6, 7],
      [8],
    ]);
    await expectLater(correct(2), throwsStateError);
    await correct(2, enabled: false);
    expect(session().pairingStartPages, {6});
    expect(session().visiblePageIndices, [2]);
  });

  test('相同显示名的不同完整sourceKey可以分别校正', () async {
    final source = await replaceFirstSource();
    source.pages[2] = const PageEntry(
      index: 2,
      name: 'same.png',
      sourceKey: 'part-a/same.png',
    );
    source.pages[5] = const PageEntry(
      index: 5,
      name: 'same.png',
      sourceKey: 'part-b/same.png',
    );
    await openFirst();
    await correct(2);
    expect(session().pairingStartPages, {2});
    await correct(5);
    expect(session().pairingStartPages, {2, 5});
    expect(
      await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
      {'part-a/same.png', 'part-b/same.png'},
    );
  });

  test('前方新增页面后仍按sourceKey找到校正，而非复用旧物理下标', () async {
    final source = await replaceFirstSource();
    await openFirst();
    final originalKey = session().pages[2].sourceKey;
    await correct(2);
    await controller().onExit();
    source.pages = [
      const PageEntry(index: 0, name: '00.png'),
      for (final (index, page) in source.pages.indexed)
        PageEntry(index: index + 1, name: page.name, sourceKey: page.sourceKey),
    ];
    await openFirst(page: 3);
    expect(session().pages[3].sourceKey, originalKey);
    expect(session().pairingStartPages, {3});
    expect(session().visiblePageIndices, [3, 4]);
    expect(
      await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
      {originalKey},
    );
  });

  test('暂时未匹配的来源标识保留并计数，页面返回后恢复校正', () async {
    final source = await replaceFirstSource();
    final originalPages = [...source.pages];
    final key = originalPages[2].sourceKey;
    await store.setPairingStart(
      comics.first.id,
      chapters.first.first.id,
      key,
      true,
    );
    await store.setPairingStart(
      comics.first.id,
      chapters.first.first.id,
      'temporarily-missing.png',
      true,
    );
    source.pages = [
      for (final page in originalPages)
        if (page.sourceKey != key) page,
    ];
    await openFirst();
    expect(session().pairingStartPages, isEmpty);
    expect(session().pairingCorrectionCount, 2);
    expect(
      await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
      {key, 'temporarily-missing.png'},
    );
    source.pages = originalPages;
    await openFirst();
    expect(session().pairingStartPages, {2});
    expect(session().pairingCorrectionCount, 2);
  });

  test('重复sourceKey不批量匹配或写入，已存重复标识可整体重置', () async {
    final source = await replaceFirstSource();
    for (final index in [2, 5]) {
      source.pages[index] = PageEntry(
        index: index,
        name: source.pages[index].name,
        sourceKey: 'duplicated.png',
      );
    }
    await store.setPairingStart(
      comics.first.id,
      chapters.first.first.id,
      'duplicated.png',
      true,
    );
    await openFirst();
    expect(session().pairingStartPages, isEmpty);
    expect(session().pairingCorrectionCount, 1);
    await expectLater(correct(2), throwsStateError);
    await expectLater(correct(5, enabled: false), throwsStateError);
    expect(session().pairingCorrectionCount, 1);
    await resetCurrent();
    expect(session().pairingCorrectionCount, 0);
    expect(
      await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
      isEmpty,
    );
  });

  test('拒绝过期书章身份、第一页及预览期间的修改', () async {
    await openFirst();
    final sourceKey = session().pages[2].sourceKey;
    for (final identity in [
      (comics[1].id, chapters.first.first.id),
      (comics.first.id, chapters.first[1].id),
    ]) {
      await expectLater(
        controller().setPairingStartAt(
          comicId: identity.$1,
          chapterId: identity.$2,
          sourceKey: sourceKey,
          enabled: true,
        ),
        throwsStateError,
      );
    }
    await expectLater(correct(0), throwsStateError);
    controller().previewPage(4);
    await expectLater(correct(2), throwsStateError);
    await expectLater(resetCurrent(), throwsStateError);
    expect(session().previewPageIndex, 4);
    expect(session().pairingCorrectionCount, 0);
    expect(
      await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
      isEmpty,
    );
  });

  test('重置落库完成前保留当前校正，成功后保持物理页', () async {
    final gated = _GatedPairingStore(db);
    store = gated;
    container = makeContainer();
    await openFirst(page: 3);
    await correct(2);
    final gate = gated.blockNext();
    final resetting = resetCurrent();
    expect(session().pairingStartPages, {2});
    expect(session().visiblePageIndices, [2, 3]);
    gate.complete();
    await resetting;
    expect(session().pageIndex, 3);
    expect(session().pairingCorrectionCount, 0);
    expect(session().visiblePageIndices, [3, 4]);
  });

  for (final switchBook in [false, true]) {
    test('保存期间切换${switchBook ? '书' : '章'}不会把旧校正应用到新内容', () async {
      final gated = _GatedPairingStore(db);
      store = gated;
      container = makeContainer();
      await openFirst(page: 3);
      final sourceKey = session().pages[2].sourceKey;
      final gate = gated.blockNext();
      final writing = correct(2);
      if (switchBook) {
        await controller().open(comics[1].id);
      } else {
        await controller().jumpToChapter(1);
      }
      final newComicId = session().comic!.id;
      final newChapterId = session().currentChapter!.id;
      final newGroups = session().spreads;
      gate.complete();
      await writing;
      expect(session().comic!.id, newComicId);
      expect(session().currentChapter!.id, newChapterId);
      expect(session().pairingStartPages, isEmpty);
      expect(session().pairingCorrectionCount, 0);
      expect(session().spreads, newGroups);
      expect(
        await store.loadPairingStarts(comics.first.id, chapters.first.first.id),
        {sourceKey},
      );
      await openFirst(page: 3);
      expect(session().pairingStartPages, {2});
      expect(session().visiblePageIndices, [2, 3]);
    });
  }
}

/// 只延迟实际存储前的一步，其余读取与持久化仍使用真实内存数据库。
class _GatedPairingStore extends ReaderConfigLocalDataSource {
  _GatedPairingStore(super.db);

  Completer<void>? _gate;
  Object? _failure;

  Completer<void> blockNext({Object? failure}) {
    final gate = Completer<void>();
    _gate = gate;
    _failure = failure;
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
    });
    return gate;
  }

  Future<void> _waitBeforeWrite() async {
    final gate = _gate;
    final failure = _failure;
    _gate = null;
    _failure = null;
    if (gate != null) await gate.future;
    if (failure != null) throw failure;
  }

  @override
  Future<Set<String>> setPairingStart(
    int comicId,
    int chapterId,
    String sourceKey,
    bool enabled,
  ) async {
    await _waitBeforeWrite();
    return super.setPairingStart(comicId, chapterId, sourceKey, enabled);
  }

  @override
  Future<void> resetPairingStarts(int comicId, int chapterId) async {
    await _waitBeforeWrite();
    await super.resetPairingStarts(comicId, chapterId);
  }
}

/// 仅用于模拟来源页序/标识变化，不替代控制器、配置或数据库链路。
class _MutablePagesSource implements ComicSource {
  _MutablePagesSource(this.pages, this.bytes);

  List<PageEntry> pages;
  final Uint8List bytes;

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => [...pages];

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async => bytes;

  @override
  Future<void> dispose() async {}
}

class _ChapterSourceEngine implements ReaderEngine {
  _ChapterSourceEngine(this.delegate, this.chapterPath, this.source);

  final ReaderEngine delegate;
  final String chapterPath;
  final ComicSource source;

  @override
  ComicSource sourceFor(String path) =>
      path == chapterPath ? source : delegate.sourceFor(path);
}
