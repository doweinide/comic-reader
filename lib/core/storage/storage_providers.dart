import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'local_storage.dart';
import 'secure_storage.dart';

/// 本地缓存（SharedPreferences）
///
/// 需在 [bootstrap] 中通过 override 注入已初始化的实例。
final localStorageProvider = Provider<LocalStorage>((ref) {
  throw UnimplementedError('localStorageProvider 必须在 bootstrap 中 override');
});

/// 安全存储
final secureStorageProvider = Provider<SecureStorage>((ref) {
  return SecureStorage();
});
