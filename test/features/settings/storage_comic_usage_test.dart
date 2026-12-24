import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/settings/data/storage_comic_usage.dart';
import 'package:flutter_starter/features/sync/data/local/keys/sync_storage_keys.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;

  setUp(() => database = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => database.close());

  Future<int> chapter(String path, {bool private = false}) async {
    final comic = await database
        .into(database.comics)
        .insert(
          ComicsCompanion.insert(
            title: '测试漫画',
            sortKey: 'comic',
            sourcePath: path,
            isPrivate: Value(private),
          ),
        );
    return database
        .into(database.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comic,
            title: '一话',
            path: path,
            sortKey: '1',
            fileSize: const Value(1000),
          ),
        );
  }

  test(
    'counts current external files and preserved sync originals once',
    () async {
      final directory = await Directory.systemTemp.createTemp('comic-storage-');
      addTearDown(() => directory.delete(recursive: true));

      Future<String> write(String relativePath, int bytes) async {
        final file = File('${directory.path}/$relativePath');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(List<int>.filled(bytes, 0));
        return file.path;
      }

      final archive = await write('external.cbz', 30);
      await chapter(archive);
      await chapter(archive);
      final image = await write('pages/panel #1.webp', 21);
      await write('pages/.hidden.jpg', 5);
      await write('pages/chapter.txt', 5);
      await write('pages/nested/image.jpg', 5);
      final excluded = await write('pages/excluded.png', 5);
      await chapter('${directory.path}/pages', private: true);
      final managedCopy = await write('app/copy.cbz', 50);
      final managedChapter = await chapter(managedCopy);
      final origin = await write('app-other/old.cbz', 12);
      await database
          .into(database.appSettings)
          .insert(
            AppSettingsCompanion.insert(
              key: SyncStorageKeys.chapterOrigin(managedChapter),
              value: jsonEncode({'path': origin}),
            ),
          );
      if (!Platform.isWindows) {
        final alias = await Link('${directory.path}/alias.cbz').create(archive);
        await chapter(alias.path);
        await Link('${directory.path}/pages/linked-page.webp').create(image);
        await Link(
          '${directory.path}/pages/linked-exclusion.png',
        ).create(excluded);
      }

      Future<({int bytes, bool incomplete})> usage() => readStorageComicUsage(
        database,
        const FileSystemServiceImpl(),
        excludedDirectories: ['${directory.path}/app'],
        excludedFiles: {excluded},
        isCancelled: () => false,
      );

      expect(await usage(), (bytes: 63, incomplete: false));
      await chapter('${directory.path}/unavailable.cbz');
      expect(await usage(), (bytes: 63, incomplete: true));
    },
  );

  test('deduplicates SAF grants and flags a missing reported size', () async {
    const prefix = 'content://provider/tree';
    const first = '$prefix/root/document/chapter%2F1';
    const second = '$prefix/chapter/document/chapter%2F1';
    const third = '$prefix/chapter/document/chapter%2F2';
    await chapter(first);
    await chapter(second);
    await chapter(third);

    final fileSystem = _DocumentFileSystem({
      first: [
        const FileEntry(
          name: 'known.jpg',
          path: '$prefix/root/document/page%2F1',
          type: FileEntryType.image,
          size: 23,
        ),
      ],
      second: [
        const FileEntry(
          name: 'known.jpg',
          path: '$prefix/chapter/document/page%2F1',
          type: FileEntryType.image,
          size: 23,
        ),
      ],
      third: [
        const FileEntry(
          name: 'known.jpg',
          path: '$prefix/chapter/document/page%2F1',
          type: FileEntryType.image,
          size: 23,
        ),
        const FileEntry(
          name: 'unknown.jpg',
          path: '$prefix/chapter/document/page%2F2',
          type: FileEntryType.image,
        ),
      ],
    });

    final usage = await readStorageComicUsage(
      database,
      fileSystem,
      excludedDirectories: [],
      isCancelled: () => false,
    );

    expect(usage, (bytes: 23, incomplete: true));
    expect(fileSystem.visited, hasLength(2));
    expect(fileSystem.visited.where((path) => path != third), hasLength(1));
  });
}

class _DocumentFileSystem extends FileSystemServiceImpl {
  _DocumentFileSystem(this.directories);

  final Map<String, List<FileEntry>> directories;
  final visited = <String>[];

  @override
  Future<FileEntry?> stat(String path) async =>
      FileEntry(name: 'Chapter', path: path, type: FileEntryType.directory);

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async {
    expect(includeMetadata, isTrue);
    visited.add(path);
    return directories[path]!;
  }

  @override
  Future<String> cacheFile(String path) =>
      throw StateError('storage statistics should not materialize documents');
}
