import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/online_reader.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/online/data/commons_source.dart';
import 'package:flutter_starter/features/online/data/local/keys/online_keys.dart';
import 'package:flutter_starter/features/online/data/mangadex_source.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/data/online_reader_engine.dart';
import 'package:flutter_starter/features/online/domain/online_source.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/data/services/reader_page_cache.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_cache_providers.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_navigation_panel.dart';

import 'package:flutter_starter/shared/widgets/app_artwork_button.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/image_region_decodes.dart';
import 'online_test_server.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
);
const _book = (
  site: OnlineSite.mangaDex,
  id: 'demo.zh',
  title: '夜行列车',
  subtitle: '简中',
  cover: null,
);
const _first = (id: 'one.1', title: '第一话', pages: 3);
const _second = (id: 'two.1', title: '第二话', pages: 3);

class _Source implements OnlineSource {
  _Source(this.site, this.log);
  @override
  final OnlineSite site;
  final List<String> log;
  int indexes = 0;
  bool closed = false;
  bool failOnce = false;
  bool hasUpdate = false;
  bool longCatalog = false;

  @override
  Future<OnlineResults> search(String keyword, int offset) async {
    log.add('${site.key}:$keyword:$offset');
    if (site == OnlineSite.commons) {
      throw const NetworkException(message: '单源不可用');
    }
    if (keyword == '翻页') {
      return (
        books: List.generate(
          35,
          (i) => (
            site: site,
            id: 'book$i.zh',
            title: '第 $i 本',
            subtitle: '简中',
            cover: null,
          ),
        ),
        next: offset + 35,
      );
    }
    return (books: [_book], next: null);
  }

  @override
  Future<List<OnlineChapter>> chapters(String bookId) async => [
    _first,
    _second,
    if (hasUpdate) (id: 'three.1', title: '第三话', pages: 3),
    if (longCatalog)
      for (int i = 4; i <= 40; i++)
        (id: 'chapter-$i', title: '第 $i 话', pages: 3),
  ];
  @override
  Future<OnlinePages> pages(String bookId, String chapterId) async {
    indexes++;
    if (failOnce && chapterId == _second.id) {
      failOnce = false;
      throw const NetworkException(message: '章节连接失败');
    }
    return OnlinePages(
      keys: ['rev/a', 'rev/b', 'rev/c'],
      read: (i) async => _png,
    );
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  test('MangaDex 按语言区分版本，保留组名，图片失效后重新取址', () async {
    var lookups = 0;
    final server = OnlineTestServer((uri) {
      if (uri.path == '/manga') {
        return {
          'data': [
            {
              'id': 'm',
              'attributes': {
                'title': {'zh': '列车'},
                'availableTranslatedLanguages': ['zh', 'en', 'fr'],
              },
            },
          ],
          'total': 5,
        };
      }
      if (uri.path == '/manga/m/feed') {
        return {
          'data': [
            {
              'id': 'c',
              'attributes': {
                'pages': 2,
                'chapter': '1',
                'version': 3,
                'translatedLanguage': 'zh',
              },
              'relationships': [
                {
                  'type': 'scanlation_group',
                  'attributes': {'name': '夜组'},
                },
              ],
            },
            {
              'id': 'd',
              'attributes': {'externalUrl': 'https://example.org', 'pages': 0},
            },
          ],
          'total': 2,
        };
      }
      if (uri.path == '/at-home/server/c') {
        return {
          'baseUrl': 'https://s${++lookups}.mangadex.network',
          'chapter': {
            'hash': 'hash',
            'data': ['1.png', '2.png'],
          },
        };
      }
      if (uri.host.startsWith('s1.')) return 403;
      return _png;
    });
    final source = MangaDexSource(server.http);
    addTearDown(source.close);
    final result = await source.search('列车', 0);
    expect(result.books.map((v) => v.id), ['m.zh', 'm.en']);
    expect(result.next, 1);
    expect(
      server.requests.first.queryParametersAll['availableTranslatedLanguage[]'],
      ['zh', 'zh-hk', 'en'],
    );
    final chapter = (await source.chapters('m.zh')).single;
    expect(chapter.title, contains('夜组'));
    final pages = await source.pages('m.zh', chapter.id);
    expect(pages.keys.last, 'hash/2.png');
    expect(await pages.read(1), orderedEquals(_png));
    expect(
      server.requests.last.toString(),
      'https://s2.mangadex.network/data/hash/2.png',
    );
  });

  test('「一拳」按搜索顺序分批补全扫描本，跳过无效条目并保留翻页位置', () async {
    final server = OnlineTestServer((uri) {
      final params = uri.queryParameters;
      if (params['list'] == 'search') {
        expect(params['srsearch'], '一拳 filetype:office');
        expect(params['srnamespace'], '6');
        expect(params['sroffset'], '20');
        expect(params.containsKey('iiurlwidth'), isFalse);
        return {
          'continue': {'sroffset': 40, 'continue': '-||'},
          'query': {
            'search': [
              {
                'pageid': 142654303,
                'ns': 6,
                'title': 'File:NDL817059 仏教一拳.pdf',
              },
              {'pageid': 0, 'title': 'File:bad.pdf'},
              {'pageid': 12, 'title': 'File:other.txt'},
              {'pageid': 122178090, 'title': 'File:兒童世界 1924年.pdf'},
              {'pageid': 99, 'title': 'File:画册.DjVu'},
            ],
          },
        };
      }
      expect(params['pageids'], '142654303|122178090|99');
      expect(params['iiurlwidth'], '240');
      return {
        'query': {
          'pages': [
            {
              'pageid': 122178090,
              'imageinfo': [
                {
                  'pagecount': 64,
                  'thumburl':
                      'https://thumb.wikimedia.org/page1-250px-scan.jpg',
                },
              ],
            },
            {'pageid': 99, 'imageinfo': []},
            {
              'pageid': 142654303,
              'imageinfo': [
                {'pagecount': 13, 'thumburl': 42},
              ],
            },
          ],
        },
      };
    });
    final source = CommonsSource(server.http);
    addTearDown(source.close);
    final results = await source.search('一拳', 20);
    expect(results.next, 40);
    expect(results.books.map((b) => b.title), [
      'NDL817059 仏教一拳',
      '兒童世界 1924年',
      '画册',
    ]);
    expect(results.books.first.cover, isNull);
    expect(results.books[1].cover?.host, 'thumb.wikimedia.org');
    expect(results.books[1].subtitle, 'PDF · 64 页');
    expect(results.books.last.subtitle, 'DJVU');
    expect(server.requests, hasLength(2));
  });

  test('获取封面时返回网页或接口错误，仍能看到书目并打开目录', () async {
    for (final failure in <Object>[
      Uint8List.fromList(utf8.encode('<html>blocked</html>')),
      {
        'error': {'code': 'internal_api_error'},
      },
      502,
    ]) {
      final server = OnlineTestServer((uri) {
        final params = uri.queryParameters;
        if (params['list'] == 'search') {
          return {
            'query': {
              'search': [
                {'pageid': 8, 'title': 'File:测试.pdf'},
              ],
            },
          };
        }
        if (params.containsKey('iiurlwidth')) return failure;
        return {
          'query': {
            'pages': [
              {
                'pageid': 8,
                'imageinfo': [
                  {'pagecount': 7, 'sha1': 'v1'},
                ],
              },
            ],
          },
        };
      });
      final source = CommonsSource(server.http);
      addTearDown(source.close);
      final book = (await source.search('测试', 0)).books.single;
      expect(book.cover, isNull);
      expect((await source.chapters(book.id)).single.pages, 7);
    }
  });

  test('无匹配不补查，限流和网页响应不误判为空结果或泄露响应正文', () async {
    final server = OnlineTestServer(
      (uri) => {
        'query': {'search': []},
      },
    );
    final source = CommonsSource(server.http);
    addTearDown(source.close);
    expect((await source.search('一拳', 0)).books, isEmpty);
    expect(server.requests, hasLength(1));
    for (final (response, hint) in <(Object, String)>[
      (
        {
          'error': {'code': 'ratelimited', 'info': 'private'},
        },
        '频繁',
      ),
      (Uint8List.fromList(utf8.encode('<html>private</html>')), '网页'),
      ({'info': 'private'}, '搜索结果'),
    ]) {
      final broken = CommonsSource(OnlineTestServer((_) => response).http);
      addTearDown(broken.close);
      await expectLater(
        broken.search('一拳', 0),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            '提示',
            allOf(contains(hint), isNot(contains('private'))),
          ),
        ),
      );
    }
  });

  test('共享资源只请求目标页，版本替换后不展示新图', () async {
    var version = 'old';
    final server = OnlineTestServer((uri) {
      if (uri.host == 'thumb.wikimedia.org') return _png;
      if (uri.queryParameters['list'] == 'search') {
        return {
          'query': {
            'search': [
              {'pageid': 123, 'title': 'File:画集.djvu'},
            ],
          },
        };
      }
      return {
        'query': {
          'pages': [
            {
              'pageid': 123,
              'title': 'File:画集.djvu',
              'index': 1,
              'imageinfo': [
                {
                  'pagecount': 35,
                  'sha1': version,
                  'thumburl':
                      'https://thumb.wikimedia.org/wikipedia/commons/thumb/a/ab/scan.djvu/page3-960px-scan.djvu.jpg?utm_source=commons.wikimedia.org',
                },
              ],
            },
          ],
        },
      };
    });
    final source = CommonsSource(server.http);
    addTearDown(source.close);
    final book = (await source.search('画集', 0)).books.single;
    final chapter = (await source.chapters(book.id)).single;
    final pages = await source.pages(book.id, chapter.id);
    expect(pages.keys, hasLength(35));
    expect(await pages.read(2), orderedEquals(_png));
    expect(server.requests[4].queryParameters['iiurlparam'], 'page3-1280px');
    version = 'new';
    await expectLater(pages.read(3), throwsA(isA<ParseException>()));
    expect(
      server.requests.where((v) => v.host == 'thumb.wikimedia.org'),
      hasLength(1),
    );
  });

  test('拒绝非来源地址、重定向、HTML 假图片与已关闭请求', () async {
    final server = OnlineTestServer(
      (uri) => uri.path == '/redirect' ? 302 : 'blocked',
    );
    final http = server.http;
    for (final u in [
      'http://api.mangadex.org',
      'https://localhost/',
      'https://api.mangadex.org.invalid',
      'https://thumb.wikimedia.org.invalid/page.jpg',
    ]) {
      await expectLater(
        http.image(Uri.parse(u)),
        throwsA(isA<ServerException>()),
      );
    }
    expect(server.requests, isEmpty);
    await expectLater(
      http.image(Uri.https('uploads.mangadex.org', '/redirect')),
      throwsA(isA<ServerException>()),
    );
    await expectLater(
      http.image(Uri.https('uploads.mangadex.org', '/bad')),
      throwsA(isA<ParseException>()),
    );
    http.close();
    await expectLater(
      http.image(Uri.https('uploads.mangadex.org', '/closed')),
      throwsA(isA<NetworkException>()),
    );
    expect(server.requests, hasLength(2));
  });

  test('在线阅读器合并并发索引，拒绝混用来源，退出释放网络', () async {
    final source = _Source(_book.site, []);
    final db = OnlineDatabase.inMemory();
    addTearDown(db.close);
    final engine = OnlineReaderEngine(
      source,
      verifyPages: OnlineLibrary(db).verifyPages,
    );
    final path = onlineChapterPath(_book, _first);
    final pages = await Future.wait([
      engine.getPages(path),
      engine.getPages(path),
    ]);
    expect(pages.first, same(pages.last));
    expect(pages.first.first.versioned, isTrue);
    expect(await engine.readPage(path, 1), orderedEquals(_png));
    expect(source.indexes, 1);
    await expectLater(
      engine.getPages('online://commons/demo/one'),
      throwsFormatException,
    );
    await expectLater(engine.readPage(path, 3), throwsRangeError);
    await engine.dispose();
    expect(source.closed, isTrue);
    await expectLater(engine.getPages(path), throwsStateError);
  });

  test('重排保留章节 ID 与锚点，旧版暂缺不串进度，重复章节回滚', () async {
    final db = OnlineDatabase.inMemory();
    addTearDown(db.close);
    final store = OnlineLibrary(db);
    final a = await store.open(_book, [_first, _second], _second);
    await store.saveProgress(
      ReadingProgress(
        comicId: a.comicId,
        chapterId: a.chapterId,
        page: 1,
        pageFraction: .25,
      ),
    );
    final b = await store.open(_book, [_second, _first], _second);
    expect(a, b);
    expect((await store.getProgress(b.comicId))!.pageFraction, .25);
    expect((await store.history().first).single.page, 1);
    const updated = (id: 'two.2', title: '第二话', pages: 3);
    final c = await store.open(_book, [_first, updated], updated);
    expect(c.chapterId, isNot(a.chapterId));
    expect(
      (await store.getChapters(c.comicId)).map((ch) => ch.id),
      isNot(contains(a.chapterId)),
    );
    expect(
      (await store.position(_book))!.chapterPath,
      onlineChapterPath(_book, _second),
    );
    expect(await store.open(_book, [_second], _second), a);
    await expectLater(
      store.open(_book, [_first, _first], _first),
      throwsFormatException,
    );
    expect((await store.getChapters(c.comicId)).single.id, a.chapterId);
    final other = await store.open(
      (
        site: OnlineSite.commons,
        id: _book.id,
        title: _book.title,
        subtitle: '',
        cover: null,
      ),
      [_first],
      _first,
    );
    expect(other.comicId, isNot(a.comicId));
    expect(await db.select(db.syncEvents).get(), isEmpty);
    expect(await db.select(db.fileReferences).get(), isEmpty);
  });

  test('重新打开磁盘书库后可追溯进度，原章节换页拒绝沿用旧书签坐标', () async {
    final dir = await Directory.systemTemp.createTemp('online-persistence-');
    addTearDown(() => dir.delete(recursive: true));
    final db = OnlineDatabase(dir);
    final library = OnlineLibrary(db);
    final ids = await library.open(_book, [_first], _first);
    final path = onlineChapterPath(_book, _first);
    await library.verifyPages(path, ['a', 'b', 'c']);
    await library.saveProgress(
      ReadingProgress(comicId: ids.comicId, chapterId: ids.chapterId, page: 2),
    );
    await db.close();
    final restored = OnlineLibrary(OnlineDatabase(dir));
    addTearDown(restored.database.close);
    expect((await restored.position(_book))?.page, 2);
    expect((await restored.history().first).single.book.subtitle, '简中');
    await restored.verifyPages(path, ['a', 'b', 'c']);
    await expectLater(
      restored.verifyPages(path, ['a', 'c', 'b']),
      throwsA(isA<ParseException>()),
    );
    await restored.verifyPages(path, ['a', 'b', 'c']);
  });

  testWidgets('在线分源预览随窗口重排，保留输入和来源，不重复联网', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    final db = OnlineDatabase.inMemory();
    final requests = <String>[];
    final container = ProviderContainer(
      overrides: [
        onlineLibraryProvider.overrideWithValue(OnlineLibrary(db)),
        managedStorageBaseDirProvider.overrideWithValue(Directory.systemTemp),
        onlineSourceFactoryProvider.overrideWithValue(
          (site) => _Source(site, requests),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final router = container.read(goRouterProvider)..go(AppRoutes.online);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.dark(),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: withForuiTheme(context, child),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final input = find.byType(EditableText);
    await tester.enterText(input, '翻页');
    await tester.tap(find.byIcon(AppIcons.filter));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MangaDex').last);
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(requests, ['mangadex:翻页:0']);
    await tester.tap(find.text('全部来源'));
    await tester.pumpAndSettle();
    final preview = find.byType(AppArtworkButton);
    expect(preview, findsNWidgets(2));
    expect(find.text('查看全部'), findsOneWidget);
    final beforeResize = List.of(requests);
    tester.view.physicalSize = const Size(1120, 760);
    await tester.pumpAndSettle();
    expect(preview.evaluate().length, greaterThan(2));
    expect(tester.widget<EditableText>(input).controller.text, '翻页');
    expect(requests, beforeResize);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  for (final width in [390.0, 1120.0]) {
    Future<void> runOnline(
      WidgetTester tester, {
      required bool downloads,
    }) async {
      tester.binding.defaultBinaryMessenger.setMockMessageHandler(
        'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
        (_) async => null,
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorage(await SharedPreferences.getInstance());
      final dir = Directory.systemTemp.createTempSync('online-reader-');
      final db = OnlineDatabase.inMemory();
      final local = AppDatabase.forTesting(NativeDatabase.memory());
      final config = ReaderConfigLocalDataSource(local);
      await config.save(const ReaderConfig(mode: ReaderMode.single));
      final log = <String>[];
      var updated = false;
      var sourceCalls = 0;
      final container = ProviderContainer(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          managedStorageBaseDirProvider.overrideWithValue(dir),
          appDatabaseProvider.overrideWithValue(local),
          readerConfigLocalProvider.overrideWithValue(config),
          readerPageCacheProvider.overrideWith((ref) {
            final cache = ReaderPageCache(
              directory: dir,
              memoryBytes: 1 << 20,
              diskBytes: 0,
            );
            ref.onDispose(cache.dispose);
            return cache;
          }),
          onlineLibraryProvider.overrideWithValue(OnlineLibrary(db)),
          onlineSourceFactoryProvider.overrideWithValue((site) {
            sourceCalls++;
            return _Source(site, log)
              ..longCatalog = !downloads && width > 500
              ..failOnce = (width < 500)
              ..hasUpdate = updated;
          }),
        ],
      );
      final router = container.read(goRouterProvider)..go(AppRoutes.online);
      Future<void> pump() async {
        for (int i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 70));
        }
      }

      Future<void> checkCoverFlight({
        bool checkColdOpen = false,
        bool closing = false,
        double? sourceY,
      }) async {
        final cover = find.byKey(const ValueKey('reader-cover-opening'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));
        await tester.pump(const Duration(milliseconds: 70));
        expect(cover, findsOneWidget);
        if (sourceY != null) {
          final top = tester.getTopLeft(cover).dy;
          expect(top, inInclusiveRange(0, sourceY));
        }
        final widthBefore = tester.getSize(cover).width;
        await tester.pump(const Duration(milliseconds: 70));
        expect(
          tester.getSize(cover).width,
          closing ? lessThan(widthBefore) : greaterThan(widthBefore),
        );
        if (checkColdOpen) {
          final scope = container.read(
            onlineReaderScopeProvider((site: _book.site, offline: false)),
          );
          final page = tester.widget<PageImage>(
            find.byType(PageImage, skipOffstage: false),
          );
          expect(page.pageIndex, 0);
          expect(
            scope.exists(pageBytesProvider((page.chapterPath, 1))),
            isFalse,
          );
        }
        await pump();
        if (checkColdOpen) {
          expect(
            find.byWidgetPredicate(
              (w) => w is PageImage && w.pageIndex == 1,
              skipOffstage: false,
            ),
            findsOneWidget,
          );
        }
        expect(cover, findsNothing);
      }

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
              builder: withForuiTheme,
            ),
          ),
        );
        await pump();
        expect(log, isEmpty);
        if (width > 500 && !downloads) {
          await tester.enterText(find.byType(EditableText), '翻页');
          await tester.tap(find.text('搜索'));
          await pump();
          await tester.tap(find.text('查看全部'));
          await pump();
          expect(log.where((e) => e.startsWith('mangadex:')), [
            'mangadex:翻页:0',
          ]);
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -4000),
          );
          await pump();
          expect(log.where((e) => e.startsWith('mangadex:')), [
            'mangadex:翻页:0',
            'mangadex:翻页:35',
          ]);
          expect(find.text('本批没有新版本，继续查找'), findsOneWidget);
          await tester.tap(find.text('全部来源'));
          await pump();
          log.clear();
        }
        await tester.enterText(find.byType(EditableText), '夜行');
        await tester.pump();
        expect(log, isEmpty);
        await tester.tap(find.text('搜索'));
        await pump();
        expect(log, unorderedEquals(['mangadex:夜行:0', 'commons:夜行:0']));
        expect(find.text('单源不可用'), findsOneWidget);
        expect(find.byIcon(AppIcons.close), findsOneWidget);
        expect(find.byTooltip('清除搜索'), findsOneWidget);
        if (!downloads) {
          await tester.enterText(find.byType(EditableText), '');
          await pump();
          expect(find.text('最近在线阅读'), findsOneWidget);
          expect(find.text(_book.title), findsNothing);
          expect(find.byIcon(AppIcons.close), findsNothing);
          expect(log, hasLength(2));
          await tester.enterText(find.byType(EditableText), '夜行');
          await tester.tap(find.text('搜索'));
          await pump();
        }
        await tester.tap(find.text(_book.title));
        await pump();
        if (downloads) {
          Future<void> tap(String label) async {
            await tester.tap(find.text(label));
            await pump();
          }

          Future<void> waitFor(bool Function() ready) async {
            for (int i = 0; i < 150 && !ready(); i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 8)),
              );
              await tester.pump(const Duration(milliseconds: 30));
            }
            await pump();
            expect(ready(), isTrue);
          }

          await tap('加入追更');
          expect(find.text('已追更'), findsOneWidget);
          router.pop();
          await pump();
          await tester.tap(find.byTooltip('清除搜索'));
          await pump();
          final followKey = OnlineKeys.following + onlineBookPath(_book);
          final record =
              jsonDecode((await db.appSettingDao.get(followKey))!) as Map;
          record['checked'] = 0;
          await db.appSettingDao.set(followKey, jsonEncode(record));
          final beforeCheck = sourceCalls;
          await tap('我的追更');
          expect(sourceCalls, beforeCheck);
          await tap('进入时自动检查更新');
          expect(
            await container.read(onlineShelfProvider).autoCheckEnabled(),
            isTrue,
          );
          expect(sourceCalls, beforeCheck);
          updated = true;
          await tap('已下载');
          await tap('我的追更');
          expect(sourceCalls, beforeCheck + 1);
          expect(find.text('1 个更新'), findsOneWidget);
          await tap('已下载');
          await tap('我的追更');
          expect(sourceCalls, beforeCheck + 1);
          await tap('检查更新');
          expect(sourceCalls, beforeCheck + 2);
          expect(find.text('1 个更新'), findsOneWidget);
          await tap(_book.title);
          expect(find.text('第三话'), findsOneWidget);
          await tap('清除更新提示');
          expect(find.text('1 个更新'), findsNothing);
          await tester.tap(find.byTooltip('下载 第一话'));
          await pump();
          await tap('开始下载');
          await waitFor(() => find.text('下载完成').evaluate().isNotEmpty);
          expect(find.text('只看已下载 · 1 章'), findsOneWidget);
          await tap('关闭');
          const alternate = (
            site: OnlineSite.commons,
            id: 'alt',
            title: '另一个版本',
            subtitle: '',
            cover: null,
          );
          final lib = container.read(onlineLibraryProvider);
          final origin = await lib.open(alternate, [_second], _second);
          final marks = BookmarkLocalStore(db);
          await marks.save(
            Bookmark(
              id: 1,
              comicId: origin.comicId,
              chapterId: origin.chapterId,
              page: 1,
              note: '副本之间',
            ),
          );
          await tester.runAsync(
            () => container
                .read(offlineChaptersProvider)
                .download(
                  alternate,
                  _second,
                  0,
                  _Source(alternate.site, []),
                  cancelled: () => false,
                  progress: (_, _) {},
                ),
          );
          container.invalidate(offlineListProvider);
          await pump();
          await tap('只看已下载 · 1 章');
          await tester.tap(find.byTooltip('匹配跨源书签 第一话'));
          await waitFor(() => find.text('复制书签').evaluate().isNotEmpty);
          await tap('取消');
          expect(await lib.bookmarkChapter(_book, _first), isNull);
          await tester.tap(find.byTooltip('匹配跨源书签 第一话'));
          await waitFor(() => find.text('复制书签').evaluate().isNotEmpty);
          await tap('复制书签');
          await waitFor(() => find.text('已复制 1 条书签').evaluate().isNotEmpty);
          final destination = (await lib.bookmarkChapter(_book, _first))!;
          expect(
            (await marks.getAt(destination.comicId, destination.id, 1))?.note,
            '副本之间',
          );
          final copies = await container.read(offlineChaptersProvider).list();
          await tester.runAsync(
            () => container
                .read(offlineChaptersProvider)
                .remove(copies[onlineChapterPath(alternate, _second)]!),
          );
          container.invalidate(offlineListProvider);
          await pump();
          expect(find.text('MangaDex · 离线阅读'), findsOneWidget);
          router.pop();
          await pump();
          await tap('已追更');
          router.pop();
          await pump();
          expect(find.text('检查更新'), findsNothing);
          final before = sourceCalls;
          await tap('已下载');
          await tap(_book.title);
          expect(find.text('第一话'), findsOneWidget);
          expect(find.text('第二话'), findsNothing);
          await tester.tap(find.text('开始阅读'));
          await checkCoverFlight();
          final scope = container.read(
            onlineReaderScopeProvider((site: _book.site, offline: true)),
          );
          await waitFor(
            () => scope.read(readerControllerProvider).pages.length == 3,
          );
          expect(
            scope.read(readerControllerProvider).currentChapter?.title,
            '第一话',
          );
          router.pop();
          await pump();
          await tester.tap(find.byTooltip('移除下载 第一话'));
          await pump();
          await tap('移除副本');
          await waitFor(() => find.text('暂无完整的离线章节').evaluate().isNotEmpty);
          expect(sourceCalls, before);
          router.pop();
          await pump();
          router.push(AppRoutes.onlineTitle, extra: _book);
          await pump();
          await tap('批量下载');
          await tap('全选');
          await tap('第二话');
          await tap('下载 2 章');
          await tap('开始下载');
          await waitFor(() => find.text('下载完成').evaluate().isNotEmpty);
          expect(find.text('只看已下载 · 2 章'), findsOneWidget);
          expect(
            (await container.read(offlineChaptersProvider).list()).values.map(
              (c) => c.order,
            ),
            unorderedEquals([0, 2]),
          );
          await tap('关闭');
          await tap('批量下载');
          await tap('全选');
          expect(find.text('下载 1 章'), findsOneWidget);
          await tap('取消');
          expect(await local.comicDao.getAll(), isEmpty);
          expect(await db.select(db.syncEvents).get(), isEmpty);
          return;
        }
        await tester.tap(find.text(_second.title));
        await checkCoverFlight(checkColdOpen: width > 500);
        expect(find.byType(ReaderPage), findsOneWidget);
        if (width < 500) {
          expect(find.text('章节连接失败'), findsOneWidget);
          await tester.tap(find.text('重试'));
          await pump();
        }
        final scope = container.read(
          onlineReaderScopeProvider((site: _book.site, offline: false)),
        );
        final controller = scope.read(readerControllerProvider.notifier);
        final session = scope.read(readerControllerProvider);
        expect(session.error, isNull);
        expect(session.loading, isFalse);
        expect(session.currentChapter?.title, _second.title);
        expect(session.pages, hasLength(3));
        expect(session.config.mode, ReaderMode.single);
        controller.toggleMenu();
        await pump();
        await tester.tap(find.byTooltip('目录与页面总览'));
        await pump();
        expect(find.byType(ReaderNavigationPanel), findsOneWidget);
        router.pop();
        await pump();
        await controller.jumpToChapter(0);
        controller.setPage(1);
        await pump();
        final first = scope.read(readerControllerProvider).currentChapter!;
        await scope
            .read(bookmarkRepositoryProvider)
            .save(
              Bookmark(
                id: 0,
                comicId: first.comicId,
                chapterId: first.id,
                page: 1,
              ),
            );
        router.pop();
        await checkCoverFlight(closing: true);
        expect(find.text('继续阅读'), findsOneWidget);
        expect(
          (await db.readingProgressDao.getByComic(first.comicId))!.page,
          1,
        );
        await tester.tap(find.text('继续阅读'));
        await checkCoverFlight();
        final resumed = container
            .read(onlineReaderScopeProvider((site: _book.site, offline: false)))
            .read(readerControllerProvider);
        expect(resumed.currentChapter?.id, first.id);
        expect(resumed.pageIndex, 1);
        expect(resumed.favoritePages, contains((first.path, 1)));
        expect(await local.comicDao.getAll(), isEmpty);
        expect(await local.select(local.readingProgresses).get(), isEmpty);
        expect(await db.select(db.syncEvents).get(), isEmpty);
        router.pop();
        await pump();
        if (width > 500) {
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, -4000),
          );
          await pump();
          final last = find.text('第 40 话');
          final sourceY = tester.getCenter(last).dy;
          await tester.tap(last);
          await checkCoverFlight(sourceY: sourceY);
          router.pop();
          await checkCoverFlight(closing: true, sourceY: sourceY);
          expect(tester.getCenter(last).dy, closeTo(sourceY, 1));
        }
      } finally {
        await unmountImagePreviews(tester);
        container.dispose();
        await pump();
        await local.close();
        await db.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    }

    testWidgets(
      '在线搜索、跨章、目录、书签和续读独立于本地书库 $width',
      (tester) => runOnline(tester, downloads: false),
    );
    testWidgets(
      '追更、更新提示、下载、取消追更与纯离线阅读 $width',
      (tester) => runOnline(tester, downloads: true),
    );
  }
}
