import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/local_storage.dart';
import '../../../../core/storage/secure_storage.dart';
import '../../../../core/utils/logger.dart';
import '../../data/local/keys/sync_storage_keys.dart';
import '../domain/token_store.dart';

/// [SyncTokenStore] 双写实现：SecureStorage + SharedPreferences 备份
///
/// macOS Keychain 在签名变更 / Data Protection 切换后会出现
/// `errSecInvalidOwnerEdit`（-25244），导致令牌**删不掉也读不准**，
/// 配对与解除配对都会卡在「设备未配对或令牌无效」。
///
/// 策略：
/// - **read**：优先本地备份（最近一次成功 write 的权威值），再回落 Keychain
/// - **write**：两边都写；Keychain 失败只记日志，本地副本仍生效
/// - **delete**：本地保留空串作为撤销标记，阻止不可删除的旧 Keychain 令牌复活
class ResilientSyncTokenStore implements SyncTokenStore {
  ResilientSyncTokenStore(
    this._secure,
    this._local, {
    this.secureKeyPrefix = '',
  });

  final SecureStorage _secure;
  final LocalStorage _local;

  /// SharedPreferences already uses the library's scoped [LocalStorage].
  /// Keychain still needs a separate key for the same peer in two libraries.
  final String secureKeyPrefix;

  static String _localKey(String deviceId) =>
      '${SyncStorageKeys.deviceTokenPrefix}$deviceId';

  String _secureKey(String deviceId) =>
      '$secureKeyPrefix${_localKey(deviceId)}';

  @override
  Future<String?> read(String deviceId) async {
    // 1. 本地备份优先（可写、无 Keychain 属主问题）
    try {
      final local = _local.getString(_localKey(deviceId));
      if (local != null) return local.isEmpty ? null : local;
    } catch (e) {
      AppLogger.w('读取本地令牌备份失败：$deviceId', e);
      // 无法读取权威值时不能绕过可能存在的撤销标记。
      return null;
    }

    // 2. 回落 Keychain / EncryptedSharedPreferences
    try {
      final secure = await _secure.read(_secureKey(deviceId));
      // 等待 Keychain 期间可能已经重新配对或解除配对。
      final current = _local.getString(_localKey(deviceId));
      if (current != null) return current.isEmpty ? null : current;
      if (secure == null || secure.isEmpty) return null;
      // 迁移到本地，后续不再依赖 Keychain 可删性
      try {
        await _local.setString(_localKey(deviceId), secure);
      } catch (_) {}
      return secure;
    } catch (e, s) {
      AppLogger.e('读取安全存储令牌失败：$deviceId', e, s);
      return null;
    }
  }

  @override
  Future<void> write(String deviceId, String token) async {
    // 本地必须成功，否则配对不可用
    if (!await _local.setString(_localKey(deviceId), token)) {
      throw const CacheException(message: '保存配对令牌失败，请重试');
    }
    try {
      await _secure.write(_secureKey(deviceId), token);
    } catch (e) {
      AppLogger.w('写入安全存储令牌失败（已保留本地副本）：$deviceId', e);
    }
  }

  @override
  Future<List<String>> listDeviceIds() async {
    final ids = <String>{};
    try {
      for (final key in _local.keysWithPrefix(
        SyncStorageKeys.deviceTokenPrefix,
      )) {
        final id = key.substring(SyncStorageKeys.deviceTokenPrefix.length);
        final value = _local.getString(key);
        if (id.isNotEmpty && value != null && value.isNotEmpty) {
          ids.add(id);
        }
      }
    } catch (e) {
      AppLogger.w('列举本地令牌备份失败', e);
    }
    return ids.toList(growable: false);
  }

  @override
  Future<void> delete(String deviceId) async {
    // 必须先持久撤销；即使 Keychain 因签名问题删不掉，重启后也不能恢复旧信任。
    if (!await _local.setString(_localKey(deviceId), '')) {
      throw const CacheException(message: '保存解除配对状态失败，请重试');
    }
    try {
      await _secure.delete(_secureKey(deviceId));
    } catch (e) {
      // Keychain -25244 等：删除失败时写入空串作废，避免旧令牌继续被读到
      AppLogger.w('删除安全存储令牌失败，尝试写入空值作废：$deviceId', e);
      try {
        await _secure.write(_secureKey(deviceId), '');
      } catch (e2) {
        AppLogger.w('安全存储令牌作废也失败（已保留本地撤销标记）：$deviceId', e2);
      }
    }
  }
}
