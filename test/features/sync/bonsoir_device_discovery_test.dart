import 'dart:async';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/sync/discovery/data/bonsoir_device_discovery.dart';
import 'package:flutter_starter/features/sync/discovery/domain/device_discovery.dart';

class _FakeResolver with ServiceResolver {
  @override
  Future<void> resolveService(BonsoirService service) async {}

  @override
  bool supportsMdnsHostname() => true;
}

class _FakeDiscovery implements BonsoirDiscovery {
  _FakeDiscovery({this.initializeGate, this.startError, this.onStart});

  final Completer<void>? initializeGate;
  final Object? startError;
  final void Function(_FakeDiscovery)? onStart;
  final events = StreamController<BonsoirDiscoveryEvent>.broadcast(sync: true);
  int starts = 0;
  int stops = 0;

  @override
  final type = '_comicreader._tcp';
  @override
  final ServiceResolver serviceResolver = _FakeResolver();
  @override
  bool isReady = false;
  @override
  bool isStopped = false;
  @override
  Stream<BonsoirDiscoveryEvent> get eventStream => events.stream;

  @override
  Future<void> initialize() async {
    await initializeGate?.future;
    isReady = true;
  }

  @override
  Future<void> start() async {
    starts++;
    if (startError != null) throw startError!;
    onStart?.call(this);
  }

  @override
  Future<void> stop() async {
    stops++;
    isStopped = true;
  }
}

Future<void> _waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(condition(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('并发 discover 共享启动，start 期间立即发出的结果也能收到', () async {
    final gate = Completer<void>();
    final service = BonsoirService.ignoreNorms(
      name: 'peer-now',
      type: '_comicreader._tcp',
      port: 8080,
      hostAddresses: const ['192.168.1.9'],
    );
    final fake = _FakeDiscovery(
      initializeGate: gate,
      onStart: (fake) => fake.events.add(
        BonsoirDiscoveryServiceResolvedEvent(service: service),
      ),
    );
    var creations = 0;
    final discovery = BonsoirDeviceDiscovery(
      discoveryFactory: () {
        creations++;
        return fake;
      },
    );
    addTearDown(discovery.dispose);
    addTearDown(fake.events.close);
    final found = <DiscoveryEvent>[];
    final subscription = discovery.discover().listen(found.add);
    addTearDown(subscription.cancel);
    discovery.discover();
    discovery.discover();
    gate.complete();
    await _waitFor(() => found.isNotEmpty);

    expect(creations, 1);
    expect(fake.starts, 1);
    expect(found.single, isA<DeviceFound>());
  });

  test('初始化中停止不会在初始化结束后重启发现', () async {
    final gate = Completer<void>();
    final fake = _FakeDiscovery(initializeGate: gate);
    final discovery = BonsoirDeviceDiscovery(discoveryFactory: () => fake);
    addTearDown(discovery.dispose);
    addTearDown(fake.events.close);
    final subscription = discovery.discover().listen((_) {});
    addTearDown(subscription.cancel);
    await Future<void>.delayed(Duration.zero);
    final stopping = discovery.stopDiscovery();
    gate.complete();
    await stopping;

    expect(fake.starts, 0);
    expect(fake.stops, 1);
  });

  test('首次启动失败通过流报告，并在下一轮自动恢复', () async {
    final failed = _FakeDiscovery(startError: StateError('temporary failure'));
    final healthy = _FakeDiscovery();
    final instances = [failed, healthy];
    var creations = 0;
    final discovery = BonsoirDeviceDiscovery(
      discoveryFactory: () => instances[creations++],
      discoveryRotation: const Duration(milliseconds: 15),
    );
    addTearDown(discovery.dispose);
    for (final instance in instances) {
      addTearDown(instance.events.close);
    }
    final errors = <Object>[];
    final subscription = discovery.discover().listen(
      (_) {},
      onError: errors.add,
    );
    addTearDown(subscription.cancel);
    await _waitFor(() => healthy.starts == 1);
    await discovery.stopDiscovery();

    expect(errors, hasLength(1));
    expect(failed.stops, 1);
    expect(creations, 2);
  });

  test('Android 轮换失败后仍继续重试，停止后旧实例不再发出事件', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final instances = [
      _FakeDiscovery(),
      _FakeDiscovery(startError: StateError('rotation failed')),
      _FakeDiscovery(),
    ];
    var creations = 0;
    final discovery = BonsoirDeviceDiscovery(
      discoveryFactory: () => instances[creations++],
      discoveryRotation: const Duration(milliseconds: 15),
    );
    addTearDown(discovery.dispose);
    for (final instance in instances) {
      addTearDown(instance.events.close);
    }
    final events = <DiscoveryEvent>[];
    final errors = <Object>[];
    final subscription = discovery.discover().listen(
      events.add,
      onError: errors.add,
    );
    addTearDown(subscription.cancel);
    await _waitFor(() => instances.last.starts == 1);
    await discovery.stopDiscovery();
    instances.last.events.add(
      BonsoirDiscoveryServiceLostEvent(
        service: BonsoirService(
          name: 'old-peer',
          type: '_comicreader._tcp',
          port: 8080,
        ),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(creations, 3);
    expect(errors, hasLength(1));
    expect(events, isEmpty);
    expect(instances.map((instance) => instance.stops), [1, 1, 1]);
  });

  test('Found 事件会触发服务解析', () async {
    final service = BonsoirService(
      name: 'peer-1',
      type: '_comicreader._tcp',
      port: 8080,
    );

    BonsoirService? resolvedService;
    await BonsoirDeviceDiscovery.handleBonsoirEvent(
      BonsoirDiscoveryServiceFoundEvent(service: service),
      resolveService: (target) async => resolvedService = target,
      handleResolved: (_) {},
      handleLost: (_) {},
    );

    expect(resolvedService?.name, 'peer-1');
  });

  test('Bonjour 重名和多地址实例共用 TXT 身份，最后一个实例丢失才移除', () async {
    final fake = _FakeDiscovery();
    final discovery = BonsoirDeviceDiscovery(discoveryFactory: () => fake);
    addTearDown(discovery.dispose);
    addTearDown(fake.events.close);
    final events = <DiscoveryEvent>[];
    final subscription = discovery.discover().listen(events.add);
    addTearDown(subscription.cancel);
    await _waitFor(() => fake.starts == 1);

    final first = BonsoirService.ignoreNorms(
      name: 'peer-id',
      type: '_comicreader._tcp',
      port: 8080,
      hostAddresses: const ['192.168.1.9'],
      attributes: const {'deviceId': 'peer-id', 'name': '我的 Mac'},
    );
    final alias = BonsoirService.ignoreNorms(
      name: 'peer-id (2)',
      type: '_comicreader._tcp',
      port: 8080,
      hostAddresses: const ['10.0.0.9'],
      attributes: const {'deviceId': 'peer-id', 'name': '我的 Mac'},
    );
    fake.events.add(BonsoirDiscoveryServiceResolvedEvent(service: first));
    fake.events.add(BonsoirDiscoveryServiceResolvedEvent(service: alias));
    await _waitFor(() => events.length == 2);
    expect(events.whereType<DeviceFound>().map((e) => e.device.deviceId), [
      'peer-id',
      'peer-id',
    ]);

    fake.events.add(BonsoirDiscoveryServiceLostEvent(service: alias));
    await _waitFor(() => events.length == 3);
    expect(events.last, isA<DeviceFound>());
    expect((events.last as DeviceFound).device.address, '192.168.1.9:8080');
    fake.events.add(BonsoirDiscoveryServiceLostEvent(service: first));
    await _waitFor(() => events.length == 4);
    expect((events.last as DeviceLost).deviceId, 'peer-id');
  });

  test('相同显示名但不同真实设备保留两个身份', () async {
    final fake = _FakeDiscovery();
    final discovery = BonsoirDeviceDiscovery(discoveryFactory: () => fake);
    addTearDown(discovery.dispose);
    addTearDown(fake.events.close);
    final events = <DiscoveryEvent>[];
    final subscription = discovery.discover().listen(events.add);
    addTearDown(subscription.cancel);
    await _waitFor(() => fake.starts == 1);
    for (final id in ['first-mac', 'second-mac']) {
      fake.events.add(
        BonsoirDiscoveryServiceResolvedEvent(
          service: BonsoirService.ignoreNorms(
            name: id,
            type: '_comicreader._tcp',
            port: 8080,
            hostAddresses: const ['192.168.1.9'],
            attributes: {'deviceId': id, 'name': '我的 Mac'},
          ),
        ),
      );
    }
    await _waitFor(() => events.length == 2);
    expect(
      events.whereType<DeviceFound>().map((event) => event.device.deviceId),
      ['first-mac', 'second-mac'],
    );
  });

  test('serviceAddress 优先选择可直连的 IPv4 地址', () {
    final service = BonsoirService.ignoreNorms(
      name: 'peer-1',
      type: '_comicreader._tcp',
      port: 8080,
      hostAddresses: const ['fe80::1234', '192.168.1.9'],
      attributes: const {'name': 'Peer'},
    );

    expect(BonsoirDeviceDiscovery.serviceAddress(service), '192.168.1.9:8080');
  });

  test('serviceAddress 在缺少 IP 时回退到 hostname', () {
    final service = BonsoirService.ignoreNorms(
      name: 'peer-1',
      type: '_comicreader._tcp',
      port: 8080,
      hostname: 'peer-1.local.',
      attributes: const {'name': 'Peer'},
    );

    expect(BonsoirDeviceDiscovery.serviceAddress(service), 'peer-1.local:8080');
  });
}
