import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/result/result.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/domain/repositories/reading_progress_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

class _Wakelock extends WakelockPlusMacOSPlugin {
  final values = <bool>[];
  @override
  Future<void> toggle({required bool enable}) async => values.add(enable);
}

class _DelayedProgress implements ReadingProgressRepository {
  final entered = Completer<void>();
  final release = Completer<void>();
  final saved = <ReadingProgress>[];
  bool delayNext = true;
  @override
  Future<Result<ReadingProgress?>> getProgress(int comicId) async =>
      Result.success(null);
  @override
  Future<Result<void>> saveProgress(ReadingProgress progress) async {
    saved.add(progress);
    if (delayNext) {
      delayNext = false;
      entered.complete();
      await release.future;
    }
    return Result.success(null);
  }

  @override
  Future<Result<void>> clearProgress(int comicId) async => Result.success(null);
}

class _Source implements ReaderEngine, ComicSource {
  @override
  ComicSource sourceFor(String path) => this;
  @override
  Future<List<PageEntry>> getPages(String path) async => [
    for (var i = 0; i < 3; i++) PageEntry(index: i, name: '$i.png'),
  ];
  @override
  Future<Uint8List> readPage(String path, int page) async => base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
  );
  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('旧页面退出异步保存保留旧进度快照，不关闭新读者的常亮状态', () async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final delayed = _DelayedProgress();
    final source = _Source();
    final wakelock = _Wakelock();
    final previousWakelock = wakelockPlusPlatformInstance;
    wakelockPlusPlatformInstance = wakelock;
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        readingProgressRepositoryProvider.overrideWithValue(delayed),
        readerEngineProvider.overrideWithValue(source),
        pageDimensionsProvider.overrideWith(
          (ref, key) async => const Size(800, 1200),
        ),
        pageBytesProvider.overrideWith(
          (ref, key) => source.readPage(key.$1, key.$2),
        ),
      ],
    );
    container.listen(readerControllerProvider, (_, _) {});
    try {
      final ids = <int>[];
      for (var i = 0; i < 2; i++) {
        final comic =
            (await container
                    .read(comicRepositoryProvider)
                    .saveComic(
                      Comic(
                        id: 0,
                        title: '书$i',
                        sortKey: '$i',
                        sourcePath: '/book$i',
                      ),
                    ))
                .dataOrNull!;
        ids.add(comic.id);
        await container
            .read(chapterRepositoryProvider)
            .saveChapter(
              Chapter(
                id: 0,
                comicId: comic.id,
                title: '章节',
                sortKey: '0',
                path: '/book$i/chapter',
              ),
            );
      }
      final controller = container.read(readerControllerProvider.notifier);
      await controller.open(ids[0]);
      controller.setPage(2);
      final oldExit = controller.onExit();
      await delayed.entered.future;
      await controller.open(ids[1]);
      final beforeRelease = wakelock.values.toList();
      delayed.release.complete();
      await oldExit;
      expect(container.read(readerControllerProvider).comic!.id, ids[1]);
      expect(delayed.saved.first.comicId, ids[0]);
      expect(delayed.saved.first.page, 2);
      expect(wakelock.values, beforeRelease);
      expect(wakelock.values.last, isTrue);
      await controller.onExit();
      expect(wakelock.values.last, isFalse);
    } finally {
      container.dispose();
      await db.close();
      wakelockPlusPlatformInstance = previousWakelock;
    }
  });
}
