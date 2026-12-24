/// 环境配置：通过 dart-define 注入，支持 dev / staging / prod
///
/// 运行示例：
/// ```
/// flutter run --dart-define=ENV=dev
/// flutter run --dart-define=ENV=prod --dart-define=BASE_URL=https://api.example.com
/// ```
class Env {
  const Env._();

  /// 当前环境，默认 dev
  static const String environment =
      String.fromEnvironment('ENV', defaultValue: Environment.dev);

  /// API Base URL
  static const String baseUrl =
      String.fromEnvironment('BASE_URL', defaultValue: 'https://api.example.com');

  /// 是否为开发环境
  static bool get isDev => environment == Environment.dev;

  /// 是否为生产环境
  static bool get isProd => environment == Environment.prod;

  /// 是否为预发布环境
  static bool get isStaging => environment == Environment.staging;
}

/// 环境常量
class Environment {
  const Environment._();

  static const String dev = 'dev';
  static const String staging = 'staging';
  static const String prod = 'prod';
}
