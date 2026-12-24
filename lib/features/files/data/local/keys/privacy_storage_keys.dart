/// 隐私文件夹相关本地存储 Key
class PrivacyStorageKeys {
  const PrivacyStorageKeys._();

  /// 隐私文件夹密码哈希（sha256；未设置 = 隐私文件夹未启用）
  static const String privacyPasswordHash = 'privacy_password_hash';
}
