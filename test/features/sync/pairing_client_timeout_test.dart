import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_client_impl.dart';

class _StalledPing implements HttpClientAdapter {
  _StalledPing({required this.drip});

  final bool drip;
  bool cancelled = false;
  bool bodyCancelled = false;
  Timer? timer;
  StreamController<Uint8List>? body;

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
        timer?.cancel();
        if (!headers.isCompleted) {
          headers.complete(ResponseBody.fromString('{}', 200));
        }
      }),
    );
    if (drip) {
      body = StreamController<Uint8List>(
        onCancel: () {
          bodyCancelled = true;
          timer?.cancel();
        },
      );
      body!.add(Uint8List.fromList('{'.codeUnits));
      timer = Timer.periodic(const Duration(milliseconds: 2), (_) {
        body!.add(Uint8List.fromList(' '.codeUnits));
      });
      headers.complete(ResponseBody(body!.stream, 200));
    }
    return headers.future;
  }

  @override
  void close({bool force = false}) {
    timer?.cancel();
    unawaited(body?.close());
  }
}

void main() {
  for (final drip in [false, true]) {
    test('设备发现${drip ? '滴流响应' : '等待响应头'}超过总预算会取消真实请求', () async {
      final adapter = _StalledPing(drip: drip);
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final client = PairingClientImpl(
        dio: dio,
        pingTimeout: const Duration(milliseconds: 20),
      );
      await expectLater(
        client.ping('old-dev:80'),
        throwsA(isA<TimeoutException>()),
      );
      await Future<void>.delayed(Duration.zero);
      expect(adapter.cancelled, isTrue);
      if (drip) expect(adapter.bodyCancelled, isTrue);
    });
  }
}
