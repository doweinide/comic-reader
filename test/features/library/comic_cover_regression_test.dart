import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/error/failures.dart';
import 'package:flutter_starter/core/result/result.dart';
import 'package:flutter_starter/features/library/data/services/thumbnail_service_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/repositories/chapter_repository.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:image/image.dart' as img;

final _widePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
);
final _portraitPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
);

class _CoverCatalog implements ComicRepository, ChapterRepository {
  _CoverCatalog(List<(Comic, Chapter)> entries)
    : books = {for (final (book, _) in entries) book.id: book},
      chapters = {for (final (_, chapter) in entries) chapter.comicId: chapter};

  final Map<int, Comic> books;
  final Map<int, Chapter> chapters;
  var catalogReads = 0;
  final individualReads = <int>[];
  final chapterReads = <int>[];
  Future<Result<List<Comic>>> Function()? readCatalog;

  @override
  Future<Result<List<Comic>>> getComics({
    String? search,
    ComicSort sort = ComicSort.title,
  }) async {
    catalogReads++;
    return readCatalog == null
        ? Success(books.values.toList())
        : await readCatalog!();
  }

  @override
  Future<Result<Comic?>> getComic(int id) async {
    individualReads.add(id);
    return Success(books[id]);
  }

  @override
  Future<Result<List<Chapter>>> getChapters(int comicId) async {
    chapterReads.add(comicId);
    return Success([?chapters[comicId]]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 50; attempt++) {
    if (ready()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(ready(), isTrue, reason: '封面异步查询或解码超时');
}

Size? _paintedCoverSize(WidgetTester tester) {
  final images = tester.widgetList<RawImage>(find.byType(RawImage));
  final image = images.firstOrNull?.image;
  return image == null
      ? null
      : Size(image.width.toDouble(), image.height.toDouble());
}

void main() {
  test('目录失败后可重试，缺失封面按最新来源单本重试，切库后重新检查', () async {
    final dir = Directory.systemTemp.createTempSync('cover_session');
    addTearDown(() => dir.deleteSync(recursive: true));
    Comic comic(int id, String name) => Comic(
      id: id,
      title: name,
      sortKey: name,
      sourcePath: dir.path,
      coverPath: '${dir.path}/$name.png',
    );
    Chapter chapter(int id) => Chapter(
      id: id,
      comicId: id,
      title: '1',
      path: '${dir.path}/missing-chapter-$id',
      sortKey: '1',
    );
    final missing = comic(1, 'missing');
    final good = comic(2, 'good');
    final removed = comic(3, 'removed');
    await File(good.coverPath!).writeAsBytes(_widePng);
    final service = ThumbnailServiceImpl(directory: dir);
    final book = _CoverCatalog([
      (missing, chapter(1)),
      (good, chapter(2)),
      (removed, chapter(3)),
    ]);
    ProviderContainer openLibrary() => ProviderContainer(
      overrides: [
        comicRepositoryProvider.overrideWithValue(book),
        chapterRepositoryProvider.overrideWithValue(book),
        thumbnailServiceProvider.overrideWithValue(service),
      ],
    );
    final first = openLibrary();
    addTearDown(first.dispose);
    book.readCatalog = () async => const FailureResult(CacheFailure());
    await first.read(ensureMissingThumbnailsProvider.future);
    await first.pump();
    book.readCatalog = null;
    await first.read(ensureMissingThumbnailsProvider.future);
    await first.pump();
    expect(book.chapterReads, [1, 2, 3]);
    expect(await service.exists(1), isFalse);
    expect(await service.exists(2), isTrue);

    // The source was relinked since the failure. Reusing the old Comic
    // would look for the missing file and fail again.
    final restored = comic(1, 'restored');
    book.books[1] = restored;
    book.books.remove(removed.id);
    await File(restored.coverPath!).writeAsBytes(_portraitPng);
    await first.read(ensureMissingThumbnailsProvider.future);
    await first.pump();
    await first.read(ensureMissingThumbnailsProvider.future);
    expect(await service.exists(1), isTrue);
    expect(book.catalogReads, 2);
    expect(book.chapterReads, [1, 2, 3, 1]);
    expect(book.individualReads, [1, 3]);

    final second = openLibrary();
    addTearDown(second.dispose);
    await second.read(ensureMissingThumbnailsProvider.future);
    expect(book.catalogReads, 3);
    expect(book.chapterReads, [1, 2, 3, 1]);

    final pending = Completer<Result<List<Comic>>>();
    book.readCatalog = () => pending.future;
    final closing = openLibrary();
    final repair = closing.read(ensureMissingThumbnailsProvider.future);
    closing.dispose();
    pending.complete(Success([removed]));
    await repair;
    expect(book.chapterReads, [1, 2, 3, 1]);
  });

  test('文件夹导入合并上次失败项，只检查相关书籍，不再读取全库', () async {
    final dir = await Directory.systemTemp.createTemp('cover_import_retry');
    addTearDown(() => dir.delete(recursive: true));
    final service = ThumbnailServiceImpl(directory: dir);
    final catalog = _CoverCatalog([]);
    void addBook(int id) {
      catalog.books[id] = Comic(
        id: id,
        title: '书$id',
        sortKey: '$id',
        sourcePath: '${dir.path}/$id',
        coverPath: '${dir.path}/page-$id.png',
      );
      catalog.chapters[id] = Chapter(
        id: id,
        comicId: id,
        title: '首页',
        sortKey: '1',
        path: '${dir.path}/$id',
      );
    }

    addBook(1);
    addBook(2);
    await File(catalog.books[1]!.coverPath!).writeAsBytes(_widePng);
    final container = ProviderContainer(
      overrides: [
        comicRepositoryProvider.overrideWithValue(catalog),
        chapterRepositoryProvider.overrideWithValue(catalog),
        thumbnailServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    final queue = Provider(
      (ref) =>
          (Set<int> ids) => queueImportedThumbnails(ref, ids),
    );
    await container.read(ensureMissingThumbnailsProvider.future);
    await container.pump();
    expect(await service.exists(2), isFalse);
    addBook(3);
    for (final id in [2, 3]) {
      await File(catalog.books[id]!.coverPath!).writeAsBytes(_portraitPng);
    }
    container.read(queue)({3});
    await container.read(ensureMissingThumbnailsProvider.future);
    expect(catalog.catalogReads, 1);
    expect(catalog.individualReads, [2, 3]);
    expect(catalog.chapterReads, [1, 2, 2, 3]);
    expect(await service.exists(2), isTrue);
    expect(await service.exists(3), isTrue);
  });

  test('缩略图文件丢失后不再报告已缓存', () async {
    final dir = Directory.systemTemp.createTempSync('cover_disk');
    addTearDown(() => dir.deleteSync(recursive: true));
    final thumbnails = ThumbnailServiceImpl(directory: dir);
    final file = File(await thumbnails.pathFor(1))..writeAsBytesSync(_widePng);
    expect(await thumbnails.exists(1), isTrue);
    file.deleteSync();
    expect(await thumbnails.exists(1), isFalse);
  });

  testWidgets('返回书架时重新读取此前不存在的封面', (tester) async {
    final dir = Directory.systemTemp.createTempSync('cover_reentry');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = ThumbnailServiceImpl(directory: dir);
    final file = await tester.runAsync(
      () async => File(await service.pathFor(1)),
    );
    final container = ProviderContainer(
      overrides: [
        thumbnailServiceProvider.overrideWithValue(service),
        missingComicSourcesProvider.overrideWith(
          (ref) => Stream.value(<int>{}),
        ),
      ],
    );
    addTearDown(container.dispose);
    Widget page(bool visible) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: visible
            ? const SizedBox(
                width: 120,
                height: 180,
                child: ComicCover(comicId: 1),
              )
            : const SizedBox(),
      ),
    );
    await tester.pumpWidget(page(true));
    await _pumpUntil(
      tester,
      () => container.read(comicThumbnailProvider(1)).hasValue,
    );
    expect(find.byType(Image), findsNothing);
    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    file!.writeAsBytesSync(_widePng);
    await tester.pumpWidget(page(true));
    await _pumpUntil(
      tester,
      () => _paintedCoverSize(tester) == const Size(4, 2),
    );
    await tester.pumpWidget(page(false));
  });

  testWidgets('优先等缩略图，缩略图不可用时回退到原图', (tester) async {
    final dir = Directory.systemTemp.createTempSync('cover_priority');
    addTearDown(() => dir.deleteSync(recursive: true));
    final original = File('${dir.path}/original.png')
      ..writeAsBytesSync(_portraitPng);
    final thumbnail = File('${dir.path}/1.png')..writeAsBytesSync(_widePng);
    final container = ProviderContainer(
      overrides: [
        thumbnailServiceProvider.overrideWithValue(
          ThumbnailServiceImpl(directory: dir),
        ),
        missingComicSourcesProvider.overrideWith((ref) => Stream.value({})),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Center(
            child: SizedBox(
              width: 120,
              height: 180,
              child: ComicCover(comicId: 1, coverPath: original.path),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(Image), findsNothing);
    await _pumpUntil(
      tester,
      () => _paintedCoverSize(tester) == const Size(4, 2),
    );
    expect(
      PaintingBinding.instance.imageCache.containsKey(FileImage(original)),
      isFalse,
    );

    thumbnail.deleteSync();
    container.invalidate(comicThumbnailProvider(1));
    await tester.pump();
    await _pumpUntil(
      tester,
      () => _paintedCoverSize(tester) == const Size(4, 6),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('原封面按卡片物理尺寸解码，保留细密网点灰阶', (tester) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    final dir = Directory.systemTemp.createTempSync('cover_original_preview');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = img.Image(width: 1024, height: 1536, numChannels: 3);
    for (final pixel in source) {
      final tone = (pixel.x + pixel.y).isEven ? 0 : 255;
      pixel.setRgb(tone, tone, tone);
    }
    final file = File('${dir.path}/screen_tone.png')
      ..writeAsBytesSync(img.encodePng(source));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 48,
              child: ComicCover(coverPath: file.path),
            ),
          ),
        ),
      ),
    );
    await _pumpUntil(tester, () => _paintedCoverSize(tester) != null);
    final bitmap = tester.widget<RawImage>(find.byType(RawImage)).image!;
    expect((bitmap.width, bitmap.height), (96, 96));
    final rgba = await tester.runAsync(() => bitmap.toByteData());
    expect(rgba!.getUint8(4 * (48 * 96 + 48)), closeTo(128, 4));
    expect(
      PaintingBinding.instance.imageCache.containsKey(FileImage(file)),
      isFalse,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('强制更新后可见封面使用新位图而不保留同路径旧缓存', (tester) async {
    final dir = Directory.systemTemp.createTempSync('cover_refresh');
    addTearDown(() => dir.deleteSync(recursive: true));
    final original = File('${dir.path}/source.png');
    original.writeAsBytesSync(_widePng);
    final service = ThumbnailServiceImpl(directory: dir);
    final comic = Comic(
      id: 1,
      title: 'T',
      sortKey: 'T',
      sourcePath: original.path,
      coverPath: original.path,
    );
    expect(
      await tester.runAsync(() => service.generate(comic, null, force: true)),
      isTrue,
    );
    final container = ProviderContainer(
      overrides: [
        thumbnailServiceProvider.overrideWithValue(service),
        missingComicSourcesProvider.overrideWith(
          (ref) => Stream.value(<int>{}),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: SizedBox(
            width: 120,
            height: 180,
            child: ComicCover(comicId: 1),
          ),
        ),
      ),
    );
    await _pumpUntil(
      tester,
      () => _paintedCoverSize(tester) == const Size(4, 2),
    );
    original.writeAsBytesSync(_portraitPng);
    expect(
      await tester.runAsync(() => service.generate(comic, null, force: true)),
      isTrue,
    );
    container.invalidate(comicThumbnailProvider(1));
    await tester.pump();
    await _pumpUntil(
      tester,
      () => _paintedCoverSize(tester) == const Size(4, 6),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('从 CBZ 首页重建旧封面，缩小细密网点时保留灰阶和粗线', (tester) async {
    final dir = Directory.systemTemp.createTempSync('cover_antialias');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = ThumbnailServiceImpl(directory: dir);
    final bytes = img.Image(width: 1537, height: 2049, numChannels: 3);
    for (final pixel in bytes) {
      final dark = pixel.y < 128 || (pixel.x % 4 < 2 && pixel.y % 4 < 2);
      final tone = dark ? 0 : 255;
      pixel.setRgb(tone, tone, tone);
    }
    final png = img.encodePng(bytes);
    final archive = Archive()
      ..addFile(ArchiveFile('1.png', png.length, png))
      ..addFile(ArchiveFile('2.png', _portraitPng.length, _portraitPng));
    final cbz = File('${dir.path}/test.cbz');
    final comic = Comic(
      id: 1,
      title: '网点',
      sortKey: '网点',
      sourcePath: cbz.path,
    );
    final chapter = Chapter(
      id: 1,
      comicId: comic.id,
      title: '第 1 章',
      path: cbz.path,
      sortKey: '1',
    );
    final legacy = File('${dir.path}/1.png')..writeAsBytesSync(_widePng);
    final existingBook = _CoverCatalog([(comic, chapter)]);
    final container = ProviderContainer(
      overrides: [
        comicRepositoryProvider.overrideWithValue(existingBook),
        chapterRepositoryProvider.overrideWithValue(existingBook),
        thumbnailServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    final thumbnail = comicThumbnailProvider(comic.id);
    await tester.runAsync(() async {
      final subscription = container.listen(thumbnail, (_, _) {});
      addTearDown(subscription.close);
      expect(await service.exists(comic.id), isFalse);
      expect((await container.read(thumbnail.future))?.path, legacy.path);
      expect(await service.generate(comic, chapter), isFalse);
      expect(await legacy.readAsBytes(), _widePng);

      await cbz.writeAsBytes(ZipEncoder().encode(archive));
      await container.read(ensureMissingThumbnailsProvider.future);
      expect(await service.exists(comic.id), isTrue);
      expect(await legacy.exists(), isFalse);
      final cached = (await container.read(thumbnail.future))!;
      expect(cached.path, isNot(legacy.path));
      final result = img.decodePng(await File(cached.path).readAsBytes())!;
      expect(result.width, 320);
      expect(result.height, closeTo(320 * bytes.height / bytes.width, 1));
      expect(result.getPixel(150, 10).r, 0);
      for (var y = 64; y < result.height - 8; y += 7) {
        for (var x = 8; x < result.width - 8; x += 7) {
          expect(
            result.getPixel(x, y).r,
            closeTo(255 * 3 / 4, 4),
            reason: '网点灰阶在 ($x, $y) 应保持均匀',
          );
        }
      }
    });
  });
}
