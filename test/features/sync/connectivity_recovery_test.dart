import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/sync/connectivity/data/device_connectivity_service_impl.dart';
import 'package:flutter_starter/features/sync/connectivity/domain/device_connectivity.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/identity/domain/token_store.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/pairing/domain/pairing.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_client_impl.dart';

class _Tokens implements SyncTokenStore {
  @override
  Future<String?> read(String deviceId) async => null;
  @override
  Future<void> write(String deviceId, String token) async {}
  @override
  Future<void> delete(String deviceId) async {}
  @override
  Future<List<String>> listDeviceIds() async => [];
}

class _Ping implements PairingClient {
  _Ping(this.handler);
  final Future<Device> Function(String) handler;
  final List<String> calls = [];

  @override
  Future<Device> ping(String address) {
    calls.add(address);
    return handler(address);
  }

  @override
  Future<PairingCredential> confirmPairing({
    required String address,
    required String code,
    required Device initiator,
  }) => throw UnimplementedError();
}

class _PairedTokens extends _Tokens {
  @override
  Future<String?> read(String deviceId) async => 'trusted';
}

class _SlowWhoami extends SyncClient {
  final response = Completer<bool>();

  @override
  Future<bool> whoami({
    required String address,
    required String token,
    required String selfDeviceId,
  }) => response.future;
}

class _ProbeDeadlineAdapter implements HttpClientAdapter {
  _ProbeDeadlineAdapter({required this.stallPing});
  final bool stallPing;
  bool cancelled = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/ping') && !stallPing) {
      return ResponseBody.fromString(
        '{"deviceId":"peer","name":"Peer","platform":"macOS"}',
        200,
      );
    }
    final response = Completer<ResponseBody>();
    unawaited(
      cancelFuture?.then((_) {
        cancelled = true;
        response.complete(ResponseBody.fromString('{}', 200));
      }),
    );
    return response.future;
  }

  @override
  void close({bool force = false}) {}
}

const _peer = Device(
  deviceId: 'peer',
  name: 'Peer',
  platform: DevicePlatform.macOS,
);

DeviceConnectivityServiceImpl _service(_Ping ping) =>
    DeviceConnectivityServiceImpl(
      pingClient: ping,
      syncClient: SyncClient(),
      tokenStore: _Tokens(),
      selfDeviceId: () async => 'self',
      probeInterval: const Duration(seconds: 10),
    );

void main() {
  test('首次候选探测和同步解析共享同一结果，不提前返回 null', () async {
    final response = Completer<Device>();
    final ping = _Ping((_) => response.future);
    final service = _service(ping);
    addTearDown(service.dispose);
    service.noteCandidate('peer', 'new:80');
    var resolved = false;
    final address = service.resolveAddress('peer').then((value) {
      resolved = true;
      return value;
    });
    await Future<void>.delayed(Duration.zero);
    expect(resolved, isFalse);
    expect(ping.calls, ['new:80']);
    response.complete(_peer);
    expect(await address, 'new:80');
    expect(service.of('peer')?.isOnline, isTrue);
  });

  test('旧地址失败后使用探测期间收到的新候选，并去重相同地址', () async {
    final old = Completer<Device>();
    final ping = _Ping(
      (address) async => address == 'old:80' ? await old.future : _peer,
    );
    final service = _service(ping);
    addTearDown(service.dispose);
    service.confirmReachable('peer', 'old:80');
    final first = service.probe('peer');
    service.noteCandidate('peer', 'new:80');
    final second = service.resolveAddress('peer');
    old.completeError(StateError('old address disconnected'));
    expect(await first, 'new:80');
    expect(await second, 'new:80');
    expect(ping.calls, ['old:80', 'new:80']);
  });

  testWidgets('一次失败后周期探测仍会重连，无需再次收到 mDNS', (tester) async {
    var reachable = false;
    final ping = _Ping((_) async {
      if (!reachable) throw StateError('network unavailable');
      return _peer;
    });
    final service = _service(ping);
    service.noteCandidate('peer', 'peer:80');
    await tester.pump();
    expect(service.of('peer')?.status, Reachability.unreachable);
    reachable = true;
    await tester.pump(const Duration(seconds: 10));
    expect(service.of('peer')?.isOnline, isTrue);
    expect(ping.calls, ['peer:80', 'peer:80']);
    await service.dispose();
  });

  test('地址对应其他设备时拒绝确认在线', () async {
    final ping = _Ping(
      (_) async => const Device(
        deviceId: 'someone-else',
        name: 'Other',
        platform: DevicePlatform.macOS,
      ),
    );
    final service = _service(ping);
    addTearDown(service.dispose);
    expect(await service.probe('peer', candidateAddress: 'reused:80'), isNull);
    expect(service.of('peer')?.isOnline, isFalse);
    expect(service.of('peer')?.failure, contains('其他设备'));
    expect(ping.calls, ['reused:80']);
  });

  test('Lost 确实清除 candidate，已确认地址仍保留供重连', () async {
    final service = _service(_Ping((_) async => _peer));
    addTearDown(service.dispose);
    service.confirmReachable('peer', 'peer:80');
    service.noteCandidateLost('peer');
    expect(service.of('peer')?.candidateAddress, isNull);
    expect(service.of('peer')?.confirmedAddress, 'peer:80');
    expect(service.of('peer')?.isOnline, isTrue);
  });

  test('业务成功后的在线状态不被较早探测的迟到失败覆盖', () async {
    final response = Completer<Device>();
    final service = _service(_Ping((_) => response.future));
    addTearDown(service.dispose);
    final pending = service.probe('peer', candidateAddress: 'peer:80');
    service.confirmReachable('peer', 'peer:80');
    response.completeError(StateError('old request failed'));
    expect(await pending, 'peer:80');
    expect(service.of('peer')?.isOnline, isTrue);
  });

  test('销毁后忽略在途探测结果，不重启周期定时器', () async {
    final response = Completer<Device>();
    final service = _service(_Ping((_) => response.future));
    final pending = service.probe('peer', candidateAddress: 'peer:80');
    await service.dispose();
    response.complete(_peer);
    expect(await pending, isNull);
    expect(service.of('peer')?.isOnline, isFalse);
    service.noteCandidate('new', 'new:80');
    expect(service.of('new'), isNull);
  });

  for (final slowPing in [true, false]) {
    testWidgets('${slowPing ? 'ping' : 'whoami'}超过旧三秒限制仍等待客户端完整结果', (
      tester,
    ) async {
      final response = Completer<Device>();
      final auth = _SlowWhoami();
      final service = DeviceConnectivityServiceImpl(
        pingClient: _Ping(
          (_) async => slowPing ? await response.future : _peer,
        ),
        syncClient: auth,
        tokenStore: slowPing ? _Tokens() : _PairedTokens(),
        selfDeviceId: () async => 'self',
      );
      var completed = false;
      final pending = service.probe('peer', candidateAddress: 'peer:80').then((
        value,
      ) {
        completed = true;
        return value;
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(completed, isFalse);
      if (slowPing) {
        response.complete(_peer);
      } else {
        auth.response.complete(true);
      }
      await tester.pump();
      expect(await pending, 'peer:80');
      expect(service.of('peer')?.isOnline, isTrue);
      await service.dispose();
    });
  }

  for (final stallPing in [true, false]) {
    test('${stallPing ? 'ping' : 'whoami'}客户端预算用尽时取消请求并结束共享探测', () async {
      final adapter = _ProbeDeadlineAdapter(stallPing: stallPing);
      final dio = Dio()..httpClientAdapter = adapter;
      final service = DeviceConnectivityServiceImpl(
        pingClient: PairingClientImpl(
          dio: dio,
          pingTimeout: const Duration(milliseconds: 20),
        ),
        syncClient: SyncClient(
          dio: dio,
          metadataTimeout: const Duration(milliseconds: 20),
        ),
        tokenStore: _PairedTokens(),
        selfDeviceId: () async => 'self',
      );
      addTearDown(service.dispose);
      addTearDown(() => dio.close(force: true));
      service.noteCandidate('peer', 'peer:80');
      expect(await service.resolveAddress('peer'), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(adapter.cancelled, isTrue);
      expect(service.of('peer')?.failure, contains('超时'));
      expect(service.of('peer')?.isOnline, isFalse);
    });
  }
}
