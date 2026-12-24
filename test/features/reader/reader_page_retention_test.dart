import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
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
import 'package:flutter_starter/features/reader/domain/entities/reader_cache_budget.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/controllers/continuous_scroll_controller.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_cache_providers.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_page_error.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/reader_large_image.dart';

const _path = '/long-retention-chapter';
const _pageCount = 180;
const _encodedPageSize = 1024;
const _budget = ReaderCacheBudget(
  memoryBytes: 16 * _encodedPageSize,
  bitmapBytes: 16 * 4 * 6 * 4,
  diskBytes: 0,
);

/// Each read returns a new buffer, like a real source read after LRU eviction.
/// Keeping every page in this fixture would conceal production byte retention.
class _Source implements ComicSource {
  _Source({this.largeImage});

  final LargeReaderImage? largeImage;
  final reads = <int, int>{};
  final issuedBytes = <WeakReference<Uint8List>>[];
  late final entries = [
    for (var page = 0; page < _pageCount; page++)
      PageEntry(
        index: page,
        name: '$page.png',
        size: largeImage?.encodedBytes ?? _encodedPageSize,
      ),
  ];
  final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
  );

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => entries;

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    reads.update(pageIndex, (count) => count + 1, ifAbsent: () => 1);
    if (largeImage case final fixture?) {
      // File reads return separate buffers. Keeping one fixture on disk avoids
      // retaining a second in-memory book inside the test itself.
      final bytes = await fixture.file.readAsBytes();
      issuedBytes.add(WeakReference(bytes));
      return bytes;
    }
    // Valid PNG with harmless trailing bytes; a small deterministic budget can
    // evict old pages without needing hundreds of megabytes in a widget test.
    return Uint8List(_encodedPageSize)..setRange(0, _png.length, _png);
  }

  @override
  Future<void> dispose() async {}
}

class _Engine implements ReaderEngine {
  const _Engine(this.source);
  final ComicSource source;

  @override
  ComicSource sourceFor(String chapterPath) => source;
}

class _SingleColumnHost implements ContinuousScrollHost {
  @override
  int get crossAxisCount => 1;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _page(int index) => find.byWidgetPredicate(
  (widget) => widget is PageImage && widget.pageIndex == index,
  skipOffstage: false,
);

bool _hasBitmap(int index) => find
    .descendant(
      of: _page(index),
      matching: find.byType(RawImage, skipOffstage: false),
      skipOffstage: false,
    )
    .evaluate()
    .any((element) => (element.widget as RawImage).image != null);

Future<void> _settlePage(WidgetTester tester, int index) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    if (_hasBitmap(index) &&
        PaintingBinding.instance.imageCache.pendingImageCount == 0) {
      // Drain provider auto-disposal and the final viewport/idle callbacks.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      return;
    }
  }
  fail('Page $index did not finish decoding');
}

void _expectBoundedRetention(
  ProviderContainer container,
  ReaderMode mode,
  ReaderCacheBudget budget,
) {
  final mounted = find.byType(PageImage, skipOffstage: false).evaluate().length;
  final activeBytes = [
    for (var page = 0; page < _pageCount; page++)
      if (container.exists(pageBytesProvider((_path, page)))) page,
  ];
  final imageCache = PaintingBinding.instance.imageCache;
  final cache = container.read(readerPageCacheProvider);

  expect(mounted, inInclusiveRange(1, mode == ReaderMode.single ? 3 : 12));
  expect(
    activeBytes.length,
    lessThanOrEqualTo(16),
    reason:
        'Visited pages must release their byte providers after leaving '
        'the viewport and prefetch window',
  );
  expect(imageCache.liveImageCount, lessThanOrEqualTo(16));
  expect(imageCache.currentSizeBytes, lessThanOrEqualTo(budget.bitmapBytes));
  expect(cache.memorySizeBytes, lessThanOrEqualTo(budget.memoryBytes * 3 ~/ 4));
  expect(find.byType(ReaderPageError), findsNothing);
}

void _reportLargeImageMemory(
  ProviderContainer container,
  _Source source,
  ReaderMode mode,
  String stage,
) {
  if (source.largeImage == null) return;
  final cache = container.read(readerPageCacheProvider);
  final imageCache = PaintingBinding.instance.imageCache;
  var reachableEncodedBytes = 0;
  var reachableBuffers = 0;
  for (final weak in source.issuedBytes) {
    final bytes = weak.target;
    if (bytes != null) {
      reachableBuffers++;
      reachableEncodedBytes += bytes.length;
    }
  }
  // Diagnostic only: weak targets depend on GC timing, and currentSizeBytes
  // overlaps mounted images. These counters must not be added into a fake
  // process-memory total or used as a device-specific RSS assertion.
  debugPrint(
    'LARGE_READER_MEMORY ${jsonEncode({
      'mode': mode.name,
      'stage': stage,
      'sourcePageBytes': source.largeImage!.encodedBytes,
      'encodedCacheBytes': cache.memorySizeBytes,
      'byteProviders': [for (var page = 0; page < _pageCount; page++)
        if (container.exists(pageBytesProvider((_path, page)))) page].length,
      'bitmapCacheBytes': imageCache.currentSizeBytes,
      'liveImages': imageCache.liveImageCount,
      'pendingImages': imageCache.pendingImageCount,
      'mountedDecodedDimensions': [for (final element in find.byType(RawImage, skipOffstage: false).evaluate())
        if ((element.widget as RawImage).image case final image?) '${image.width}x${image.height}'],
      'weakReachableBuffers': reachableBuffers,
      'weakReachableEncodedBytes': reachableEncodedBytes,
      'currentRss': ProcessInfo.currentRss,
      'maxRss': ProcessInfo.maxRss,
    })}',
  );
}

void main() {
  test('continuous scroll reuses long-chapter row metadata between frames', () {
    final controller = ContinuousScrollController(host: _SingleColumnHost());
    final rows = controller.rowsOf(10000);
    expect(rows.length, 10000);
    expect(rows.first, [0]);
    expect(rows.last, [9999]);
    for (var frame = 0; frame < 120; frame++) {
      expect(
        controller.rowsOf(10000),
        same(rows),
        reason: 'A viewport notification must not allocate every chapter row',
      );
    }
    final changed = controller.rowsOf(10001);
    expect(changed.length, 10001);
    expect(changed.last, [10000]);
    expect(controller.rowsOf(10001), same(changed));
    controller.dispose();
  });

  for (final large in [false, true]) {
    for (final mode in [ReaderMode.single, ReaderMode.continuous]) {
      testWidgets(
        '${large ? 'large PNG' : 'small PNG'} ${mode.name} releases distant pages after reading 120 pages and reloads '
        'an evicted page on return',
        (tester) async {
          tester.view.physicalSize = const Size(600, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final imageCache = PaintingBinding.instance.imageCache;
          imageCache.clear();
          imageCache.clearLiveImages();
          final directory = Directory.systemTemp.createTempSync(
            'reader_page_retention_',
          );
          final largeImage = large
              ? await tester.runAsync(() async {
                  final fixture = await createLargeReaderImage(directory);
                  await validateLargeReaderImage(fixture);
                  return fixture;
                })
              : null;
          final balanced = ReaderCacheBudget.forPreset(
            ReaderCachePreset.balanced,
          );
          // Keep production RAM budgets; disable optional disk persistence to
          // isolate RAM retention from archive IO and cache-directory growth.
          final budget = large
              ? ReaderCacheBudget(
                  memoryBytes: balanced.memoryBytes,
                  bitmapBytes: balanced.bitmapBytes,
                  diskBytes: 0,
                )
              : _budget;
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          final source = _Source(largeImage: largeImage);
          SharedPreferences.setMockInitialValues({});
          final container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              managedStorageBaseDirProvider.overrideWithValue(directory),
              localStorageProvider.overrideWithValue(
                LocalStorage(await SharedPreferences.getInstance()),
              ),
              readerEngineProvider.overrideWithValue(_Engine(source)),
              readerCacheBudgetProvider.overrideWithValue(budget),
            ],
          );
          // Keep the production controller alive while its async open precedes
          // the first widget, just as the ReaderPage route does.
          final subscription = container.listen(
            readerControllerProvider,
            (_, _) {},
          );
          final controller = container.read(readerControllerProvider.notifier);
          try {
            await tester.runAsync(() async {
              final comic =
                  (await container
                          .read(comicRepositoryProvider)
                          .saveComic(
                            const Comic(
                              id: 0,
                              title: '长篇回收',
                              sortKey: 'retention',
                              sourcePath: _path,
                            ),
                          ))
                      .dataOrNull!;
              await container
                  .read(chapterRepositoryProvider)
                  .saveChapter(
                    Chapter(
                      id: 0,
                      comicId: comic.id,
                      title: '180 页',
                      path: _path,
                      sortKey: '1',
                      pageCount: _pageCount,
                    ),
                  );
              await container
                  .read(readerConfigLocalProvider)
                  .save(
                    ReaderConfig(
                      mode: mode,
                      fit: PageFit.width,
                      pageTurnAnimMs: 0,
                    ),
                  );
              await controller.open(comic.id);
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
            await _settlePage(tester, 0);
            final originalReads = source.reads[0]!;
            final scrollable = mode == ReaderMode.continuous
                ? tester.state<ScrollableState>(find.byType(Scrollable))
                : null;
            final scrollPosition = scrollable?.position;
            _expectBoundedRetention(container, mode, budget);
            _reportLargeImageMemory(container, source, mode, 'page-0');

            for (var page = 1; page < 120; page++) {
              if (scrollPosition == null) {
                controller.setPage(page);
              } else {
                // Drive the mounted list's actual position, as a scroll gesture
                // does. setPage goes through the indexed list's jumpTo and can
                // recreate its children, concealing retention during scrolling.
                final rowHeight = tester.getSize(_page(page - 1)).height;
                scrollPosition.jumpTo(scrollPosition.pixels + rowHeight);
              }
              await _settlePage(tester, page);
              if (scrollPosition != null) {
                final current = tester.state<ScrollableState>(
                  find.byType(Scrollable),
                );
                expect(current, same(scrollable));
                expect(current.position, same(scrollPosition));
                expect(
                  container.read(readerControllerProvider).pageIndex,
                  page,
                );
              }
              if (page == 20 || page == 60 || page == 119) {
                _expectBoundedRetention(container, mode, budget);
                _reportLargeImageMemory(container, source, mode, 'page-$page');
                // The positioned list may retain its initial anchor as a
                // lightweight placeholder. It must release the image and bytes;
                // the total mounted child count must still stay bounded.
                if (mode == ReaderMode.single) {
                  expect(_page(0), findsNothing);
                }
                expect(_hasBitmap(0), isFalse);
                expect(
                  container.exists(pageBytesProvider((_path, 0))),
                  isFalse,
                );
              }
            }
            expect(source.reads.length, greaterThanOrEqualTo(120));

            controller.setPage(0);
            await _settlePage(tester, 0);
            expect(_hasBitmap(0), isTrue);
            expect(source.reads[0], greaterThan(originalReads));
            _expectBoundedRetention(container, mode, budget);
            _reportLargeImageMemory(container, source, mode, 'returned-to-0');
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(milliseconds: 300));
            expect(
              imageCache.liveImageCount,
              0,
              reason: 'Unmounting the reader must remove all bitmap listeners',
            );
            _reportLargeImageMemory(container, source, mode, 'unmounted');
          } finally {
            await tester.runAsync(controller.onExit);
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(milliseconds: 300));
            await tester.runAsync(() async {
              if (container.exists(readerPageCacheProvider)) {
                await container.read(readerPageCacheProvider).flush();
              }
              subscription.close();
              container.dispose();
              await db.close();
              await directory.delete(recursive: true);
            });
            await tester.pump();
            imageCache.clear();
            imageCache.clearLiveImages();
          }
        },
        timeout: const Timeout(Duration(minutes: 4)),
      );
    }
  }
}
