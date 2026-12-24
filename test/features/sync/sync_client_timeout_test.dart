import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';

/// Real Dio request/response handling without a TCP port. The peer can stall
/// before headers or drip a body indefinitely; cancellation releases both.
class _StallingAdapter implements HttpClientAdapter {
  _StallingAdapter({this.dripBody = false});

  final bool dripBody;
  bool cancelled = false;
  bool bodyCancelled = false;
  Timer? _timer;
  StreamController<Uint8List>? _body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final headers = Completer<ResponseBody>();
    unawaited(
      cancelFuture?.then((_) {
        cancelled = true;
        _timer?.cancel();
        unawaited(_body?.close());
        if (!headers.isCompleted) {
          headers.complete(ResponseBody.fromString('{}', 200));
        }
      }),
    );
    if (dripBody) {
      final body = _body = StreamController<Uint8List>(
        onCancel: () {
          bodyCancelled = true;
          _timer?.cancel();
        },
      );
      body.add(Uint8List.fromList('{"events":['.codeUnits));
      _timer = Timer.periodic(const Duration(milliseconds: 2), (_) {
        body.add(Uint8List.fromList(' '.codeUnits));
      });
      headers.complete(ResponseBody(body.stream, 200));
    }
    return headers.future;
  }

  @override
  void close({bool force = false}) {
    _timer?.cancel();
    unawaited(_body?.close());
  }
}

void main() {
  final requests = <String, Future<Object?> Function(SyncClient)>{
    '连接校验': (client) =>
        client.whoami(address: 'peer:80', token: 'token', selfDeviceId: 'self'),
    '进度快照': (client) => client.fetchProgress(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
    ),
    '分页拉取': (client) => client.pullEventPage(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
    ),
    '事件推送': (client) => client.pushEvents(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
      events: [],
    ),
    '漫画库': (client) => client.fetchLibrary(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
    ),
    '漫画清单': (client) => client.fetchManifest(
      address: 'peer:80',
      token: 'token',
      selfDeviceId: 'self',
      comicSyncKey: 'comic',
    ),
  };
  for (final entry in requests.entries) {
    test('${entry.key}在等待响应头超时后取消底层请求', () async {
      final adapter = _StallingAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final client = SyncClient(
        dio: dio,
        metadataTimeout: const Duration(milliseconds: 20),
      );

      await expectLater(
        entry.value(client),
        throwsA(
          isA<SyncHttpException>()
              .having((error) => error.message, 'message', contains('超时'))
              .having((error) => error.isOffline, 'isOffline', isTrue),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(adapter.cancelled, isTrue);
    });
  }

  for (final bytes in [false, true]) {
    test('${bytes ? '进度快照' : '事件分页'}持续接收零碎数据也会在总预算后取消并关闭源流', () async {
      final adapter = _StallingAdapter(dripBody: true);
      final dio = Dio(BaseOptions(receiveTimeout: const Duration(seconds: 5)))
        ..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final client = SyncClient(
        dio: dio,
        metadataTimeout: const Duration(milliseconds: 30),
      );

      await expectLater(
        bytes
            ? client.fetchProgress(
                address: 'peer:80',
                token: 'token',
                selfDeviceId: 'self',
              )
            : client.pullEventPage(
                address: 'peer:80',
                token: 'token',
                selfDeviceId: 'self',
              ),
        throwsA(isA<SyncHttpException>()),
      );
      await Future<void>.delayed(Duration.zero);
      expect(adapter.cancelled, isTrue);
      expect(adapter.bodyCancelled, isTrue);
    });
  }
}
