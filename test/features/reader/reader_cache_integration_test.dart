import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/domain/contracts/library_index_identity.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_cache_budget.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_cache_providers.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/settings/reader_cache_controls.dart';

import '../../helpers/forui_test_app.dart';

final _wide = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
);
final _portrait = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
);

class _Identity implements LibraryIndexIdentity {
  _Identity(this.revision);
  String? revision;
  Future<void>? pendingInitialRevision;
  var revisionReads = 0;
  final changes = StreamController<String?>.broadcast();
  void update(String? value) {
    revision = value;
    changes.add(value);
  }

  @override
  Stream<String?> watchSourceRevision(String path) async* {
    revisionReads++;
    final pending = pendingInitialRevision;
    if (pending != null) await pending;
    yield revision;
    yield* changes.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Source implements ComicSource {
  Uint8List current = _wide;
  Future<Uint8List>? pendingRead;
  Completer<List<PageEntry>>? pendingPages;
  void Function()? onGetPages;
  var count = 3;
  var reads = 0;
  @override
  Future<List<PageEntry>> getPages(String chapterPath) async {
    onGetPages?.call();
    final pending = pendingPages;
    if (pending != null) {
      return pending.future;
    }
    return entries;
  }

  List<PageEntry> get entries => [
    for (var i = 0; i < count; i++)
      PageEntry(
        index: i,
        name: '$i.png',
        filePath: 'content://opaque-document-$i',
      ),
  ];
  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    reads++;
    if (pageIndex == 0 && pendingRead != null) return pendingRead!;
    return pageIndex == 0 ? current : _portrait;
  }

  @override
  Future<void> dispose() async {}
}

class _Engine implements ReaderEngine {
  _Engine(this.source);
  final ComicSource source;
  @override
  ComicSource sourceFor(String chapterPath) => source;
}

class _Fs implements FileSystemService {
  final stats = <String>[];
  @override
  Future<FileEntry?> stat(String path) async {
    stats.add(path);
    return FileEntry(
      name: 'same.png',
      path: path,
      type: FileEntryType.image,
      size: 100,
      modifiedAt: DateTime(2020),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late Directory directory;
  late ProviderContainer container;
  late _Source source;
  late _Identity identity;
  late _Fs fs;
  late int comicId;
  const path = '/content-revision';

  ReaderController controller() =>
      container.read(readerControllerProvider.notifier);
  ReaderSession session() => container.read(readerControllerProvider);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    directory = await Directory.systemTemp.createTemp(
      'reader_cache_integration_',
    );
    source = _Source();
    fs = _Fs();
    identity = _Identity('sha256-pages:${sha256.convert(_wide)}');
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        managedStorageBaseDirProvider.overrideWithValue(directory),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        readerEngineProvider.overrideWithValue(_Engine(source)),
        fileSystemServiceProvider.overrideWithValue(fs),
        libraryIndexIdentityProvider.overrideWithValue(identity),
      ],
    );
    container.listen(readerControllerProvider, (_, _) {});
    final comic =
        (await container
                .read(comicRepositoryProvider)
                .saveComic(
                  const Comic(
                    id: 0,
                    title: '缓存版本',
                    sortKey: 'cache',
                    sourcePath: path,
                  ),
                ))
            .dataOrNull!;
    comicId = comic.id;
    await container
        .read(chapterRepositoryProvider)
        .saveChapter(
          Chapter(
            id: 0,
            comicId: comicId,
            title: '章',
            path: path,
            sortKey: '0',
          ),
        );
  });

  tearDown(() async {
    if (container.exists(readerPageCacheProvider)) {
      await container.read(readerPageCacheProvider).flush();
    }
    container.dispose();
    await identity.changes.close();
    await db.close();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 100 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(condition(), isTrue);
  }

  test('目录插入前置章节后更新当前来源，重载仍停在原章原页', () async {
    await controller().open(comicId);
    controller().setPage(1);
    final original = session().currentChapter!.id;
    await container
        .read(chapterRepositoryProvider)
        .saveChapter(
          Chapter(
            id: 0,
            comicId: comicId,
            title: '序章',
            path: '/intro',
            sortKey: '-1',
          ),
        );
    await until(() => session().chapterIndex == 1);
    source.count = 4;
    identity.update('sha256-pages:${sha256.convert(_portrait)}');
    await until(() => !session().loading && session().pages.length == 4);
    expect(session().currentChapter?.id, original);
    expect(session().chapterIndex, 1);
    expect(session().pageIndex, 1);
    await controller().onExit();
  });

  test('首次打开等内容版本失效完成后只枚举一次章节', () async {
    final revision = Completer<void>();
    identity.pendingInitialRevision = revision.future;
    var loadingReads = 0;
    source.onGetPages = () {
      if (session().loading) loadingReads++;
    };
    await container
        .read(readerConfigLocalProvider)
        .save(const ReaderConfig(mode: ReaderMode.single));
    final opening = controller().open(comicId);
    try {
      await until(() => identity.revisionReads > 0);
      expect(loadingReads, 0);
    } finally {
      revision.complete();
      await opening;
    }
    expect(loadingReads, 1);
    expect(session().pages.length, source.count);
  });

  test(
    'content revision refreshes bytes, dimensions, crop and spread grouping even at equal file metadata',
    () async {
      await container
          .read(readerConfigLocalProvider)
          .save(
            const ReaderConfig(mode: ReaderMode.doublePage, coverAlone: false),
          );
      await controller().open(comicId);
      await until(() => session().widePages.contains(0));
      expect(
        await container.read(pageDimensionsProvider((path, 0)).future),
        const Size(4, 2),
      );
      final oldKey = await container.read(
        readerPageCacheKeyProvider((path, 0)).future,
      );
      await container
          .read(readerCropCacheProvider)
          .saveRect(oldKey.key, 0, left: .1, top: .1, right: .9, bottom: .9);
      final cropSub = container.listen(
        autoCropRectProvider((path, 0)),
        (_, _) {},
      );
      expect(
        (await container.read(autoCropRectProvider((path, 0)).future))?.left,
        .1,
      );
      source.current = _portrait;
      identity.update('sha256-pages:${sha256.convert(_portrait)}');
      await until(
        () =>
            !session().loading &&
            !session().widePages.contains(0) &&
            session().spreads.first.length == 2,
      );
      expect(
        await container.read(pageBytesProvider((path, 0)).future),
        _portrait,
      );
      expect(
        await container.read(pageDimensionsProvider((path, 0)).future),
        const Size(4, 6),
      );
      expect(
        await container.read(autoCropRectProvider((path, 0)).future),
        isNull,
      );
      final newKey = await container.read(
        readerPageCacheKeyProvider((path, 0)).future,
      );
      expect(newKey.key, isNot(oldKey.key));
      cropSub.close();
    },
  );

  test(
    'revision finishing during chapter parse restarts the pending directory before publishing it',
    () async {
      source.count = 2;
      await controller().open(comicId);
      final oldEntries = source.entries;
      final pending = Completer<List<PageEntry>>();
      source.pendingPages = pending;
      final jump = controller().jumpToChapter(0);
      await until(() => session().loading);
      source.count = 3;
      source.current = _portrait;
      identity.update('sha256-pages:${sha256.convert(_portrait)}');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      source.pendingPages = null;
      pending.complete(oldEntries);
      await jump;
      expect(session().pages.length, 3);
      expect(session().loading, isFalse);
    },
  );

  test(
    'exit invalidates a pending page before it can fill memory or disk',
    () async {
      final pending = Completer<Uint8List>();
      source.pendingRead = pending.future;
      await controller().open(comicId);
      await until(() => source.reads > 0);
      final cache = container.read(readerPageCacheProvider);
      container.read(readerCacheBindingProvider);
      await controller().onExit();
      pending.complete(_wide);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await cache.flush();
      expect(cache.memorySizeBytes, 0);
      final key = await container.read(
        readerPageCacheKeyProvider((path, 0)).future,
      );
      final file = File(
        '${cache.directory.path}/${sha256.convert(utf8.encode(key.key))}.page',
      );
      expect(await file.exists(), isFalse);
    },
  );

  test(
    'budget changes configure one live cache and persist across settings reconstruction',
    () async {
      final cache = container.read(readerPageCacheProvider);
      container.read(readerCacheBindingProvider);
      await container
          .read(readerCachePresetProvider.notifier)
          .setPreset(ReaderCachePreset.compact);
      expect(identical(container.read(readerPageCacheProvider), cache), isTrue);
      expect(
        PaintingBinding.instance.imageCache.maximumSizeBytes,
        64 * ReaderCacheBudget.mebibyte,
      );
      container.invalidate(readerCachePresetProvider);
      expect(
        container.read(readerCachePresetProvider),
        ReaderCachePreset.compact,
      );
    },
  );

  test(
    'system memory pressure releases encoded caches while keeping verified disk pages',
    () async {
      await container.read(pageBytesProvider((path, 0)).future);
      final cache = container.read(readerPageCacheProvider);
      container.read(readerCacheBindingProvider);
      await cache.flush();
      expect(cache.memorySizeBytes, greaterThan(0));
      WidgetsBinding.instance.handleMemoryPressure();
      expect(cache.memorySizeBytes, 0);
      final files = await cache.directory
          .list()
          .where((entry) => entry.path.endsWith('.page'))
          .toList();
      expect(files, isNotEmpty);
    },
  );

  test(
    'an open chapter follows a reconnected path and preserves the latest content anchor and likes',
    () async {
      await container
          .read(readerConfigLocalProvider)
          .save(const ReaderConfig(mode: ReaderMode.continuous));
      await controller().open(comicId);
      final chapter = session().currentChapter!;
      await container
          .read(comicRepositoryProvider)
          .setFavoritePage(comicId, chapter.id, 1, true);
      controller().stageViewportPosition((
        pageIndex: 1,
        pageFraction: .6,
        viewportFraction: .2,
      ), chapterId: chapter.id);
      await container
          .read(chapterRepositoryProvider)
          .saveChapter(
            Chapter(
              id: chapter.id,
              comicId: comicId,
              title: chapter.title,
              path: '/reconnected-content',
              sortKey: '0',
            ),
          );
      await until(
        () =>
            session().currentChapter?.path == '/reconnected-content' &&
            !session().loading &&
            session().pageIndex == 1,
      );
      expect(session().currentChapter!.id, chapter.id);
      expect(session().pageFraction, .6);
      expect(session().viewportFraction, .2);
      expect(session().favoritePages, contains(('/reconnected-content', 1)));
      expect(session().favoritePages, isNot(contains((path, 1))));
    },
  );

  test(
    'chapter path replacement during an unresolved load publishes only the new source',
    () async {
      await controller().open(comicId);
      final chapter = session().currentChapter!;
      final entries = source.entries;
      final pending = Completer<List<PageEntry>>();
      source.pendingPages = pending;
      final jump = controller().jumpToChapter(0);
      await until(() => session().loading);
      await container
          .read(chapterRepositoryProvider)
          .saveChapter(
            Chapter(
              id: chapter.id,
              comicId: comicId,
              title: chapter.title,
              path: '/reconnected-during-load',
              sortKey: '0',
            ),
          );
      await until(
        () => session().currentChapter?.path == '/reconnected-during-load',
      );
      source.pendingPages = null;
      pending.complete(entries);
      await jump;
      expect(session().currentChapter?.path, '/reconnected-during-load');
      expect(session().loading, isFalse);
      expect(session().error, isNull);
    },
  );

  test(
    'a chapter catalog update from the previous book cannot rewrite a new reader session',
    () async {
      await controller().open(comicId);
      final oldChapter = session().currentChapter!;
      final next =
          (await container
                  .read(comicRepositoryProvider)
                  .saveComic(
                    const Comic(
                      id: 0,
                      title: '另一本',
                      sortKey: 'other',
                      sourcePath: '/other-source',
                    ),
                  ))
              .dataOrNull!;
      await container
          .read(chapterRepositoryProvider)
          .saveChapter(
            Chapter(
              id: 0,
              comicId: next.id,
              title: '新章',
              path: '/other-source/chapter',
              sortKey: '0',
            ),
          );
      await controller().open(next.id);
      await container
          .read(chapterRepositoryProvider)
          .saveChapter(
            Chapter(
              id: oldChapter.id,
              comicId: comicId,
              title: oldChapter.title,
              path: '/old-source-moved-late',
              sortKey: '0',
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(session().comic?.id, next.id);
      expect(session().currentChapter?.path, '/other-source/chapter');
    },
  );

  testWidgets('cache budget controls fit narrow layout', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: ReaderCacheControls(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('缓存预算'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
