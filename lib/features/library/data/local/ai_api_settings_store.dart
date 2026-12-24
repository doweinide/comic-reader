import 'dart:convert';

import '../../../../core/error/exceptions.dart';
import '../../../../core/storage/secure_storage.dart';
import '../../domain/ai_organization.dart';
import 'keys/library_storage_keys.dart';

class AiApiSettingsStore {
  const AiApiSettingsStore(this._storage);

  final SecureStorage _storage;

  Future<AiApiConfig?> load() async {
    try {
      final saved = await _storage.read(LibraryStorageKeys.aiApiConfig);
      if (saved == null) return null;
      final json = jsonDecode(saved);
      if (json case {
        'endpoint': final String endpoint,
        'model': final String model,
        'apiKey': final String key,
      }) {
        return AiApiConfig.fromInput(endpoint, model, key);
      }
    } catch (_) {
      // Storage and decoding errors may contain credential data.
    }
    throw const CacheException(message: '无法读取本机 AI 接口配置');
  }

  Future<void> save(AiApiConfig config) async {
    try {
      await _storage.write(
        LibraryStorageKeys.aiApiConfig,
        jsonEncode({
          'endpoint': config.endpoint.toString(),
          'model': config.model,
          'apiKey': config.apiKey,
        }),
      );
    } catch (_) {
      throw const CacheException(message: '无法保存 AI 接口配置，请检查本机安全存储');
    }
  }
}
