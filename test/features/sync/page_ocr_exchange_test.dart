import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/domain/contracts/page_ocr_exchange.dart';
import 'package:flutter_starter/features/library/domain/entities/page_ocr.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/protocol/page_ocr_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'metadata_sync_e2e_test.dart' show SyncNode, createNode, seedComic;

const _ocrOnly = SyncSelection(
  readerSettings: false,
  readingProgress: false,
  favorites: false,
  bookmarks: false,
  tags: false,
  collections: false,
  comicFiles: false,
  pageColorIndex: false,
  pageOcrIndex: true,
);

class _PageOcrTransport implements HttpClientAdapter {
  _PageOcrTransport(this.router);
  final Router router;
  final requests = <Map<String, dynamic>>[];
  final wire = <String>[];
  bool legacy = false;
  int? failDownload;
  Future<void> Function(Map<String, dynamic>)? beforeRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async {
    final bytes = await body?.expand((chunk) => chunk).toList() ?? <int>[];
    if (options.uri.path == PageOcrProtocol.path) {
      final raw = utf8.decode(bytes);
      wire.add(raw);
      expect(bytes.length, lessThanOrEqualTo(PageOcrProtocol.maxBytes));
      final request = jsonDecode(raw) as Map<String, dynamic>;
      requests.add(request);
      await beforeRequest?.call(request);
      if (legacy) return ResponseBody.fromString('Not Found', 404);
      if (request['op'] == 'download' &&
          requests.where((r) => r['op'] == 'download').length == failDownload) {
        throw const SocketException('test disconnect');
      }
    }
    final response = await router.call(
      shelf.Request(
        options.method,
        options.uri,
        headers: options.headers.map((k, v) => MapEntry(k, '$v')),
        body: bytes,
      ),
    );
    final reply = await response.readAsString();
    if (options.uri.path == PageOcrProtocol.path) {
      expect(
        utf8.encode(reply).length,
        lessThanOrEqualTo(PageOcrProtocol.maxBytes),
      );
      wire.add(reply);
    }
    return ResponseBody.fromString(
      reply,
      response.statusCode,
      headers: response.headersAll,
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<OcrChapter> _chapter(SyncNode node, String digit, int count) async {
  final directory = '/private-to-this-device/${node.deviceId}/$digit';
  final comicId = await seedComic(node.db, directory, title: '本机书名-$digit');
  final path = '$directory/本机章节.cbz';
  await node.db.customStatement(
    'INSERT INTO chapters(comic_id,title,path,sort_key,page_count) VALUES(?,?,?,?,?)',
    [comicId, '本机章节名', path, '1', count],
  );
  final id = (await node.db.chapterDao.getByComic(comicId)).single.id;
  final revision = 'sha256-file:${digit * 64}';
  await node.db.customStatement(
    'INSERT INTO file_references(chapter_id,path,file_hash) VALUES(?,?,?)',
    [id, path, revision],
  );
  return (comicId: comicId, id: id, path: path, revision: revision);
}

void main() {
  late SyncNode a, b;
  late PageOcrStore phone, desktop;
  late _PageOcrTransport transport;
  late MetadataSyncServiceImpl service;
  late SyncSelection phoneChoice, desktopChoice;
  late Router router;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    a = await createNode('phone', withServer: false);
    b = await createNode('desktop', withServer: false);
    phone = PageOcrStore(a.db);
    desktop = PageOcrStore(b.db);
    phoneChoice = desktopChoice = _ocrOnly;
    await a.tokenStore.write(b.deviceId, 'paired');
    await b.tokenStore.write(a.deviceId, 'paired');
    await a.deviceRepository.upsertDevice(
      Device(
        deviceId: b.deviceId,
        name: '桌面',
        platform: DevicePlatform.macOS,
        pairStatus: PairStatus.paired,
        address: 'paired-peer:8080',
      ),
    );
    router = Router();
    transport = _PageOcrTransport(router);
    final dio = Dio(BaseOptions(validateStatus: (_) => true))
      ..httpClientAdapter = transport;
    service = MetadataSyncServiceImpl(
      a.db,
      a.eventStore,
      a.tokenStore,
      a.deviceRepository,
      a.identity,
      SyncClient(dio: dio),
      200,
      null,
      null,
      null,
      () => phoneChoice,
      null,
      null,
      null,
      phone,
    );
    SyncRoutes(
      db: b.db,
      eventStore: b.eventStore,
      tokenStore: b.tokenStore,
      syncService: b.syncService,
      manifestBuilder: ManifestBuilder(b.db),
      localStorage: LocalStorage(await SharedPreferences.getInstance()),
      incomingDir: Directory.systemTemp,
      selection: () => desktopChoice,
      pageOcr: desktop,
    ).mount(router);
    addTearDown(() async {
      dio.close(force: true);
      await service.dispose();
      await a.syncService.dispose();
      await b.syncService.dispose();
      await a.close();
      await b.close();
    });
  });

  test('手机无需本机识别即可搜索及查看来自桌面的第22页，双方部分结果与单页重识可收敛', () async {
    await _chapter(a, 'e', 3);
    final target = await _chapter(a, 'a', 0);
    final source = await _chapter(b, 'a', 100);
    expect(source.id, isNot(target.id));
    await desktop.beginChapter(source, 100);
    await desktop.savePage(source, 21, '原諒\n你個頭啊！！');
    await desktop.savePage(source, 22, '');
    await service.syncWithDevice(b.deviceId);
    for (final query in ['原谅你个头', '原諒你個頭啊！！']) {
      expect((await phone.search(query)).single.page, 21);
      expect(
        (await phone.search(query, comicId: target.comicId)).single.page,
        21,
      );
    }
    final text = await phone.readPageText(
      comicId: target.comicId,
      chapterId: target.id,
      page: 21,
    );
    expect(text.status, PageOcrPageStatus.recognized);
    expect(text.text, '原諒\n你個頭啊！！');
    expect(
      (await phone.readPageText(
        comicId: target.comicId,
        chapterId: target.id,
        page: 22,
      )).status,
      PageOcrPageStatus.empty,
    );

    await phone.savePage(target, 21, '手动纠正', refreshedPageCount: 100);
    await phone.savePage(target, 5, '手机第六页');
    await desktop.savePage(source, 6, '桌面第七页');
    await service.syncWithDevice(b.deviceId);
    for (final store in [phone, desktop]) {
      expect((await store.search('手动纠正')).single.page, 21);
      expect(await store.search('原谅你个头'), isEmpty);
      expect((await store.search('手机第六页')).single.page, 5);
      expect((await store.search('桌面第七页')).single.page, 6);
    }
    final wire = transport.wire.join();
    for (final privateField in [
      '/private-to-this-device',
      '本机书名',
      '本机章节名',
      'searchText',
    ]) {
      expect(wire, isNot(contains(privateField)));
    }
    expect(await a.eventStore.countAll(), 0);
    expect(await b.eventStore.countAll(), 0);
    transport.requests.clear();
    await service.syncWithDevice(b.deviceId);
    expect(transport.requests.map((m) => m['op']), ['catalog']);
  });

  test('中断后只传尚未提交的物理页，重复同步不传正文', () async {
    const count = 75;
    await _chapter(a, 'b', count);
    final bChapter = await _chapter(b, 'b', count);
    await desktop.beginChapter(bChapter, count);
    for (var p = 0; p < count; p++) {
      await desktop.savePage(bChapter, p, '对白编号$p。');
    }
    transport.failDownload = 2;
    await expectLater(service.syncWithDevice(b.deviceId), throwsA(anything));
    final saved = (await phone.coverage()).indexedPages;
    expect(saved, inInclusiveRange(1, count - 1));
    transport.requests.clear();
    transport.failDownload = null;
    await service.syncWithDevice(b.deviceId);
    final requested = [
      for (final r in transport.requests.where((r) => r['op'] == 'download'))
        ...(r['pages'] as List),
    ];
    expect(requested, [for (var p = saved; p < count; p++) p]);
    expect((await phone.search('对白编号74。')).single.page, 74);
  });

  test('旧版、关闭选择、私有及不相同的章节不会传出正文，接口要求配对鉴权', () async {
    await _chapter(a, 'c', 4);
    final same = await _chapter(b, 'c', 4);
    final other = await _chapter(b, 'd', 4);
    for (final c in [same, other]) {
      await desktop.beginChapter(c, 4);
      await desktop.savePage(c, 0, '不应传输的对白');
    }
    desktopChoice = _ocrOnly.copyWith(pageOcrIndex: false);
    await service.syncWithDevice(b.deviceId);
    expect(await phone.search('不应传输'), isEmpty);
    desktopChoice = _ocrOnly;
    phoneChoice = _ocrOnly.copyWith(pageOcrIndex: false);
    transport.requests.clear();
    await service.syncWithDevice(b.deviceId);
    expect(transport.requests, isEmpty);
    phoneChoice = _ocrOnly;
    transport.legacy = true;
    await service.syncWithDevice(b.deviceId);
    expect(transport.requests.map((m) => m['op']), ['catalog']);
    transport.legacy = false;
    await b.db.customStatement('UPDATE comics SET is_private=1 WHERE id=?', [
      same.comicId,
    ]);
    await service.syncWithDevice(b.deviceId);
    expect(await phone.search('不应传输'), isEmpty);
    expect(transport.wire.join(), isNot(contains('不应传输的对白')));
    final blocked = await router.call(
      shelf.Request(
        'POST',
        Uri.parse('http://peer${PageOcrProtocol.path}'),
        body: '{}',
      ),
    );
    expect(blocked.statusCode, 401);
  });

  test('清单生成后移入隐私或更换文件，已知摘要也不能再读取此页', () async {
    final target = await _chapter(a, 'f', 1);
    final source = await _chapter(b, 'f', 1);
    await desktop.beginChapter(source, 1);
    await desktop.savePage(source, 0, '隐私调整前才有的文字');
    for (final hide in [true, false]) {
      transport.requests.clear();
      transport.wire.clear();
      transport.beforeRequest = (request) async {
        if (request['op'] != 'download') return;
        if (hide) {
          await b.db.customStatement(
            'UPDATE comics SET is_private=1 WHERE id=?',
            [source.comicId],
          );
        } else {
          await b.db.customStatement(
            'UPDATE file_references SET file_hash=? WHERE chapter_id=?',
            ['sha256-file:${'d' * 64}', source.id],
          );
        }
      };
      await service.syncWithDevice(b.deviceId);
      expect(transport.requests.map((m) => m['op']), contains('download'));
      expect(transport.wire.join(), isNot(contains('隐私调整前才有的文字')));
      expect(
        (await phone.readPageText(
          comicId: target.comicId,
          chapterId: target.id,
          page: 0,
        )).status,
        PageOcrPageStatus.pending,
      );
      await b.db.customStatement('UPDATE comics SET is_private=0 WHERE id=?', [
        source.comicId,
      ]);
    }
  });

  test('长正文和 JSON 转义以实际网络字节分包，拒绝乱序或越界页', () {
    final max = PageOcrEdition.maxTextBytes;
    final pages = [0, 1, 2];
    final record = PageOcrRecord(algorithm: 4, text: '\u0001' * max);
    final data = {for (final p in pages) p: record};
    final packet = PageOcrProtocol.pack(pages, data, maxAlgorithm: 4);
    expect(packet.through, 0);
    expect(
      utf8.encode(jsonEncode(packet.rows)).length,
      lessThan(PageOcrProtocol.maxBytes),
    );
    final edition = PageOcrEdition(
      revision: 'sha256-file:${'a' * 64}',
      pageCount: 3,
    );
    expect(
      PageOcrProtocol.readRecords(packet.rows, edition)[0]!.text,
      record.text,
    );
    expect(
      () => PageOcrProtocol.readPages([2, 1], edition),
      throwsFormatException,
    );
    expect(
      () => PageOcrProtocol.readRecords([
        [3, 4, 'test', 0],
      ], edition),
      throwsFormatException,
    );
  });
}
