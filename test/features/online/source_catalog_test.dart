import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/online/data/configured_source.dart';
import 'package:flutter_starter/features/online/data/online_http.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/data/online_reader_engine.dart';
import 'package:flutter_starter/features/online/data/online_shelf.dart';
import 'package:flutter_starter/features/online/data/offline_chapters.dart';
import 'package:flutter_starter/features/online/data/source_catalog.dart';
import 'package:flutter_starter/features/online/domain/online_source.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';
import 'online_test_server.dart';

const _static = {
  'name': '画册',
  'catalogUrl': 'https://books.example.org/album/index.json',
};
const _api = {'name': '连载', 'baseUrl': 'https://books.example.org/api'};
const _image =
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC';
const _book = {'id': '月?x=4', 'title': '月光列车'};
const _chapter = {'id': '一 #', 'title': '第一话'};
const _pages = [
  {'key': 'v1-p1', 'url': '1.png'},
  {'key': 'v1-p2', 'url': '2.png'},
];
Json _doc(List<Json> rows) => {'version': 1, 'sources': rows};

void main() {
  late OnlineDatabase db;
  late SourceCatalog catalog;
  setUp(() async {
    db = OnlineDatabase.inMemory();
    catalog = await SourceCatalog.load(db);
  });
  tearDown(() => db.close());

  test('订阅更新按地址保留排序和启用状态，增加域名须再次启用，取消订阅保留手动添加的来源', () async {
    final feed = sourceAddress('https://feed.example.org/src.json');
    final server = OnlineTestServer((_) => _doc([_api, _static]));
    final http = server.restricted({feed.host});
    addTearDown(http.close);
    catalog = await catalog.subscribe(feed, http);
    expect(catalog.active, OnlineSite.builtins);
    final site = catalog.entries[2].site;
    catalog = catalog
        .toggle(site, true)
        .toggle(OnlineSite.commons, false)
        .move(2, 0);
    await catalog.save(db);
    catalog = await SourceCatalog.load(db);
    expect(catalog.active, [site, OnlineSite.mangaDex]);
    expect(catalog.subscriptions, {feed});
    final renamed = {
      ..._api,
      'name': '更新后',
      'baseUrl': 'https://BOOKS.example.org/api/',
    };
    final updated = catalog.merge(_doc([renamed]), subscription: feed);
    expect(updated.active.first.name, '更新后');
    expect(updated.active.first, site);
    expect(updated.entries.length, 3);
    final expanded = updated.merge(
      _doc([
        {
          ...renamed,
          'imageHosts': ['cdn.example.org'],
        },
      ]),
      subscription: feed,
    );
    expect(expanded.active, [OnlineSite.mangaDex]);
    expect(expanded.entries.first.imageHosts, contains('cdn.example.org'));
    final manual = expanded.paste(jsonEncode(_doc([_static])));
    final removed = manual.remove(manual.entries.first);
    expect(removed.subscriptions, isEmpty);
    expect(removed.entries.last.site.name, '画册');
    expect(OnlineSite.validKey(site.key), isTrue);
    expect(OnlineSite.fromKey(site.key), site);
    expect(OnlineSite.validKey('ext-invented'), isFalse);
  });

  test('订阅不能接管其他来源，错误、超限或重定向的订阅不覆盖当前配置', () async {
    final feed = sourceAddress('https://feed.example.org/list.json');
    catalog = catalog
        .merge(_doc([_api]))
        .merge(_doc([_static]), subscription: feed);
    await catalog.save(db);
    for (final response in <Object>[
      302,
      500,
      _doc([_api]),
      _doc([]),
      _doc([_static, _static]),
      _doc([
        _static,
        {..._api, 'script': 'untrusted'},
      ]),
      {'invalid': 'A' * 131072},
    ]) {
      final server = OnlineTestServer((_) => response);
      final http = server.restricted({feed.host});
      await expectLater(
        catalog.subscribe(feed, http),
        throwsA(isA<AppException>()),
      );
      expect(server.requests, [feed]);
      http.close();
    }
    final existing = await SourceCatalog.load(db);
    expect(existing.entries.last.subscription, feed);
    expect(existing.entries.length, 4);
  });

  test('入口和图片主机校验拒绝本机、内网、账号、脚本、未知版本和跨源 URL', () async {
    for (final host in [
      '127.0.0.1',
      '0.0.0.0',
      '100.64.0.1',
      '169.254.169.254',
      '10.8.1.1',
      '172.16.3.2',
      '192.168.1.1',
      '::1',
      'fc00::1',
      '::ffff:127.0.0.1',
      'fe80::1',
    ]) {
      expect(OnlineHttp.isPublicAddress(InternetAddress(host)), isFalse);
    }
    for (final url in [
      'file:///bad',
      'http://a.example.org',
      'https://127.0.0.1',
      'https://host.local',
      'https://a.example.org:9090',
      'https://x@a.example.org',
      'https://a.example.org/?key=x',
      'https://a.example.org/#token',
    ]) {
      expect(() => sourceAddress(url), throwsA(isA<ParseException>()));
    }
    for (final doc in [
      {
        'version': 2,
        'sources': [_api],
      },
      _doc([
        {..._api, 'script': 'x'},
      ]),
      _doc([
        {
          ..._api,
          'imageHosts': ['*.example.org'],
        },
      ]),
      _doc([
        {..._api, 'name': 'mangadex'},
      ]),
    ]) {
      expect(() => catalog.merge(doc), throwsA(isA<ParseException>()));
    }
    final server = OnlineTestServer(
      (_) => {
        'pages': [
          {'key': '1', 'url': 'https://other.example.org/image'},
        ],
      },
    );
    final entry = catalog.merge(_doc([_api])).entries.last;
    final http = server.restricted(entry.imageHosts);
    final source = ConfiguredSource(entry, http);
    await expectLater(
      http.image(Uri.parse('https://other.example.org/image')),
      throwsA(isA<ServerException>()),
    );
    await expectLater(source.pages('b', 'c'), throwsA(isA<ParseException>()));
    await expectLater(source.chapters('..'), throwsA(isA<ParseException>()));
    expect(server.requests, hasLength(1));
    source.close();
  });

  test('分页 API 保留中文和 ID 边界，按授权域名读图，拒绝重复页键', () async {
    final entry = catalog
        .merge(
          _doc([
            {
              ..._api,
              'imageHosts': ['cdn.example.org'],
            },
          ]),
        )
        .entries
        .last;
    var duplicate = false;
    final server = OnlineTestServer((uri) {
      if (uri.host == 'cdn.example.org') return base64Decode(_image);
      return switch (uri.pathSegments.last) {
        'search' => {
          'books': [_book],
          'next': 60,
        },
        'chapters' => {
          'chapters': [
            {..._chapter, 'pages': 2},
          ],
        },
        _ => {
          'pages': duplicate
              ? [_pages.first, _pages.first]
              : [
                  _pages.first,
                  {
                    'key': 'page-v2',
                    'url': 'https://cdn.example.org/p.png?token=temporary',
                  },
                ],
        },
      };
    });
    final source = ConfiguredSource(entry, server.restricted(entry.imageHosts));
    final results = await source.search('月光 & Train', 30);
    expect(results.next, 60);
    expect(server.requests.first.queryParameters, {
      'q': '月光 & Train',
      'offset': '30',
    });
    final book = results.books.single;
    final chapter = (await source.chapters(book.id)).single;
    final pages = await source.pages(book.id, chapter.id);
    expect(server.requests.last.pathSegments, [
      'api',
      'books',
      book.id,
      'chapters',
      chapter.id,
      'pages',
    ]);
    expect(pages.keys, ['v1-p1', 'page-v2']);
    expect(await pages.read(1), base64Decode(_image));
    duplicate = true;
    await expectLater(
      source.pages(book.id, chapter.id),
      throwsA(isA<ParseException>()),
    );
    source.close();
  });

  test('自定义来源由当前书库的有效配置创建，过期的预览不能覆盖新配置', () async {
    final container = ProviderContainer(
      overrides: [onlineLibraryProvider.overrideWithValue(OnlineLibrary(db))],
    );
    addTearDown(container.dispose);
    final current = await container.read(onlineCatalogProvider.future);
    final controller = container.read(onlineCatalogProvider.notifier);
    final installed = current.merge(_doc([_static]));
    final site = installed.entries.last.site;
    final make = container.read(onlineSourceFactoryProvider);
    await controller.save(current, installed);
    expect(() => make(site), throwsA(isA<ServerException>()));
    final enabled = installed.toggle(site, true);
    await controller.save(installed, enabled);
    await expectLater(
      controller.save(installed, current),
      throwsA(isA<CacheException>()),
    );
    final client = make(OnlineSite.fromKey(site.key));
    expect(client, isA<ConfiguredSource>());
    expect(client.site.name, '画册');
    client.close();
    expect((await SourceCatalog.load(db)).active, contains(site));
    await controller.save(enabled, enabled.toggle(site, false));
    expect(() => make(site), throwsA(isA<ServerException>()));
  });

  test('静态目录按标题分页，来源移除后保留追更、离线阅读和原始进度', () async {
    final root = Directory.systemTemp.createTempSync('custom-source-');
    addTearDown(() => root.deleteSync(recursive: true));
    final entry = catalog.merge(_doc([_static])).entries.last;
    final server = OnlineTestServer(
      (uri) => uri.path.endsWith('.png')
          ? base64Decode(_image)
          : {
              'books': [
                for (var i = 0; i < 31; i++)
                  {
                    ..._book,
                    'id': '书$i',
                    'chapters': [
                      {..._chapter, 'pages': _pages},
                    ],
                  },
              ],
            },
    );
    final source = ConfiguredSource(entry, server.restricted(entry.imageHosts));
    final batch = await source.search('月光', 0);
    expect(batch.books, hasLength(30));
    final book = (await source.search('月光', batch.next!)).books.single;
    final chapters = await source.chapters(book.id);
    expect(server.requests, [entry.endpoint]);
    final lib = OnlineLibrary(db);
    final shelf = OnlineShelf(db);
    final downloads = OfflineChapters(lib, root);
    await shelf.follow(book, chapters);
    final ids = await lib.open(book, chapters, chapters.single);
    await lib.saveProgress(
      ReadingProgress(comicId: ids.comicId, chapterId: ids.chapterId, page: 1),
    );
    await downloads.download(
      book,
      chapters.single,
      0,
      source,
      cancelled: () => false,
      progress: (_, _) {},
    );
    expect(server.requests.last.path, '/album/2.png');
    source.close();
    final installed = catalog.merge(_doc([_static])).toggle(entry.site, true);
    await installed.save(db);
    await installed.remove(installed.entries.last).save(db);
    final container = ProviderContainer(
      overrides: [onlineLibraryProvider.overrideWithValue(lib)],
    );
    addTearDown(container.dispose);
    await container.read(onlineCatalogProvider.future);
    expect(
      () => container.read(onlineSourceFactoryProvider)(book.site),
      throwsA(isA<ServerException>()),
    );
    final copy = (await downloads.list()).values.single;
    expect(copy.book.site.name, '画册');
    expect((await shelf.list()).single.book, copy.book);
    expect((await lib.history().first).single.book.site, book.site);
    expect((await lib.position(copy.book))?.page, 1);
    final path = onlineChapterPath(copy.book, copy.chapter);
    final engine = OnlineReaderEngine.offline(
      OnlineSite.fromKey(Uri.parse(path).host),
      verifyPages: lib.verifyPages,
      offlinePages: downloads.open,
    );
    expect(await engine.readPage(path, 1), base64Decode(_image));
    await engine.dispose();
    expect(server.requests, hasLength(3));
  });

  for (final width in [360.0, 1000.0]) {
    testWidgets('漫画源管理 $width 预览确认、排序和启停不会重发原查询', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 820);
      addTearDown(tester.view.reset);
      final calls = <OnlineSite>[];
      final entry = catalog.merge(_doc([_static])).entries.last;
      final server = OnlineTestServer(
        (_) => {
          'books': [_book],
        },
      );
      final container = ProviderContainer(
        overrides: [
          onlineLibraryProvider.overrideWithValue(OnlineLibrary(db)),
          managedStorageBaseDirProvider.overrideWithValue(Directory.systemTemp),
          onlineSourceFactoryProvider.overrideWithValue((site) {
            calls.add(site);
            return ConfiguredSource(entry, server.restricted(entry.imageHosts));
          }),
        ],
      );
      addTearDown(container.dispose);
      final router = container.read(goRouterProvider)..go(AppRoutes.online);
      Future<void> pump() async {
        for (int i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 75));
        }
      }

      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await pump();
      }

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
      await tester.enterText(find.byType(EditableText), '月光');
      await tap(find.text('搜索'));
      expect(calls, OnlineSite.builtins);
      await tap(find.text('漫画源'));
      await tap(find.text('添加来源'));
      await tester.enterText(
        find.byType(EditableText),
        jsonEncode(_doc([_static])),
      );
      await tap(find.text('预览导入'));
      expect((await SourceCatalog.load(db)).entries, hasLength(2));
      if (width < 500) {
        await tap(find.text('取消'));
        expect((await SourceCatalog.load(db)).entries, hasLength(2));
        await tap(find.text('预览导入'));
      }
      await tap(find.text('确认导入'));
      expect((await SourceCatalog.load(db)).active, OnlineSite.builtins);
      await tap(find.byTooltip('管理画册'));
      await tap(find.text('上移'));
      await tap(find.byType(UiSwitch).at(1));
      await tap(find.byType(UiSwitch).first);
      await tap(find.byType(UiSwitch).last);
      expect((await SourceCatalog.load(db)).active, [entry.site]);
      await tap(find.byTooltip('返回'));
      expect(calls, OnlineSite.builtins);
      expect(find.text('最近在线阅读'), findsOneWidget);
      await tap(find.text('搜索'));
      expect(calls, [...OnlineSite.builtins, entry.site]);
      expect(find.text('月光列车'), findsOneWidget);
      await tap(find.text('漫画源'));
      await tap(find.byTooltip('管理画册'));
      await tap(find.text('移除来源'));
      await tap(find.text('移除'));
      await tap(find.byTooltip('返回'));
      expect((await SourceCatalog.load(db)).active, isEmpty);
      expect(find.textContaining('暂无启用的来源'), findsOneWidget);
      await tap(find.text('已下载'));
      expect(find.textContaining('保存后可断网阅读'), findsOneWidget);
      expect(calls, hasLength(3));
      await tester.pumpWidget(const SizedBox.shrink());
      await pump();
    });
  }
}
