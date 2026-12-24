import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/settings/data/storage_usage_service.dart';
import 'package:flutter_starter/features/settings/domain/storage_usage.dart';
import 'package:flutter_starter/platform/app_storage_locations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('counts owned files once and preserves category boundaries', () async {
    final root = await Directory.systemTemp.createTemp('storage-usage-test');
    addTearDown(() => root.delete(recursive: true));
    final appSupport = await Directory('${root.path}/support').create();
    final cache = await Directory('${root.path}/app-cache').create();
    final dbFile = File('${appSupport.path}/library.sqlite');
    final database = AppDatabase.forTesting(NativeDatabase(dbFile));
    addTearDown(database.close);
    await database.customSelect('PRAGMA page_count').get();

    final archive = await _writeFile(appSupport, 'imports/comic.cbz', 20);
    await _writeFile(appSupport, 'sync_incoming/comic/chapter/1.png', 13);
    await _writeFile(appSupport, 'sync_incoming/comic/chapter/2.png.part', 7);
    await _writeFile(appSupport, '隐私/漫画/1.png', 4);
    await _writeFile(appSupport, 'backups/2026.json', 5);
    await _writeFile(appSupport, 'character_models/model.onnx', 29);
    await _writeFile(appSupport, 'reader_page_cache_v1/book/1.bytes', 6);
    await _writeFile(appSupport, 'bookmark_palette_v1.cache', 9);
    await _writeFile(appSupport, 'misc/legacy.dat', 3);
    await _writeFile(cache, 'saf/random.cbz', 11);
    final preferences = await _writeFile(root, 'preferences.plist', 2);
    final external = await _writeFile(root, 'external/owned.cbz', 19);
    final unrelated = await _writeFile(root, 'external/unrelated.png', 23);
    if (!Platform.isWindows) {
      await Link('${appSupport.path}/external-link').create(unrelated.path);
    }

    final comicId = await database
        .into(database.comics)
        .insert(
          ComicsCompanion.insert(
            title: '漫画',
            sortKey: '1',
            sourcePath: archive.path,
          ),
        );
    for (final file in [archive, external]) {
      await database
          .into(database.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: comicId,
              path: file.path,
              sortKey: file.path,
              title: '章节',
            ),
          );
    }

    final usage = await readStorageUsage(
      database: database,
      fileSystem: const FileSystemServiceImpl(),
      appSupport: appSupport,
      locations: AppStorageLocations(
        cacheDirectories: [
          cache,
          cache,
          Directory('${root.path}/missing-cache'),
        ],
        preferenceFiles: [preferences],
      ),
      isCancelled: () => false,
    );

    expect(usage.incompleteCategories, isEmpty);
    expect(usage.bytesByCategory[StorageCategory.localComics], 56);
    expect(usage.bytesByCategory[StorageCategory.backups], 5);
    final dbBytes = await dbFile.length();
    expect(usage.totalBytes, dbBytes + 128);
  });
}

Future<File> _writeFile(Directory base, String relativePath, int size) async {
  final file = File('${base.path}/$relativePath');
  await file.parent.create(recursive: true);
  return file.writeAsBytes(List.filled(size, 0));
}
