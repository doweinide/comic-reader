/// 同步 HTTP 异常（携带状态码，调用方区分 offline / error）
///
/// 定义在 domain，便于 presentation 按契约捕获，不必依赖 data 层。
class SyncHttpException implements Exception {
  SyncHttpException(this.message, [this.statusCode = 0]);

  final String message;
  final int statusCode;

  /// 连接层失败（对端离线）
  bool get isOffline =>
      statusCode == 0 ||
      statusCode == 404 ||
      statusCode == 408 ||
      statusCode >= 500;

  @override
  String toString() => message;
}
