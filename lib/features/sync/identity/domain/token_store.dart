/// 配对令牌存取契约（Phase 9）
///
/// 配对时双方各持同一 token（key = 对端 deviceId），
/// 元数据 / 文件同步请求用它做 Bearer 鉴权。
abstract class SyncTokenStore {
  /// 读取为指定设备保存的令牌
  Future<String?> read(String deviceId);

  Future<void> write(String deviceId, String token);

  Future<void> delete(String deviceId);

  /// 列出当前保存了令牌的 deviceId（启动对账用）
  Future<List<String>> listDeviceIds();
}
