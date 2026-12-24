import 'dart:async';

import 'package:dio/dio.dart';

import '../../domain/sync_constants.dart';
import '../../metadata/data/sync_client.dart';
import '../../pairing/domain/pairing.dart';
import '../../identity/domain/token_store.dart';
import '../domain/device_connectivity.dart';

/// [DeviceConnectivity] 实现
///
/// 设计要点（P0）：
/// - mDNS 地址只作为 **candidate**，绝不直接等于在线
/// - 在线 = 最近一次主动探测（ping / whoami）成功且未过期
/// - 同步 / 传输前通过 [resolveAddress] 拿 confirmed 地址；
///   confirmed 过期或缺失时自动用 candidate 重探
/// - Android mDNS 60s 轮换继续保留，但轮换只刷新 candidate，
///   不再决定在线态
class DeviceConnectivityServiceImpl implements DeviceConnectivity {
  DeviceConnectivityServiceImpl({
    required this._pingClient,
    required this._syncClient,
    required this._tokenStore,
    required this._selfDeviceId,
    Duration? ttl,
    Duration? probeInterval,
    Dio? dio,
  }) : _ttl = ttl ?? SyncConstants.reachabilityTtl,
       _probeInterval =
           probeInterval ?? SyncConstants.connectivityProbeInterval;

  final PairingClient _pingClient;
  final SyncClient _syncClient;
  final SyncTokenStore _tokenStore;
  final Future<String> Function() _selfDeviceId;
  final Duration _ttl;
  final Duration _probeInterval;

  final Map<String, DeviceReachability> _states = {};
  final StreamController<Map<String, DeviceReachability>> _controller =
      StreamController<Map<String, DeviceReachability>>.broadcast();

  Timer? _sweepTimer;
  final Map<String, Future<String?>> _probing = {};
  bool _disposed = false;

  /// 探测是否已启动（首次 note/probe 时惰性启动）
  bool _started = false;

  @override
  Stream<Map<String, DeviceReachability>> watchAll() {
    _ensureSweep();
    return _controller.stream;
  }

  @override
  DeviceReachability? of(String deviceId) => _decorate(_states[deviceId]);

  @override
  Set<String> get onlineIds => {
    for (final e in _states.entries)
      if (_decorate(e.value)?.isOnline == true) e.key,
  };

  void _ensureSweep() {
    if (_started || _disposed) return;
    _started = true;
    _sweepTimer = Timer.periodic(_probeInterval, (_) => unawaited(_sweep()));
  }

  /// 继续探测离线设备，也在 TTL 到期前刷新在线设备。
  Future<void> _sweep() async {
    final ids = [
      for (final entry in _states.entries)
        if (entry.value.candidateAddress != null ||
            entry.value.confirmedAddress != null)
          entry.key,
    ];
    for (
      var i = 0;
      i < ids.length && !_disposed;
      i += SyncConstants.connectivityProbeConcurrency
    ) {
      await Future.wait([
        for (final id
            in ids.skip(i).take(SyncConstants.connectivityProbeConcurrency))
          probe(id),
      ]);
    }
  }

  /// 按 TTL 装饰：confirmed 过期 → stale
  DeviceReachability? _decorate(DeviceReachability? raw) {
    if (raw == null) return null;
    if (raw.status != Reachability.reachable) return raw;
    final at = raw.confirmedAt;
    if (at == null) return raw.copyWith(status: Reachability.stale);
    if (DateTime.now().difference(at) > _ttl) {
      return raw.copyWith(status: Reachability.stale);
    }
    return raw;
  }

  void _emit() {
    if (_controller.isClosed) return;
    final snapshot = <String, DeviceReachability>{};
    for (final entry in _states.entries) {
      final d = _decorate(entry.value);
      if (d != null) snapshot[entry.key] = d;
    }
    _controller.add(snapshot);
  }

  @override
  void noteCandidate(String deviceId, String address) {
    if (address.isEmpty || _disposed) return;
    _ensureSweep();
    final existing = _states[deviceId];
    final addressChanged = existing?.candidateAddress != address;
    _states[deviceId] =
        (existing ??
                DeviceReachability(
                  deviceId: deviceId,
                  status: Reachability.unknown,
                ))
            .copyWith(candidateAddress: address);
    // 地址变化：旧 confirmed 立即失效，下次使用前重探
    if (addressChanged &&
        existing?.confirmedAddress != null &&
        existing!.confirmedAddress != address) {
      _states[deviceId] = _states[deviceId]!.copyWith(
        status: Reachability.stale,
      );
    }
    _emit();
    // 新 candidate 且当前非在线 → 立即探测一次
    final current = _decorate(_states[deviceId]);
    if (current != null &&
        current.status != Reachability.reachable &&
        !_probing.containsKey(deviceId)) {
      unawaited(probe(deviceId));
    }
  }

  @override
  void noteCandidateLost(String deviceId) {
    final existing = _states[deviceId];
    if (existing == null || _disposed) return;
    // 只清 candidate；是否离线由探测 / TTL 决定
    _states[deviceId] = existing.copyWith(clearCandidateAddress: true);
    // 若无 confirmed，直接标 unreachable
    if (existing.confirmedAddress == null) {
      _states[deviceId] = _states[deviceId]!.copyWith(
        status: Reachability.unreachable,
        failure: 'mDNS 服务消失且无已确认地址',
      );
    }
    _emit();
  }

  @override
  Future<String?> probe(String deviceId, {String? candidateAddress}) {
    if (_disposed) return Future.value(null);
    _ensureSweep();
    if (candidateAddress != null && candidateAddress.isNotEmpty) {
      _states[deviceId] =
          (_states[deviceId] ??
                  DeviceReachability(
                    deviceId: deviceId,
                    status: Reachability.unknown,
                  ))
              .copyWith(candidateAddress: candidateAddress);
    }
    final running = _probing[deviceId];
    if (running != null) return running;
    final completer = Completer<String?>();
    _probing[deviceId] = completer.future;
    unawaited(() async {
      try {
        completer.complete(await _probeDevice(deviceId));
      } catch (error, stack) {
        completer.completeError(error, stack);
      } finally {
        _probing.remove(deviceId);
      }
    }());
    return completer.future;
  }

  Future<String?> _probeDevice(String deviceId) async {
    final confirmation = _states[deviceId]?.confirmedAt;
    final attempted = <String>{};
    Object? lastError;
    while (!_disposed) {
      // 重读候选，涵盖旧地址探测期间到达的 DHCP/mDNS 更新。
      final raw = _states[deviceId];
      final candidates =
          <String>{
                if (raw?.candidateAddress case final String address) address,
                if (raw?.confirmedAddress case final String address) address,
              }
              .where(
                (address) => address.isNotEmpty && !attempted.contains(address),
              )
              .toList();
      if (candidates.isEmpty) break;
      final address = candidates.first;
      attempted.add(address);
      try {
        final sw = Stopwatch()..start();
        final ok = await _probeAddress(address, deviceId);
        sw.stop();
        if (_disposed) return null;
        if (!ok) {
          lastError = '探测失败';
          continue;
        }
        _markReachable(
          deviceId,
          address,
          sw.elapsedMilliseconds,
          preserveCandidate: true,
        );
        return address;
      } catch (e) {
        lastError = e;
      }
    }
    // 业务请求成功的确认晚于本次探测，不能被迟到的失败覆盖。
    final latest = _states[deviceId];
    if (latest?.confirmedAt != confirmation &&
        _decorate(latest)?.isOnline == true) {
      return latest?.confirmedAddress;
    }
    if (!_disposed) {
      _markUnreachable(deviceId, '${lastError ?? '无可用地址'}');
    }
    return null;
  }

  /// 对单地址执行探测：优先 ping（无鉴权），已配对设备再验 whoami
  Future<bool> _probeAddress(String address, String deviceId) async {
    // 各客户端拥有完整响应预算并在超时时取消真实请求。外包 Future.timeout
    // 会提前报离线、丢失共享探测结果，却留下仍在收发的迟到请求。
    final peer = await _pingClient.ping(address);
    if (peer.deviceId != deviceId) {
      throw StateError('地址对应其他设备，请等待设备地址更新');
    }
    // 已有令牌时额外 whoami，避免「ping 通但鉴权失败」被当成在线
    final token = await _tokenStore.read(deviceId);
    if (token == null) return true;
    final selfId = await _selfDeviceId();
    if (selfId.isEmpty) return true;
    final authed = await _syncClient.whoami(
      address: address,
      token: token,
      selfDeviceId: selfId,
    );
    return authed;
  }

  void _markReachable(
    String deviceId,
    String address,
    int rttMs, {
    bool preserveCandidate = false,
  }) {
    _states[deviceId] =
        (_states[deviceId] ??
                DeviceReachability(
                  deviceId: deviceId,
                  status: Reachability.unknown,
                ))
            .copyWith(
              status: Reachability.reachable,
              confirmedAddress: address,
              candidateAddress: preserveCandidate
                  ? _states[deviceId]?.candidateAddress
                  : address,
              confirmedAt: DateTime.now(),
              rtt: rttMs,
              clearFailure: true,
            );
    _emit();
  }

  void _markUnreachable(String deviceId, String reason) {
    final existing = _states[deviceId];
    if (existing == null && reason == '无可用地址') return;
    _states[deviceId] =
        (existing ??
                DeviceReachability(
                  deviceId: deviceId,
                  status: Reachability.unknown,
                ))
            .copyWith(status: Reachability.unreachable, failure: reason);
    _emit();
  }

  @override
  void confirmReachable(String deviceId, String address) {
    if (address.isEmpty || _disposed) return;
    _ensureSweep();
    _markReachable(deviceId, address, 0);
  }

  @override
  Future<String?> resolveAddress(String deviceId) async {
    final raw = _states[deviceId];
    final decorated = _decorate(raw);
    if (decorated == null) return null;
    // 在线且未过期：直接用 confirmed
    if (decorated.status == Reachability.reachable &&
        decorated.confirmedAddress != null) {
      return decorated.confirmedAddress;
    }
    // 等待候选验证；首次连接与换网不能提前使用旧地址或返回离线。
    return probe(deviceId);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _sweepTimer?.cancel();
    _sweepTimer = null;
    await _controller.close();
  }
}
