import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/sync/pairing/data/pairing_client_impl.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_server_impl.dart';
import 'package:flutter_starter/features/sync/pairing/domain/pairing.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/sync_constants.dart';

/// 配对端到端测试：真实启动 shelf HTTP 服务 + dio 客户端走 localhost
void main() {
  late PairingServerImpl server;
  late PairingClientImpl client;

  setUp(() async {
    server = PairingServerImpl()
      ..self = const Device(
        deviceId: 'server-device',
        name: '接收方 Mac',
        platform: DevicePlatform.macOS,
        appVersion: '1.0.0',
      );
    await server.start();
    client = PairingClientImpl();
  });

  tearDown(() async {
    await server.stop();
  });

  // main 内不能声明 getter，用局部函数
  String address() => '127.0.0.1:${server.port}';

  Device initiator() => const Device(
        deviceId: 'client-device',
        name: '发起方 iPhone',
        platform: DevicePlatform.iOS,
      );

  test('ping 返回对端设备信息', () async {
    final remote = await client.ping(address());
    expect(remote.deviceId, 'server-device');
    expect(remote.name, '接收方 Mac');
    expect(remote.platform, DevicePlatform.macOS);
    expect(remote.appVersion, '1.0.0');
  });

  test('完整配对流程：验证码正确 → 返回 token 并回调落库', () async {
    final code = server.enterPairingMode();

    Device? pairedPeer;
    PairingCredential? issuedCredential;
    server.onPeerPaired = (device, credential) async {
      pairedPeer = device;
      issuedCredential = credential;
    };

    final credential = await client.confirmPairing(
      address: address(),
      code: code,
      initiator: initiator(),
    );

    expect(credential.token, hasLength(64)); // 256-bit hex
    expect(pairedPeer, isNotNull);
    expect(pairedPeer!.deviceId, 'client-device');
    expect(issuedCredential!.token, credential.token); // 双方持有同一 token
    // 配对成功后验证码一次性失效
    expect(server.isPairingModeActive, isFalse);
  });

  test('接收方落库失败时配对请求被拒绝', () async {
    final code = server.enterPairingMode();
    server.onPeerPaired = (device, credential) async {
      throw StateError('db write failed');
    };

    await expectLater(
      client.confirmPairing(
        address: address(),
        code: code,
        initiator: initiator(),
      ),
      throwsA(isA<PairingRejectedException>()
          .having((e) => e.reason, 'reason', contains('保存配对信息失败'))),
    );
  });

  test('未开启配对模式时请求被拒绝', () async {
    expect(
      () => client.confirmPairing(
        address: address(),
        code: '123456',
        initiator: initiator(),
      ),
      throwsA(isA<PairingRejectedException>()
          .having((e) => e.reason, 'reason', contains('未开启配对模式'))),
    );
  });

  test('验证码错误累计尝试并提示剩余次数', () async {
    server.enterPairingMode();

    await expectLater(
      () => client.confirmPairing(
        address: address(),
        code: '000000',
        initiator: initiator(),
      ),
      throwsA(isA<PairingRejectedException>()
          .having((e) => e.reason, 'reason', contains('剩余 4 次机会'))),
    );
  });

  test('连续 5 次错误后锁定并退出配对模式', () async {
    server.enterPairingMode();

    for (var i = 0; i < SyncConstants.pairingMaxAttempts; i++) {
      try {
        await client.confirmPairing(
          address: address(),
          code: '000000',
          initiator: initiator(),
        );
      } on PairingRejectedException {
        // 忽略，继续触发锁定
      }
    }

    expect(server.isPairingModeActive, isFalse);
    // 锁定后即使重开也需要新的验证码（旧会话已退出）
    expect(
      () => client.confirmPairing(
        address: address(),
        code: '000000',
        initiator: initiator(),
      ),
      throwsA(isA<PairingRejectedException>()),
    );
  });

  test('验证码一次性：成功配对后同码再试被拒绝', () async {
    final code = server.enterPairingMode();
    await client.confirmPairing(
      address: address(),
      code: code,
      initiator: initiator(),
    );

    // 对端重新开启生成新码前，旧码不可复用
    expect(
      () => client.confirmPairing(
        address: address(),
        code: code,
        initiator: initiator(),
      ),
      throwsA(isA<PairingRejectedException>()
          .having((e) => e.reason, 'reason', contains('未开启配对模式'))),
    );
  });

  test('连接不存在的端口抛出异常（连接测试离线场景）', () async {
    // 绑定后立即释放，得到一个几乎必然无监听的端口
    final probe = await ServerSocket.bind('127.0.0.1', 0);
    final deadPort = probe.port;
    await probe.close();

    await expectLater(
      client.ping('127.0.0.1:$deadPort'),
      throwsA(anything),
    );
  });
}
