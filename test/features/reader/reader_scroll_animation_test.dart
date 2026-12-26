import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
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
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_cache_providers.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';

import '../../helpers/forui_test_app.dart';

class _LongPageSource implements ComicSource {
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAoCAYAAADZn1szAAAAFklEQVR4nGPQLd7yHxkzjAqMCgw+AQAr23Pw3g45TAAAAABJRU5ErkJggg==',
  );

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => [
    for (var index = 0; index < 12; index++)
      PageEntry(index: index, name: '$index.png'),
  ];

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async => png;

  @override
  Future<void> dispose() async {}
}

class _Engine implements ReaderEngine {
  final source = _LongPageSource();

  @override
  ComicSource sourceFor(String chapterPath) => source;
}

void main() {
  for (final direction in [ReadingDirection.ltr, ReadingDirection.rtl]) {
    testWidgets('long-page ${direction.name} tap turns slide without fading', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final directory = Directory.systemTemp.createTempSync(
        'reader_scroll_animation_',
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          managedStorageBaseDirProvider.overrideWithValue(directory),
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
          readerEngineProvider.overrideWithValue(_Engine()),
        ],
      );
      final controller = container.read(readerControllerProvider.notifier);
      const path = '/long-page-animation';
      Finder page(int index) => find.byWidgetPredicate(
        (widget) => widget is PageImage && widget.pageIndex == index,
      );

      Future<void> animateTap({required bool next}) async {
        final before = container.read(readerControllerProvider).pageIndex;
        final target = before + (next ? 1 : -1);
        final right = next == (direction == ReadingDirection.ltr);
        await tester.tapAt(Offset(right ? 550 : 50, 400));
        // A single touch is handed to page turning only after the bookmark
        // double-tap window. Measure the configured turn from that instant.
        await tester.pump(kDoubleTapTimeout);
        final offsets = <double>[];
        var maxStreams = 0;
        for (var frame = 0; frame < 18; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
          final scrollables = tester.stateList<ScrollableState>(
            find.byType(Scrollable),
          );
          if (scrollables.length > maxStreams) maxStreams = scrollables.length;
          for (final fade in tester.widgetList<FadeTransition>(
            find.byType(FadeTransition),
          )) {
            expect(
              fade.opacity.value,
              anyOf(0.0, 1.0),
              reason: 'The current picture must not dissolve into another page',
            );
          }
          offsets.add(scrollables.first.position.pixels);
        }
        expect(
          maxStreams,
          1,
          reason: 'A page turn must keep one continuous picture stream',
        );
        expect(
          offsets.any((offset) => (offset - offsets.first).abs() > 100),
          isTrue,
          reason: 'Turning a page must visibly scroll during the animation',
        );
        expect(container.read(readerControllerProvider).pageIndex, target);
        expect(page(target), findsOneWidget);
        expect(tester.getTopLeft(page(target)).dy, closeTo(0, 1));
        expect(tester.takeException(), isNull);
      }

      try {
        await tester.runAsync(() async {
          final comic =
              (await container
                      .read(comicRepositoryProvider)
                      .saveComic(
                        const Comic(
                          id: 0,
                          title: '连续翻页',
                          sortKey: 'animation',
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
                          title: '长页',
                          path: path,
                          sortKey: '0',
                        ),
                      ))
                  .dataOrNull!;
          await container
              .read(readerConfigLocalProvider)
              .save(
                ReaderConfig(
                  mode: ReaderMode.continuous,
                  fit: PageFit.width,
                  direction: direction,
                  pageTurnAnimMs: 800,
                ),
              );
          await controller.open(
            comic.id,
            initialChapterId: chapter.id,
            initialPage: 0,
          );
          await Future.wait([
            for (var index = 0; index < 12; index++)
              container.read(pageDimensionsProvider((path, index)).future),
          ]);
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              builder: withForuiTheme,
              home: Scaffold(body: ReaderContent()),
            ),
          ),
        );
        for (var attempt = 0; attempt < 10; attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
        // Reach a later row using the existing scroll stream. Opening directly
        // at row 4 creates an anchor there and keeps its adjacent slivers laid
        // out, which hides the transition used for an unbuilt next row.
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(25200);
        for (var attempt = 0; attempt < 10; attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(container.read(readerControllerProvider).pageIndex, 4);
        expect(tester.getTopLeft(page(4)).dy, closeTo(-1200, 1));

        await animateTap(next: true);
        await animateTap(next: false);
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
          await directory.delete(recursive: true);
        });
        await tester.pump();
      }
    });
  }
}
