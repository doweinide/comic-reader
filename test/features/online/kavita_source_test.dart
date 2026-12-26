import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/features/online/data/offline_chapters.dart';
import 'package:flutter_starter/features/online/data/online_http.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/data/remote_library.dart';
import 'package:flutter_starter/features/online/data/source_catalog.dart';
import 'package:flutter_starter/features/online/domain/online_source.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import 'online_test_server.dart';

final _image = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
);

Json _chapter(int id, int order) => {
  'id': id,
  'volumeId': 10,
  'pages': 2,
  'sortOrder': order,
  'lastModifiedUtc': '2026-12-11T01:00:00Z',
  'titleName': '第$order话',
  'files': [
    {
      'id': 7,
      'chapterId': id,
      'bytes': 400,
      'format': 4,
      'filePath': '/private/data.pdf',
    },
  ],
};

void main() {
  final library = RemoteLibrary.create(
    kind: RemoteKind.kavita,
    name: '漫画库',
    address: 'https://nas.example.org:9443/books/kavita/',
  );
  final secret = library.credential('', 'my-key');
  late OnlineHttp http;
  late OnlineTestServer server;
  late OnlineSource source;
  late List<Json> volumes;
  late Json chapter;
  late List<RequestOptions> requests;
  setUp(() {
    chapter = _chapter(32, 1);
    volumes = [
      {
        'id': 10,
        'seriesId': 1,
        'name': '卷一',
        'chapters': [_chapter(35, 2), _chapter(32, 1)],
      },
    ];
    server = OnlineTestServer((uri) {
      switch (uri.path.split('/api/').last) {
        case 'Series/all-v2':
          return uri.queryParameters['PageNumber'] == '1'
              ? [
                  for (int i = 1; i <= 30; i++)
                    {
                      'id': i,
                      'name': '月光$i',
                      'format': i == 2 ? 3 : 1,
                      'libraryName': '连载',
                    },
                ]
              : [];
        case 'Series/volumes':
          return volumes;
        case 'Series/chapter':
          return chapter;
        case 'Reader/image':
        case 'Image/series-cover':
          return _image;
        default:
          return 404;
      }
    });
    requests = [];
    final dio = Dio()..httpClientAdapter = server;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.next(options);
        },
      ),
    );
    http = OnlineHttp.remote(
      library,
      () async => library.headers(secret),
      client: dio,
    );
    source = remoteSource(library, http);
  });
  tearDown(() => source.close());

  test('Kavita 按书名分页，过滤 EPUB，凭据只送书库路径，连接与重新授权保持身份', () async {
    final db = OnlineDatabase.inMemory();
    addTearDown(db.close);
    final stored = (await SourceCatalog.load(db)).connect(library);
    await stored.save(db);
    final entry = (await SourceCatalog.load(db)).find(library.site)!;
    expect(entry.remote?.kind, RemoteKind.kavita);
    expect(jsonEncode(entry), isNot(contains(secret)));
    expect(
      entry.site,
      RemoteLibrary.create(
        kind: RemoteKind.kavita,
        name: '改名',
        address: library.base.toString(),
      ).site,
    );
    expect(
      entry.site,
      isNot(
        RemoteLibrary.create(
          kind: RemoteKind.komga,
          name: '另一个',
          address: library.base.toString(),
        ).site,
      ),
    );

    final first = await source.search('月光', 0);
    expect(first.next, 1);
    expect(first.books.length, 29);
    expect(first.books.first.subtitle, '连载');
    expect((await source.search('月光', first.next!)).next, isNull);
    expect(requests.first.method, 'POST');
    expect(requests.first.data['statements'], [
      {'field': 1, 'comparison': 5, 'value': '月光'},
    ]);
    expect(requests.last.uri.queryParameters['PageNumber'], '2');
    expect(await http.image(first.books.first.cover!), _image);
    await expectLater(
      http.image(library.base.resolve('/outside')),
      throwsA(isA<ServerException>()),
    );
    expect(requests, hasLength(3));
    for (final request in requests) {
      expect(request.headers['X-API-Key'], secret);
      expect(request.uri.path, startsWith('/books/kavita/api/'));
      expect(request.uri.toString(), isNot(contains(secret)));
      expect(request.followRedirects, false);
    }
  });

  test('目录排序、按零起始页码取图、PDF 交服务转换，下载后无需来源', () async {
    final base = await Directory.systemTemp.createTemp('reader-kavita-');
    final db = OnlineDatabase.inMemory();
    addTearDown(() async {
      await db.close();
      await base.delete(recursive: true);
    });
    final store = OfflineChapters(OnlineLibrary(db), base);
    final book = (await source.search('', 0)).books.first;
    final list = await source.chapters(book.id);
    expect(list.map((c) => c.title), ['卷一 · 第1话', '卷一 · 第2话']);
    final first = list.first;
    final path = onlineChapterPath(book, first);
    await store.download(
      book,
      first,
      0,
      source,
      cancelled: () => false,
      progress: (_, _) {},
    );
    final images = server.requests.where((uri) => uri.path.endsWith('/image'));
    expect(images.map((uri) => uri.queryParameters['page']), ['0', '1']);
    expect(images.last.queryParameters, {
      'chapterId': '32',
      'page': '1',
      'extractPdf': 'true',
    });
    final values = (await db.select(db.appSettings).get())
        .map((e) => e.value)
        .join();
    expect(values, isNot(contains('/private/')));
    expect(values, isNot(contains(secret)));
    source.close();
    expect(await (await store.open(path))!.read(1), _image);
  });

  test('拒绝跨系列、跨卷和重复章节，换版不沿用阅读身份或页键', () async {
    final first = (await source.chapters('1')).first;
    final original = await source.pages('1', first.id);
    chapter['pagesRead'] = 1;
    expect((await source.pages('1', first.id)).keys, original.keys);
    chapter['files'][0]['bytes'] = 401;
    expect((await source.pages('1', first.id)).keys, isNot(original.keys));
    chapter['lastModifiedUtc'] = '2026-12-12T01:00:00Z';
    await expectLater(
      source.pages('1', first.id),
      throwsA(isA<ParseException>()),
    );
    await expectLater(source.chapters('2'), throwsA(isA<ParseException>()));
    volumes.first['chapters'] = [chapter, chapter];
    await expectLater(source.chapters('1'), throwsA(isA<ParseException>()));
    volumes.first['chapters'] = [
      {...chapter, 'volumeId': 11},
    ];
    await expectLater(source.chapters('1'), throwsA(isA<ParseException>()));
    expect(server.requests.where((e) => e.path.endsWith('/image')), isEmpty);
  });
}
