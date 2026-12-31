import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_comic_import_provider.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart'
    show ensureMissingThumbnailsProvider;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/library/data/services/library_index_identity_store.dart';
import 'package:flutter_starter/features/library/data/services/managed_comic_import.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late Directory source;
  late Directory library;
  late AppDatabase db;
  late LibraryLocalDataSource local;
  late ComicHashService hashes;
  late ManagedComicImport importer;

  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
  );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('managed_folder_import_');
    source = await Directory('${temp.path}/external').create();
    library = await Directory('${temp.path}/library').create();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    local = LibraryLocalDataSource(db);
    hashes = ComicHashService(db);
    importer = ManagedComicImport(
      database: db,
      local: local,
      identity: LibraryIndexIdentityStore(db, hashes),
      libraryDirectory: library,
      builtInDirectory: library,
      runOperation: <T>(Future<T> Function() operation) => operation(),
      isSessionActive: () => true,
    );
  });

  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  Future<File> page(String relativePath) async {
    final file = File('${source.path}/$relativePath');
    await file.parent.create(recursive: true);
    return file.writeAsBytes(png);
  }

  Future<File> archive(String relativePath) async {
    final file = File('${source.path}/$relativePath');
    await file.parent.create(recursive: true);
    final content = Archive()..addFile(ArchiveFile('1.png', png.length, png));
    return file.writeAsBytes(ZipEncoder().encode(content));
  }

  test('书架补查完成后导入文件夹，已有封面保持不变，新 PDF 从托管首页生成封面', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('comic_reader/pdf');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final rendered = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pageCount') return 1275;
      expect(call.method, 'render');
      expect(call.arguments['index'], 0);
      expect(call.arguments['maxEdge'], 512);
      rendered.add(call.arguments['path'] as String);
      return png;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        libraryLocalDataSourceProvider.overrideWithValue(local),
        managedStorageBaseDirProvider.overrideWithValue(library),
        libraryIndexIdentityProvider.overrideWithValue(
          LibraryIndexIdentityStore(db, hashes),
        ),
      ],
    );
    addTearDown(container.dispose);
    final managed = container.read(managedComicImportProvider);
    final covers = container.read(thumbnailServiceProvider);
    await File('${source.path}/旧书.pdf').writeAsString('old pdf');
    await managed.importDirectory(source.path);
    await container.read(ensureMissingThumbnailsProvider.future);
    final old = (await db.comicDao.getAll()).single;
    expect(rendered, [old.sourcePath]);
    await File('${source.path}/新书.PDF').writeAsString('new pdf');
    await managed.importDirectory(source.path);
    final added = (await db.comicDao.getAll()).singleWhere(
      (c) => c.id != old.id,
    );
    final thumbnail = comicThumbnailProvider(added.id);
    final watch = container.listen(thumbnail, (_, _) {});
    addTearDown(watch.close);
    expect(await container.read(thumbnail.future), isNull);
    await container.read(ensureMissingThumbnailsProvider.future);
    expect(rendered, [old.sourcePath, added.sourcePath]);
    final image = (await container.read(thumbnail.future))!;
    expect(await File(image.path).readAsBytes(), png);
    expect(await covers.exists(old.id), isTrue);
    await File(image.path).delete();
    await managed.importDirectory(source.path);
    await container.read(ensureMissingThumbnailsProvider.future);
    expect(rendered, [old.sourcePath, added.sourcePath, added.sourcePath]);
  });

  test('目录内单卷 PDF 即使临时文件无后缀也按原格式校验并入库', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('comic_reader/pdf');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pageCount');
      expect(await File(call.arguments['path']).readAsString(), 'mock pdf');
      return 6;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await File('${source.path}/单卷.PDF').writeAsString('mock pdf');
    expect(await importer.importDirectory(source.path), 1);
    final book = (await db.comicDao.getAll()).single;
    expect(book.sourcePath, endsWith('.pdf'));
    final chapter = (await db.chapterDao.getByComic(book.id)).single;
    expect(chapter.pageCount, 6);
    expect(await File(chapter.path).readAsString(), 'mock pdf');
  });

  test(
    'copies mixed folders and archives with reading order and usable covers',
    () async {
      await page('Series/Chapter 2/001.png');
      await archive('Series/Vol.10.cbz');
      await archive('Loose.cbz');
      await page('001.png');
      final readme = await File(
        '${source.path}/Series/note.txt',
      ).writeAsString('keep');
      final linked = await File('${temp.path}/private.png').writeAsBytes(png);
      await Link('${source.path}/Series/Chapter 2/002.png').create(linked.path);

      expect(await importer.importDirectory(source.path), 3);
      final books = await db.comicDao.getAll();
      expect(books.map((book) => book.title), ['external', 'Loose', 'Series']);
      final series = books.last;
      final chapters = await db.chapterDao.getByComic(series.id);
      expect(chapters.map((chapter) => chapter.title), ['Chapter 2', 'Vol.10']);
      expect(chapters.map((chapter) => chapter.pageCount), [1, 1]);
      expect(series.sourcePath, contains('/library/imports/'));
      expect(await File(series.coverPath!).readAsBytes(), png);
      expect(await Directory(chapters.first.path).list().length, 1);
      expect(await readme.readAsString(), 'keep');
      expect(await File('${series.sourcePath}/note.txt').exists(), isFalse);
      expect(
        await hashes.savedFingerprint(chapters.first.id, chapters.first.path),
        isNotNull,
      );
      final loose = await db.chapterDao.getByComic(books[1].id);
      expect(loose.single.sortKey, '0');
      expect(
        SyncKeys.comicSyncKey(books[1].sourcePath),
        matches(r'^[a-f0-9]{64}\.cbz$'),
      );
    },
  );

  test(
    'duplicate batch copies once and opt-in removes only source pages',
    () async {
      final first = await page('First/001.png');
      final second = await page('Second/001.png');
      final notes = await File(
        '${source.path}/First/notes.txt',
      ).writeAsString('keep');
      expect(await importer.importDirectory(source.path), 1);
      final book = (await db.comicDao.getAll()).single;
      final contents = await Directory(
        '${library.path}/imports',
      ).list().toList();
      expect(contents, hasLength(1));
      expect(await (contents.single as Directory).list().length, 1);
      expect(await first.exists(), isTrue);
      expect(await second.exists(), isTrue);

      expect(
        await importer.importDirectory(source.path, deleteOriginal: true),
        1,
      );
      expect((await db.comicDao.getAll()).single.id, book.id);
      expect(await Directory('${library.path}/imports').list().length, 1);
      expect(await first.exists(), isFalse);
      expect(await second.exists(), isFalse);
      expect(await notes.readAsString(), 'keep');
      expect(await File(book.coverPath!).readAsBytes(), png);
    },
  );

  test(
    'failed archive validation does not publish anything or remove originals',
    () async {
      final valid = await page('Book/001.png');
      final corrupt = await File(
        '${source.path}/Broken.cbz',
      ).writeAsString('invalid');
      await expectLater(
        importer.importDirectory(source.path, deleteOriginal: true),
        throwsA(anything),
      );
      expect(await db.comicDao.getAll(), isEmpty);
      expect(await Directory('${library.path}/imports').list().isEmpty, isTrue);
      expect(await valid.exists(), isTrue);
      expect(await corrupt.readAsString(), 'invalid');
    },
  );

  test(
    'existing public source preserves comic and chapter IDs on rebind',
    () async {
      final image = await page('Legacy/001.png');
      final path = image.parent.path;
      final original = await local.insertComic(
        Comic(
          id: 0,
          title: 'Reader title',
          sortKey: 'reader title',
          sourcePath: path,
        ),
      );
      final chapter = (await local.insertChapters(original.id, [
        Chapter(
          id: 0,
          comicId: original.id,
          title: 'First',
          path: path,
          sortKey: 'first',
        ),
      ])).single;
      await db.readingProgressDao.upsert(
        ReadingProgressesCompanion.insert(
          comicId: original.id,
          chapterId: Value(chapter.id),
          page: const Value(2),
        ),
      );

      await expectLater(
        importer.importDirectory(source.path, deleteOriginal: true),
        throwsFormatException,
      );
      expect(await importer.importDirectory(source.path), 1);
      final rebound = (await db.comicDao.getAll()).single;
      expect(rebound.id, original.id);
      expect(rebound.title, original.title);
      expect(SyncKeys.comicSyncKey(rebound.sourcePath), 'legacy');
      expect(
        (await db.chapterDao.getByComic(rebound.id)).single.id,
        chapter.id,
      );
      expect((await db.readingProgressDao.getByComic(rebound.id))!.page, 2);
      expect(await image.exists(), isTrue);
      expect(await File(rebound.coverPath!).exists(), isTrue);
    },
  );

  test(
    'registered private sources cannot be imported through their parent',
    () async {
      final original = await page('Private/001.png');
      await local.insertComic(
        Comic(
          id: 0,
          title: 'Private',
          sortKey: 'private',
          sourcePath: original.parent.path,
          isPrivate: true,
        ),
      );
      await expectLater(
        importer.importDirectory(source.path),
        throwsFormatException,
      );
      expect((await db.comicDao.getAll()).single.isPrivate, isTrue);
    },
  );

  test(
    'a custom library preserves originals still used by the default library',
    () async {
      final loose = await archive('Loose.cbz');
      final defaultDbFile = File('${temp.path}/default.sqlite');
      AppDatabase openBuiltIn() =>
          AppDatabase.forTesting(NativeDatabase(defaultDbFile));
      final old = openBuiltIn();
      final legacy = LibraryLocalDataSource(old);
      final book = await legacy.insertComic(
        Comic(id: 0, title: 'Loose', sortKey: 'loose', sourcePath: loose.path),
      );
      await old.close();

      final custom = ManagedComicImport(
        database: db,
        local: local,
        identity: LibraryIndexIdentityStore(db, hashes),
        libraryDirectory: library,
        builtInDirectory: library,
        runOperation: <T>(Future<T> Function() operation) => operation(),
        isSessionActive: () => true,
        openBuiltInDatabase: openBuiltIn,
      );
      await expectLater(
        custom.importDirectory(source.path, deleteOriginal: true),
        throwsFormatException,
      );
      expect(await loose.exists(), isTrue);
      expect(await db.comicDao.getAll(), isEmpty);

      final hiddenDb = openBuiltIn();
      await LibraryLocalDataSource(hiddenDb).setComicPrivate(book.id, true);
      await hiddenDb.close();
      await expectLater(
        custom.importDirectory(source.path),
        throwsFormatException,
      );
      expect(await db.comicDao.getAll(), isEmpty);
    },
  );

  test('optional cleanup checks and removes an imported archive', () async {
    final loose = await archive('Loose.cbz');
    expect(
      await importer.importDirectory(source.path, deleteOriginal: true),
      1,
    );
    expect(await loose.exists(), isFalse);
    final book = (await db.comicDao.getAll()).single;
    expect(await File(book.sourcePath).exists(), isTrue);
    expect((await db.chapterDao.getByComic(book.id)).single.pageCount, 1);
  });
}
