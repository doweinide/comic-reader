import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_palette_cache.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/local/page_color_index_store.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/data/services/managed_library_location.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/settings/data/library_backup_service.dart';
import 'package:flutter_starter/features/settings/data/managed_library_migration.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final warn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = warn);
  late Directory temp;
  late Directory output;
  late AppDatabase source;
  late AppDatabase destination;
  late ManagedLibraryMigration exporter;
  late ManagedLibraryMigration restorer;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('comic_library_migration_');
    output = await Directory('${temp.path}/exports').create();
    source = AppDatabase.forTesting(NativeDatabase.memory());
    destination = AppDatabase.forTesting(NativeDatabase.memory());
    exporter = ManagedLibraryMigration(
      database: source,
      fileSystem: const FileSystemServiceImpl(),
    );
    restorer = ManagedLibraryMigration(
      database: destination,
      fileSystem: const FileSystemServiceImpl(),
    );
  });
  tearDown(() async {
    await source.close();
    await destination.close();
    await temp.delete(recursive: true);
  });

  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
  );

  Future<File> archive(String name) async {
    final file = File('${temp.path}/$name');
    await file.parent.create(recursive: true);
    final contents = Archive()..addFile(ArchiveFile('01.png', png.length, png));
    return file.writeAsBytes(ZipEncoder().encode(contents));
  }

  Future<int> comic(String title, String path, {bool private = false}) => source
      .into(source.comics)
      .insert(
        ComicsCompanion.insert(
          title: title,
          sortKey: title,
          sourcePath: path,
          isPrivate: Value(private),
        ),
      );

  Future<int> chapter(int parent, String title, String path, String key) =>
      source
          .into(source.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: parent,
              title: title,
              path: path,
              sortKey: key,
              pageCount: const Value(1),
            ),
          );

  Future<AppDatabase> openExport(String path) async {
    final directory = Directory(await Directory(path).resolveSymbolicLinks());
    final database = AppDatabase.forTesting(
      NativeDatabase(File('${directory.path}/$managedLibraryDatabaseName')),
    );
    addTearDown(database.close);
    await initializeManagedLibrary(database, directory);
    return database;
  }

  test('publishes the library under the supplied folder name', () async {
    final file = await archive('legacy/readable.cbz');
    final id = await comic('Readable', file.path);
    await chapter(id, 'Chapter', file.path, '0');

    const name = '周末阅读 é 2026';
    final result = await exporter.exportTo(
      output.path,
      libraryName: '  $name  ',
    );
    final parent = await output.resolveSymbolicLinks();
    expect(result.path, '$parent${Platform.pathSeparator}$name');
    expect(
      (await output.list().toList()).single.path,
      endsWith('${Platform.pathSeparator}$name'),
    );
    final library = await openExport(result.path);
    expect((await library.comicDao.getAll()).single.title, 'Readable');
  });

  test('full export copies folder ComicInfo and reopens catalog', () async {
    final folder = await Directory(
      '${temp.path}/legacy/info-book',
    ).create(recursive: true);
    await File('${folder.path}/1.png').writeAsBytes(png);
    const xml = '<ComicInfo><Series>系列</Series></ComicInfo>';
    await File('${folder.path}/ComicInfo.xml').writeAsString(xml);
    final id = await comic('Info book', folder.path);
    await chapter(id, 'Chapter', folder.path, '0');
    final result = await exporter.exportTo(output.path);
    final library = await openExport(result.path);
    final copiedBook = (await library.comicDao.getAll()).single;
    expect(
      await File('${copiedBook.sourcePath}/ComicInfo.xml').readAsString(),
      xml,
    );
    expect(
      (await library.customSelect('PRAGMA quick_check').getSingle())
          .data
          .values
          .single,
      'ok',
    );
  });

  test('rejects unsafe folder names before creating output', () async {
    for (final name in [
      '  ',
      '.',
      ' .. ',
      '../outside',
      r'..\outside',
      '/absolute',
      r'C:\books',
      'name:stream',
      'broken\nname',
      'name.',
      'aux.txt',
      'COM¹.backup',
      ' LPT9 .comics ',
      'CONOUT\$',
      '书' * 86,
    ]) {
      await expectLater(
        exporter.exportTo(output.path, libraryName: name),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('书库名称'),
          ),
        ),
        reason: name,
      );
    }
    expect(await output.list().toList(), isEmpty);
  });

  test(
    'preserves existing files, directories and links at the output path',
    () async {
      final existingFile = File('${output.path}/existing.txt');
      await existingFile.writeAsString('keep this file');
      final existingDirectory = await Directory(
        '${output.path}/existing-folder',
      ).create();
      final existingLink = Link('${output.path}/existing-link');
      if (!Platform.isWindows) {
        await existingLink.create('${temp.path}/missing');
      }

      for (final name in [
        'existing.txt',
        'existing-folder',
        if (!Platform.isWindows) 'existing-link',
      ]) {
        await expectLater(
          exporter.exportTo(output.path, libraryName: name),
          throwsA(isA<FileSystemException>()),
        );
      }
      expect(await existingFile.readAsString(), 'keep this file');
      expect(await existingDirectory.list().toList(), isEmpty);
      if (!Platform.isWindows) {
        expect(await existingLink.target(), endsWith('/missing'));
      }
      expect(
        await output.list().toList(),
        hasLength(Platform.isWindows ? 2 : 3),
      );
    },
  );

  test('does not publish over an empty folder created during export', () async {
    final file = await archive('legacy/readable.cbz');
    final id = await comic('Readable', file.path);
    await chapter(id, 'Chapter', file.path, '0');

    const name = 'During export';
    final claimed = Directory('${output.path}/$name');
    exporter = ManagedLibraryMigration(
      database: source,
      fileSystem: const FileSystemServiceImpl(),
      readShelfOrders: (_) {
        claimed.createSync();
        return const {};
      },
    );
    await expectLater(
      exporter.exportTo(output.path, libraryName: name),
      throwsA(isA<FileSystemException>()),
    );
    expect(await claimed.list().toList(), isEmpty);
    expect((await output.list().toList()).single.path, claimed.path);
    expect(await file.exists(), isTrue);
  });

  test(
    'opens a moved library with original IDs, bookmarks and searchable indexes',
    () async {
      final storage = await Directory('${temp.path}/storage').create();
      exporter = ManagedLibraryMigration(
        database: source,
        fileSystem: const FileSystemServiceImpl(),
        currentStorage: storage,
        openBuiltInDatabase: () =>
            throw StateError('unexpected built-in library access'),
        readShelfOrders: (_) => {
          'favorites': [3, 1],
        },
      );
      final alpha = await Directory(
        '${temp.path}/legacy/Alpha',
      ).create(recursive: true);
      final pages = await Directory('${alpha.path}/第一页').create();
      await File('${pages.path}/01.png').writeAsBytes(png);
      await File('${pages.path}/notes.txt').writeAsString('unrelated');
      final volume = await archive('legacy/Alpha/Vol 2.cbz');
      final first = await comic('First', alpha.path);
      await chapter(first, '第一页', pages.path, 'chapter-1');
      final volumeId = await chapter(first, '卷二', volume.path, 'chapter-2');
      final firstDuplicate = await archive('legacy/A/same.cbz');
      final secondDuplicate = await archive('legacy/B/same.cbz');
      final duplicateA = await comic('Duplicate A', firstDuplicate.path);
      final duplicateB = await comic('Duplicate B', secondDuplicate.path);
      await chapter(duplicateA, 'A', firstDuplicate.path, '0');
      await chapter(duplicateB, 'B', secondDuplicate.path, '0');
      await comic('Secret', '${temp.path}/not-accessible', private: true);

      final collection = await source.collectionDao.insert(
        CollectionsCompanion.insert(name: 'My collection'),
      );
      await source.collectionDao.addComic(collection, first);
      final timestamp = DateTime.utc(2026, 1, 2);
      await source.readingProgressDao.upsert(
        ReadingProgressesCompanion.insert(
          comicId: first,
          chapterId: Value(volumeId),
          pageFraction: const Value(.6),
          updatedAt: Value(timestamp),
        ),
      );
      final bookmarkId = Bookmark.newEntryId();
      await BookmarkLocalStore(source).save(
        Bookmark(
          id: 1,
          comicId: first,
          chapterId: volumeId,
          page: 0,
          entryId: bookmarkId,
          note: 'A note',
          updatedAt: timestamp,
        ),
      );

      final revision =
          'sha256-file:${sha256.convert(await volume.readAsBytes())}';
      await source.fileReferenceDao.upsert(
        FileReferencesCompanion.insert(
          chapterId: volumeId,
          path: volume.path,
          fileHash: Value(revision),
        ),
      );
      final ocr = PageOcrStore(source);
      final edition = (await ocr.currentEdition(first, volumeId))!;
      expect(await ocr.beginChapter(edition, 1), isTrue);
      expect(await ocr.savePage(edition, 0, '保留原有搜尋索引'), isTrue);
      const swatch = BookmarkImageSwatch(rgb: 0xDD2222, fraction: 1);
      final colors = PageColorIndexStore(source);
      final colorChapter = (await colors.chaptersAfter(
        0,
      )).singleWhere((chapter) => chapter.id == volumeId);
      expect(
        await colors.savePages(colorChapter, {
          0: BookmarkImagePalette([swatch]),
        }),
        isTrue,
      );
      await source.appSettingDao.set('device_token_local', 'never-export-this');
      final paletteKey = 'a' * 64;
      await BookmarkPaletteCache(
        File('${storage.path}/${BookmarkPaletteCache.fileName}'),
      ).writeMany({
        paletteKey: BookmarkImagePalette([swatch]),
      });

      final export = await exporter.exportTo(output.path);
      expect(export.comicCount, 3);
      expect(export.fromBuiltIn, isFalse);
      expect(await Directory(export.path).exists(), isTrue);
      final moved = await Directory(
        export.path,
      ).rename('${temp.path}/Moved library');
      expect(
        await File(
          '${moved.path}/${ManagedLibraryMigration.manifestFileName}',
        ).exists(),
        isFalse,
      );
      final catalog = await openExport(moved.path);
      final imports = await catalog.comicDao.getAll();
      final savedPalettes = await BookmarkPaletteCache(
        File('${moved.path}/${BookmarkPaletteCache.fileName}'),
      ).readMany([paletteKey]);
      expect(savedPalettes[paletteKey]!.swatches.single.rgb, swatch.rgb);
      expect(imports.map((book) => book.title), [
        'Duplicate A',
        'Duplicate B',
        'First',
      ]);
      expect(
        imports.take(2).map((book) => SyncKeys.comicSyncKey(book.sourcePath)),
        everyElement('same.cbz'),
      );
      expect(
        imports.take(2).map((book) => book.sourcePath).toSet(),
        hasLength(2),
      );
      final restoredBook = imports.last;
      expect(restoredBook.id, first);
      final chapters = await catalog.chapterDao.getByComic(restoredBook.id);
      expect(chapters.map((item) => item.sortKey), ['chapter-1', 'chapter-2']);
      expect(await File('${chapters.first.path}/01.png').readAsBytes(), png);
      expect(await File('${chapters.first.path}/notes.txt').exists(), isFalse);
      expect(
        await File(chapters.last.path).readAsBytes(),
        await volume.readAsBytes(),
      );
      expect(await volume.exists(), isTrue);
      final progress = await catalog.readingProgressDao.getByComic(
        restoredBook.id,
      );
      expect(progress?.chapterId, volumeId);
      expect(progress?.pageFraction, .6);
      final bookmark = (await BookmarkLocalStore(
        catalog,
      ).getByComic(restoredBook.id)).single;
      expect(bookmark.entryId, bookmarkId);
      expect(bookmark.note, 'A note');
      final restoredCollection = await catalog.collectionDao.getByName(
        'My collection',
      );
      expect(restoredCollection, isNotNull);
      expect(
        await catalog.collectionDao.getComicIds(restoredCollection!.id),
        contains(restoredBook.id),
      );
      expect(await catalog.appSettingDao.get('device_token_local'), isNull);
      expect(
        await catalog.appSettingDao.get(
          LibraryStorageKeys.shelfOrder('favorites'),
        ),
        '[3,1]',
      );
      expect(
        (await PageOcrStore(catalog).search('搜寻索引')).single.chapterId,
        volumeId,
      );
      expect(
        (await PageColorIndexStore(
          catalog,
        ).search(swatch.rgb)).single.chapterId,
        volumeId,
      );
      expect(
        await PageOcrStore(catalog).pendingChaptersAfter(volumeId - 1),
        isNot(
          contains(predicate<OcrChapter>((chapter) => chapter.id == volumeId)),
        ),
      );
    },
  );

  test(
    'empty public shelf copies the built-in library after restoring access',
    () async {
      final present = await archive('legacy/original.cbz');
      final legacyRoot = present.parent.path;
      final legacyDbFile = File('${temp.path}/legacy.sqlite');
      final legacy = _TrackingDatabase(NativeDatabase(legacyDbFile));
      addTearDown(() async {
        if (!legacy.closed) await legacy.close();
      });
      final rootId = await legacy.libraryRootDao.insert(
        LibraryRootsCompanion.insert(path: legacyRoot, name: 'Legacy source'),
      );
      final legacyComic = await legacy
          .into(legacy.comics)
          .insert(
            ComicsCompanion.insert(
              title: 'Original',
              sortKey: 'Original',
              sourcePath: present.path,
              libraryRootId: Value(rootId),
            ),
          );
      await legacy
          .into(legacy.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: legacyComic,
              title: 'Chapter',
              path: present.path,
              sortKey: '0',
              pageCount: const Value(1),
            ),
          );
      await comic('Secret', '${temp.path}/not-accessible', private: true);

      const bookmarkChannel = MethodChannel('comic_reader/scoped_bookmark');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final authorized = <String>[];
      messenger.setMockMethodCallHandler(bookmarkChannel, (call) async {
        if (call.method == 'startAccessing') {
          authorized.add((call.arguments as Map)['path'] as String);
        }
        return true;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(bookmarkChannel, null),
      );

      exporter = ManagedLibraryMigration(
        database: source,
        fileSystem: const FileSystemServiceImpl(),
        openBuiltInDatabase: () => legacy,
      );
      final export = await exporter.exportTo(output.path);
      expect(export.fromBuiltIn, isTrue);
      expect(export.comicCount, 1);
      expect(legacy.closed, isTrue);
      if (Platform.isMacOS) expect(authorized, [legacyRoot]);
      expect((await source.comicDao.getAll()).single.title, 'Secret');
      expect(await present.exists(), isTrue);

      final catalog = await openExport(export.path);
      final restored = (await catalog.comicDao.getAll()).single;
      expect(restored.title, 'Original');
      expect(
        await File(restored.sourcePath).readAsBytes(),
        await present.readAsBytes(),
      );

      final reopened = AppDatabase.forTesting(NativeDatabase(legacyDbFile));
      try {
        expect(
          (await reopened.comicDao.getAll()).single.sourcePath,
          present.path,
        );
      } finally {
        await reopened.close();
      }
    },
  );

  test(
    'complete export keeps private books marked private in its own folder',
    () async {
      final present = await archive('legacy/secret.cbz');
      final privateId = await comic('Secret', present.path, private: true);
      await chapter(privateId, 'Secret chapter', present.path, '0');
      final export = await exporter.exportTo(output.path, includePrivate: true);
      final catalog = await openExport(export.path);
      final book = (await catalog.comicDao.getAll()).single;
      expect(book.id, privateId);
      expect(book.isPrivate, isTrue);
      expect(
        book.sourcePath,
        contains('${Platform.pathSeparator}private${Platform.pathSeparator}'),
      );
      expect(
        await File(book.sourcePath).readAsBytes(),
        await present.readAsBytes(),
      );
    },
  );

  test('refuses to export or restore libraries without public books', () async {
    await comic('Secret', '${temp.path}/not-accessible', private: true);
    await expectLater(
      exporter.exportTo(output.path),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('没有可导出的公开漫画'),
        ),
      ),
    );
    expect(await output.list().toList(), isEmpty);

    final oldBundle = await Directory('${output.path}/empty-library').create();
    final metadata = await LibraryBackupService(source).exportPublic();
    await File(
      '${oldBundle.path}/${ManagedLibraryMigration.manifestFileName}',
    ).writeAsString(
      jsonEncode({
        'format': 'comic-reader-managed-library',
        'version': 1,
        'id': '00000000000000000000000000000000',
        'metadata': metadata.data,
        'books': [],
      }),
    );
    await expectLater(
      restorer.restoreIfPresent(oldBundle.path),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('此导出目录没有漫画'),
        ),
      ),
    );
    expect(await destination.comicDao.getAll(), isEmpty);
    expect(
      await destination.appSettingDao.get('managed_library_migration_v1'),
      isNull,
    );
  });

  test('failed export leaves no selectable library or staging data', () async {
    final present = await archive('legacy/valid.cbz');
    final good = await comic('Good', present.path);
    await chapter(good, 'Available', present.path, '0');
    final missing = '${temp.path}/legacy/missing.cbz';
    final bad = await comic('Missing', missing);
    await chapter(bad, 'Unavailable', missing, '0');

    await expectLater(exporter.exportTo(output.path), throwsStateError);
    expect(await output.list().toList(), isEmpty);
    expect(await present.exists(), isTrue);
  });

  test(
    'tampered migration is rejected without leaving partial indexes',
    () async {
      final firstFile = await archive('legacy/first.cbz');
      final secondFile = await archive('legacy/second.cbz');
      final first = await comic('First', firstFile.path);
      final second = await comic('Second', secondFile.path);
      await chapter(first, 'Chapter', firstFile.path, '0');
      await chapter(second, 'Chapter', secondFile.path, '0');
      final legacy = await Directory('${output.path}/old-export').create();
      final files = [firstFile, secondFile];
      final books = <Map<String, Object>>[];
      for (final (index, sourceFile) in files.indexed) {
        final name = sourceFile.uri.pathSegments.last;
        final path = ['migration', '$index', name];
        final parent = await Directory(
          '${legacy.path}/migration/$index',
        ).create(recursive: true);
        await sourceFile.copy('${parent.path}/$name');
        books.add({
          'path': path,
          'createdAt': DateTime.utc(2026, 1, 1).toIso8601String(),
          'chapters': [
            {
              'path': path,
              'title': 'Chapter',
              'sortKey': '0',
              'pageCount': 1,
              'digest':
                  'sha256-file:${sha256.convert(await sourceFile.readAsBytes())}',
            },
          ],
        });
      }
      await File(
        '${legacy.path}/${ManagedLibraryMigration.manifestFileName}',
      ).writeAsString(
        jsonEncode({
          'format': 'comic-reader-managed-library',
          'version': 1,
          'id': '00000000000000000000000000000001',
          'metadata': (await LibraryBackupService(source).exportPublic()).data,
          'books': books,
        }),
      );
      final file = File('${legacy.path}/migration/1/second.cbz');
      final original = await file.readAsBytes();
      await file.writeAsString('unexpected replacement');

      await expectLater(
        restorer.restoreIfPresent(legacy.path),
        throwsA(isA<FileSystemException>()),
      );
      expect(await destination.comicDao.getAll(), isEmpty);
      await file.writeAsBytes(original);
      expect(await restorer.restoreIfPresent(legacy.path), isTrue);
      expect(await restorer.restoreIfPresent(legacy.path), isTrue);
      expect(await destination.comicDao.getAll(), hasLength(2));
    },
  );
}

class _TrackingDatabase extends AppDatabase {
  _TrackingDatabase(super.executor) : super.forTesting();

  bool closed = false;

  @override
  Future<void> close() async {
    await super.close();
    closed = true;
  }
}
