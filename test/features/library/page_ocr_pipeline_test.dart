import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_index_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_store_provider.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_ocr_provider.dart';
import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  test(
    '导入 CBZ 后按真实图片的台词定位物理页，重开书库直接使用旧索引',
    () async {
      final temp = await Directory.systemTemp.createTemp('page-ocr-cbz-');
      addTearDown(() => temp.delete(recursive: true));
      addTearDown(ArchiveComicSource.closeAll);

      // 不同宽度让模拟引擎能辨认收到的实际图片，结果不依赖调用顺序。
      const pages = [
        (name: '10.png', width: 180, text: 'Last train'),
        (name: '1.png', width: 100, text: ''),
        (name: '2.png', width: 220, text: 'Rain stopped'),
      ];
      final archive = Archive();
      for (final page in pages) {
        final image = img.fill(
          img.Image(width: page.width, height: 48),
          color: img.ColorRgb8(255, 255, 255),
        );
        img.drawString(
          image,
          page.text,
          font: img.arial24,
          x: 4,
          y: 4,
          color: img.ColorRgb8(0, 0, 0),
        );
        final bytes = img.encodePng(image);
        archive.addFile(ArchiveFile(page.name, bytes.length, bytes));
      }
      final cbz = File('${temp.path}/末班车.cbz');
      await cbz.writeAsBytes(ZipEncoder().encode(archive));

      final recognized = <String>[];
      const channel = MethodChannel('comic_reader/page_ocr');
      final messenger = binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'recognize');
        final args = call.arguments as Map<Object?, Object?>;
        final png = img.decodePng(args['bytes'] as Uint8List)!;
        final page = pages.singleWhere((entry) => entry.width == png.width);
        recognized.add(page.name);
        // The OCR bridge supplies the transcribed text for this physical page.
        return page.name == '10.png' ? '終點到了' : page.text;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      SharedPreferences.setMockInitialValues({});
      final prefs = LocalStorage(await SharedPreferences.getInstance());
      final dbFile = File('${temp.path}/library.sqlite');
      var db = AppDatabase.forTesting(NativeDatabase(dbFile));
      ProviderContainer mount() => ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localStorageProvider.overrideWithValue(prefs),
          managedStorageBaseDirProvider.overrideWithValue(temp),
        ],
      );
      var container = mount();
      addTearDown(() async {
        container.dispose();
        await db.close();
      });

      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      Future<void> nextIdle() {
        final idle = Completer<void>();
        final subscription = container.listen(pageOcrIndexProvider, (
          previous,
          next,
        ) {
          if (previous?.running == true && !next.running && !idle.isCompleted) {
            idle.complete();
          }
        });
        return idle.future
            .timeout(const Duration(seconds: 8))
            .whenComplete(subscription.close);
      }

      // The two app-level workers share the archive reader during import.
      container.read(pageColorIndexProvider.notifier);
      final colors = container.read(pageColorIndexStoreProvider);
      final colorsReady = colors
          .watchChanges()
          .asyncMap((_) => colors.coverage())
          .firstWhere((coverage) => coverage.indexedPages == 3)
          .timeout(const Duration(seconds: 8));
      await nextIdle();
      final imported = await container.read(openComicFileProvider)(cbz.path);
      expect(imported.isSuccess, isTrue, reason: '${imported.failureOrNull}');
      final comic = imported.dataOrNull!;
      final chapters = await container
          .read(chapterRepositoryProvider)
          .getChapters(comic.id);
      final chapter = chapters.dataOrNull!.single;
      final store = container.read(pageOcrStoreProvider);
      await store
          .watch(store.coverage)
          .firstWhere((coverage) => coverage.indexedPages == 3)
          .timeout(const Duration(seconds: 8));
      expect(container.read(pageOcrIndexProvider).error, isNull);
      expect(recognized, ['1.png', '2.png', '10.png']);
      await colorsReady;
      final coverage = await container.read(pageOcrCoverageProvider.future);
      expect((coverage.indexedPages, coverage.totalPages), (3, 3));

      container.dispose();
      await db.close();
      ArchiveComicSource.closeAll();
      db = AppDatabase.forTesting(NativeDatabase(dbFile));
      container = mount();
      await nextIdle();
      final results = await container.read(
        pageOcrSearchProvider((query: '终点', offset: 0)).future,
      );
      final hit = results.single;
      expect((hit.comicId, hit.chapterId, hit.page), (comic.id, chapter.id, 2));
      expect(hit.snippet, contains('終點到了'));
      expect(hit.path, chapter.path);
      final source = container
          .read(readerEngineProvider)
          .sourceFor(chapter.path);
      try {
        final physicalPage = await source.readPage(chapter.path, hit.page);
        expect(img.decodePng(physicalPage)!.width, pages.first.width);
      } finally {
        await source.dispose();
      }
      expect(container.read(pageOcrIndexProvider).error, isNull);
      expect(container.read(pageOcrIndexProvider).processed, 0);
      expect(recognized, ['1.png', '2.png', '10.png']);
    },
    // Windows 的 OCR 入口是本机 Tesseract 进程。
    skip: Platform.isWindows,
  );
}
