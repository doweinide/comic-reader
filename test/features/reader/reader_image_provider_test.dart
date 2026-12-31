import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/controllers/continuous_scroll_controller.dart';
import 'package:flutter_starter/features/reader/presentation/reader_image_provider.dart';
import 'package:flutter_starter/features/reader/presentation/reader_image_utils.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_opening_frame.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_page_raster.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Uint8List page;

  setUpAll(() {
    page = _largePng();
    // Every byte belongs to real PNG scanlines/chunks, not trailing padding.
    expect(page.length, inInclusiveRange(5 * 1024 * 1024, 6 * 1024 * 1024));
  });

  setUp(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  tearDown(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  test(
    'keys share only an opaque identity and scale, never the encoded page',
    () async {
      final first = ReaderMemoryImage(page);
      final sameBytes = ReaderMemoryImage(page);
      final copiedBytes = ReaderMemoryImage(Uint8List.fromList(page));
      final scaled = ReaderMemoryImage(page, scale: 2);
      final key = await first.obtainKey(ImageConfiguration.empty);
      final sameKey = await sameBytes.obtainKey(ImageConfiguration.empty);
      final copiedKey = await copiedBytes.obtainKey(ImageConfiguration.empty);
      final scaledKey = await scaled.obtainKey(ImageConfiguration.empty);

      expect(first, sameBytes);
      expect(key, sameKey);
      expect(key.identity.runtimeType, Object);
      expect(identical(key.identity, page), isFalse);
      expect(identical(key.identity, first), isFalse);
      expect(key, isNot(copiedKey));
      expect(key, isNot(scaledKey));
      expect(key.identity, same(scaledKey.identity));
    },
  );

  testWidgets(
    'a valid 5–6 MiB page decodes at original size and reuses its bitmap',
    (tester) async {
      final provider = ReaderMemoryImage(page);
      final info = await tester.runAsync(() => _decode(provider));
      expect(info!.image.width, 1200);
      expect(info.image.height, 1600);
      info.dispose();
      final first = provider.resolve(ImageConfiguration.empty);
      final repeated = ReaderMemoryImage(
        page,
      ).resolve(ImageConfiguration.empty);
      expect(first.completer, same(repeated.completer));
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final cache = PaintingBinding.instance.imageCache;
      expect(cache.statusForKey(key).keepAlive, isTrue);
      expect(cache.currentSizeBytes, 1200 * 1600 * 4);
      expect(key.identity.runtimeType, Object);
      await tester.pump();
    },
  );

  testWidgets('PDF 跳页先显示缩略图，原页解码时保留旧帧，完成后换成高清图', (tester) async {
    final pending = Completer<Uint8List>();
    final source = _PreviewSource();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pageRenderHintProvider.overrideWith(
            (ref, key) => const ReaderPageRenderHint(
              isPrimary: true,
              inRenderWindow: true,
              inPreloadWindow: false,
              quality: PageDecodeQuality.normal,
            ),
          ),
          bookmarkThumbSourceProvider.overrideWith((ref, key) => source),
          pageBytesProvider.overrideWith((ref, key) => pending.future),
          pageDimensionsProvider.overrideWith(
            (ref, key) async => const Size(1200, 1600),
          ),
        ],
        child: const MaterialApp(
          builder: withForuiTheme,
          home: PageImage(
            chapterPath: '/book.pdf',
            pageIndex: 7,
            config: ReaderConfig(fit: PageFit.width),
            zoomed: false,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final raster = find.byType(ReaderPageRaster);
    ImageProvider current() => tester.widget<ReaderPageRaster>(raster).image;
    int? paintedHeight() => tester
        .widget<RawImage>(
          find.descendant(of: raster, matching: find.byType(RawImage)),
        )
        .image
        ?.height;
    expect(source.reads, [(7, DocumentPreview.thumbnail)]);
    final preview = current();
    await tester.runAsync(() => precacheReaderImage(preview));
    await tester.pump();
    expect(paintedHeight(), 6);
    pending.complete(page);
    await tester.pump();
    await tester.pump();
    expect(current(), isNot(preview));
    expect(paintedHeight(), 6);
    await tester.runAsync(() => precacheReaderImage(current()));
    await tester.pumpAndSettle();
    expect(paintedHeight(), 1600);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final cropped in [false, true]) {
    testWidgets('展开优先解码大图首屏并保留预览直到高清帧到达（裁边 $cropped）', (tester) async {
      final opening = ValueNotifier(true);
      addTearDown(opening.dispose);
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(1400, 1800);
      addTearDown(tester.view.reset);
      final reads = <int>[];
      var pending = true;
      final config = ReaderConfig(
        margins: cropped ? const CropMargins(left: .1) : const CropMargins(),
      );
      const currentKey = ValueKey('current opening page');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            readerControllerProvider.overrideWith(_OpeningController.new),
            pageDimensionsProvider.overrideWith(
              (ref, key) async => const Size(1200, 1600),
            ),
            pageBytesProvider.overrideWith((ref, key) async {
              reads.add(key.$2);
              return page;
            }),
          ],
          child: MaterialApp(
            builder: withForuiTheme,
            home: ValueListenableBuilder<bool>(
              valueListenable: opening,
              builder: (context, inFlight, child) => ReaderOpeningFrame(
                inFlight: inFlight,
                isPending: () => pending,
                onReady: () => pending = false,
                child: child!,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: PageImage(
                      key: currentKey,
                      chapterPath: _openingPath,
                      pageIndex: 0,
                      config: config,
                      zoomed: false,
                    ),
                  ),
                  Expanded(
                    child: PageImage(
                      chapterPath: _openingPath,
                      pageIndex: 1,
                      config: config,
                      zoomed: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      final raster = find.descendant(
        of: find.byKey(currentKey),
        matching: find.byType(ReaderPageRaster),
      );
      ReaderPageRaster current() => tester.widget<ReaderPageRaster>(raster);
      int paintedHeight() => tester
          .widget<RawImage>(
            find.descendant(of: raster, matching: find.byType(RawImage)),
          )
          .image!
          .height;
      expect(reads, [0]);
      expect(current().fadeIn, isTrue);
      final preview = current().image as ResizeImage;
      expect(preview.height, 1024);
      await tester.runAsync(() => precacheReaderImage(preview));
      await tester.pump();
      expect(pending, isFalse);
      expect(paintedHeight(), 1024);

      opening.value = false;
      await tester.pump();
      expect(current().image, isNot(preview));
      expect(paintedHeight(), 1024);
      await tester.runAsync(() => precacheReaderImage(current().image));
      await tester.pumpAndSettle();
      expect(paintedHeight(), 1600);
      expect(reads, [0, 1]);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
    'precache releases the listener image handle while keeping the bitmap',
    (tester) async {
      final provider = readerImageProvider(page, cacheWidth: 600);
      await tester.runAsync(() async {
        final info = await _decode(provider);
        try {
          final image = info.image;
          final handles = image.debugGetOpenHandleStackTraces()!.length;
          await precacheReaderImage(provider);
          expect(image.debugGetOpenHandleStackTraces(), hasLength(handles));
          final key = await provider.obtainKey(ImageConfiguration.empty);
          expect(
            PaintingBinding.instance.imageCache.statusForKey(key).keepAlive,
            isTrue,
          );
        } finally {
          info.dispose();
        }
      });
    },
  );

  testWidgets('Smart Fit preheats a portrait page at display width', (
    tester,
  ) async {
    final host = _PrecacheHost(page);
    final controller = ContinuousScrollController(host: host);
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.precacheOnePage(
        chapterPath: '/comic.cbz',
        pageIndex: 1,
        config: const ReaderConfig(
          mode: ReaderMode.continuous,
          fit: PageFit.smart,
        ),
        viewport: const Size(700, 900),
        devicePixelRatio: 2,
      ),
    );

    final displayed = readerImageProvider(
      host.pageBuffers[1]!,
      cacheWidth: 1400,
    );
    final key = await displayed.obtainKey(ImageConfiguration.empty);
    final cache = PaintingBinding.instance.imageCache;
    expect(cache.statusForKey(key).keepAlive, isTrue);
    expect(cache.currentSize, 1);
  });

  testWidgets(
    'continuous predecodes outside both visible edges and yields to a new drag',
    (tester) async {
      final host = _PrecacheHost(page);
      final session = ReaderSession(
        pageIndex: 5,
        chapterIndex: 0,
        chapters: const [
          Chapter(
            id: 1,
            comicId: 1,
            title: 'test',
            path: '/comic.cbz',
            sortKey: '1',
          ),
        ],
        pages: [
          for (var i = 0; i < 12; i++) PageEntry(index: i, name: '$i.png'),
        ],
        config: const ReaderConfig(
          mode: ReaderMode.continuous,
          fit: PageFit.width,
        ),
      );
      final controller = ContinuousScrollController(host: host);
      addTearDown(controller.dispose);
      final positions =
          controller.positionsListener.itemPositions
              as ValueNotifier<Iterable<ItemPosition>>;
      positions.value = const [
        ItemPosition(index: 4, itemLeadingEdge: -.1, itemTrailingEdge: .3),
        ItemPosition(index: 5, itemLeadingEdge: .3, itemTrailingEdge: .7),
        ItemPosition(index: 6, itemLeadingEdge: .7, itemTrailingEdge: 1.1),
      ];
      await tester.runAsync(
        () => controller.precacheUpcomingPages(session, epoch: 0),
      );
      expect(host.requested, [7, 3]);
      for (final index in host.requested) {
        final provider = readerImageProvider(
          host.pageBuffers[index]!,
          cacheWidth: 1400,
        );
        final status = PaintingBinding.instance.imageCache.statusForKey(
          await provider.obtainKey(ImageConfiguration.empty),
        );
        expect(status.keepAlive, isTrue);
      }

      host.requested.clear();
      host.readGate = Completer<void>();
      final warming = controller.precacheUpcomingPages(session, epoch: 0);
      expect(host.requested, [7]);
      controller.notifyDragStarted();
      host.readGate!.complete();
      await warming;
      expect(host.requested, [7]);

      host.requested.clear();
      controller.setCoverOpening(true);
      await controller.precacheUpcomingPages(session, epoch: 2);
      expect(host.requested, isEmpty);
    },
  );

  testWidgets(
    'two page halves share a resized stream and preview has its own small bitmap',
    (tester) async {
      ImageProvider<Object> resized(int width, int height) => ResizeImage(
        ReaderMemoryImage(page),
        width: width,
        height: height,
        policy: ResizeImagePolicy.fit,
      );
      final left = resized(600, 800);
      final right = resized(600, 800);
      final normal = await tester.runAsync(() => _decode(left));
      expect(normal!.image.width, 600);
      expect(normal.image.height, 800);
      normal.dispose();
      expect(
        left.resolve(ImageConfiguration.empty).completer,
        same(right.resolve(ImageConfiguration.empty).completer),
      );
      final preview = resized(240, 320);
      final small = await tester.runAsync(() => _decode(preview));
      expect(small!.image.width, 240);
      expect(small.image.height, 320);
      small.dispose();
      expect(
        await left.obtainKey(ImageConfiguration.empty),
        isNot(await preview.obtainKey(ImageConfiguration.empty)),
      );
      expect(PaintingBinding.instance.imageCache.currentSize, 2);
      await tester.pump();
    },
  );

  testWidgets('different byte instances never reuse a stale decoded page', (
    tester,
  ) async {
    final first = ResizeImage(ReaderMemoryImage(page), width: 120, height: 160);
    final replacement = ResizeImage(
      ReaderMemoryImage(Uint8List.fromList(page)),
      width: 120,
      height: 160,
    );
    final a = await tester.runAsync(() => _decode(first));
    final b = await tester.runAsync(() => _decode(replacement));
    a!.dispose();
    b!.dispose();
    expect(
      first.resolve(ImageConfiguration.empty).completer,
      isNot(same(replacement.resolve(ImageConfiguration.empty).completer)),
    );
    expect(PaintingBinding.instance.imageCache.currentSize, 2);
    await tester.pump();
  });

  testWidgets(
    'decode errors evict direct and resized keys so retry starts a fresh decode',
    (tester) async {
      final broken = _CountingImage(Uint8List.fromList([0, 1, 2]));
      for (final provider in <ImageProvider<Object>>[
        broken,
        ResizeImage(
          broken,
          width: 240,
          height: 320,
          policy: ResizeImagePolicy.fit,
        ),
      ]) {
        final before = broken.decodes;
        for (var attempt = 0; attempt < 2; attempt++) {
          await tester.runAsync(() async {
            await expectLater(_decode(provider), throwsA(isA<Exception>()));
            await Future<void>.delayed(Duration.zero);
          });
          final key = await provider.obtainKey(ImageConfiguration.empty);
          expect(PaintingBinding.instance.imageCache.containsKey(key), isFalse);
          await tester.pump();
        }
        expect(broken.decodes, before + 2);
      }
    },
  );
}

const _openingPath = '/opening.cbz';

class _PreviewSource extends Fake implements DocumentPageSource {
  final reads = <(int, DocumentPreview)>[];

  @override
  Future<Uint8List> readPreview(
    String path,
    int index, {
    DocumentPreview size = DocumentPreview.thumbnail,
  }) async {
    reads.add((index, size));
    return base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
    );
  }
}

class _OpeningController extends ReaderController {
  @override
  ReaderSession build() => const ReaderSession(
    chapters: [
      Chapter(id: 1, comicId: 1, title: '开书', path: _openingPath, sortKey: '1'),
    ],
    pages: [
      PageEntry(index: 0, name: '0.png'),
      PageEntry(index: 1, name: '1.png'),
    ],
    chapterIndex: 0,
    pageIndex: 0,
  );
}

class _PrecacheHost implements ContinuousScrollHost {
  _PrecacheHost(this.bytes);

  final Uint8List bytes;

  @override
  Future<Uint8List> readPageBytes((String, int) key) async {
    requested.add(key.$2);
    if (readGate != null) await readGate!.future;
    return pageBuffers.putIfAbsent(key.$2, () => Uint8List.fromList(bytes));
  }

  final requested = <int>[];
  final pageBuffers = <int, Uint8List>{};
  Completer<void>? readGate;
  @override
  bool get mounted => true;
  @override
  int get activeDragPointerId => -1;
  @override
  int get crossAxisCount => 1;
  @override
  Size get viewportSize => const Size(700, 900);
  @override
  double get devicePixelRatio => 2;

  @override
  Future<Size> readPageDimensions((String, int) key) async =>
      const Size(1200, 1600);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ImageInfo> _decode(ImageProvider<Object> provider) {
  final result = Completer<ImageInfo>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      stream.removeListener(listener);
      result.complete(info);
    },
    onError: (Object error, StackTrace? stack) {
      stream.removeListener(listener);
      result.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  return result.future;
}

class _CountingImage extends ReaderMemoryImage {
  _CountingImage(super.bytes);
  final _counter = _DecodeCounter();
  int get decodes => _counter.value;

  @override
  ImageStreamCompleter loadImage(
    ReaderMemoryImageKey key,
    ImageDecoderCallback decode,
  ) {
    _counter.value++;
    return super.loadImage(key, decode);
  }
}

class _DecodeCounter {
  int value = 0;
}

Uint8List _largePng() {
  const width = 1200;
  const height = 1600;
  final scanlines = Uint8List(height * (width * 3 + 1));
  for (var y = 0; y < height; y++) {
    final row = y * (width * 3 + 1);
    for (var x = 0; x < width; x++) {
      final pixel = row + 1 + x * 3;
      scanlines[pixel] = x & 255;
      scanlines[pixel + 1] = y & 255;
      scanlines[pixel + 2] = (x + y) & 255;
    }
  }
  final header = Uint8List(13);
  final headerData = ByteData.sublistView(header);
  headerData.setUint32(0, width);
  headerData.setUint32(4, height);
  header[8] = 8;
  header[9] = 2;
  final result = BytesBuilder(copy: false)
    ..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String name, List<int> content) {
    final body = Uint8List(4 + content.length)
      ..setRange(0, 4, ascii.encode(name))
      ..setRange(4, 4 + content.length, content);
    final length = Uint8List(4);
    ByteData.sublistView(length).setUint32(0, content.length);
    final checksum = Uint8List(4);
    ByteData.sublistView(checksum).setUint32(0, getCrc32(body));
    result
      ..add(length)
      ..add(body)
      ..add(checksum);
  }

  chunk('IHDR', header);
  chunk('IDAT', ZLibEncoder(level: 0).convert(scanlines));
  chunk('IEND', const []);
  return result.takeBytes();
}
