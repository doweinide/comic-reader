import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/logger.dart';
import 'platform_providers.dart';

final syncBackgroundBridgeProvider = Provider<SyncBackgroundBridge>((ref) {
  return SyncBackgroundBridge(
    enabled: ref.watch(platformCapabilitiesProvider).isMobile,
  );
});

/// The running Flutter engine owns all database, network and transfer work.
/// The native service keeps that engine eligible to run and shows its progress.
class SyncBackgroundBridge {
  SyncBackgroundBridge({
    required this.enabled,
    this.channel = _platformChannel,
  });

  static const _platformChannel = MethodChannel('comic_reader/sync_background');

  /// Android supplies an app-scoped hash for explicit re-pairing after reinstall.
  static Future<String?> readDevicePairingFingerprint() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _platformChannel.invokeMethod<String>(
        'devicePairingFingerprint',
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  final bool enabled;
  final MethodChannel channel;

  Future<bool> requestNotificationPermission() =>
      _invoke('requestNotificationPermission');

  Future<bool> update(Map<String, Object?> progress) =>
      _invoke('update', progress);

  Future<void> stop(String phase) async {
    await _invoke('stop', {'phase': phase});
  }

  void setExpirationHandler(Future<void> Function()? handler) {
    if (!enabled) return;
    channel.setMethodCallHandler(
      handler == null
          ? null
          : (call) async {
              if (call.method == 'expired') await handler();
            },
    );
  }

  Future<bool> _invoke(String method, [Map<String, Object?>? arguments]) async {
    if (!enabled) return false;
    try {
      return await channel.invokeMethod<bool>(method, arguments) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      AppLogger.w('系统同步进度不可用（$method）', error);
      return false;
    }
  }
}
