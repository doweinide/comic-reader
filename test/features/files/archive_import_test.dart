import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart' show FilePickerMacOS;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/data/services/archive_import_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/library/application/usecases/open_comic_file.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/library/data/services/imported_archive_source_removal.dart';
import 'package:flutter_starter/features/library/data/services/library_index_identity_store.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/reading_progress_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  late Directory storage;
  late ArchiveImportServiceImpl imports;
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
  );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('archive_import_test_');
    storage = Directory('${temp.path}/managed/imports');
    imports = ArchiveImportServiceImpl(
      fileSystem: const FileSystemServiceImpl(),
      storageDirectory: storage,
    );
  });

  tearDown(() async => temp.delete(recursive: true));

  Future<File> archive(String name, List<String> entries) async {
    final zip = Archive();
    for (final entry in entries) {
      zip.addFile(ArchiveFile(entry, png.length, png));
    }
    return File('${temp.path}/$name').writeAsBytes(ZipEncoder().encode(zip));
  }

  test('macOS 漫画文件面板允许多选并保留全部选择', () async {
    final first = await archive('first.cbz', ['001.png']);
    final second = await archive('second.zip', ['001.png']);
    List<String>? selected = [first.path, second.path];
    FilePickerMacOS.registerWith();
    const channel = MethodChannel('miguelruivo.flutter.plugins.filepicker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickFiles');
      expect(call.arguments, containsPair('allowMultiple', true));
      expect(
        call.arguments,
        containsPair(
          'allowedExtensions',
          containsAll([
            'zip',
            'cbz',
            'tar',
            'cbt',
            'pdf',
            'rar',
            'cbr',
            '7z',
            'cb7',
            'epub',
            'tgz',
            'gz',
            'xz',
            'bz2',
          ]),
        ),
      );
      return selected;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    expect(await imports.pickArchives(), [first.path, second.path]);
    selected = null;
    expect(await imports.pickArchives(), isEmpty);
  });

  test('导入为持久副本，流式复制不移动源文件，记录实际页数', () async {
    final source = await archive('第 1 卷.CBZ', [
      '001.png',
      '002.png',
      'notes.txt',
    ]);
    final imported = await imports.importArchive(source.path);
    expect(imported.title, '第 1 卷');
    expect(imported.pageCount, 2);
    expect(imported.path.startsWith(storage.path), isTrue);
    expect(await source.exists(), isTrue);
    final originalBytes = await source.readAsBytes();
    expect(await File(imported.path).readAsBytes(), originalBytes);
    await source.delete();
    expect(await File(imported.path).readAsBytes(), originalBytes);
    expect(
      storage.listSync().where((entry) => entry.path.contains('.import-')),
      isEmpty,
    );
  });

  test('同内容不同文件名复用同一副本，同名不同内容互不覆盖', () async {
    final source = await archive('第一卷.cbz', ['001.png']);
    final renamed = await source.copy('${temp.path}/改名.zip');
    final first = await imports.importArchive(source.path);
    final second = await imports.importArchive(renamed.path);
    expect(second.path, first.path);
    expect(
      SyncKeys.comicSyncKey(second.path),
      SyncKeys.comicSyncKey(first.path),
    );
    final changed = await archive('第一卷.cbz', ['001.png', '002.png']);
    final third = await imports.importArchive(changed.path);
    expect(third.path, isNot(first.path));
    expect(
      SyncKeys.comicSyncKey(third.path),
      isNot(SyncKeys.comicSyncKey(first.path)),
    );
    expect(await File(first.path).exists(), isTrue);
    expect(third.pageCount, 2);
  });

  test('非法路径及隐藏图片不能冒充可阅读漫画，失败清理临时副本', () async {
    final source = await archive('unsafe.cbz', ['../001.png', '.hidden.png']);
    await expectLater(
      imports.importArchive(source.path),
      throwsFormatException,
    );
    expect(await source.exists(), isTrue);
    expect(await storage.list().toList(), isEmpty);
  });

  test('错误格式、无图片、损坏包有错误反馈且不改源文件', () async {
    final unsupported = await File(
      '${temp.path}/book.xyz',
    ).writeAsString('pdf');
    await expectLater(
      imports.importArchive(unsupported.path),
      throwsFormatException,
    );
    final empty = await archive('empty.zip', ['readme.txt']);
    await expectLater(imports.importArchive(empty.path), throwsFormatException);
    final broken = await File(
      '${temp.path}/broken.cbz',
    ).writeAsString('broken');
    await expectLater(imports.importArchive(broken.path), throwsA(anything));
    expect(await broken.readAsString(), 'broken');
    expect(await storage.list().toList(), isEmpty);
  });

  test('加密图片包明确拒绝，不建立看似成功但无法读取的书目', () async {
    final source = await archive('encrypted.cbz', ['001.png']);
    final bytes = await source.readAsBytes();
    for (var index = 0; index + 8 < bytes.length; index++) {
      if (bytes[index] == 0x50 &&
          bytes[index + 1] == 0x4b &&
          bytes[index + 2] == 0x01 &&
          bytes[index + 3] == 0x02) {
        bytes[index + 8] |= 1;
        break;
      }
    }
    await source.writeAsBytes(bytes);
    await expectLater(
      imports.importArchive(source.path),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('加密'),
        ),
      ),
    );
    expect(await storage.list().toList(), isEmpty);
  });

  test('SAF content URI 先由平台物化，落库路径不依赖临时缓存', () async {
    final cached = await archive('cache.zip', ['001.png']);
    final fs = _LocalizedFileSystem(cached.path);
    final safImports = ArchiveImportServiceImpl(
      fileSystem: fs,
      storageDirectory: storage,
    );
    final imported = await safImports.importArchive(
      'content://provider/document/123',
    );
    expect(fs.localizedUri, 'content://provider/document/123');
    expect(imported.title, 'SAF 漫画');
    await cached.delete();
    expect(await File(imported.path).exists(), isTrue);
  });

  test('macOS 拖入临时授权在复制完成或失败后释放', () async {
    const channel = MethodChannel('desktop_drop');
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final source = await archive('scoped.cbz', ['001.png']);
    final bookmark = Uint8List.fromList([1, 2, 3]);
    await imports.importArchive(source.path, accessBookmark: bookmark);
    await expectLater(
      imports.importArchive(
        '${temp.path}/missing.cbz',
        accessBookmark: bookmark,
      ),
      throwsFormatException,
    );
    expect(calls, [
      'startAccessingSecurityScopedResource',
      'stopAccessingSecurityScopedResource',
      'startAccessingSecurityScopedResource',
      'stopAccessingSecurityScopedResource',
    ]);
  });

  test('SAF 导入刷新当前内容快照，不以相同元数据复用旧缓存', () async {
    final cached = await archive('saf-cache.zip', ['001.png']);
    final fs = _RefreshingFileSystem(cached.path);
    final safImports = ArchiveImportServiceImpl(
      fileSystem: fs,
      storageDirectory: storage,
    );
    final imported = await safImports.importArchive(
      'content://provider/document/456',
    );
    expect(fs.refreshed, isTrue);
    expect(imported.pageCount, 1);
  });

  test('独立文件入库、重导、并发打开和重建用例均保留原身份及进度', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final local = LibraryLocalDataSource(db);
    final comics = ComicRepositoryImpl(local);
    final chapters = ChapterRepositoryImpl(local);
    final progress = ReadingProgressRepositoryImpl(local);
    OpenComicFile useCase() =>
        OpenComicFile(imports: imports, comics: comics, chapters: chapters);
    final source = await archive('独立文件.cbz', ['001.png', '002.png']);
    final open = useCase();
    final results = await Future.wait([open(source.path), open(source.path)]);
    expect(results.every((result) => result.isSuccess), isTrue);
    final comic = results.first.dataOrNull!;
    expect(results.last.dataOrNull!.id, comic.id);
    final chapter = (await chapters.getChapters(comic.id)).dataOrNull!.single;
    expect(chapter.pageCount, 2);
    expect(chapter.sortKey, '0');
    await progress.saveProgress(
      ReadingProgress(comicId: comic.id, chapterId: chapter.id, page: 1),
    );
    await comics.setFavorite(comic.id, true);
    final renamed = await source.copy('${temp.path}/改名.cbz');
    final reopened = (await useCase()(renamed.path)).dataOrNull!;
    expect(reopened.id, comic.id);
    expect(reopened.favorite, isTrue);
    expect(reopened.title, '独立文件');
    expect((await progress.getProgress(comic.id)).dataOrNull!.page, 1);
    expect((await comics.getComics()).dataOrNull, hasLength(1));
    await source.delete();
    expect(await File(chapter.path).exists(), isTrue);
  });

  test('托管导入后才删除已校验原件，并保留旧书和章节身份', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final local = LibraryLocalDataSource(db);
    final comics = ComicRepositoryImpl(local);
    final chapters = ChapterRepositoryImpl(local);
    final identity = LibraryIndexIdentityStore(
      db,
      ComicHashService(db, fileSystem: const FileSystemServiceImpl()),
    );
    final source = await archive('已登记.cbz', ['001.png', '002.png']);
    final book = (await comics.saveComic(
      Comic(id: 0, title: '已登记', sortKey: '已登记', sourcePath: source.path),
    )).dataOrNull!;
    final chapter = (await chapters.saveChapter(
      Chapter(
        id: 0,
        comicId: book.id,
        title: '原章',
        path: source.path,
        sortKey: 'legacy',
      ),
    )).dataOrNull!;
    final progress = ReadingProgressRepositoryImpl(local);
    await progress.saveProgress(
      ReadingProgress(comicId: book.id, chapterId: chapter.id, page: 1),
    );
    final open = OpenComicFile(
      imports: imports,
      comics: comics,
      chapters: chapters,
      identity: identity,
      removeOriginal: ImportedArchiveSourceRemoval(
        database: db,
        libraryDirectory: storage.parent,
        builtInDirectory: storage.parent,
        isCustomLibrary: false,
      ).call,
    );

    final result = await open(source.path, deleteOriginal: true);
    expect(
      result.isSuccess,
      isTrue,
      reason: result.failureOrNull?.displayMessage,
    );
    expect(result.dataOrNull!.id, book.id);
    expect(await source.exists(), isFalse);
    final managed = (await chapters.getChapters(book.id)).dataOrNull!.single;
    expect(managed.id, chapter.id);
    expect(managed.sortKey, 'legacy');
    expect(await File(managed.path).exists(), isTrue);
    expect((await progress.getProgress(book.id)).dataOrNull!.page, 1);
  });

  test('副本 CRC 校验失败时保留请求删除的源压缩包', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final local = LibraryLocalDataSource(db);
    final source = await archive('损坏页面.cbz', ['001.png']);
    final bytes = await source.readAsBytes();
    // ZIP central directory checksum differs from the local file checksum.
    for (var index = 0; index + 16 < bytes.length; index++) {
      if (bytes[index] == 0x50 &&
          bytes[index + 1] == 0x4b &&
          bytes[index + 2] == 0x01 &&
          bytes[index + 3] == 0x02) {
        bytes[index + 16] ^= 1;
        break;
      }
    }
    await source.writeAsBytes(bytes);
    final open = OpenComicFile(
      imports: imports,
      comics: ComicRepositoryImpl(local),
      chapters: ChapterRepositoryImpl(local),
      removeOriginal: ImportedArchiveSourceRemoval(
        database: db,
        libraryDirectory: storage.parent,
        builtInDirectory: storage.parent,
        isCustomLibrary: false,
      ).call,
    );

    final result = await open(source.path, deleteOriginal: true);
    expect(result.isFailure, isTrue);
    expect(await source.exists(), isTrue);
  });

  test('已扫描的独立源文件沿用书架身份，不生成第二个书目', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final local = LibraryLocalDataSource(db);
    final comics = ComicRepositoryImpl(local);
    final source = await archive('已有.cbz', ['001.png']);
    final existing = (await comics.saveComic(
      Comic(id: 0, title: '已有', sortKey: '已有', sourcePath: source.path),
    )).dataOrNull!;
    final open = OpenComicFile(
      imports: imports,
      comics: comics,
      chapters: ChapterRepositoryImpl(local),
    );
    expect((await open(source.path)).dataOrNull!.id, existing.id);
    expect(await storage.exists(), isFalse);
  });
}

class _LocalizedFileSystem extends FileSystemServiceImpl {
  _LocalizedFileSystem(this.localPath);

  final String localPath;
  String? localizedUri;

  @override
  Future<FileEntry?> stat(String path) async =>
      FileEntry(name: 'SAF 漫画.zip', path: path, type: FileEntryType.archive);

  @override
  Future<String> cacheFile(String path) async {
    localizedUri = path;
    return localPath;
  }
}

class _RefreshingFileSystem extends _LocalizedFileSystem
    implements FileContentHashing {
  _RefreshingFileSystem(super.localPath);

  bool refreshed = false;

  @override
  Future<String> contentSha256(String path) async {
    refreshed = true;
    return 'current-content-digest';
  }

  @override
  Future<String> cacheFile(String path) async {
    if (!refreshed) throw StateError('读到了未经刷新的旧缓存');
    return super.cacheFile(path);
  }
}
