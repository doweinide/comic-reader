import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_index_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_store_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/public_chapter_version_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

class _CountingFiles extends FileSystemServiceImpl {
  int listings = 0, reads = 0, hashReads = 0;

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) {
    listings++;
    return super.listDirectory(path, includeMetadata: includeMetadata);
  }

  @override
  Future<Uint8List> readFile(String path) {
    reads++;
    return super.readFile(path);
  }

  @override
  Future<String> cacheFile(String path) {
    hashReads++;
    return super.cacheFile(path);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('暂停长文件指纹时抛弃已读片段，不读章内其余图片', () async {
    final temp = await Directory.systemTemp.createTemp('page-color-hash-');
    addTearDown(() => temp.delete(recursive: true));
    for (final name in ['1.png', '2.png']) {
      await File('${temp.path}/$name').writeAsBytes(Uint8List(512 * 1024));
    }
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final files = _CountingFiles();
    final hashes = ComicHashService(db, fileSystem: files);
    var openChecks = 0;
    // The one-shot cancellation occurs inside an open file's stream.
    final interrupted = await hashes.fingerprintPathCancellable(
      temp.path,
      isCancelled: () => files.hashReads > 0 && ++openChecks == 3,
    );
    expect(interrupted, isNull);
    expect(files.hashReads, 1);
    expect(
      await hashes.fingerprintPath(temp.path),
      startsWith('sha256-pages:'),
    );
    expect(files.hashReads, 3);
  });

  test('OCR 与取色同时为旧章节建立内容版本时只计算一次指纹', () async {
    final directory = await Directory.systemTemp.createTemp(
      'page-index-version-',
    );
    addTearDown(() => directory.delete(recursive: true));
    await File('${directory.path}/page.png').writeAsBytes([1, 2, 3]);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO comics(id,title,sort_key,source_path) VALUES(1,'漫画','1',?)",
      [directory.path],
    );
    await db.customStatement(
      "INSERT INTO chapters(id,comic_id,title,path,sort_key) VALUES(4,1,'章节',?,'1')",
      [directory.path],
    );
    final files = _CountingFiles();
    SharedPreferences.setMockInitialValues({});
    final prefs = LocalStorage(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(prefs),
        fileSystemServiceProvider.overrideWithValue(files),
      ],
    );
    addTearDown(container.dispose);
    final store = container.read(pageColorIndexStoreProvider);
    final chapter = (await store.unversionedChaptersAfter(0)).single;
    final identify = container.read(publicChapterVersionerProvider);
    await Future.wait([
      identify(chapter, () => false),
      identify(chapter, () => false),
    ]);
    expect(files.hashReads, 1);
    expect(
      (await store.chaptersAfter(0)).single.revision,
      startsWith('sha256-pages:'),
    );
  });

  test('真实 PNG 从无版本旧书库建索引，重开数据库后选色不读取原图', () async {
    final temp = await Directory.systemTemp.createTemp('page-color-pipeline-');
    addTearDown(() => temp.delete(recursive: true));
    final chapter = await Directory('${temp.path}/chapter').create();
    final blue = img.ColorRgb8(0, 0, 255), red = img.ColorRgb8(255, 0, 0);
    for (final (name, color) in [('10.png', red), ('2.png', blue)]) {
      final data = img.fill(img.Image(width: 16, height: 22), color: color);
      await File('${chapter.path}/$name').writeAsBytes(img.encodePng(data));
    }
    final file = File('${temp.path}/catalog.sqlite');
    final files = _CountingFiles();
    var db = AppDatabase.forTesting(NativeDatabase(file));
    SharedPreferences.setMockInitialValues({});
    final prefs = LocalStorage(await SharedPreferences.getInstance());
    ProviderContainer mount() => ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(prefs),
        fileSystemServiceProvider.overrideWithValue(files),
      ],
    );
    var container = mount();
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    await db.customStatement(
      "INSERT INTO comics (id,title,sort_key,source_path) VALUES (1,'测试漫画','1',?)",
      [chapter.path],
    );
    await db.customStatement(
      "INSERT INTO chapters (id,comic_id,title,path,sort_key,page_count) VALUES (4,1,'旧章节',?,'1',0)",
      [chapter.path],
    );
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    var localWrites = 0;
    var writes = container
        .read(pageColorLocalWritesProvider)
        .listen((_) => localWrites++);
    expect(container.exists(pageColorIndexProvider), isFalse);
    container.read(pageColorIndexProvider.notifier);

    Future<void> nextIdle() {
      final done = Completer<void>();
      final subscription = container.listen(pageColorIndexProvider, (
        previous,
        next,
      ) {
        if (previous?.running == true && !next.running && !done.isCompleted) {
          done.complete();
        }
      });
      return done.future
          .timeout(const Duration(seconds: 8))
          .whenComplete(subscription.close);
    }

    final cold = nextIdle();
    await cold;
    var store = container.read(pageColorIndexStoreProvider);
    expect((await store.coverage()).indexedPages, 2);
    expect(
      (await store.chaptersAfter(0)).single.revision,
      startsWith('sha256-pages:'),
    );
    expect((await store.search(0xff0000, accuracy: 1)).single.page, 1);
    expect((await store.search(0x0000ff, accuracy: 1)).single.page, 0);
    expect([files.reads, files.hashReads], [2, 2]);
    final lists = files.listings;
    await Future<void>.delayed(Duration.zero);
    expect(localWrites, 1);
    await writes.cancel();

    container.dispose();
    await db.close();
    db = AppDatabase.forTesting(NativeDatabase(file));
    container = mount();
    writes = container
        .read(pageColorLocalWritesProvider)
        .listen((_) => localWrites++);
    addTearDown(writes.cancel);
    container.read(pageColorIndexProvider.notifier);
    await nextIdle();
    store = container.read(pageColorIndexStoreProvider);
    final hit = (await store.search(0xff0000, accuracy: 1)).single;
    expect(
      [hit.comicId, hit.chapterId, hit.page, hit.rgb],
      [1, 4, 1, 0xff0000],
    );
    expect([files.listings, files.reads, files.hashReads], [lists, 2, 2]);
    expect(localWrites, 1);
    expect(
      container.read(pageColorIndexProvider).phaseFor(await store.coverage()),
      PageColorIndexPhase.complete,
    );

    final nextChapter = await Directory('${temp.path}/new').create();
    await File('${chapter.path}/10.png').copy('${nextChapter.path}/1.png');
    final resumed = nextIdle();
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: 1,
            title: '新章节',
            path: nextChapter.path,
            sortKey: '2',
          ),
        );
    final added = await store.coverage();
    expect(
      [added.indexedPages, added.totalPages, added.pendingChapters],
      [2, 2, 1],
    );
    expect(
      container.read(pageColorIndexProvider).phaseFor(added),
      isNot(PageColorIndexPhase.complete),
    );
    await resumed;
    await Future<void>.delayed(Duration.zero);
    final done = await store.coverage();
    expect(
      [done.indexedPages, done.totalPages, done.pendingChapters],
      [3, 3, 0],
    );
    expect(
      container.read(pageColorIndexProvider).phaseFor(done),
      PageColorIndexPhase.complete,
    );
    expect([files.reads, files.hashReads, localWrites], [3, 3, 2]);

    // A different chapter ID can already have the same strong content hash,
    // even when its archive/folder page count has never been discovered.
    final same = await Directory('${temp.path}/copy').create();
    for (final name in ['2.png', '10.png']) {
      await File('${chapter.path}/$name').copy('${same.path}/$name');
    }
    final digest = (await store.chaptersAfter(0)).first.revision;
    final beforeCopy = files.listings;
    final copied = nextIdle();
    final copyId = await db.transaction(() async {
      final id = await db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: 1,
              title: '同内容副本',
              path: same.path,
              sortKey: '3',
            ),
          );
      await db
          .into(db.fileReferences)
          .insert(
            FileReferencesCompanion.insert(
              chapterId: id,
              path: same.path,
              fileHash: Value(digest),
            ),
          );
      return id;
    });
    await copied;
    final reused = await store.coverage();
    expect(
      [reused.indexedPages, reused.totalPages, reused.pendingChapters],
      [5, 5, 0],
    );
    final blueHits = await store.search(0x0000ff, accuracy: 1);
    expect(blueHits.map((hit) => (hit.chapterId, hit.page)), [
      (4, 0),
      (copyId, 0),
    ]);
    expect(
      [files.listings, files.reads, files.hashReads, localWrites],
      [beforeCopy, 3, 3, 2],
    );
  });
}
