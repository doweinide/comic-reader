import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_config.dart';

/// 应用配置
final appConfigProvider = Provider<AppConfig>((ref) {
  return AppConfig.fromEnv();
});
