import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/utils/logger.dart';
import '../domain/device_discovery.dart';
import '../../domain/entities/device.dart';
import '../../domain/sync_constants.dart';

/// [DeviceDiscovery] Bonsoir（mDNS / Bonjour）实现（Phase 8）
///
/// 广播：服务名 = 本机 deviceId，TXT 携带设备名 / 平台 / 版本；
/// 发现：Resolved 事件解析地址（hostAddresses + port），Lost 事件下线。
///
/// Android：NsdManager 在部分 ROM 上长时间运行后不再上报新服务
/// （mDNS offload / 省电策略），每 60s 轮换一次 discovery 恢复响应；
/// 轮换会重新 resolve 在线服务，顺带刷新地址与 lastSeen。
class BonsoirDeviceDiscovery implements DeviceDiscovery {
  BonsoirDeviceDiscovery({
    @visibleForTesting BonsoirDiscovery Function()? discoveryFactory,
    @visibleForTesting Duration? discoveryRotation,
  }) : _discoveryFactory =
           discoveryFactory ??
           (() => BonsoirDiscovery(type: SyncConstants.mdnsServiceType)),
       _discoveryRotation = discoveryRotation ?? const Duration(seconds: 60);

  final BonsoirDiscovery Function() _discoveryFactory;
  final Duration _discoveryRotation;
  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySub;
  Timer? _rotationTimer;
  Future<void> _discoveryOperation = Future<void>.value();
  bool _discoveryRequested = false;
  bool _rotationPending = false;
  bool _disposed = false;
  int _discoveryGeneration = 0;

  final StreamController<DiscoveryEvent> _events =
      StreamController<DiscoveryEvent>.broadcast();

  /// 服务实例名 → 稳定设备身份；Bonjour 可能自动为实例名追加重名后缀。
  final Map<String, Device> _resolved = {};

  @override
  Future<void> startAdvertising({
    required Device self,
    required int port,
  }) async {
    await stopAdvertising();
    final broadcast = BonsoirBroadcast(
      service: BonsoirService(
        name: self.deviceId,
        type: SyncConstants.mdnsServiceType,
        port: port,
        attributes: {
          'deviceId': self.deviceId,
          'name': self.name,
          'platform': self.platform.name,
          if (self.appVersion != null) 'version': self.appVersion!,
        },
      ),
    );
    await broadcast.initialize();
    await broadcast.start();
    _broadcast = broadcast;
    AppLogger.i('mDNS 广播已启动：${self.name} @ :$port');
  }

  @override
  Future<void> stopAdvertising() async {
    final broadcast = _broadcast;
    _broadcast = null;
    if (broadcast != null && !broadcast.isStopped) {
      try {
        await broadcast.stop();
      } catch (e) {
        AppLogger.w('停止 mDNS 广播失败', e);
      }
    }
  }

  @override
  Stream<DiscoveryEvent> discover() {
    if (_disposed) return _events.stream;
    _discoveryRequested = true;
    // 启动失败也保留重试；其他平台只在发现实例缺失时重建。
    _rotationTimer ??= Timer.periodic(_discoveryRotation, (_) => _rotate());
    unawaited(_startDiscoveryIfNeeded().catchError(_reportDiscoveryError));
    return _events.stream;
  }

  Future<void> _queueDiscovery(Future<void> Function() operation) {
    final next = _discoveryOperation.then((_) => operation());
    // 单次失败不能使后续停止、重试也被同一 Future 的异常跳过。
    _discoveryOperation = next.catchError((Object _) {});
    return next;
  }

  Future<void> _startDiscoveryIfNeeded() {
    final generation = _discoveryGeneration;
    return _queueDiscovery(() async {
      if (!_isCurrentDiscovery(generation) || _discovery != null) return;
      await _startDiscovery(generation);
    });
  }

  bool _isCurrentDiscovery(int generation) =>
      !_disposed && _discoveryRequested && generation == _discoveryGeneration;

  void _reportDiscoveryError(Object error, StackTrace stack) {
    AppLogger.w('mDNS 发现启动或轮换失败', error, stack);
    if (!_disposed && _discoveryRequested && !_events.isClosed) {
      _events.addError(error, stack);
    }
  }

  Future<void> _startDiscovery(int generation) async {
    final discovery = _discoveryFactory();
    try {
      await discovery.initialize();
      if (!_isCurrentDiscovery(generation)) {
        await _stopBonsoirInstance(discovery);
        return;
      }
      _discovery = discovery;
      // 平台可在 start() 返回前立即发出 Found；必须先装好监听和 resolver。
      _discoverySub = discovery.eventStream?.listen((event) {
        if (_isCurrentDiscovery(generation) &&
            identical(_discovery, discovery)) {
          _onEvent(event);
        }
      }, onError: _reportDiscoveryError);
      await discovery.start();
      if (!_isCurrentDiscovery(generation)) {
        await _stopDiscoveryInstance();
        return;
      }
      AppLogger.i('mDNS 发现已启动');
    } catch (_) {
      if (identical(_discovery, discovery)) {
        await _stopDiscoveryInstance();
      } else {
        await _stopBonsoirInstance(discovery);
      }
      rethrow;
    }
  }

  /// 停止并立即重启 discovery（Android NsdManager 恢复响应的标准做法）
  Future<void> _rotate() async {
    if (_disposed || !_discoveryRequested || _rotationPending) return;
    _rotationPending = true;
    final generation = _discoveryGeneration;
    try {
      await _queueDiscovery(() async {
        if (!_isCurrentDiscovery(generation)) return;
        if (_discovery != null &&
            (kIsWeb || defaultTargetPlatform != TargetPlatform.android)) {
          return;
        }
        await _stopDiscoveryInstance();
        if (_isCurrentDiscovery(generation)) await _startDiscovery(generation);
      });
    } catch (e, s) {
      _reportDiscoveryError(e, s);
    } finally {
      _rotationPending = false;
    }
  }

  /// 仅停止单个 discovery 实例（不清缓存、不动轮换定时器）
  Future<void> _stopDiscoveryInstance() async {
    final discovery = _discovery;
    _discovery = null;
    await _discoverySub?.cancel();
    _discoverySub = null;
    if (discovery != null) await _stopBonsoirInstance(discovery);
  }

  Future<void> _stopBonsoirInstance(BonsoirDiscovery discovery) async {
    if (!discovery.isStopped) {
      try {
        await discovery.stop();
      } catch (e) {
        AppLogger.w('停止 mDNS 发现失败', e);
      }
    }
  }

  void _onEvent(BonsoirDiscoveryEvent event) {
    unawaited(
      handleBonsoirEvent(
        event,
        resolveService: _resolveService,
        handleResolved: _handleResolved,
        handleLost: (service) {
          final device = _resolved.remove(service.name);
          if (device == null) return;
          // 同一设备可能从多个接口/重名服务被发现，单个实例消失不等于设备消失。
          final remaining = _resolved.values.where(
            (candidate) => candidate.deviceId == device.deviceId,
          );
          if (remaining.isEmpty) {
            _events.add(DeviceLost(device.deviceId));
          } else {
            _events.add(DeviceFound(remaining.last));
          }
        },
        onResolveFailed: () => AppLogger.w('mDNS 服务解析失败'),
      ).catchError(_reportDiscoveryError),
    );
  }

  @visibleForTesting
  static Future<void> handleBonsoirEvent(
    BonsoirDiscoveryEvent event, {
    required Future<void> Function(BonsoirService service) resolveService,
    required void Function(BonsoirService service) handleResolved,
    required void Function(BonsoirService service) handleLost,
    void Function()? onResolveFailed,
  }) async {
    switch (event) {
      case BonsoirDiscoveryServiceFoundEvent():
        await resolveService(event.service);
        break;
      case BonsoirDiscoveryServiceResolvedEvent():
        handleResolved(event.service);
        break;
      case BonsoirDiscoveryServiceUpdatedEvent():
        handleResolved(event.service);
        break;
      case BonsoirDiscoveryServiceResolveFailedEvent():
        onResolveFailed?.call();
        break;
      case BonsoirDiscoveryServiceLostEvent():
        handleLost(event.service);
        break;
      default:
        break;
    }
  }

  Future<void> _resolveService(BonsoirService service) async {
    final discovery = _discovery;
    if (discovery == null) return;
    try {
      await discovery.serviceResolver.resolveService(service);
    } catch (e) {
      AppLogger.w('mDNS 服务解析异常：${service.name}', e);
    }
  }

  void _handleResolved(BonsoirService service) {
    final attrs = service.attributes;
    final advertisedId = attrs['deviceId']?.trim();
    final deviceId = advertisedId == null || advertisedId.isEmpty
        ? service.name
        : advertisedId;
    final address = serviceAddress(service);
    if (address == null || address.isEmpty) return;

    final device = Device(
      deviceId: deviceId,
      name: attrs['name'] ?? deviceId,
      platform: _platformOf(attrs['platform']),
      appVersion: attrs['version'],
      address: address,
      pairStatus: PairStatus.unpaired,
      lastSeenAt: DateTime.now(),
    );
    final previous = _resolved[service.name];
    _resolved[service.name] = device;
    if (previous != null &&
        previous.deviceId != deviceId &&
        !_resolved.values.any((entry) => entry.deviceId == previous.deviceId)) {
      _events.add(DeviceLost(previous.deviceId));
    }
    _events.add(DeviceFound(device));
  }

  @visibleForTesting
  static String? serviceAddress(BonsoirService service) {
    final host = _selectReachableHost(service);
    if (host == null || host.isEmpty || service.port <= 0) return null;
    return _socketAddress(host, service.port);
  }

  static String? _selectReachableHost(BonsoirService service) {
    for (final candidate in service.hostAddresses) {
      final normalized = _normalizeHost(candidate);
      if (normalized == null) continue;
      final parsed = InternetAddress.tryParse(normalized);
      if (parsed != null &&
          parsed.type == InternetAddressType.IPv4 &&
          !parsed.isLoopback) {
        return normalized;
      }
    }
    for (final candidate in service.hostAddresses) {
      final normalized = _normalizeHost(candidate);
      if (normalized == null) continue;
      final parsed = InternetAddress.tryParse(normalized);
      if (parsed != null && !parsed.isLoopback) {
        return normalized;
      }
    }
    return _normalizeHost(service.hostname);
  }

  static String? _normalizeHost(String? host) {
    if (host == null) return null;
    final trimmed = host.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.endsWith('.')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static String _socketAddress(String host, int port) {
    final parsed = InternetAddress.tryParse(host);
    if (parsed?.type == InternetAddressType.IPv6) {
      return '[$host]:$port';
    }
    return '$host:$port';
  }

  static DevicePlatform _platformOf(String? name) {
    if (name == null) return DevicePlatform.linux;
    for (final p in DevicePlatform.values) {
      if (p.name == name) return p;
    }
    return DevicePlatform.linux;
  }

  @override
  Future<void> stopDiscovery() async {
    _discoveryRequested = false;
    _discoveryGeneration++;
    _rotationTimer?.cancel();
    _rotationTimer = null;
    await _queueDiscovery(_stopDiscoveryInstance);
    _resolved.clear();
  }

  /// 释放全部资源
  Future<void> dispose() async {
    _disposed = true;
    await stopAdvertising();
    await stopDiscovery();
    await _events.close();
  }
}
