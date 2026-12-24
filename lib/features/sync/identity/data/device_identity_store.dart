import 'package:flutter/foundation.dart';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/local_storage.dart';
import '../../../../core/utils/uuid.dart';
import '../../../../platform/sync_background_bridge.dart';
import '../../data/local/keys/sync_storage_keys.dart';
import '../../domain/entities/device.dart';

/// 本机设备身份（Phase 8）
///
/// 首次启动生成 UUID v4 设备 ID，持久化到 SharedPreferences；
/// 设备名默认取「主机名」，用户可在设置中修改。
class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    required this.name,
    required this.platform,
    this.appVersion,
    this.pairingFingerprint,
  });

  final String deviceId;
  final String name;
  final DevicePlatform platform;
  final String? appVersion;
  final String? pairingFingerprint;

  /// 转为通用设备实体（地址由配对服务运行时填充）
  Device toDevice({String? address}) => Device(
    deviceId: deviceId,
    name: name,
    platform: platform,
    appVersion: appVersion,
    address: address,
    pairingFingerprint: pairingFingerprint,
  );
}

/// 本机身份存取
class DeviceIdentityStore {
  DeviceIdentityStore(
    this._storage, {
    this._loadPairingFingerprint =
        SyncBackgroundBridge.readDevicePairingFingerprint,
  });

  final LocalStorage _storage;
  final Future<String?> Function() _loadPairingFingerprint;

  DeviceIdentity? _cached;
  Future<DeviceIdentity>? _loading;
  String? _pendingId;

  /// 已缓存的本机 deviceId（未 load 过时为 null）
  String? get cachedDeviceId => _cached?.deviceId;

  /// 加载（或首次生成）本机身份
  Future<DeviceIdentity> load() {
    final cached = _cached;
    if (cached != null) return Future.value(cached);
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<DeviceIdentity> _load() async {
    var id = _pendingId ?? _storage.getString(SyncStorageKeys.deviceId);
    if (_pendingId != null || id == null || id.trim().isEmpty) {
      id = _pendingId ?? generateUuidV4();
      _pendingId = id;
      if (!await _storage.setString(SyncStorageKeys.deviceId, id)) {
        // 未持久化的身份不能用于广播或配对，否则重启会变成另一台设备。
        throw const CacheException(message: '保存本机设备身份失败，请重试');
      }
      _pendingId = null;
    }

    final identity = DeviceIdentity(
      deviceId: id,
      name: _storage.getString(SyncStorageKeys.deviceName) ?? _defaultName,
      platform: currentPlatform,
      pairingFingerprint: await _loadPairingFingerprint(),
    );
    _cached = identity;
    return identity;
  }

  /// 修改本机设备名
  Future<void> rename(String name) async {
    await _storage.setString(SyncStorageKeys.deviceName, name);
    final old = _cached;
    if (old != null) {
      _cached = DeviceIdentity(
        deviceId: old.deviceId,
        name: name,
        platform: old.platform,
        appVersion: old.appVersion,
        pairingFingerprint: old.pairingFingerprint,
      );
    }
  }

  static String get _defaultName {
    final os = switch (defaultTargetPlatform) {
      TargetPlatform.macOS => 'Mac',
      TargetPlatform.windows => 'PC',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.iOS => 'iPhone',
      TargetPlatform.android => 'Android',
      TargetPlatform.fuchsia => 'Device',
    };
    return '我的 $os';
  }

  /// 当前运行平台 → 设备平台
  static DevicePlatform get currentPlatform => switch (defaultTargetPlatform) {
    TargetPlatform.macOS => DevicePlatform.macOS,
    TargetPlatform.windows => DevicePlatform.windows,
    TargetPlatform.linux => DevicePlatform.linux,
    TargetPlatform.iOS => DevicePlatform.iOS,
    TargetPlatform.android => DevicePlatform.android,
    TargetPlatform.fuchsia => DevicePlatform.linux,
  };
}
