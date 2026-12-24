import '../env/env.dart';

/// 应用全局配置
class AppConfig {
  const AppConfig({
    required this.environment,
    required this.baseUrl,
    required this.connectTimeout,
    required this.receiveTimeout,
    required this.sendTimeout,
  });

  /// 根据 [Env] 生成默认配置
  factory AppConfig.fromEnv() {
    final isProd = Env.isProd;
    return AppConfig(
      environment: Env.environment,
      baseUrl: Env.baseUrl,
      connectTimeout: Duration(seconds: isProd ? 10 : 15),
      receiveTimeout: Duration(seconds: isProd ? 15 : 30),
      sendTimeout: Duration(seconds: isProd ? 10 : 15),
    );
  }

  final String environment;
  final String baseUrl;

  /// 连接超时
  final Duration connectTimeout;

  /// 接收超时
  final Duration receiveTimeout;

  /// 发送超时
  final Duration sendTimeout;

  bool get isDev => environment == Environment.dev;
  bool get isProd => environment == Environment.prod;
}
