import 'failures.dart';

/// 应用异常基类（Data 层抛出，由 Repository 转换为 [Failure]）
sealed class AppException implements Exception {
  const AppException({this.message, this.code, this.stackTrace});

  final String? message;
  final int? code;
  final StackTrace? stackTrace;

  /// 转换为对应的 [Failure]
  Failure toFailure();

  @override
  String toString() => '$runtimeType: $message';
}

/// 服务器异常
final class ServerException extends AppException {
  const ServerException({super.message, super.code, super.stackTrace});

  @override
  Failure toFailure() => ServerFailure(
        message: message,
        code: code,
        stackTrace: stackTrace,
      );
}

/// 网络异常
final class NetworkException extends AppException {
  const NetworkException({super.message, super.stackTrace});

  @override
  Failure toFailure() => NetworkFailure(message: message, stackTrace: stackTrace);
}

/// 超时异常
final class TimeoutException extends AppException {
  const TimeoutException({super.message, super.stackTrace});

  @override
  Failure toFailure() => TimeoutFailure(message: message, stackTrace: stackTrace);
}

/// 解析异常
final class ParseException extends AppException {
  const ParseException({super.message, super.stackTrace});

  @override
  Failure toFailure() => ParseFailure(message: message, stackTrace: stackTrace);
}

/// 未授权异常（预留）
final class UnauthorizedException extends AppException {
  const UnauthorizedException({super.message, super.code, super.stackTrace});

  @override
  Failure toFailure() => UnauthorizedFailure(
        message: message,
        code: code,
        stackTrace: stackTrace,
      );
}

/// 缓存异常
final class CacheException extends AppException {
  const CacheException({super.message, super.stackTrace});

  @override
  Failure toFailure() => CacheFailure(message: message, stackTrace: stackTrace);
}
