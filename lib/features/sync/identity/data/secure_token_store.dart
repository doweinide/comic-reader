import '../../../../core/storage/secure_storage.dart';
import '../../../../core/utils/logger.dart';
import '../domain/token_store.dart';

/// [SyncTokenStore] SecureStorage 实现
///
/// key 与 Phase 8 配对流程一致（`device_token:<deviceId>`）。
class SecureSyncTokenStore implements SyncTokenStore {
  SecureSyncTokenStore(this._storage);

  final SecureStorage _storage;

  static String _key(String deviceId) => 'device_token:$deviceId';

  @override
  Future<String?> read(String deviceId) async {
    try {
      return await _storage.read(_key(deviceId));
    } catch (e, s) {
      // 不可静默：读失败会被鉴权层当成「未配对」，掩盖真实存储故障
      AppLogger.e('读取配对令牌失败：$deviceId', e, s);
      return null;
    }
  }

  @override
  Future<void> write(String deviceId, String token) =>
      _storage.write(_key(deviceId), token);

  @override
  Future<void> delete(String deviceId) async {
    try {
      await _storage.delete(_key(deviceId));
    } catch (e) {
      AppLogger.w('删除配对令牌失败：$deviceId', e);
    }
  }

  @override
  Future<List<String>> listDeviceIds() async {
    // SecureStorage 无枚举 API；生产路径走 ResilientSyncTokenStore
    return const [];
  }
}
