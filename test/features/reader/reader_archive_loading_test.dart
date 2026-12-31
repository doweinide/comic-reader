import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/reader/data/datasources/archive_comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_cache_providers.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_page_error.dart';

import '../../helpers/forui_test_app.dart';

Future<Uint8List> _pagePng(int index) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(
    Color.fromARGB(255, index * 5, 255 - index * 5, 80),
    BlendMode.src,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(4, 6);
  try {
    final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
    return encoded!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  _testContinuousReading('cbz');
  _testContinuousReading('pdf');
}

void _testContinuousReading(String extension) {
  testWidgets(
    '${extension.toUpperCase()} continuous reading loads concurrent neighbors around pages 35 and 36',
    (tester) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final directory = Directory.systemTemp.createTempSync(
        'reader_archive_loading_',
      );
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          managedStorageBaseDirProvider.overrideWithValue(directory),
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
        ],
      );
      final controller = container.read(readerControllerProvider.notifier);
      final path = '${directory.path}/chapter.$extension';
      final pages = <Uint8List>[];

      Finder page(int index) => find.byWidgetPredicate(
        (widget) => widget is PageImage && widget.pageIndex == index,
      );

      Future<void> settleImages(int index) async {
        for (var attempt = 0; attempt < 50; attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          final images = tester.widgetList<RawImage>(
            find.descendant(of: page(index), matching: find.byType(RawImage)),
          );
          if (images.isNotEmpty &&
              images.every((image) => image.image != null)) {
            await tester.pump();
            return;
          }
        }
        fail('Archive pages did not finish decoding');
      }

      void expectPainted(int index) {
        expect(page(index), findsOneWidget);
        final images = tester.widgetList<RawImage>(
          find.descendant(of: page(index), matching: find.byType(RawImage)),
        );
        expect(images.any((image) => image.image != null), isTrue);
        expect(find.byType(ReaderPageError), findsNothing);
        expect(tester.takeException(), isNull);
      }

      try {
        await tester.runAsync(() async {
          final archive = Archive();
          for (var index = 0; index < 48; index++) {
            final bytes = await _pagePng(index);
            pages.add(bytes);
            archive.addFile(
              ArchiveFile('${index + 1}.png', bytes.length, bytes),
            );
          }
          if (extension == 'pdf') {
            await File(path).writeAsString('mock pdf');
            const channel = MethodChannel('comic_reader/pdf');
            final messenger = tester.binding.defaultBinaryMessenger;
            messenger.setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'pageCount') return pages.length;
              if (call.method == 'pageSize') return [4, 6];
              return pages[call.arguments['index'] as int];
            });
            addTearDown(
              () => messenger.setMockMethodCallHandler(channel, null),
            );
          } else {
            await File(path).writeAsBytes(ZipEncoder().encode(archive));
          }
          final comic =
              (await container
                      .read(comicRepositoryProvider)
                      .saveComic(
                        Comic(
                          id: 0,
                          title: '并发读取',
                          sortKey: 'concurrent',
                          sourcePath: path,
                        ),
                      ))
                  .dataOrNull!;
          final chapter =
              (await container
                      .read(chapterRepositoryProvider)
                      .saveChapter(
                        Chapter(
                          id: 0,
                          comicId: comic.id,
                          title: extension.toUpperCase(),
                          path: path,
                          sortKey: '0',
                          pageCount: pages.length,
                        ),
                      ))
                  .dataOrNull!;
          await container
              .read(readerConfigLocalProvider)
              .save(
                const ReaderConfig(
                  mode: ReaderMode.continuous,
                  fit: PageFit.width,
                  pageTurnAnimMs: 0,
                ),
              );
          await controller.open(
            comic.id,
            initialChapterId: chapter.id,
            initialPage: 34,
          );

          // Keep actual preheat and display reads concurrent. Serial source
          // fixtures cannot expose an isolate closure capturing pending Futures.
          await Future.wait([
            for (var index = 32; index <= 41; index++)
              Future.wait([
                container.read(pageBytesProvider((path, index)).future).then((
                  bytes,
                ) {
                  expect(bytes, pages[index]);
                }),
                container
                    .read(pageDimensionsProvider((path, index)).future)
                    .then((size) {
                      expect(size, const Size(4, 6));
                    }),
              ]),
          ]);
        });

        expect(container.read(readerControllerProvider).pageIndex, 34);
        expect(container.read(readerControllerProvider).error, isNull);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              builder: withForuiTheme,
              home: Scaffold(body: ReaderContent()),
            ),
          ),
        );
        await settleImages(34);
        expectPainted(34);

        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        final start = scrollable.position.pixels;
        scrollable.position.jumpTo(start + 900);
        await settleImages(35);
        expectPainted(35);
        scrollable.position.jumpTo(start);
        await settleImages(34);
        expectPainted(34);
      } finally {
        await tester.runAsync(controller.onExit);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
        await tester.runAsync(() async {
          if (container.exists(readerPageCacheProvider)) {
            await container.read(readerPageCacheProvider).flush();
          }
          container.dispose();
          await db.close();
          ArchiveComicSource.closeAll();
          await directory.delete(recursive: true);
        });
        await tester.pump();
      }
    },
  );
}
