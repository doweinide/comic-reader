import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/sync/application/library_merge_service.dart';
import 'package:flutter_starter/features/sync/connectivity/domain/device_connectivity.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_server_impl.dart';
import 'package:flutter_starter/features/sync/pairing/domain/pairing.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';

import 'connectivity_and_scheduler_test.dart'
    show FakePairingClient, MemoryTokenStore;
import 'devices_controller_test.dart'
    show FakeDeviceDiscovery, MemorySecureStorage;

class _Server extends PairingServerImpl {
  int starts = 0;
  int stops = 0;
  Completer<void>? starting;
  late Future<void> Function(Device, PairingCredential) confirmPeer;

  @override
  set onPeerPaired(Future<void> Function(Device, PairingCredential) callback) {
    confirmPeer = callback;
  }

  @override
  Future<void> start() async {
    starts++;
    await starting?.future;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  int get port => 1234;
  @override
  String get localAddress => 'self:1234';
}

class _Connectivity implements DeviceConnectivity {
  final Map<String, DeviceReachability> states = {};
  final List<String> candidates = [];
  final Map<String, String> confirmed = {};
  String? probedAddress;
  @override
  void noteCandidate(String deviceId, String address) {
    candidates.add(address);
    states[deviceId] = DeviceReachability(
      deviceId: deviceId,
      status: Reachability.unknown,
      candidateAddress: address,
    );
  }

  @override
  DeviceReachability? of(String deviceId) => states[deviceId];
  @override
  Future<String?> probe(String deviceId, {String? candidateAddress}) async {
    probedAddress = candidateAddress;
    return candidateAddress;
  }

  @override
  Stream<Map<String, DeviceReachability>> watchAll() => const Stream.empty();
  @override
  Set<String> get onlineIds => {};
  @override
  void confirmReachable(String deviceId, String address) {
    confirmed[deviceId] = address;
  }

  @override
  Future<void> dispose() async {}
  @override
  void noteCandidateLost(String deviceId) {}
  @override
  Future<String?> resolveAddress(String deviceId) async => confirmed[deviceId];
}

class _InitialMerge implements LibraryMergeService {
  final peers = <Device>[];

  @override
  Future<void> syncNewPairing(
    String deviceId,
    Future<Device?> Function() resolvePeer,
  ) async {
    final peer = await resolvePeer();
    if (peer != null) peers.add(peer);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingTokens extends MemoryTokenStore {
  @override
  Future<void> delete(String deviceId) async =>
      throw StateError('cannot persist revocation');
}

class _DelayedTokens extends MemoryTokenStore {
  Completer<void>? writeGate;
  final writing = Completer<void>();

  @override
  Future<void> write(String deviceId, String token) async {
    if (deviceId == 'canonical' && token == 'trusted' && writeGate != null) {
      writing.complete();
      await writeGate!.future;
      writeGate = null;
    }
    await super.write(deviceId, token);
  }
}

class _DelayedRepository extends DeviceRepositoryImpl {
  _DelayedRepository(AppDatabase db) : super(DeviceLocalDataSource(db));

  Completer<void>? upsertGate;
  final writing = Completer<void>();
  bool failCanonicalUpsert = false;
  bool failedUpsert = false;

  @override
  Future<void> upsertDevice(Device device) async {
    if (device.deviceId == 'canonical' && failCanonicalUpsert) {
      failedUpsert = true;
      throw StateError('cannot persist canonical device');
    }
    if (device.deviceId == 'canonical' && upsertGate != null) {
      writing.complete();
      await upsertGate!.future;
      upsertGate = null;
    }
    await super.upsertDevice(device);
  }
}

class _Pairing extends FakePairingClient {
  final Map<String, Device> peers = {};
  final Map<String, Completer<void>> gates = {};
  final Map<String, int> calls = {};
  PairingCredential? credential;
  final confirming = Completer<void>();

  @override
  Future<Device> ping(String address) async {
    calls.update(address, (count) => count + 1, ifAbsent: () => 1);
    await gates[address]?.future;
    return peers[address] ?? (throw StateError('offline'));
  }

  @override
  Future<PairingCredential> confirmPairing({
    required String address,
    required String code,
    required Device initiator,
  }) async {
    confirming.complete();
    return credential!;
  }
}

class _AuthenticatedClient extends SyncClient {
  bool authenticated = true;
  Completer<void>? authGate;
  int authCalls = 0;

  @override
  Future<bool> whoami({
    required String address,
    required String token,
    required String selfDeviceId,
  }) async {
    authCalls++;
    await authGate?.future;
    return authenticated;
  }
}

Future<void> _waitUntil(Future<bool> Function() predicate) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (!await predicate()) {
    if (DateTime.now().isAfter(deadline)) fail('condition did not complete');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late _Server server;
  late _Connectivity connectivity;
  late FakeDeviceDiscovery discovery;
  late MemoryTokenStore tokens;
  late _Pairing pairing;
  late _AuthenticatedClient syncClient;
  late _DelayedRepository repository;
  late _InitialMerge initialMerge;

  Future<void> setup({MemoryTokenStore? tokenStore}) async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    server = _Server();
    connectivity = _Connectivity();
    discovery = FakeDeviceDiscovery();
    tokens = tokenStore ?? MemoryTokenStore();
    pairing = _Pairing();
    syncClient = _AuthenticatedClient();
    repository = _DelayedRepository(db);
    initialMerge = _InitialMerge();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        secureStorageProvider.overrideWithValue(MemorySecureStorage()),
        pairingServerProvider.overrideWithValue(server),
        deviceConnectivityProvider.overrideWithValue(connectivity),
        deviceDiscoveryProvider.overrideWithValue(discovery),
        syncTokenStoreProvider.overrideWithValue(tokens),
        pairingClientProvider.overrideWithValue(pairing),
        syncClientProvider.overrideWithValue(syncClient),
        deviceRepositoryProvider.overrideWithValue(repository),
        libraryMergeServiceProvider.overrideWithValue(initialMerge),
      ],
    );
    addTearDown(() async {
      await container.read(devicesControllerProvider.notifier).stop();
      container.dispose();
      await db.close();
    });
  }

  const saved = Device(
    deviceId: 'peer',
    name: 'Mac',
    platform: DevicePlatform.macOS,
    address: 'saved:80',
    pairStatus: PairStatus.paired,
  );

  const fingerprint = '1234567890abcdef1234567890abcdef';
  const phone = Device(
    deviceId: 'first-install',
    name: '我的 Android',
    platform: DevicePlatform.android,
    pairingFingerprint: fingerprint,
    address: 'phone:1234',
  );

  test('通过验证码重配对只替换同一 Android 安装，保留同名设备', () async {
    await setup();
    final controller = container.read(devicesControllerProvider.notifier);
    expect(await controller.start(), isTrue);
    await server.confirmPeer(
      phone,
      PairingCredential(token: 'original', pairedAt: DateTime.now()),
    );
    await server.confirmPeer(
      const Device(
        deviceId: 'different-phone',
        name: '我的 Android',
        platform: DevicePlatform.android,
      ),
      PairingCredential(token: 'different', pairedAt: DateTime.now()),
    );
    await server.confirmPeer(
      phone.copyWith(deviceId: 'reinstall'),
      PairingCredential(token: 'replacement', pairedAt: DateTime.now()),
    );

    expect(
      (await repository.getDevices()).map((device) => device.deviceId),
      unorderedEquals(['reinstall', 'different-phone']),
    );
    expect(await repository.getPairedInstallation(fingerprint), 'reinstall');
    expect(await tokens.read(phone.deviceId), isNull);
    expect(await tokens.read('reinstall'), 'replacement');
    expect(await tokens.read('different-phone'), 'different');
  });

  test('旧配对撤销失败时保留原安装，不留下新的令牌或设备记录', () async {
    await setup(tokenStore: _FailingTokens());
    final controller = container.read(devicesControllerProvider.notifier);
    expect(await controller.start(), isTrue);
    await server.confirmPeer(
      phone,
      PairingCredential(token: 'original', pairedAt: DateTime.now()),
    );
    await expectLater(
      server.confirmPeer(
        phone.copyWith(deviceId: 'reinstall'),
        PairingCredential(token: 'replacement', pairedAt: DateTime.now()),
      ),
      throwsStateError,
    );

    expect((await repository.getDevices()).single.deviceId, phone.deviceId);
    expect(await repository.getPairedInstallation(fingerprint), phone.deviceId);
    expect(await tokens.read(phone.deviceId), 'original');
    expect(await tokens.read('reinstall'), isNull);
  });

  test('发起配对的令牌验证失败时保留同一 Android 的原配对', () async {
    await setup();
    final controller = container.read(devicesControllerProvider.notifier);
    expect(await controller.start(), isTrue);
    await server.confirmPeer(
      phone,
      PairingCredential(token: 'original', pairedAt: DateTime.now()),
    );
    final replacement = phone.copyWith(deviceId: 'reinstall');
    pairing.peers[replacement.address!] = replacement;
    pairing.credential = PairingCredential(
      token: 'invalid',
      pairedAt: DateTime.now(),
      peerDeviceId: replacement.deviceId,
      peerPairingFingerprint: fingerprint,
    );
    syncClient.authenticated = false;
    expect(await controller.pairWith(replacement, '123456'), isFalse);
    expect((await repository.getDevices()).single.deviceId, phone.deviceId);
    expect(await tokens.read(phone.deviceId), 'original');
    expect(await tokens.read('reinstall'), isNull);
  });

  test('由输入验证码的一端在令牌验证成功后发起首次同步', () async {
    await setup();
    final controller = container.read(devicesControllerProvider.notifier);
    await controller.start();
    final inboundPeer = saved.copyWith(deviceId: 'inbound', address: 'in:90');
    await server.confirmPeer(
      inboundPeer,
      PairingCredential(token: 'inbound-token', pairedAt: DateTime.now()),
    );
    expect(initialMerge.peers, isEmpty);

    pairing.peers[saved.address!] = saved;
    pairing.credential = PairingCredential(
      token: 'new-token',
      pairedAt: DateTime.now(),
      peerDeviceId: saved.deviceId,
    );
    syncClient.authGate = Completer<void>();
    final paired = controller.pairWith(saved, '123456');
    await _waitUntil(() async => syncClient.authCalls > 0);
    expect(initialMerge.peers, isEmpty);
    expect(await tokens.read(saved.deviceId), 'new-token');
    syncClient.authGate!.complete();

    expect(await paired, isTrue);
    await _waitUntil(() async => initialMerge.peers.isNotEmpty);
    expect(initialMerge.peers.single.deviceId, saved.deviceId);
    expect(initialMerge.peers.single.address, saved.address);
  });

  test('设备管理可在服务启动前打开，最后一个视图关闭时立即撤销码', () async {
    await setup();
    final controller = container.read(devicesControllerProvider.notifier);
    final closeFirst = controller.showPairingCode();
    expect(server.currentCode, isNull);

    expect(await controller.start(), isTrue);
    final code = container.read(devicesControllerProvider).invite?.code;
    expect(code, matches(RegExp(r'^\d{6}$')));
    expect(code, server.currentCode);
    final closeSecond = controller.showPairingCode();
    closeFirst();
    closeFirst();
    expect(server.currentCode, code);

    closeSecond();
    expect(server.currentCode, isNull);
    expect(container.read(devicesControllerProvider).invite, isNull);
  });

  test('并发启动只创建一个服务，避免多端口和重复广播', () async {
    await setup();
    server.starting = Completer<void>();
    final controller = container.read(devicesControllerProvider.notifier);
    final first = controller.start();
    final second = controller.start();
    await Future<void>.delayed(Duration.zero);
    server.starting!.complete();
    expect(await first, isTrue);
    expect(await second, isTrue);
    expect(server.starts, 1);
    expect(discovery.advertising, isTrue);
  });

  test('启动期间停止会等待启动完成并完整停止服务', () async {
    await setup();
    server.starting = Completer<void>();
    final controller = container.read(devicesControllerProvider.notifier);
    final starting = controller.start();
    final stopping = controller.stop();
    await Future<void>.delayed(Duration.zero);
    server.starting!.complete();
    await starting;
    await stopping;
    expect(server.stops, 1);
    expect(discovery.advertising, isFalse);
    expect(container.read(devicesControllerProvider).serviceRunning, isFalse);
  });

  test('启动从已配对记录恢复候选地址，不依赖 mDNS 重发', () async {
    await setup();
    await tokens.write('peer', 'trusted');
    await container.read(deviceRepositoryProvider).upsertDevice(saved);
    await container.read(devicesControllerProvider.notifier).start();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(connectivity.candidates, ['saved:80']);
  });

  test('手动连接测试直接使用已保存地址，支持尚未收到发现事件的设备', () async {
    await setup();
    await tokens.write('peer', 'trusted');
    await container.read(deviceRepositoryProvider).upsertDevice(saved);
    final controller = container.read(devicesControllerProvider.notifier);
    expect(await controller.testConnection(saved), isTrue);
    expect(connectivity.probedAddress, 'saved:80');
  });

  test('撤销令牌持久化失败时保留设备记录，避免出现已解除的假象', () async {
    await setup(tokenStore: _FailingTokens());
    await tokens.write('peer', 'trusted');
    await container.read(deviceRepositoryProvider).upsertDevice(saved);
    final controller = container.read(devicesControllerProvider.notifier);
    await expectLater(controller.unpair('peer'), throwsStateError);
    expect(
      await container.read(deviceRepositoryProvider).getDevice('peer'),
      isNotNull,
    );
    expect(await tokens.read('peer'), 'trusted');
  });

  test('启动校正已鉴权的历史别名，保留同名但真实身份不同的设备', () async {
    await setup();
    final repository = container.read(deviceRepositoryProvider);
    final canonical = saved.copyWith(deviceId: 'canonical');
    final other = saved.copyWith(deviceId: 'another', address: 'other:80');
    for (final device in [saved, canonical, other]) {
      await tokens.write(device.deviceId, 'trusted');
      await repository.upsertDevice(device);
    }
    pairing.peers['saved:80'] = canonical;
    pairing.peers['other:80'] = other;
    await container.read(devicesControllerProvider.notifier).start();
    await _waitUntil(() async => await repository.getDevice('peer') == null);
    expect((await repository.getDevices()).map((d) => d.deviceId).toSet(), {
      'canonical',
      'another',
    });
    expect(await tokens.read('peer'), isNull);
    expect(await tokens.read('canonical'), 'trusted');
    expect(await tokens.read('another'), 'trusted');
  });

  test('地址被其他设备占用且旧令牌不被接受时不合并或删除', () async {
    await setup();
    final repository = container.read(deviceRepositoryProvider);
    await tokens.write('peer', 'old-token');
    await repository.upsertDevice(saved);
    pairing.peers['saved:80'] = saved.copyWith(deviceId: 'stranger');
    syncClient.authenticated = false;
    await container.read(devicesControllerProvider.notifier).start();
    await _waitUntil(() async => syncClient.authCalls == 1);
    await Future<void>.delayed(Duration.zero);
    expect(await repository.getDevice('peer'), isNotNull);
    expect(await repository.getDevice('stranger'), isNull);
    expect(await tokens.read('peer'), 'old-token');
    expect(await tokens.read('stranger'), isNull);
  });

  test('身份校正等待鉴权时解除旧设备不会被迟到响应恢复', () async {
    await setup();
    final repository = container.read(deviceRepositoryProvider);
    await tokens.write('peer', 'trusted');
    await repository.upsertDevice(saved);
    pairing.peers['saved:80'] = saved.copyWith(deviceId: 'canonical');
    syncClient.authGate = Completer<void>();
    final controller = container.read(devicesControllerProvider.notifier);
    await controller.start();
    await _waitUntil(() async => syncClient.authCalls == 1);
    await controller.unpair('peer');
    syncClient.authGate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await repository.getDevices(), isEmpty);
    expect(await tokens.read('canonical'), isNull);
  });

  test('附近设备按端点真实身份合并 dev 重名缓存，拒绝旧端口并保留同名其他设备', () async {
    await setup();
    final controller = container.read(devicesControllerProvider.notifier);
    await controller.start();
    pairing.peers['live:80'] = saved.copyWith(deviceId: 'real-mac');
    pairing.peers['other:80'] = saved.copyWith(deviceId: 'another-mac');
    for (final id in ['old-service', 'old-service (2)', 'old-service (3)']) {
      discovery.emitFound(saved.copyWith(deviceId: id, address: 'live:80'));
    }
    discovery.emitFound(
      saved.copyWith(deviceId: 'dead-service', address: 'dead:80'),
    );
    discovery.emitFound(
      saved.copyWith(deviceId: 'another-service', address: 'other:80'),
    );
    await _waitUntil(
      () async => container.read(devicesControllerProvider).nearby.length == 2,
    );
    expect(container.read(devicesControllerProvider).nearby.keys.toSet(), {
      'real-mac',
      'another-mac',
    });
    discovery.emitLost('old-service (2)');
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(devicesControllerProvider).nearby.containsKey('real-mac'),
      isTrue,
    );
    discovery.emitLost('old-service');
    discovery.emitLost('old-service (3)');
    await _waitUntil(
      () async => container.read(devicesControllerProvider).nearby.length == 1,
    );
    expect(container.read(devicesControllerProvider).nearby.keys, [
      'another-mac',
    ]);
  });

  test('已配对设备的多个旧服务名不会重新进入附近未配对列表', () async {
    await setup();
    await tokens.write('peer', 'trusted');
    await container.read(deviceRepositoryProvider).upsertDevice(saved);
    pairing.peers['saved:80'] = saved;
    await container.read(devicesControllerProvider.notifier).start();
    discovery.emitFound(saved.copyWith(deviceId: 'peer (2)'));
    discovery.emitFound(saved.copyWith(deviceId: 'peer (3)'));
    await _waitUntil(() async {
      final state = container.read(devicesControllerProvider);
      return state.nearby.isNotEmpty && state.paired.length == 1;
    });
    expect(container.read(devicesControllerProvider).nearby.keys, ['peer']);
    expect(container.read(devicesControllerProvider).nearbyUnpaired, isEmpty);
  });

  test('同一身份更新端口后，旧探测迟到不能覆盖新地址，Lost 后不重新入列', () async {
    await setup();
    await container.read(devicesControllerProvider.notifier).start();
    pairing.peers['old:80'] = saved;
    pairing.peers['new:90'] = saved;
    final oldGate = Completer<void>();
    pairing.gates['old:80'] = oldGate;
    discovery.emitFound(saved.copyWith(address: 'old:80'));
    await _waitUntil(() async => pairing.calls['old:80'] == 1);
    discovery.emitFound(saved.copyWith(address: 'new:90'));
    await _waitUntil(
      () async =>
          container.read(devicesControllerProvider).nearby['peer']?.address ==
          'new:90',
    );
    oldGate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(devicesControllerProvider).nearby['peer']?.address,
      'new:90',
    );

    final pending = Completer<void>();
    pairing.gates['new:90'] = pending;
    discovery.emitFound(saved.copyWith(address: 'new:90'));
    await _waitUntil(() async => pairing.calls['new:90'] == 2);
    discovery.emitLost('peer');
    await _waitUntil(
      () async => container.read(devicesControllerProvider).nearby.isEmpty,
    );
    pending.complete();
    await Future<void>.delayed(Duration.zero);
    expect(container.read(devicesControllerProvider).nearby, isEmpty);
  });

  for (final delayToken in [true, false]) {
    for (final action in ['canonical', 'peer', 'pair-again']) {
      final stage = delayToken ? '令牌写入' : '设备行写入';
      final intent = action == 'pair-again' ? '重新配对原身份' : '解除$action身份';
      test('身份校正$stage挂起时$intent，提交不会交错覆盖最新信任', () async {
        final delayedTokens = _DelayedTokens();
        await setup(tokenStore: delayedTokens);
        await tokens.write('peer', 'trusted');
        await repository.upsertDevice(saved);
        pairing.peers['saved:80'] = saved.copyWith(deviceId: 'canonical');
        final gate = Completer<void>();
        if (delayToken) {
          delayedTokens.writeGate = gate;
        } else {
          repository.upsertGate = gate;
        }
        final controller = container.read(devicesControllerProvider.notifier);
        await controller.start();
        await (delayToken
            ? delayedTokens.writing.future
            : repository.writing.future);

        if (action == 'pair-again') {
          // 原 ID 通过新一次验证码配对重新被确认；较早的校正不能删掉新令牌。
          pairing.peers['saved:80'] = saved;
          pairing.credential = PairingCredential(
            token: 'new-trust',
            pairedAt: DateTime.now(),
            peerDeviceId: 'peer',
          );
          final paired = controller.pairWith(saved, '123456');
          await pairing.confirming.future;
          gate.complete();
          expect(await paired, isTrue);
          expect(await tokens.read('peer'), 'new-trust');
          expect(
            (await repository.getDevice('peer'))?.pairStatus,
            PairStatus.paired,
          );
        } else {
          var revoked = false;
          final unpairing = controller
              .unpair(action)
              .then((_) => revoked = true);
          await Future<void>.delayed(Duration.zero);
          expect(revoked, isFalse);
          gate.complete();
          await unpairing;
          expect(await tokens.read('peer'), isNull);
          expect(await tokens.read('canonical'), isNull);
          expect(await repository.getDevices(), isEmpty);
        }
      });
    }
  }

  test('身份校正已写真实令牌但设备行失败后，撤销旧身份也清除孤儿令牌', () async {
    await setup();
    await tokens.write('peer', 'trusted');
    await repository.upsertDevice(saved);
    repository.failCanonicalUpsert = true;
    pairing.peers['saved:80'] = saved.copyWith(deviceId: 'canonical');
    final controller = container.read(devicesControllerProvider.notifier);
    await controller.start();
    await _waitUntil(() async => repository.failedUpsert);
    expect(await tokens.read('canonical'), 'trusted');
    await controller.unpair('peer');
    expect(await tokens.read('canonical'), isNull);
    expect(await tokens.read('peer'), isNull);
    expect(await repository.getDevices(), isEmpty);
    await controller.stop();
    await controller.start();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await repository.getDevices(), isEmpty);
  });
}
