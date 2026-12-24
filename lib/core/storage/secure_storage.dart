import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../constants/app_constants.dart';
import '../error/exceptions.dart';

/// 安全存储封装（基于 flutter_secure_storage）
///
/// 用于存储敏感数据，如 token、密码等。Key 自动添加前缀。
class SecureStorage {
  SecureStorage({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock,
            ),
            mOptions: MacOsOptions(
              accessibility: KeychainAccessibility.first_unlock,
              // 本地开发态经常没有完整签名链，关闭 Data Protection Keychain
              // 可以避免 macOS 返回 -34018 entitlement 错误。
              useDataProtectionKeyChain: false,
            ),
          );

  final FlutterSecureStorage _storage;

  String _key(String key) => '${AppConstants.storagePrefix}$key';

  Future<String?> read(String key) async {
    try {
      return _storage.read(key: _key(key));
    } catch (e, s) {
      throw CacheException(message: '安全存储读取失败: $e', stackTrace: s);
    }
  }

  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: _key(key), value: value);
    } catch (e, s) {
      throw CacheException(message: '安全存储写入失败: $e', stackTrace: s);
    }
  }

  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: _key(key));
    } catch (e, s) {
      throw CacheException(message: '安全存储删除失败: $e', stackTrace: s);
    }
  }

  Future<bool> containsKey(String key) async {
    try {
      return _storage.containsKey(key: _key(key));
    } catch (e, s) {
      throw CacheException(message: '安全存储查询失败: $e', stackTrace: s);
    }
  }

  Future<void> deleteAll() async {
    try {
      await _storage.deleteAll();
    } catch (e, s) {
      throw CacheException(message: '安全存储清空失败: $e', stackTrace: s);
    }
  }
}
