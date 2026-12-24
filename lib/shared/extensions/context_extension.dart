import 'package:flutter/material.dart';
import '../widgets/app_toast.dart';

/// BuildContext 便捷扩展
extension BuildContextExtension on BuildContext {
  /// 当前 [ThemeData]
  ThemeData get theme => Theme.of(this);

  /// 当前 [ColorScheme]
  ColorScheme get colorScheme => theme.colorScheme;

  /// 当前 [TextTheme]
  TextTheme get textTheme => theme.textTheme;

  /// 当前 [MediaQueryData]
  MediaQueryData get mediaQuery => MediaQuery.of(this);

  /// 屏幕宽度
  double get screenWidth => mediaQuery.size.width;

  /// 屏幕高度
  double get screenHeight => mediaQuery.size.height;

  /// 状态栏高度
  double get statusBarHeight => mediaQuery.padding.top;

  /// 底部安全区高度
  double get bottomPadding => mediaQuery.padding.bottom;

  /// 是否深色模式
  bool get isDarkMode => theme.brightness == Brightness.dark;

  /// 弹出当前路由
  void pop<T extends Object?>([T? result]) => Navigator.maybePop(this, result);

  /// 显示 Ui Snackbar 提示
  void showSnackBar(
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    AppToast.show(this, message, duration: duration);
  }
}
