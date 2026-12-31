import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/library_root_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/library_root.dart';
import 'package:flutter_starter/features/library/application/usecases/scan_library.dart';
import 'package:flutter_starter/features/library/application/models/scan_models.dart';

/// 内存文件系统：模拟漫画目录结构
class FakeFileSystemService implements FileSystemService {
  FakeFileSystemService(this.tree);

  /// path → 子条目名列表（目录）；文件不在 Map 中
  final Map<String, List<String>> tree;

  bool _exists(String path) => tree.containsKey(path);

  @override
  bool get supportsWatching => false;

  @override
  Future<bool> exists(String path) async => _exists(path);

  @override
  Future<bool> isDirectory(String path) async => _exists(path);

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async {
    final names = tree[path];
    if (names == null) throw Exception('目录不存在：$path');
    return names.map((name) {
      final childPath = path == '/' ? '/$name' : '$path/$name';
      return FileEntry(
        name: name,
        path: childPath,
        type: tree.containsKey(childPath)
            ? FileEntryType.directory
            : _typeOfName(name),
        size: 1024,
        modifiedAt: DateTime(2026, 1, 1),
      );
    }).toList();
  }

  FileEntryType _typeOfName(String name) {
    final ext = name.split('.').last.toLowerCase();
    if (['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'avif'].contains(ext)) {
      return FileEntryType.image;
    }
    if (['zip', 'cbz'].contains(ext)) return FileEntryType.archive;
    return FileEntryType.file;
  }

  @override
  Future<FileEntry?> stat(String path) async => null;

  @override
  Stream<FileChange> watch(String path) => const Stream.empty();

  @override
  Future<String?> pickDirectory() async => null;

  @override
  Future<Uint8List> readFile(String path) async => Uint8List(0);

  @override
  Future<String> cacheFile(String path) async => path;
}

void main() {
  late AppDatabase db;
  late LibraryLocalDataSource local;
  late ComicRepositoryImpl comicRepo;
  late ChapterRepositoryImpl chapterRepo;
  late LibraryRootRepositoryImpl rootRepo;
  late FakeFileSystemService fs;
  late LibraryScanner scanner;
  late LibraryRoot root;

  /// 测试目录结构：
  /// ```text
  /// root/
  /// ├── OneShot/001.jpg 002.jpg           → 单章节文件夹漫画
  /// ├── SeriesB/第1话/、第2话/、第10话/    → 多章节（验证自然排序）
  /// ├── SeriesC/Vol.01.cbz Vol.02.cbz     → 压缩包章节漫画
  /// ├── Loose.cbz                          → 根级压缩包单章节漫画
  /// ├── .hidden/、__MACOSX/、Empty/        → 应被忽略
  /// ```
  Map<String, List<String>> buildTree() => {
    '/root': [
      'OneShot',
      'SeriesB',
      'SeriesC',
      'Loose.cbz',
      '.hidden',
      '__MACOSX',
      'Empty',
    ],
    '/root/OneShot': ['001.jpg', '002.jpg', '003.jpg'],
    '/root/SeriesB': ['第1话', '第2话', '第10话'],
    '/root/SeriesB/第1话': ['a.jpg', 'b.jpg'],
    '/root/SeriesB/第2话': ['a.jpg'],
    '/root/SeriesB/第10话': ['a.jpg', 'b.jpg', 'c.jpg'],
    '/root/SeriesC': ['Vol.02.cbz', 'Vol.01.cbz'],
    '/root/.hidden': ['x.jpg'],
    '/root/__MACOSX': ['junk'],
    '/root/Empty': <String>[],
  };

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    local = LibraryLocalDataSource(db);
    comicRepo = ComicRepositoryImpl(local);
    chapterRepo = ChapterRepositoryImpl(local);
    rootRepo = LibraryRootRepositoryImpl(local);
    fs = FakeFileSystemService(buildTree());
    scanner = LibraryScanner(
      fileSystem: fs,
      comicRepository: comicRepo,
      chapterRepository: chapterRepo,
      libraryRootRepository: rootRepo,
    );
    final added = await rootRepo.addRoot('/root');
    root = added.dataOrNull!;
  });

  tearDown(() async => db.close());

  Future<ScanResult> runScan() async {
    final progresses = <ScanProgress>[];
    await for (final progress in scanner.scan(root)) {
      progresses.add(progress);
    }
    return progresses.last.result!;
  }

  test('扫描根目录 PDF 单卷和多章目录，混合格式按章名自然排序', () async {
    fs.tree['/root'] = ['单册.PDF', '系列', '.hidden.pdf'];
    fs.tree['/root/系列'] = ['10.pdf', '2.cbz', '1.Pdf'];
    expect((await runScan()).comicsAdded, 2);
    final books = (await comicRepo.getComics()).dataOrNull!;
    final series = books.singleWhere((book) => book.title == '系列');
    final chapters = (await chapterRepo.getChapters(series.id)).dataOrNull!;
    expect(chapters.map((chapter) => chapter.title), ['1', '2', '10']);
    expect(
      books.singleWhere((book) => book.title == '单册').sourcePath,
      '/root/单册.PDF',
    );
    expect((await runScan()).comicsAdded, 0);
  });

  test('首次扫描：识别全部漫画形态并写入索引', () async {
    final result = await runScan();

    // OneShot / SeriesB / SeriesC / Loose.cbz = 4 本（.hidden、__MACOSX、Empty 忽略）
    expect(result.comicsScanned, 4);
    expect(result.comicsAdded, 4);

    final comics = (await comicRepo.getComics()).dataOrNull!;
    expect(comics.length, 4);
    expect(comics.map((c) => c.title).toSet(), {
      'OneShot',
      'SeriesB',
      'SeriesC',
      'Loose',
    });

    // 单章节文件夹漫画：章节 = 目录本身，页数 3
    final oneShot = comics.firstWhere((c) => c.title == 'OneShot');
    final oneShotChapters = (await chapterRepo.getChapters(
      oneShot.id,
    )).dataOrNull!;
    expect(oneShotChapters.length, 1);
    expect(oneShotChapters.first.pageCount, 3);

    // 多章节漫画：自然排序 第1话 < 第2话 < 第10话
    final seriesB = comics.firstWhere((c) => c.title == 'SeriesB');
    final bChapters = (await chapterRepo.getChapters(seriesB.id)).dataOrNull!;
    expect(bChapters.map((c) => c.title).toList(), ['第1话', '第2话', '第10话']);

    // 压缩包章节漫画：Vol.01 < Vol.02
    final seriesC = comics.firstWhere((c) => c.title == 'SeriesC');
    final cChapters = (await chapterRepo.getChapters(seriesC.id)).dataOrNull!;
    expect(cChapters.map((c) => c.title).toList(), ['Vol.01', 'Vol.02']);

    // 根级压缩包单章节漫画
    final loose = comics.firstWhere((c) => c.title == 'Loose');
    final looseChapters = (await chapterRepo.getChapters(loose.id)).dataOrNull!;
    expect(looseChapters.length, 1);
  });

  test('增量扫描：重复扫描不产生重复数据', () async {
    await runScan();
    final result = await runScan();

    expect(result.comicsScanned, 4);
    expect(result.comicsAdded, 0);
    expect(result.comicsRemoved, 0);

    final comics = (await comicRepo.getComics()).dataOrNull!;
    expect(comics.length, 4);
  });

  test('增量扫描：新漫画加入，消失来源保留索引等待恢复', () async {
    await runScan();

    // 文件系统变化：新增 NewManga/，删除 SeriesC/
    fs.tree['/root'] = ['OneShot', 'SeriesB', 'Loose.cbz', 'NewManga'];
    fs.tree['/root/NewManga'] = ['p1.jpg', 'p2.jpg'];
    fs.tree.remove('/root/SeriesC');

    final result = await runScan();
    expect(result.comicsAdded, 1);
    expect(result.comicsRemoved, 0);
    expect(result.comicsMissing, 1);

    final comics = (await comicRepo.getComics()).dataOrNull!;
    expect(comics.length, 5);
    expect(comics.any((c) => c.title == 'NewManga'), isTrue);
    expect(comics.any((c) => c.title == 'SeriesC'), isTrue);
  });

  test('扫描进度：以 completed 收尾并记录扫描时间', () async {
    final phases = <ScanPhase>[];
    await for (final progress in scanner.scan(root)) {
      phases.add(progress.phase);
    }
    expect(phases.last, ScanPhase.completed);
    expect(phases.first, ScanPhase.walking);

    final roots = (await rootRepo.getRoots()).dataOrNull!;
    expect(roots.first.lastScanAt, isNotNull);
  });

  test('file_references 索引随章节建立', () async {
    await runScan();
    final comics = (await comicRepo.getComics()).dataOrNull!;
    final seriesB = comics.firstWhere((c) => c.title == 'SeriesB');
    final bChapters = (await chapterRepo.getChapters(seriesB.id)).dataOrNull!;

    for (final chapter in bChapters) {
      final refs = await db.fileReferenceDao.getByChapter(chapter.id);
      expect(refs.length, 1);
      expect(refs.first.path, chapter.path);
    }
  });

  test('删除根目录：级联清理漫画与章节索引', () async {
    await runScan();
    expect((await comicRepo.getComics()).dataOrNull!.length, 4);

    await rootRepo.removeRoot(root.id, deleteIndex: true);

    expect((await comicRepo.getComics()).dataOrNull!, isEmpty);
    expect((await rootRepo.getRoots()).dataOrNull!, isEmpty);
  });
}
