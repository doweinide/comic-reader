import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';
import 'package:flutter_starter/features/reader/data/datasources/folder_comic_source.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';

/// Phase 5/6 基础设施测试：ReaderEngine 分发 / 配置层级 / Hash 服务
void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('infra_test_');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  group('ReaderEngine 数据源分发', () {
    test('zip / cbz → ArchiveComicSource', () {
      final engine = ReaderEngineImpl(_FakeFs());
      expect(engine.sourceFor('/root/a.zip'), isA<ArchiveComicSource>());
      expect(engine.sourceFor('/root/b.CBZ'), isA<ArchiveComicSource>());
    });

    test('目录 → FolderComicSource', () {
      final engine = ReaderEngineImpl(_FakeFs());
      expect(engine.sourceFor('/root/chapter1'), isA<FolderComicSource>());
    });
  });

  group('阅读配置层级（全局 + 漫画级覆盖）', () {
    late AppDatabase db;
    late ReaderConfigLocalDataSource store;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      store = ReaderConfigLocalDataSource(db);
    });

    tearDown(() async => db.close());

    test('默认配置（无任何存储）', () async {
      final config = await store.load();
      expect(config.mode.name, 'single');
    });

    test('全局保存与加载', () async {
      await store.save(const ReaderConfig().copyWith(autoCrop: true));
      expect((await store.load()).autoCrop, isTrue);
      expect((await store.load(comicId: 1)).autoCrop, isTrue); // 回退全局
    });

    test('漫画级覆盖优先 + 重置回退', () async {
      await store.save(const ReaderConfig().copyWith(autoCrop: true));
      await store.save(
        const ReaderConfig().copyWith(autoCrop: false, pageTurnAnimMs: 1000),
        comicId: 1,
      );

      expect(await store.hasComicOverride(1), isTrue);
      final comicConfig = await store.load(comicId: 1);
      expect(comicConfig.autoCrop, isFalse);
      expect(comicConfig.pageTurnAnimMs, 1000);

      // 其他漫画不受影响
      expect((await store.load(comicId: 2)).pageTurnAnimMs, 800);

      // 重置后回退全局
      await store.resetComic(1);
      expect(await store.hasComicOverride(1), isFalse);
      expect((await store.load(comicId: 1)).autoCrop, isTrue);
    });

    test('配置 JSON 往返（含手势 / 裁切）', () async {
      const config = ReaderConfig(
        mode: ReaderMode.continuous,
        direction: ReadingDirection.ltr,
        fit: PageFit.smart,
        rotateQuarterTurns: 2,
        autoCrop: true,
      );
      await store.save(config);
      final loaded = await store.load();
      expect(loaded.mode, ReaderMode.continuous);
      expect(loaded.direction, ReadingDirection.ltr);
      expect(loaded.fit, PageFit.smart);
      expect(loaded.rotateQuarterTurns, 2);
      expect(loaded.autoCrop, isTrue);
    });
  });

  group('Hash 服务', () {
    late AppDatabase db;
    late ComicHashService service;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      service = ComicHashService(db);

      // 造数据：root + comic + chapter + file_reference
      final rootId = await db.libraryRootDao.insert(
        LibraryRootsCompanion.insert(path: '/r', name: 'r'),
      );
      final comicId = await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: 'T',
              sortKey: 't',
              sourcePath: '/r/T',
              libraryRootId: Value(rootId),
            ),
          );
      final chapterId = await db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: comicId,
              title: 'C',
              path: '',
              sortKey: 'c',
            ),
          );
      await db.fileReferenceDao.upsert(
        FileReferencesCompanion.insert(chapterId: chapterId, path: ''),
      );
    });

    tearDown(() async => db.close());

    test('文件内容 SHA-256 计算并回写当前章节引用', () async {
      final file = File('${tempDir.path}/a.cbz');
      file.writeAsBytesSync(List.filled(64, 7));
      await (db.update(db.chapters)..where((t) => t.id.equals(1))).write(
        ChaptersCompanion(path: Value(file.path)),
      );
      await (db.update(db.fileReferences)..where((t) => t.chapterId.equals(1)))
          .write(FileReferencesCompanion(path: Value(file.path)));

      // chapter id 固定为 1（内存库首个自增）
      final hash = await service.ensureChapterHash(1, file.path);
      expect(hash, isNotNull);
      expect(hash, matches(RegExp(r'^sha256-file:[a-f0-9]{64}$')));

      final ref = (await db.fileReferenceDao.getByChapter(1)).first;
      expect(ref.fileHash, hash);

      // 幂等：再次调用直接返回缓存 hash
      expect(await service.ensureChapterHash(1, file.path), hash);
    });

    test('目录摘要读取图片内容而不是元数据清单', () async {
      final dir = Directory('${tempDir.path}/ch1');
      dir.createSync();
      File('${dir.path}/1.jpg').writeAsBytesSync([1, 2, 3]);

      final hash = await service.ensureChapterHash(1, dir.path);
      expect(hash, isNotNull);
    });
  });
}

/// 最小 FileSystemService 假实现（仅用于构造 FolderComicSource，不实际调用）
class _FakeFs implements FileSystemService {
  @override
  bool get supportsWatching => false;

  @override
  Future<bool> exists(String path) async => false;

  @override
  Future<bool> isDirectory(String path) async => false;

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async => const [];

  @override
  Future<FileEntry?> stat(String path) async => null;

  @override
  Stream<FileChange> watch(String path) => const Stream.empty();

  @override
  Future<String?> pickDirectory() async => null;

  @override
  Future<String> cacheFile(String path) async => path;

  @override
  Future<Uint8List> readFile(String path) async => Uint8List(0);
}
