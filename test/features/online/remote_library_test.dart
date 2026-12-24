import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/core/storage/secure_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/online/data/local/keys/online_keys.dart';
import 'package:flutter_starter/features/online/data/online_http.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/data/online_reader_engine.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/online/data/offline_chapters.dart';
import 'package:flutter_starter/features/online/data/remote_library.dart';
import 'package:flutter_starter/features/online/data/source_catalog.dart';
import 'package:flutter_starter/features/online/domain/online_source.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';

final _image = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
);

class _Vault extends SecureStorage {
  final values = <String, String>{};
  bool fail = false;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    if (fail) throw StateError('locked');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

String _row(
  String path, {
  bool folder = false,
  int size = 80,
  String version = 'v1',
}) =>
    '<d:response><d:href>$path</d:href><d:propstat><d:prop>'
    '<d:resourcetype>${folder ? "<d:collection/>" : ""}</d:resourcetype>'
    '<d:getcontentlength>$size</d:getcontentlength><d:getetag>"$version"</d:getetag>'
    '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';

void _dav(HttpRequest req, List<String> entries) {
  req.response.statusCode = 207;
  req.response.add(
    utf8.encode(
      '<d:multistatus xmlns:d="DAV:">${entries.join()}</d:multistatus>',
    ),
  );
}

void main() {
  late HttpServer server;
  late String origin;
  late OnlineDatabase db;
  late _Vault vault;
  late ProviderContainer container;
  late OnlineCatalog controller;
  late SourceCatalog initial;
  late List<String> requests;
  late Future<void> Function(HttpRequest req) handle;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin = 'http://127.0.0.1:${server.port}';
    requests = [];
    server.listen((req) async {
      requests.add('${req.method} ${req.uri.path}');
      try {
        await handle(req);
      } finally {
        await req.response.close();
      }
    });
    db = OnlineDatabase.inMemory();
    vault = _Vault();
    container = ProviderContainer(
      overrides: [
        secureStorageProvider.overrideWithValue(vault),
        onlineLibraryProvider.overrideWithValue(OnlineLibrary(db)),
      ],
    );
    initial = await container.read(onlineCatalogProvider.future);
    controller = container.read(onlineCatalogProvider.notifier);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
    await server.close(force: true);
  });

  RemoteLibrary profile(
    RemoteKind kind, {
    String mount = '/',
    String username = 'reader',
  }) => RemoteLibrary.create(
    kind: kind,
    name: '我的书库',
    address: '$origin$mount',
    username: username,
  );

  Future<OnlineSource> connect(RemoteLibrary library) async {
    await controller.save(
      initial,
      initial.connect(library),
      credential: library.credential('reader', 'token-123'),
    );
    final client = container.read(onlineSourceFactoryProvider)(library.site);
    addTearDown(client.close);
    return client;
  }

  test('Komga 子路径与密钥、分页、分卷排序、封面和按页请求，换版拒绝误绑', () async {
    final library = profile(RemoteKind.komga, mount: '/svc/komga');
    final client = await connect(library);
    final volume = <String, Object>{
      'id': 'vol_1',
      'seriesId': 's1',
      'fileHash': 'initial',
      'sizeBytes': 985,
      'media': {'pagesCount': 2, 'status': 'READY', 'mediaProfile': 'DIVINA'},
      'metadata': {'title': '第一卷'},
    };
    handle = (req) async {
      expect(req.headers.value('x-api-key'), 'token-123');
      expect(req.headers.value('authorization'), isNull);
      final reply = req.response;
      reply.headers.contentType = ContentType.json;
      switch (req.uri.path) {
        case '/svc/komga/api/v1/series/list':
          expect(req.method, 'POST');
          expect(jsonDecode(await utf8.decoder.bind(req).join()), {
            'fullTextSearch': '月光',
          });
          reply.write(
            jsonEncode({
              'content': [
                {
                  'id': 's1',
                  'metadata': {'title': '月光列车'},
                  'booksCount': 2,
                },
              ],
              'page': {'number': 0, 'totalPages': 2},
            }),
          );
        case '/svc/komga/api/v1/books/list':
          final query = jsonDecode(await utf8.decoder.bind(req).join());
          expect(query['condition']['seriesId'], {
            'operator': 'is',
            'value': 's1',
          });
          expect(req.uri.queryParameters['sort'], 'metadata.numberSort,asc');
          final last = req.uri.queryParameters['page'] == '1';
          reply.write(
            jsonEncode({
              'content': [
                if (!last) volume else {...volume, 'id': 'vol_2'},
              ],
              'last': last,
            }),
          );
        case '/svc/komga/api/v1/books/vol_1':
          reply.write(jsonEncode(volume));
        case '/svc/komga/api/v1/books/vol_1/pages/2':
        case '/svc/komga/api/v1/series/s1/thumbnail':
          reply.add(_image);
        default:
          fail('unexpected request ${req.uri}');
      }
    };
    final batch = await client.search('月光', 0);
    expect(batch.next, 1);
    final book = batch.books.single;
    expect(book.title, '月光列车');
    final cover = container.listen(onlineCoverProvider(book).future, (_, _) {});
    expect(await cover.read(), _image);
    cover.close();
    final chapters = await client.chapters(book.id);
    expect(chapters, hasLength(2));
    final pages = await client.pages(book.id, chapters.first.id);
    expect(pages.keys, hasLength(2));
    expect(await pages.read(1), _image);
    volume['fileHash'] = 'new';
    await expectLater(
      client.pages(book.id, chapters.first.id),
      throwsA(isA<ParseException>()),
    );
    expect(requests.where((r) => r.contains('/pages/')), hasLength(1));
  });

  test('WebDAV 中文路径、自然顺序、目录隔离与按需解析页数的离线副本', () async {
    final library = profile(RemoteKind.webdav, mount: '/dav');
    final client = await connect(library);
    handle = (req) async {
      expect(
        req.headers.value('authorization'),
        'Basic ${base64Encode(utf8.encode("reader:token-123"))}',
      );
      expect(req.headers.value('x-api-key'), isNull);
      if (req.method == 'PROPFIND') {
        expect(req.headers.value('depth'), '1');
        expect(await utf8.decoder.bind(req).join(), contains('getetag'));
        switch (Uri.decodeFull(req.uri.path)) {
          case '/dav/':
            _dav(req, [
              _row('/dav/', folder: true),
              _row('/dav/%E6%9C%88%20A/', folder: true),
              _row('https://other.example.org/dav/leak/', folder: true),
              _row('/outside/book.zip'),
              _row('/dav/a%2fb.zip'),
              _row('/dav/a/b.cbz'),
              _row('/dav/.cache/', folder: true),
            ]);
          case '/dav/月 A/':
            _dav(req, [_row('10/', folder: true), _row('2/', folder: true)]);
          case '/dav/月 A/2/':
            _dav(req, [_row('10.png'), _row('2.png')]);
          default:
            fail('unexpected directory ${req.uri}');
        }
      } else {
        expect(req.headers.value('if-match'), '"v1"');
        req.response.add(_image);
      }
    };
    final book = (await client.search('', 0)).books.single;
    expect(book.title, '月 A');
    final chapters = await client.chapters(book.id);
    expect(chapters.map((c) => c.title), ['2', '10']);
    expect(chapters.first.pages, 0);
    final root = Directory.systemTemp.createTempSync('dav-copy-');
    addTearDown(() => root.deleteSync(recursive: true));
    final records = OnlineLibrary(db);
    final ids = await records.open(book, chapters, chapters.first);
    final path = onlineChapterPath(book, chapters.first);
    final reader = OnlineReaderEngine(client, verifyPages: records.verifyPages);
    expect(await reader.getPages(path), hasLength(2));
    await records.saveProgress(
      ReadingProgress(comicId: ids.comicId, chapterId: ids.chapterId, page: 1),
    );
    final store = OfflineChapters(records, root);
    await store.download(
      book,
      chapters.first,
      0,
      client,
      cancelled: () => false,
      progress: (_, t) => expect(t, 2),
    );
    expect(
      requests.where((r) => r.startsWith('GET')).map((r) => r.split('/').last),
      ['2.png', '10.png'],
    );
    final copy = (await store.list()).values.single;
    expect(copy.chapter.pages, 2);
    final active = container.read(onlineCatalogProvider).requireValue;
    await controller.save(active, active.remove(active.entries.last));
    expect(vault.values, isEmpty);
    await reader.dispose();
    final seen = requests.length;
    final offline = OnlineReaderEngine.offline(
      copy.book.site,
      verifyPages: records.verifyPages,
      offlinePages: store.open,
    );
    expect((await records.position(copy.book))?.page, 1);
    expect(await offline.readPage(path, 1), _image);
    expect(requests.length, seen);
    await offline.dispose();
  });

  test('WebDAV 大目录在后台解析，根目录散图按版本读取，发生变化要求刷新', () async {
    final library = profile(RemoteKind.webdav);
    final client = await connect(library);
    var revision = 'v1';
    handle = (req) async {
      _dav(req, [
        for (int i = 0; i < 900; i++) _row('/ignore-$i.txt'),
        _row('/a.png', version: revision),
      ]);
    };
    final book = (await client.search('', 0)).books.single;
    final original = (await client.chapters(book.id)).single;
    expect(original.pages, 1);
    revision = 'v2';
    await expectLater(
      client.pages(book.id, original.id),
      throwsA(isA<ParseException>()),
    );
    expect((await client.chapters(book.id)).single.id, isNot(original.id));
  });

  test('远程 CBZ 按区间读取目录与选中页，校验响应范围和图片内容', () async {
    final library = profile(RemoteKind.webdav);
    final client = await connect(library);
    final random = Random(1);
    final bytes = ZipEncoder().encode(
      Archive()
        ..addFile(ArchiveFile.bytes('10.png', _image))
        ..addFile(
          ArchiveFile.bytes(
            'padding.bin',
            Uint8List.fromList(
              List.generate(160000, (_) => random.nextInt(256)),
            ),
          ),
        )
        ..addFile(ArchiveFile.bytes('2.png', _image)),
    );
    final ranges = <int>[];
    bool ignoreRange = false;
    bool corrupt = false;
    handle = (req) async {
      if (req.method == 'PROPFIND') {
        _dav(req, [_row('/Book.cbz', size: bytes.length)]);
        return;
      }
      final range = req.headers.value('range')!;
      expect(req.headers.value('if-match'), '"v1"');
      final limits = range.substring(6).split('-').map(int.parse).toList();
      final from = limits.first, to = limits.last;
      ranges.add(to - from + 1);
      if (ignoreRange) return;
      req.response.statusCode = 206;
      req.response.headers.set(
        'Content-Range',
        'bytes $from-$to/${bytes.length}',
      );
      final chunk = bytes.sublist(from, to + 1);
      if (corrupt) chunk[0] ^= 1;
      req.response.add(chunk);
    };
    final book = (await client.search('Book', 0)).books.single;
    final chapter = (await client.chapters(book.id)).single;
    final pages = await client.pages(book.id, chapter.id);
    expect(pages.keys.first, contains('2.png'));
    expect(await pages.read(0), _image);
    expect(ranges.length, 2);
    expect(ranges.reduce((a, b) => a + b), lessThan(bytes.length ~/ 2));
    corrupt = true;
    await expectLater(pages.read(1), throwsA(isA<ParseException>()));
    ignoreRange = true;
    await expectLater(pages.read(0), throwsA(isA<ServerException>()));
  });

  test('校验服务范围和重定向，拒绝将认证头带到其他路径或主机', () async {
    final library = profile(RemoteKind.komga, mount: '/library');
    int logins = 0;
    final http = OnlineHttp.remote(library, () async {
      logins++;
      return library.headers('test');
    });
    addTearDown(http.close);
    for (final url in [
      'http://public.example.org/',
      'https://user:key@example.org/',
      'https://example.org/a?token=abc',
      'https://example.org/%2fpriv',
      'file:///etc/',
    ]) {
      expect(() => remoteAddress(url), throwsA(isA<ParseException>()));
    }
    for (final url in [
      'https://public.example.org/library/',
      'http://127.0.0.1:1/library/',
      '$origin/library2/',
      '$origin/library/../elsewhere',
      '$origin/library/%2f/',
    ]) {
      await expectLater(
        http.json(Uri.parse(url)),
        throwsA(isA<ServerException>()),
      );
    }
    expect(logins, 0);
    handle = (req) async {
      req.response.statusCode = 302;
      req.response.headers.set('Location', '$origin/unexpected');
    };
    await expectLater(http.json(library.base), throwsA(isA<ServerException>()));
    expect(requests, ['GET /library/']);
  });

  test('密钥不写在线数据库，重新授权失败保留旧连接，订阅不能导入私有书库', () async {
    final first = profile(RemoteKind.webdav);
    await connect(first);
    final saved = await db.appSettingDao.get(OnlineKeys.sources);
    expect(saved, isNot(contains('reader')));
    expect(saved, isNot(contains('token-123')));
    expect(saved, isNot(contains(vault.values.values.single)));
    final loaded = await SourceCatalog.load(db);
    expect(loaded.entries.last.remote!.site, first.site);
    expect(
      await loaded.entries.last.remote!.readHeaders(vault),
      contains('Authorization'),
    );
    expect(
      profile(RemoteKind.webdav, username: 'other').site,
      isNot(first.site),
    );
    final current = container.read(onlineCatalogProvider).requireValue;
    expect(
      () => current.merge({
        'version': 1,
        'sources': [first.toJson()],
      }),
      throwsA(isA<ParseException>()),
    );
    final second = profile(RemoteKind.webdav);
    final next = current.connect(second);
    vault.fail = true;
    await expectLater(
      controller.save(current, next, credential: 'replacement'),
      throwsA(isA<CacheException>()),
    );
    expect(
      (await SourceCatalog.load(db)).entries.last.remote!.slot,
      first.slot,
    );
    vault.fail = false;
    await controller.save(current, next, credential: 'replacement');
    expect(vault.values.values.single, 'replacement');
    expect(
      (await SourceCatalog.load(db)).entries.last.remote!.slot,
      second.slot,
    );
  });
}
