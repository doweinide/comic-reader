/// 统一错误基类（Domain 层）
///
/// 使用 sealed class 确保错误类型穷举，便于 UI 层针对不同错误展示不同 UI。
sealed class Failure {
  const Failure({
    this.message,
    this.code,
    this.stackTrace,
  });

  /// 用户可见的错误信息
  final String? message;

  /// 错误码（可对应 HTTP 状态码或自定义码）
  final int? code;

  /// 原始堆栈
  final StackTrace? stackTrace;

  /// 用户友好的提示文案
  String get displayMessage => message ?? '未知错误，请稍后重试';
}

/// 服务器错误（HTTP 状态码非 2xx）
final class ServerFailure extends Failure {
  const ServerFailure({
    super.message,
    super.code,
    super.stackTrace,
  });

  @override
  String get displayMessage => message ?? '服务器异常，请稍后重试';
}

/// 网络错误（无网络连接 / 连接超时）
final class NetworkFailure extends Failure {
  const NetworkFailure({
    super.message,
    super.stackTrace,
  });

  @override
  String get displayMessage => message ?? '网络连接异常，请检查网络设置';
}

/// 超时错误
final class TimeoutFailure extends Failure {
  const TimeoutFailure({
    super.message,
    super.stackTrace,
  });

  @override
  String get displayMessage => message ?? '请求超时，请稍后重试';
}

/// 序列化/解析错误
final class ParseFailure extends Failure {
  const ParseFailure({
    super.message,
    super.stackTrace,
  });

  @override
  String get displayMessage => message ?? '数据解析失败';
}

/// 未授权错误（401）—— 预留，认证模块按需启用
final class UnauthorizedFailure extends Failure {
  const UnauthorizedFailure({
    super.message,
    super.code,
    super.stackTrace,
  });

  @override
  String get displayMessage => message ?? '未授权，请重新登录';
}

/// 缓存错误（本地存储异常）
final class CacheFailure extends Failure {
  const CacheFailure({
    super.message,
    super.stackTrace,
  });

  @override
  String get displayMessage => message ?? '本地数据读取失败';
}

/// 未知错误
final class UnknownFailure extends Failure {
  const UnknownFailure({
    super.message,
    super.stackTrace,
  });

  @override
  String get displayMessage => message ?? '未知错误，请稍后重试';
}
