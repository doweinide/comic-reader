import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/storage/storage_providers.dart';

/// 主题模式状态管理（持久化到本地存储）
final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final storage = ref.read(localStorageProvider);
    final saved = storage.getString(StorageKeys.themeMode);
    return _fromName(saved) ?? ThemeMode.system;
  }

  /// 切换主题模式并持久化
  void setThemeMode(ThemeMode mode) {
    state = mode;
    ref.read(localStorageProvider).setString(StorageKeys.themeMode, mode.name);
  }

  ThemeMode? _fromName(String? name) {
    switch (name) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        return null;
    }
  }
}
