import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/storage/storage_providers.dart';
import '../../../../core/storage/local_storage.dart';
import '../../data/local/keys/privacy_storage_keys.dart';
import 'file_system_providers.dart';

// ============================================================
// 隐私文件夹
// ============================================================

/// 隐私文件夹密码服务（sha256 摘要存储于本地）
class PrivacyPasswordStore {
  PrivacyPasswordStore(this._storage);

  final LocalStorage _storage;

  /// 是否已设置隐私密码（未设置 = 隐私文件夹未启用）
  bool get hasPassword =>
      _storage.getString(PrivacyStorageKeys.privacyPasswordHash) != null;

  /// 首次启用：设置密码
  Future<void> setPassword(String password) async {
    await _storage.setString(
      PrivacyStorageKeys.privacyPasswordHash,
      _hash(password),
    );
  }

  /// 校验密码
  bool verify(String password) {
    final stored = _storage.getString(PrivacyStorageKeys.privacyPasswordHash);
    return stored != null && stored == _hash(password);
  }

  static String _hash(String password) =>
      sha256.convert(utf8.encode(password)).toString();
}

final privacyPasswordStoreProvider = Provider<PrivacyPasswordStore>((ref) {
  return PrivacyPasswordStore(ref.watch(localStorageProvider));
});

/// 隐私文件夹解锁状态（页面级会话状态）
///
/// 每次进入文件页都会重新锁定：只有输入正确密码才解锁，
/// 解锁后本页会话内保持可见。
class PrivacyFolderController extends StateNotifier<bool> {
  PrivacyFolderController() : super(false);

  void unlock() => state = true;

  void lock() => state = false;
}

final privacyFolderUnlockedProvider =
    StateNotifierProvider<PrivacyFolderController, bool>((ref) {
  return PrivacyFolderController();
});

/// 应用管理目录基址的便捷 Provider（目录转移目标）
final managedBaseDirProvider = Provider<String>((ref) {
  return ref.watch(managedStorageBaseDirProvider).path;
});
