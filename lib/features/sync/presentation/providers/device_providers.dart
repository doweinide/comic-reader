import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../../platform/platform_providers.dart';
import '../../../../core/utils/logger.dart';
import '../../connectivity/domain/device_connectivity.dart';
import '../../discovery/data/bonsoir_device_discovery.dart';
import '../../identity/data/device_identity_store.dart';
import '../../pairing/data/pairing_protocol.dart';
import '../../pairing/data/pairing_server_impl.dart';
import '../../discovery/domain/device_discovery.dart';
import '../../pairing/domain/pairing.dart';
import '../../domain/entities/device.dart';
import '../../domain/sync_cancellation.dart';
import '../../domain/sync_constants.dart';
import '../../metadata/data/metadata_sync_service_impl.dart';
import '../../transfer/data/file_sync_service_impl.dart';
import 'sync_providers.dart'
    show
        deviceConnectivityProvider,
        deviceIdentityStoreProvider,
        deviceRepositoryProvider,
        fileSyncServiceProvider,
        libraryMergeServiceProvider,
        metadataSyncServiceProvider,
        pairingClientProvider,
        syncClientProvider,
        syncEventStoreProvider,
        syncRoundCoordinatorProvider,
        syncRoutesProvider,
        syncSchedulerProvider,
        syncTokenStoreProvider;

// ============================================================
// 基础设施 Provider
// ============================================================

/// 设备发现（mDNS）实现；测试可 override 为 Fake
///
/// Discovery ≠ Online：只提供地址 candidate。
final deviceDiscoveryProvider = Provider<DeviceDiscovery>((ref) {
  final discovery = BonsoirDeviceDiscovery();
  ref.onDispose(discovery.dispose);
  return discovery;
});

/// 配对服务端（Phase 9/10：同一端口挂载同步路由）
final pairingServerProvider = Provider<PairingServerImpl>((ref) {
  final server = PairingServerImpl(
    mounts: [ref.watch(syncRoutesProvider).mount],
  );
  ref.onDispose(() => unawaited(server.stop()));
  return server;
});

// ============================================================
// 会话状态
// ============================================================

/// 配对邀请（本机作为接收方）
class PairingInvite {
  const PairingInvite({required this.code, required this.expiresAt});

  final String code;
  final DateTime expiresAt;

  bool get isValid => DateTime.now().isBefore(expiresAt);
}

/// 设备页状态
class DevicesState {
  const DevicesState({
    this.self,
    this.localAddress,
    this.serviceRunning = false,
    this.discovering = false,
    this.nearby = const {},
    this.reachable = const {},
    this.paired = const [],
    this.invite,
    this.error,
  });

  /// 本机设备信息
  final Device? self;

  /// 本机服务地址（ip:port）
  final String? localAddress;

  /// 配对服务 + mDNS 广播是否运行
  final bool serviceRunning;

  /// mDNS 发现是否运行
  final bool discovering;

  /// 附近设备（mDNS 候选，**不等于在线**；key = deviceId）
  final Map<String, Device> nearby;

  /// 真正在线的设备（Connectivity 探测成功；key = deviceId）
  final Set<String> reachable;

  /// 已持久化的已配对设备
  final List<Device> paired;

  /// 本机配对邀请（验证码）
  final PairingInvite? invite;

  final String? error;

  /// 已配对设备是否在线（Connectivity 确认，非 mDNS 在场）
  bool isOnline(String deviceId) => reachable.contains(deviceId);

  /// 附近未配对设备（排除本机与已配对）
  List<Device> get nearbyUnpaired {
    final pairedIds = paired.map((d) => d.deviceId).toSet();
    return nearby.values
        .where(
          (d) =>
              d.deviceId != self?.deviceId && !pairedIds.contains(d.deviceId),
        )
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  DevicesState copyWith({
    Device? self,
    String? localAddress,
    bool? serviceRunning,
    bool? discovering,
    Map<String, Device>? nearby,
    Set<String>? reachable,
    List<Device>? paired,
    PairingInvite? invite,
    bool clearInvite = false,
    bool clearError = false,
    String? error,
  }) => DevicesState(
    self: self ?? this.self,
    localAddress: localAddress ?? this.localAddress,
    serviceRunning: serviceRunning ?? this.serviceRunning,
    discovering: discovering ?? this.discovering,
    nearby: nearby ?? this.nearby,
    reachable: reachable ?? this.reachable,
    paired: paired ?? this.paired,
    invite: clearInvite ? null : (invite ?? this.invite),
    error: clearError ? null : (error ?? this.error),
  );
}

// ============================================================
// 控制器
// ============================================================

/// 设备控制器：发现 / 配对 / 在线状态（Phase 8 + P0 连通性分离）
///
/// - mDNS：只维护附近候选与地址 candidate（仅本应用 `_comicreader._tcp`）
/// - Online：来自 [DeviceConnectivity] 探测结果
/// - nearby 带 TTL：mDNS Lost 可能丢失，超时未再发现即移除
/// - 生命周期由 [syncServiceAutoStartProvider] 启动
class DevicesController extends Notifier<DevicesState> {
  Future<bool>? _starting;
  Future<void>? _stopping;
  StreamSubscription<DiscoveryEvent>? _discoverySub;
  StreamSubscription<List<Device>>? _repoSub;
  StreamSubscription<Map<String, DeviceReachability>>? _reachSub;
  Timer? _inviteTimer;
  Timer? _nearbySweepTimer;
  int _pairingCodeViews = 0;
  final Map<String, Future<Device?>> _identityRepairs = {};
  final Map<String, int> _pairingRevisions = {};
  final Map<String, String> _identityAliases = {};
  Future<void> _pairingMutations = Future<void>.value();
  final Map<String, Device> _nearbySources = {};
  final Map<String, String> _nearbyPending = {};
  final Map<String, int> _nearbyVersions = {};
  int _discoveryGeneration = 0;
  bool _disposed = false;
  bool _closing = false;

  @override
  DevicesState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _discoverySub?.cancel();
      _repoSub?.cancel();
      _reachSub?.cancel();
      _inviteTimer?.cancel();
      _nearbySweepTimer?.cancel();
    });
    return const DevicesState();
  }

  /// 启动：身份加载 → HTTP 服务 → mDNS 广播 + 发现 → 连通性监听
  ///
  /// 幂等；插件不可用（测试 / 权限缺失）时置 error 并保持未运行。
  Future<bool> start() {
    if (_closing) return Future.value(false);
    final stopping = _stopping;
    if (stopping != null) return stopping.then((_) => start());
    if (state.serviceRunning) return Future.value(true);
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<bool> _start() async {
    if (state.serviceRunning) return true;
    try {
      // 1. 本机身份
      final store = ref.read(deviceIdentityStoreProvider);
      var identity = await store.load();
      try {
        final info = await PackageInfo.fromPlatform();
        identity = DeviceIdentity(
          deviceId: identity.deviceId,
          name: identity.name,
          platform: identity.platform,
          appVersion: '${info.version}+${info.buildNumber}',
          pairingFingerprint: identity.pairingFingerprint,
        );
      } catch (_) {} // 版本获取失败不影响启动

      state = state.copyWith(self: identity.toDevice());

      // 2. 配对 HTTP 服务
      final server = ref.read(pairingServerProvider);
      server.self = identity.toDevice();
      server.onPeerPaired = _onPeerPaired;
      await server.start();

      // 3. mDNS 广播 + 发现（candidate，不直接等于在线）
      final discovery = ref.read(deviceDiscoveryProvider);
      await discovery.startAdvertising(
        self: identity.toDevice(),
        port: server.port,
      );
      _discoverySub ??= discovery.discover().listen(
        _onDiscoveryEvent,
        onError: (Object e) => _setError('设备发现异常：$e'),
      );

      // 4. 连通性流（真·在线态）
      _reachSub ??= ref
          .read(deviceConnectivityProvider)
          .watchAll()
          .listen(_onReachability);

      // 5. 已配对设备（响应式；仅真正 paired）
      _repoSub ??= ref.read(deviceRepositoryProvider).watchDevices().listen((
        devices,
      ) {
        state = state.copyWith(
          paired: [
            for (final d in devices)
              if (d.pairStatus == PairStatus.paired) d,
          ],
        );
        // 重启后即使用已持久化地址恢复探测，不依赖下一次 mDNS 广播。
        final connectivity = ref.read(deviceConnectivityProvider);
        for (final device in state.paired) {
          final address = device.address;
          if (address != null &&
              address.isNotEmpty &&
              connectivity.of(device.deviceId) == null) {
            connectivity.noteCandidate(device.deviceId, address);
          }
        }
      });

      // 6. 附近设备 TTL 清扫
      _nearbySweepTimer ??= Timer.periodic(
        SyncConstants.nearbySweepInterval,
        (_) => _sweepNearby(),
      );

      state = state.copyWith(
        self: identity.toDevice(),
        localAddress: server.localAddress,
        serviceRunning: true,
        discovering: true,
        clearError: true,
      );
      if (_pairingCodeViews > 0) enablePairingMode();
      AppLogger.i('设备服务已启动（${identity.name} @ ${server.localAddress}）');

      // 7. token / 设备行对账（修复单边配对与孤儿令牌）
      unawaited(_reconcilePairingRecords(identity.deviceId));
      return true;
    } catch (e, s) {
      AppLogger.w('设备服务启动失败（测试环境或无局域网权限）', e, s);
      state = state.copyWith(serviceRunning: false, error: '服务启动失败：$e');
      return false;
    }
  }

  /// 停止全部服务
  Future<void> stop() =>
      _stopping ??= _stop().whenComplete(() => _stopping = null);

  Future<void> close() async {
    _closing = true;
    await stop();
    await _pairingMutations;
  }

  Future<void> _stop() async {
    await _starting;
    _discoveryGeneration++;
    _nearbySources.clear();
    _nearbyPending.clear();
    _nearbyVersions.clear();
    await _discoverySub?.cancel();
    _discoverySub = null;
    await _repoSub?.cancel();
    _repoSub = null;
    await _reachSub?.cancel();
    _reachSub = null;
    _nearbySweepTimer?.cancel();
    _nearbySweepTimer = null;
    disablePairingMode();
    try {
      final server = ref.read(pairingServerProvider);
      await server.stop();
      await ref.read(deviceDiscoveryProvider).stopAdvertising();
      await ref.read(deviceDiscoveryProvider).stopDiscovery();
    } catch (e) {
      AppLogger.w('设备服务停止异常', e);
    }
    state = state.copyWith(
      serviceRunning: false,
      discovering: false,
      nearby: {},
      reachable: {},
    );
  }

  /// 附近设备过期清扫：超时未再 mDNS 发现的条目移除
  void _sweepNearby() {
    final now = DateTime.now();
    _nearbySources.removeWhere((_, device) {
      final seen = device.lastSeenAt;
      return seen == null ||
          now.difference(seen) > SyncConstants.nearbyDeviceTtl;
    });
    _publishNearby();
  }

  // ---------------- 发现事件（candidate） ----------------

  void _onDiscoveryEvent(DiscoveryEvent event) {
    switch (event) {
      case DeviceFound(:final device):
        if (device.deviceId == state.self?.deviceId) return;
        final address = device.address;
        if (address == null ||
            address.isEmpty ||
            _nearbyPending[device.deviceId] == address) {
          return;
        }
        final version = (_nearbyVersions[device.deviceId] ?? 0) + 1;
        _nearbyVersions[device.deviceId] = version;
        _nearbyPending[device.deviceId] = address;
        unawaited(_validateNearby(device, version, _discoveryGeneration));
      case DeviceLost(:final deviceId):
        _nearbyVersions.update(
          deviceId,
          (version) => version + 1,
          ifAbsent: () => 1,
        );
        _nearbyPending.remove(deviceId);
        _nearbySources.remove(deviceId);
        _publishNearby();
    }
  }

  Future<void> _validateNearby(
    Device candidate,
    int version,
    int generation,
  ) async {
    final sourceId = candidate.deviceId;
    bool isCurrent() =>
        !_disposed &&
        generation == _discoveryGeneration &&
        _nearbyVersions[sourceId] == version;
    try {
      // mDNS 缓存可能留下多次 dev 启动的旧端口/重名服务。先确认端点和真实 ID，
      // 再显示附近设备；该 ping 不代表已配对设备通过鉴权或可同步。
      final remote = await ref
          .read(pairingClientProvider)
          .ping(candidate.address!);
      if (!isCurrent()) return;
      if (remote.deviceId.trim().isEmpty ||
          remote.deviceId == state.self?.deviceId) {
        _nearbySources.remove(sourceId);
        _publishNearby();
        return;
      }
      final verified = remote.copyWith(
        address: candidate.address,
        pairStatus: PairStatus.unpaired,
        lastSeenAt: DateTime.now(),
      );
      _nearbySources[sourceId] = verified;
      _publishNearby();
      ref
          .read(deviceConnectivityProvider)
          .noteCandidate(verified.deviceId, candidate.address!);
      for (final paired in state.paired) {
        if (paired.deviceId != verified.deviceId &&
            paired.address == candidate.address) {
          unawaited(_repairPeerIdentity(paired));
        }
      }
    } catch (_) {
      if (isCurrent()) {
        _nearbySources.remove(sourceId);
        _publishNearby();
      }
    } finally {
      if (isCurrent()) _nearbyPending.remove(sourceId);
    }
  }

  void _publishNearby() {
    final nearby = <String, Device>{};
    for (final device in _nearbySources.values) {
      final previous = nearby[device.deviceId];
      if (previous == null ||
          device.lastSeenAt!.isAfter(previous.lastSeenAt!)) {
        nearby[device.deviceId] = device;
      }
    }
    final lost = state.nearby.keys
        .where((id) => !nearby.containsKey(id))
        .toList();
    state = state.copyWith(nearby: nearby);
    final connectivity = ref.read(deviceConnectivityProvider);
    for (final id in lost) {
      connectivity.noteCandidateLost(id);
    }
  }

  // ---------------- 连通性（真·在线） ----------------

  void _onReachability(Map<String, DeviceReachability> snapshot) {
    final reachable = {
      for (final e in snapshot.entries)
        if (e.value.isOnline) e.key,
    };
    state = state.copyWith(reachable: reachable);

    // 确认在线时刷新 lastSeen / 地址（Connectivity 已验证）
    for (final entry in snapshot.entries) {
      if (!entry.value.isOnline) continue;
      if (!state.paired.any((d) => d.deviceId == entry.key)) continue;
      final address = entry.value.confirmedAddress;
      if (address == null) continue;
      ref
          .read(deviceRepositoryProvider)
          .touchDevice(entry.key, address: address);
    }
  }

  // ---------------- 配对（本机为接收方） ----------------

  /// 令牌与设备行的本地提交共用队列；网络等待始终在队列外。
  /// 失败只结束当前提交，不能阻断后续解除配对或重新配对。
  Future<T> _commitPairing<T>(Future<T> Function() commit) {
    final operation = _pairingMutations.then((_) => commit());
    _pairingMutations = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  String _canonicalDeviceId(String deviceId) {
    final visited = <String>{};
    while (visited.add(deviceId)) {
      final canonical = _identityAliases[deviceId];
      if (canonical == null) return deviceId;
      deviceId = canonical;
    }
    return deviceId;
  }

  /// 设备管理打开期间提供配对码，最后一个视图关闭时撤销。
  void Function() showPairingCode() {
    if (++_pairingCodeViews == 1 && state.serviceRunning) {
      enablePairingMode();
    }
    var closed = false;
    return () {
      if (closed) return;
      closed = true;
      if (--_pairingCodeViews == 0 && !_disposed && !_closing) {
        disablePairingMode();
      }
    };
  }

  /// 生成有时效的 6 位验证码。
  void enablePairingMode() {
    if (_closing || !state.serviceRunning) return;
    final server = ref.read(pairingServerProvider);
    final code = server.enterPairingMode();
    _inviteTimer?.cancel();
    _inviteTimer = Timer(SyncConstants.pairingCodeTtl, () {
      if (state.invite != null && !state.invite!.isValid) {
        state = state.copyWith(clearInvite: true);
      }
    });
    state = state.copyWith(
      invite: PairingInvite(
        code: code,
        expiresAt: DateTime.now().add(SyncConstants.pairingCodeTtl),
      ),
    );
  }

  /// 关闭「允许配对」
  void disablePairingMode() {
    _inviteTimer?.cancel();
    _inviteTimer = null;
    if (state.invite != null) {
      ref.read(pairingServerProvider).exitPairingMode();
      state = state.copyWith(clearInvite: true);
    }
  }

  /// 对端验证码校验通过（作为接收方被配对）：token + 设备行一起落库
  ///
  /// 设备行写入失败时回滚 token 并抛错，让配对 HTTP 失败，
  /// 避免「对端还能拉取、本机已配对显示 0 台」。
  Future<void> _onPeerPaired(
    Device initiator,
    PairingCredential credential,
  ) async {
    _pairingRevisions.update(
      initiator.deviceId,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    await _commitPairing(() async {
      if (_closing) throw StateError('正在关闭书库');
      await _savePairing(
        initiator.copyWith(
          pairStatus: PairStatus.paired,
          lastSeenAt: DateTime.now(),
        ),
        credential.token,
        fingerprint: initiator.pairingFingerprint,
      );
      _identityAliases.remove(initiator.deviceId);
    });
    // 地址作为 candidate 交给 Connectivity 验证
    final address = initiator.address;
    if (address != null && address.isNotEmpty) {
      ref
          .read(deviceConnectivityProvider)
          .noteCandidate(initiator.deviceId, address);
    }
    // 配对成功后该 mDNS 候选不再是「附近陌生设备」
    _removeNearby(initiator.deviceId);
    state = state.copyWith(clearInvite: true);
    AppLogger.i(
      '新设备已配对：${initiator.name}'
      '${initiator.address == null ? '（无地址，待 mDNS 补全）' : ' @ ${initiator.address}'}',
    );
  }

  /// Called only inside the pairing mutation queue after the code is accepted.
  Future<void> _savePairing(
    Device device,
    String token, {
    String? fingerprint,
  }) async {
    final tokens = ref.read(syncTokenStoreProvider);
    final repository = ref.read(deviceRepositoryProvider);
    final id = device.deviceId;
    final installation = device.platform == DevicePlatform.android
        ? PairingProtocol.pairingFingerprintOf(fingerprint)
        : null;
    final linkedId = installation == null
        ? null
        : await repository.getPairedInstallation(installation);
    final replaced = linkedId == null || linkedId == id
        ? null
        : await repository.getDevice(linkedId);
    if (replaced?.pairStatus == PairStatus.blocked) {
      throw PairingRejectedException('该设备已被阻止');
    }
    final replacedId = replaced?.pairStatus == PairStatus.paired
        ? replaced?.deviceId
        : null;
    final currentToken = await tokens.read(id);
    final replacedToken = replacedId == null
        ? null
        : await tokens.read(replacedId);
    var wroteNewToken = false;
    try {
      if (replacedId != null) await tokens.delete(replacedId);
      wroteNewToken = true;
      await tokens.write(id, token);
      if (installation == null) {
        await repository.upsertDevice(device);
      } else {
        await repository.savePairedInstallation(
          device,
          fingerprint: installation,
          replacedDeviceId: replacedId,
        );
      }
    } catch (_) {
      if (wroteNewToken) {
        try {
          if (currentToken == null) {
            await tokens.delete(id);
          } else {
            await tokens.write(id, currentToken);
          }
        } catch (error) {
          AppLogger.e('无法还原配对令牌', error);
        }
      }
      if (replacedId != null && replacedToken != null) {
        try {
          await tokens.write(replacedId, replacedToken);
        } catch (error) {
          AppLogger.e('无法还原原设备令牌', error);
        }
      }
      rethrow;
    }
    if (replacedId != null && !_disposed) {
      _pairingRevisions.update(
        replacedId,
        (value) => value + 1,
        ifAbsent: () => 1,
      );
      _removeNearby(replacedId);
      ref.read(deviceConnectivityProvider).noteCandidateLost(replacedId);
    }
  }

  /// token 与设备行对账：修复单边配对 / 孤儿令牌 / 脏状态
  Future<void> _reconcilePairingRecords(String selfDeviceId) async {
    try {
      final tokenStore = ref.read(syncTokenStoreProvider);
      final deviceRepo = ref.read(deviceRepositoryProvider);
      final paired = await _commitPairing(() async {
        if (_closing) return <Device>[];
        final devices = await deviceRepo.getDevices();
        final byId = {for (final d in devices) d.deviceId: d};

        final tokenIds = await tokenStore.listDeviceIds();
        for (final id in tokenIds) {
          final token = await tokenStore.read(id);
          if (token == null || token.isEmpty) continue;

          if (id == selfDeviceId) {
            // 不应为自己保存令牌
            await tokenStore.delete(id);
            continue;
          }

          final existing = byId[id];
          if (existing == null) {
            // 有 token 无设备行：历史落库失败 → 补建为已配对
            await deviceRepo.upsertDevice(
              Device(
                deviceId: id,
                name: '待确认设备',
                platform: DevicePlatform.linux,
                pairStatus: PairStatus.paired,
                lastSeenAt: DateTime.now(),
              ),
            );
            AppLogger.w('配对对账：孤儿令牌已补建设备记录 $id');
            continue;
          }

          if (existing.pairStatus == PairStatus.blocked) {
            await tokenStore.delete(id);
            continue;
          }

          if (existing.pairStatus != PairStatus.paired) {
            // 令牌仍在却标成 unpaired/pairing：恢复为 paired
            await deviceRepo.upsertDevice(
              existing.copyWith(pairStatus: PairStatus.paired),
            );
            AppLogger.w('配对对账：状态已恢复 paired $id');
          }
        }

        // 有设备行且 paired、但无 token：无法鉴权，移除避免 UI 误显示可同步
        for (final device in devices) {
          if (device.pairStatus != PairStatus.paired) continue;
          final token = await tokenStore.read(device.deviceId);
          if (token == null || token.isEmpty) {
            await deviceRepo.removeDevice(device.deviceId);
            AppLogger.w('配对对账：已配对但缺少令牌，已移除 ${device.deviceId}');
          }
        }
        return (await deviceRepo.getDevices())
            .where((device) => device.pairStatus == PairStatus.paired)
            .toList();
      });

      // 旧版曾把 Bonjour 的重名实例或临时身份作为设备键保存。
      // 仅在已保存令牌仍被真实对端接受时修正，名称/IP 相同不是合并依据。
      for (
        var i = 0;
        i < paired.length && !_disposed && !_closing;
        i += SyncConstants.connectivityProbeConcurrency
      ) {
        await Future.wait(
          paired
              .skip(i)
              .take(SyncConstants.connectivityProbeConcurrency)
              .map(_repairPeerIdentity),
        );
      }
    } catch (e, s) {
      AppLogger.w('配对对账失败（不影响服务启动）', e, s);
    }
  }

  void _removeNearby(String deviceId) {
    if (!state.nearby.containsKey(deviceId)) return;
    final nearby = Map.of(state.nearby)..remove(deviceId);
    state = state.copyWith(nearby: nearby);
  }

  Future<Device?> _repairPeerIdentity(Device device) =>
      _identityRepairs[device.deviceId] ??= _repairPeerIdentityOnce(
        device,
      ).whenComplete(() => _identityRepairs.remove(device.deviceId));

  Future<Device?> _repairPeerIdentityOnce(Device device) async {
    if (_closing) return null;
    final address = device.address;
    final selfId = state.self?.deviceId;
    if (address == null || address.isEmpty || selfId == null) return null;
    final revision = _pairingRevisions[device.deviceId] ?? 0;
    final tokens = ref.read(syncTokenStoreProvider);
    final repository = ref.read(deviceRepositoryProvider);
    final pingClient = ref.read(pairingClientProvider);
    final syncClient = ref.read(syncClientProvider);
    try {
      final token = await tokens.read(device.deviceId);
      if (token == null || token.isEmpty) return null;
      final remote = await pingClient.ping(address);
      if (remote.deviceId == device.deviceId ||
          remote.deviceId.trim().isEmpty ||
          remote.deviceId == selfId) {
        return null;
      }
      final canonicalRevision = _pairingRevisions[remote.deviceId] ?? 0;
      if (!await syncClient.whoami(
        address: address,
        token: token,
        selfDeviceId: selfId,
      )) {
        return null;
      }
      if (_closing) return null;
      final corrected = await _commitPairing<Device?>(() async {
        if (_closing) return null;
        // 排队期间也可能解除或重新配对；在持有提交队列时重新核对。
        final currentToken = await tokens.read(device.deviceId);
        final original = await repository.getDevice(device.deviceId);
        final existing = await repository.getDevice(remote.deviceId);
        if (_disposed ||
            (_pairingRevisions[device.deviceId] ?? 0) != revision ||
            (_pairingRevisions[remote.deviceId] ?? 0) != canonicalRevision ||
            currentToken != token ||
            original?.pairStatus != PairStatus.paired ||
            existing?.pairStatus == PairStatus.blocked) {
          return null;
        }
        final corrected = remote.copyWith(
          address: address,
          pairStatus: PairStatus.paired,
          lastSeenAt: DateTime.now(),
        );
        // 先登记已验证别名：即使后续设备行写入失败，撤销也能清除可能已写的真实令牌。
        _identityAliases[device.deviceId] = remote.deviceId;
        await tokens.write(remote.deviceId, token);
        await repository.upsertDevice(corrected);
        // 游标与事件不迁移、不删除；真实身份按自己的游标幂等重放。
        await tokens.delete(device.deviceId);
        await repository.removeDevice(device.deviceId);
        return corrected;
      });
      if (corrected == null) return null;
      if (!_disposed) {
        _removeNearby(device.deviceId);
        final connectivity = ref.read(deviceConnectivityProvider);
        connectivity.noteCandidateLost(device.deviceId);
        connectivity.noteCandidate(remote.deviceId, address);
      }
      AppLogger.i('已校正配对设备身份：${device.deviceId} → ${remote.deviceId}');
      return corrected;
    } catch (error) {
      // 无法鉴权的旧记录保留，不能把网络失败解释为重复设备并删除。
      AppLogger.w('设备身份校验未完成：${device.deviceId}', error);
      return null;
    }
  }

  // ---------------- 配对（本机为发起方） ----------------

  /// 向 [target] 发起配对（用户输入对端屏幕上的验证码）
  Future<bool> pairWith(Device target, String code) async {
    if (_closing) return false;
    final revision = _pairingRevisions.update(
      target.deviceId,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    final self = state.self;
    final address = target.address;
    if (self == null || address == null) {
      _setError('设备信息不完整，无法配对');
      return false;
    }
    try {
      String? remoteId;
      var remoteName = target.name;
      var remotePlatform = target.platform;
      String? remoteVersion = target.appVersion;
      try {
        final remote = await ref.read(pairingClientProvider).ping(address);
        remoteId = remote.deviceId;
        remoteName = remote.name;
        remotePlatform = remote.platform;
        remoteVersion = remote.appVersion;
      } catch (_) {
        // ping 失败不阻塞配对
      }
      if (_closing) return false;

      final initiator = self.copyWith(address: state.localAddress);
      final remoteRevision = remoteId == null || remoteId == target.deviceId
          ? null
          : (_pairingRevisions[remoteId] ?? 0);
      final credential = await ref
          .read(pairingClientProvider)
          .confirmPairing(address: address, code: code, initiator: initiator);

      final peerId = credential.peerDeviceId ?? remoteId ?? target.deviceId;
      final fingerprint = credential.peerPairingFingerprint;
      final fingerprintVerified = fingerprint == null
          ? null
          : await _verifyToken(address, peerId, credential.token);
      if (fingerprintVerified == false) {
        _setError('新配对令牌校验失败，请重新生成验证码后重试');
        return false;
      }
      final pairedDevice = Device(
        deviceId: peerId,
        name: remoteName,
        platform: remotePlatform,
        appVersion: remoteVersion,
        address: address,
        pairStatus: PairStatus.paired,
        lastSeenAt: DateTime.now(),
      );
      final committed = await _commitPairing(() async {
        if (_disposed ||
            _closing ||
            (_pairingRevisions[target.deviceId] ?? 0) != revision ||
            (remoteId == peerId &&
                remoteRevision != null &&
                (_pairingRevisions[peerId] ?? 0) != remoteRevision)) {
          return false;
        }
        await _savePairing(
          pairedDevice,
          credential.token,
          fingerprint: fingerprintVerified == true ? fingerprint : null,
        );
        if (peerId != target.deviceId) {
          AppLogger.i('配对 deviceId 校正：mDNS=${target.deviceId} → 真实=$peerId');
          try {
            await ref.read(syncTokenStoreProvider).delete(target.deviceId);
          } catch (_) {}
          await ref
              .read(deviceRepositoryProvider)
              .removeDevice(target.deviceId);
          // mDNS 旧 key 不再作为附近陌生设备展示
          _removeNearby(target.deviceId);
        }

        _identityAliases.remove(peerId);
        if (peerId != target.deviceId) {
          _identityAliases[target.deviceId] = peerId;
        }
        return true;
      });
      if (!committed) return false;

      // 地址交给 Connectivity 确认；配对成功后不再留在附近列表
      ref.read(deviceConnectivityProvider).noteCandidate(peerId, address);
      _removeNearby(peerId);
      _removeNearby(target.deviceId);

      final peerRevision = _pairingRevisions[peerId] ?? 0;
      bool isCurrent() =>
          !_disposed &&
          !_closing &&
          (_pairingRevisions[target.deviceId] ?? 0) == revision &&
          (_pairingRevisions[peerId] ?? 0) == peerRevision;
      final verified = fingerprint != null
          ? fingerprintVerified
          : await _verifyToken(address, peerId, credential.token);
      if (!isCurrent()) return false;
      if (verified == false) {
        _setError('配对已保存，但令牌校验失败，请解除配对后重试');
        AppLogger.w('配对后令牌校验失败：$peerId @ $address');
        return false;
      }

      if (verified == true &&
          (credential.peerDeviceId == peerId || remoteId == peerId)) {
        ref.read(deviceConnectivityProvider).confirmReachable(peerId, address);
        unawaited(_syncNewPairing(pairedDevice, isCurrent));
      }

      AppLogger.i('配对成功：$remoteName ($peerId)');
      return true;
    } on PairingRejectedException catch (e) {
      _setError(e.reason);
      return false;
    } catch (e) {
      _setError('连接失败：$e');
      return false;
    }
  }

  Future<void> _syncNewPairing(Device peer, bool Function() isCurrent) async {
    try {
      final connectivity = ref.read(deviceConnectivityProvider);
      await ref.read(libraryMergeServiceProvider).syncNewPairing(
        peer.deviceId,
        () async {
          if (!isCurrent() || !state.serviceRunning) return null;
          final address = await connectivity.resolveAddress(peer.deviceId);
          if (address == null || !isCurrent() || !state.serviceRunning) {
            return null;
          }
          ref.read(syncSchedulerProvider).resumeSync(peer.deviceId);
          return peer.copyWith(address: address);
        },
      );
    } on SyncCancelledException {
      // The shared round has recorded the cancellation.
    } catch (error, stack) {
      AppLogger.w('首次配对同步失败', error, stack);
    }
  }

  Future<bool?> _verifyToken(
    String address,
    String peerId,
    String token,
  ) async {
    final self = state.self;
    if (self == null) return false;
    try {
      return await ref
          .read(syncClientProvider)
          .whoami(address: address, token: token, selfDeviceId: self.deviceId);
    } catch (e) {
      AppLogger.w('whoami 校验跳过（对端未实现或网络异常）：$peerId $e');
      return null;
    }
  }

  /// 解除配对：删库 + 删 token
  Future<void> unpair(String deviceId) async {
    _pairingRevisions.update(deviceId, (value) => value + 1, ifAbsent: () => 1);
    final knownCanonical = _canonicalDeviceId(deviceId);
    if (knownCanonical != deviceId) {
      _pairingRevisions.update(
        knownCanonical,
        (value) => value + 1,
        ifAbsent: () => 1,
      );
    }
    final tokens = ref.read(syncTokenStoreProvider);
    final repository = ref.read(deviceRepositoryProvider);
    await _commitPairing(() async {
      // 校正在之前的提交中才确立的别名，也必须纳入此次撤销。
      final canonical = _canonicalDeviceId(deviceId);
      if (canonical != deviceId && canonical != knownCanonical) {
        _pairingRevisions.update(
          canonical,
          (value) => value + 1,
          ifAbsent: () => 1,
        );
      }
      for (final id in {canonical, deviceId}) {
        await tokens.delete(id);
        await repository.removeDevice(id);
      }
    });
  }

  /// 连接测试（走 Connectivity 探测，结果反映真实在线态）
  Future<bool> testConnection(Device device) async {
    try {
      // Connectivity 探测（ping + whoami），并刷新 online 态
      final connectivity = ref.read(deviceConnectivityProvider);
      final known = connectivity.of(device.deviceId);
      final confirmed = await connectivity.probe(
        device.deviceId,
        candidateAddress: known?.candidateAddress ?? device.address,
      );
      if (confirmed == null) {
        if (device.pairStatus == PairStatus.paired) {
          final corrected = await _repairPeerIdentity(device);
          if (corrected != null) return testConnection(corrected);
        }
        final reach = ref.read(deviceConnectivityProvider).of(device.deviceId);
        _setError('连接失败：${reach?.failure ?? '设备不可达'}');
        return false;
      }
      await ref
          .read(deviceRepositoryProvider)
          .touchDevice(device.deviceId, address: confirmed);

      if (device.pairStatus == PairStatus.paired) {
        try {
          await ref.read(syncEventStoreProvider).clearError(device.deviceId);
        } catch (_) {}
      }

      // 连接测试只验证可达性，不把对端写回 nearby
      // （nearby 仅表示「当前 mDNS 在场的未配对候选」）
      state = state.copyWith(clearError: true);
      return true;
    } catch (e) {
      _setError('连接失败：$e');
      return false;
    }
  }

  void _setError(String message) {
    if (_closing || _disposed) return;
    state = state.copyWith(error: message);
  }

  /// 清除错误提示（UI 关闭错误条）
  void clearError() {
    if (state.error != null) state = state.copyWith(clearError: true);
  }
}

/// 设备控制器 Provider
final devicesControllerProvider =
    NotifierProvider<DevicesController, DevicesState>(DevicesController.new);

/// Shut down the old library's server and workers before releasing its DB.
final shutdownLibrarySyncProvider = Provider<Future<void> Function()>((ref) {
  Future<void>? closing;
  return () => closing ??= () async {
    final files = ref.read(fileSyncServiceProvider);
    final metadata = ref.read(metadataSyncServiceProvider);
    final merge = ref.read(libraryMergeServiceProvider);
    ref.read(syncRoundCoordinatorProvider).cancel();
    await Future.wait([
      ref.read(syncRoutesProvider).close(),
      ref.read(syncSchedulerProvider).stop(),
      ref.read(devicesControllerProvider.notifier).close(),
      if (files is FileSyncServiceImpl)
        files.close()
      else
        files.cancelSync(interrupted: true),
      if (metadata is MetadataSyncServiceImpl)
        metadata.close()
      else
        metadata.cancelSync(),
      merge.cancel(interrupted: true),
    ]);
  }();
});

/// App 启动即启动设备服务（Phase 8；Bonjour 能力或插件不可用时 no-op）
final syncServiceAutoStartProvider = FutureProvider<bool>((ref) async {
  final capabilities = ref.watch(platformCapabilitiesProvider);
  if (!capabilities.supportsBonjour) return false;

  final controller = ref.read(devicesControllerProvider.notifier);
  return controller.start();
});
