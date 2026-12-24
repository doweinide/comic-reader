import 'package:dio/dio.dart';

import '../app/app_config.dart';
import '../error/exceptions.dart';
import 'interceptors/logging_interceptor.dart';

/// Dio 封装客户端
///
/// 统一处理 Base URL、超时、拦截器与错误转换。
/// 所有方法成功时返回解析后的数据，失败时抛出 [AppException]。
///
/// Repository 层应通过 try-catch 捕获 [AppException] 并转换为 [Result]。
class DioClient {
  DioClient({required AppConfig config})
      : _dio = _createDio(config);

  final Dio _dio;

  static Dio _createDio(AppConfig config) {
    final dio = Dio(
      BaseOptions(
        baseUrl: config.baseUrl,
        connectTimeout: config.connectTimeout,
        receiveTimeout: config.receiveTimeout,
        sendTimeout: config.sendTimeout,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        responseType: ResponseType.json,
      ),
    );

    dio.interceptors.addAll([
      ...devInterceptors(),
    ]);

    return dio;
  }

  /// GET 请求
  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    required T Function(Object? data) fromJson,
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        path,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      );
      return fromJson(response.data);
    } on DioException catch (e, s) {
      throw _mapDioException(e, s);
    }
  }

  /// POST 请求
  Future<T> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    required T Function(Object? data) fromJson,
  }) async {
    try {
      final response = await _dio.post<dynamic>(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      );
      return fromJson(response.data);
    } on DioException catch (e, s) {
      throw _mapDioException(e, s);
    }
  }

  /// PUT 请求
  Future<T> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    required T Function(Object? data) fromJson,
  }) async {
    try {
      final response = await _dio.put<dynamic>(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      );
      return fromJson(response.data);
    } on DioException catch (e, s) {
      throw _mapDioException(e, s);
    }
  }

  /// DELETE 请求
  Future<T> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    required T Function(Object? data) fromJson,
  }) async {
    try {
      final response = await _dio.delete<dynamic>(
        path,
        data: data,
        queryParameters: queryParameters,
        options: options,
        cancelToken: cancelToken,
      );
      return fromJson(response.data);
    } on DioException catch (e, s) {
      throw _mapDioException(e, s);
    }
  }

  /// 将 [DioException] 转换为 [AppException]
  AppException _mapDioException(DioException e, StackTrace stackTrace) {
    final statusCode = e.response?.statusCode;

    // 401 —— 预留，认证模块按需启用
    if (statusCode == 401) {
      return UnauthorizedException(
        message: '未授权',
        code: statusCode,
        stackTrace: stackTrace,
      );
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return TimeoutException(
          message: '请求超时',
          stackTrace: stackTrace,
        );
      case DioExceptionType.connectionError:
        return NetworkException(
          message: '网络连接失败，请检查网络',
          stackTrace: stackTrace,
        );
      case DioExceptionType.badResponse:
        return ServerException(
          message: _extractErrorMessage(e.response) ?? '服务器错误',
          code: statusCode,
          stackTrace: stackTrace,
        );
      case DioExceptionType.cancel:
        return ServerException(
          message: '请求已取消',
          code: statusCode,
          stackTrace: stackTrace,
        );
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return ServerException(
          message: e.message ?? '未知网络错误',
          code: statusCode,
          stackTrace: stackTrace,
        );
    }
  }

  /// 尝试从响应体提取错误信息
  String? _extractErrorMessage(Response<dynamic>? response) {
    if (response?.data is Map<String, dynamic>) {
      final data = response!.data as Map<String, dynamic>;
      return data['message'] as String? ?? data['error'] as String?;
    }
    return null;
  }
}
