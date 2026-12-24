import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/features/files/data/services/archive_import_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/library/application/usecases/open_comic_file.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/online/data/bt_catalog.dart';
import 'package:flutter_starter/features/online/data/bt_import.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/data/qbittorrent.dart';

const _id = '0123456789012345678901234567890123456789';
const _magnet = 'magnet:?xt=urn:btih:$_id&dn=Book&tr=https%3A%2F%2Fexample.org';
final _image = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
);
final _zip = ZipEncoder().encode(
  Archive()..addFile(ArchiveFile.bytes('1.png', _image)),
);
final _data = [_image, _zip, _image, _image, _image];
final _paths = [
  '书/卷2/10.png',
  '书/卷10.cbz',
  '书/卷2/2.png',
  '书/说明.txt',
  '../逃逸.cbz',
];
final _meta = {
  'hash': _id,
  'infohash_v1': _id,
  'info': {
    'name': '书',
    'files': [
      for (var i = 0; i < _paths.length; i++)
        {'path': _paths[i], 'length': _data[i].length},
    ],
  },
};

class _Picker extends ArchiveImportServiceImpl {
  _Picker(Directory storage)
    : super(
        fileSystem: const FileSystemServiceImpl(),
        storageDirectory: storage,
      );
  List<String> selected = [];
  @override
  Future<List<String>> pickArchives() async => selected;
}

class _WebUI {
  late HttpServer server;
  String get origin => 'http://127.0.0.1:${server.port}';
  String get address => '$origin/qbt/';
  String version = '2.16.0', state = 'stoppedDL', tag = '', selection = '';
  bool redirect = false, reject = false, truncate = false, mismatch = false;
  double progress = 1;
  final calls = <String>[];
  final downloaded = <int>[];
  final errors = <Object>[];
  Map<String, String> added = {};
  int metadataRequests = 0;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      try {
        await handle(req);
      } catch (e) {
        errors.add(e);
        req.response.statusCode = 500;
      } finally {
        await req.response.close();
      }
    });
  }

  Future<void> handle(HttpRequest req) async {
    final path = req.uri.path;
    final query = req.uri.queryParameters;
    final res = req.response;
    calls.add(path.split('/').last);
    expect(path, startsWith('/qbt/api/v2/'));
    expect(req.headers.value('origin'), origin);
    expect(req.headers.value('referer'), address);
    if (redirect) {
      res.statusCode = 302;
      res.headers.set('location', '$origin/wrong');
      return;
    }
    final body = await utf8.decoder.bind(req).join();
    if (path.endsWith('/auth/login')) {
      expect(req.method, 'POST');
      expect(Uri.splitQueryString(body), {
        'username': '读者',
        'password': 'a+b&c',
      });
      if (reject) {
        res.write('Fails.');
        return;
      }
      res.headers.add('set-cookie', 'QBT_SID_8080=token; HttpOnly; Path=/');
      if (version == '2.11.9') {
        res.write('Ok.');
      } else {
        res.statusCode = 204;
      }
      return;
    }
    expect(req.headers.value('cookie'), 'QBT_SID_8080=token');
    void json(Object value) => res.write(jsonEncode(value));
    switch (calls.last) {
      case 'webapiVersion':
        res.write(version);
      case 'fetchMetadata':
        expect(Uri.splitQueryString(body), {'source': _magnet});
        if (metadataRequests++ == 0) {
          res.statusCode = 202;
          json({'hash': _id});
        } else {
          json(_meta);
        }
      case 'parseMetadata':
        expect(req.headers.contentType?.mimeType, 'multipart/form-data');
        expect(body, contains('name="torrents"; filename="comic.torrent"'));
        expect(body, contains('test-bencode'));
        json([_meta]);
      case 'info':
        expect(req.method, 'GET');
        if (query.containsKey('hashes')) expect(query['hashes'], _id);
        json([
          if (tag.isNotEmpty)
            {
              'hash': _id,
              'name': '书',
              'tags': 'other, $tag',
              'state': state,
              'progress': progress,
              'dlspeed': 4,
              'num_seeds': 1,
            },
          if (query.containsKey('tag'))
            {'hash': 'unrelated', 'tags': '${query["tag"]}-similar'},
        ]);
      case 'add':
        expect(req.method, 'POST');
        added = {
          for (final m in RegExp(
            r'name="([^"]+)"\r\n\r\n([^\r]+)',
          ).allMatches(body))
            m[1]!: m[2]!,
        };
        expect(added['urls'], _id);
        expect(added['stopped'], 'true');
        expect(added['tags'], startsWith('ComicReader-'));
        tag = added['tags']!;
        selection = added['filePriorities']!;
        json({
          'success_count': 1,
          'failure_count': 0,
          'added_torrent_ids': [_id],
        });
      case 'files':
        expect(query, {'hash': _id});
        final flags = selection.split(',');
        json([
          for (var i = 0; i < _paths.length; i++)
            {
              'index': i,
              'priority': mismatch ? 1 : int.parse(flags[i]),
              'progress': progress,
              'size': _data[i].length,
              'name': _paths[i],
            },
        ]);
      case 'filePrio':
        expect(req.method, 'POST');
        final params = Uri.splitQueryString(body);
        expect(params, {'hash': _id, 'id': '0|2', 'priority': '1'});
        final flags = selection.split(',');
        for (final index in params['id']!.split('|')) {
          flags[int.parse(index)] = '1';
        }
        selection = flags.join(',');
        res.statusCode = 204;
      case 'start':
      case 'stop':
      case 'delete':
        expect(req.method, 'POST');
        expect(Uri.splitQueryString(body), {
          'hashes': _id,
          if (calls.last == 'delete') 'deleteFiles': 'false',
        });
        res.statusCode = 204;
        if (calls.last == 'delete') tag = '';
        state = calls.last == 'start' ? 'downloading' : 'stoppedDL';
      case 'downloadFile':
        expect(query['hash'], _id);
        final index = int.parse(query['file']!);
        downloaded.add(index);
        res.add(truncate ? _data[index].sublist(1) : _data[index]);
      default:
        throw StateError(path);
    }
  }
}

void main() {
  late _WebUI api;
  late OnlineDatabase db;
  late QBittorrent qb;
  late Directory temp;
  late _Picker picker;
  late BtImport importer;
  Future<void> connect() => qb.connect('读者', 'a+b&c');
  setUp(() async {
    api = _WebUI();
    await api.start();
    db = OnlineDatabase.inMemory();
    qb = QBittorrent(api.address, db);
    temp = await Directory.systemTemp.createTemp('bt-test-');
    picker = _Picker(Directory('${temp.path}/library'));
    importer = BtImport(qb, const FileSystemServiceImpl(), picker);
  });
  tearDown(() async {
    qb.close();
    await db.close();
    await api.server.close(force: true);
    await temp.delete(recursive: true);
    expect(api.errors, isEmpty);
  });

  test('兼容旧版种子响应和 v2，按服务端原序设置优先级，排除危险路径', () {
    final v2 = '$_id${"a" * 24}';
    final catalog = BtCatalog.metadata({
      'f.torrent': {..._meta, 'infohash_v1': '', 'infohash_v2': v2},
    });
    expect(catalog.source, v2);
    expect(catalog.skipped, 2);
    expect(catalog.volumes.map((v) => v.path), ['书/卷2', '书/卷10.cbz']);
    expect(catalog.volumes.first.files.map((f) => f.index), [2, 0]);
    expect(catalog.priorities({2}), '1,0,1,0,0');
    expect(() => catalog.priorities({4}), throwsA(isA<ParseException>()));
    expect(
      () => BtCatalog.metadata({..._meta, 'hash': 'all'}),
      throwsA(isA<ParseException>()),
    );
  });

  test('拒绝公开明文地址、跳转、错误口令和过旧 API', () async {
    expect(
      () => QBittorrent('http://example.org', db),
      throwsA(isA<ParseException>()),
    );
    api.redirect = true;
    await expectLater(connect(), throwsA(isA<ServerException>()));
    expect(api.calls, ['login']);
    api.redirect = false;
    api.reject = true;
    await expectLater(connect(), throwsA(isA<UnauthorizedException>()));
    api.reject = false;
    api.version = '2.11.8';
    await expectLater(connect(), throwsA(isA<ServerException>()));
    expect(api.calls, ['login', 'login', 'login', 'webapiVersion']);
  });

  test('磁力链接等待元数据，确认前不下载，拒绝重复提交和跨任务控制', () async {
    await connect();
    for (final invalid in [
      'https://example.org',
      '$_magnet\n$_magnet',
      'magnet:?xt=no',
    ]) {
      await expectLater(
        qb.magnet(invalid, CancelToken()),
        throwsA(isA<ParseException>()),
      );
    }
    final catalog = await qb.magnet(_magnet, CancelToken());
    expect(api.calls, [
      'login',
      'webapiVersion',
      'fetchMetadata',
      'fetchMetadata',
    ]);
    await qb.add(catalog, {2});
    expect(api.selection, '1,0,1,0,0');
    expect(
      api.calls,
      containsAllInOrder(['info', 'add', 'info', 'files', 'start']),
    );
    final task = (await qb.tasks()).single;
    await expectLater(qb.add(catalog, {1}), throwsA(isA<ServerException>()));
    await qb.setStopped(task, true);
    expect(api.state, 'stoppedDL');
    qb.close();
    qb = QBittorrent(api.address, db);
    await connect();
    await qb.setStopped(task, false);
    expect(api.state, 'downloading');
    final saved = api.tag;
    api.tag = 'external';
    expect(await qb.tasks(), isEmpty);
    await expectLater(qb.remove(task), throwsA(isA<ServerException>()));
    await expectLater(
      qb.setStopped(task, true),
      throwsA(isA<ServerException>()),
    );
    expect(api.calls.last, 'info');
    expect(api.calls.where((c) => c == 'add'), hasLength(1));
    api.tag = saved;
    await qb.remove(task);
    expect(api.tag, isEmpty);
    expect(api.calls.last, 'delete');
  });

  test('补选一组散图保留已下载卷和暂停状态，拒绝过期或其他任务的选择', () async {
    await connect();
    await qb.add(await qb.torrent(utf8.encode('test-bencode')), {1});
    final task = (await qb.tasks()).single;
    await qb.setStopped(task, true);
    final snapshot = await qb.files(task);
    expect(snapshot.available.single.key, 2);
    final tag = api.tag;
    api.tag = 'another';
    await expectLater(qb.add(snapshot, {2}), throwsA(isA<ServerException>()));
    expect(api.calls, isNot(contains('filePrio')));
    api.tag = tag;
    await qb.add(snapshot, {2});
    expect(api.selection, '1,1,1,0,0');
    expect(api.state, 'stoppedDL');
    expect((await qb.files(task)).available, isEmpty);
    await expectLater(qb.add(snapshot, {2}), throwsA(isA<ServerException>()));
    expect(api.calls.where((c) => c == 'filePrio'), hasLength(1));
    await qb.setStopped(task, false);
    expect(api.state, 'downloading');
  });

  test('服务器忽略优先级时拒绝首次启动和手动恢复', () async {
    await connect();
    final catalog = await qb.torrent(utf8.encode('test-bencode'));
    api.mismatch = true;
    await expectLater(qb.add(catalog, {1}), throwsA(isA<ServerException>()));
    final task = (await qb.tasks()).single;
    await expectLater(
      qb.setStopped(task, false),
      throwsA(isA<ServerException>()),
    );
    expect(api.calls, isNot(contains('start')));
  });

  test('散图按自然序写入可重复导入的 CBZ，原压缩包也通过托管入库', () async {
    await connect();
    await qb.add(await qb.torrent(utf8.encode('test-bencode')), {1, 2});
    final task = (await qb.tasks()).single;
    final catalog = await qb.files(task);
    final localDb = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(localDb.close);
    final local = LibraryLocalDataSource(localDb);
    final chapters = ChapterRepositoryImpl(local);
    final open = OpenComicFile(
      imports: picker,
      comics: ComicRepositoryImpl(local),
      chapters: chapters,
    );
    final ids = <int?>[];
    for (final volume in [catalog.volumes.first, ...catalog.volumes]) {
      String? temporary;
      var done = 0.0;
      final id = await importer.open(
        task,
        volume,
        token: CancelToken(),
        progress: (p) => done = p,
        import: (path) async {
          temporary = path;
          final result = await open(path, managedImport: true);
          expect(
            result.isSuccess,
            true,
            reason: result.failureOrNull.toString(),
          );
          return result.dataOrNull!.id;
        },
      );
      ids.add(id);
      expect(done, 1);
      expect(await File(temporary!).exists(), false);
      final chapter = (await chapters.getChapters(id!)).dataOrNull!.single;
      expect(chapter.pageCount, volume.images ? 2 : 1);
      final bytes = await File(chapter.path).readAsBytes();
      if (volume.images) {
        final archive = ZipDecoder().decodeBytes(bytes, verify: true);
        expect(archive.map((file) => file.name), ['00001.png', '00002.png']);
        expect(archive.first.content, _image);
      } else {
        expect(bytes, _zip);
      }
    }
    expect(ids[0], ids[1]);
    expect(ids[0], isNot(ids[2]));
    expect(api.downloaded, [2, 0, 2, 0, 1]);
  });

  test('不导入尚在下载、校验中、取消或被截断的文件', () async {
    await connect();
    await qb.add(await qb.torrent(utf8.encode('test-bencode')), {1});
    final task = (await qb.tasks()).single;
    final volume = (await qb.files(task)).volumes.last;
    Future<int?> open([CancelToken? token]) => importer.open(
      task,
      volume,
      token: token ?? CancelToken(),
      progress: (_) {},
      import: (_) async => fail('错误入库'),
    );
    api.progress = 0.99;
    await expectLater(open(), throwsA(isA<ParseException>()));
    api.progress = 1;
    api.state = 'checkingDL';
    await expectLater(open(), throwsA(isA<ParseException>()));
    api.state = 'stoppedUP';
    expect(await open(CancelToken()..cancel()), isNull);
    expect(api.downloaded, isEmpty);
    api.truncate = true;
    await expectLater(open(), throwsA(isA<AppException>()));
    expect(api.downloaded, [1]);
  });

  test('较旧的 Web API 仅从手动选择的本地同名同大小归档导入', () async {
    api.version = '2.11.9';
    await connect();
    expect(qb.direct, false);
    await qb.add(await qb.torrent(utf8.encode('test-bencode')), {1});
    final task = (await qb.tasks()).single;
    final volume = (await qb.files(task)).volumes.last;
    final file = File('${temp.path}/卷10.cbz');
    Future<int?> open() => importer.open(
      task,
      volume,
      token: CancelToken(),
      progress: (_) {},
      import: (path) async {
        expect(path, file.path);
        return 7;
      },
    );
    picker.selected = [file.path];
    await file.writeAsBytes([1]);
    await expectLater(open(), throwsA(isA<ParseException>()));
    await file.writeAsBytes(_zip);
    expect(await open(), 7);
    expect(api.downloaded, isEmpty);
  });
}
