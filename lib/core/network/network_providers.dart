import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app_config_provider.dart';
import 'dio_client.dart';

/// Dio 客户端
final dioClientProvider = Provider<DioClient>((ref) {
  return DioClient(config: ref.watch(appConfigProvider));
});
