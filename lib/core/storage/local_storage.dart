import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import '../error/exceptions.dart';

/// 本地缓存封装（基于 SharedPreferences）
///
/// 自动添加 [AppConstants.storagePrefix] 前缀，避免 Key 冲突。
/// 所有方法失败时抛出 [CacheException]。
class LocalStorage {
  LocalStorage(this._prefs) : _prefix = AppConstants.storagePrefix;

  LocalStorage._(this._prefs, this._prefix);

  final SharedPreferences _prefs;
  final String _prefix;

  LocalStorage scoped(String id) => LocalStorage._(_prefs, '$_prefix${id}_');

  String _key(String key) => '$_prefix$key';

  // ---------------- String ----------------
  Future<bool> setString(String key, String value) {
    try {
      return _prefs.setString(_key(key), value);
    } catch (e, s) {
      throw CacheException(message: '写入字符串失败: $e', stackTrace: s);
    }
  }

  String? getString(String key) {
    try {
      return _prefs.getString(_key(key));
    } catch (e, s) {
      throw CacheException(message: '读取字符串失败: $e', stackTrace: s);
    }
  }

  // ---------------- bool ----------------
  Future<bool> setBool(String key, bool value) {
    try {
      return _prefs.setBool(_key(key), value);
    } catch (e, s) {
      throw CacheException(message: '写入布尔值失败: $e', stackTrace: s);
    }
  }

  bool? getBool(String key) {
    try {
      return _prefs.getBool(_key(key));
    } catch (e, s) {
      throw CacheException(message: '读取布尔值失败: $e', stackTrace: s);
    }
  }

  // ---------------- int ----------------
  Future<bool> setInt(String key, int value) {
    try {
      return _prefs.setInt(_key(key), value);
    } catch (e, s) {
      throw CacheException(message: '写入整型失败: $e', stackTrace: s);
    }
  }

  int? getInt(String key) {
    try {
      return _prefs.getInt(_key(key));
    } catch (e, s) {
      throw CacheException(message: '读取整型失败: $e', stackTrace: s);
    }
  }

  // ---------------- double ----------------
  Future<bool> setDouble(String key, double value) {
    try {
      return _prefs.setDouble(_key(key), value);
    } catch (e, s) {
      throw CacheException(message: '写入浮点数失败: $e', stackTrace: s);
    }
  }

  double? getDouble(String key) {
    try {
      return _prefs.getDouble(_key(key));
    } catch (e, s) {
      throw CacheException(message: '读取浮点数失败: $e', stackTrace: s);
    }
  }

  // ---------------- StringList ----------------
  Future<bool> setStringList(String key, List<String> value) {
    try {
      return _prefs.setStringList(_key(key), value);
    } catch (e, s) {
      throw CacheException(message: '写入列表失败: $e', stackTrace: s);
    }
  }

  List<String>? getStringList(String key) {
    try {
      return _prefs.getStringList(_key(key));
    } catch (e, s) {
      throw CacheException(message: '读取列表失败: $e', stackTrace: s);
    }
  }

  // ---------------- 通用操作 ----------------
  bool containsKey(String key) => _prefs.containsKey(_key(key));

  Future<bool> remove(String key) => _prefs.remove(_key(key));

  Future<bool> clear() async {
    if (_prefix == AppConstants.storagePrefix) return _prefs.clear();
    final removed = await Future.wait(keysWithPrefix('').map(remove));
    return removed.every((success) => success);
  }

  /// 列出带指定逻辑前缀的键（返回值已去掉应用存储前缀）
  List<String> keysWithPrefix(String prefix) {
    final full = _key(prefix);
    return _prefs
        .getKeys()
        .where((k) => k.startsWith(full))
        .map((k) => k.substring(_prefix.length))
        .toList();
  }
}
