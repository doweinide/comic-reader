import 'package:flutter/material.dart';

/// 中性画布衬托漫画封面，导航和续读操作共用红色强调。
class AppColors {
  const AppColors._();

  static const Color seed = primary;
  static const Color primary = Color(0xFFDF2036);
  static const Color primaryLight = Color(0xFFFF6576);
  static const Color primaryDark = Color(0xFFC8172D);
  static const Color primaryContainer = Color(0xFFFCE8EB);
  static const Color success = Color(0xFF2B745E);
  static const Color successDark = Color(0xFF75C5A9);
  static const Color warning = Color(0xFF8F5D14);
  static const Color error = primaryDark;
  static const Color info = Color(0xFF606471);
  static const Color textPrimary = Color(0xFF191B23);
  static const Color textSecondary = Color(0xFF606471);
  static const Color textHint = Color(0xFF696E7C);
  static const Color divider = Color(0xFFE5E6EC);
  static const Color background = Color(0xFFFAFAFC);
  static const Color canvasTop = Color(0xFFF3F4FA);
  static const Color canvasTopDark = Color(0xFF23242C);
  static const Color sidebarTop = Color(0xFFF0F2F6);
  static const Color sidebarTopDark = Color(0xFF1A1B21);
  static const Color sidebarBottom = Color(0xFFF2F3F7);
  static const Color sidebarBottomDark = Color(0xFF141519);
  static const Color sidebarSelected = Color(0xFFF4374A);
  static Color sidebarLabel(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFFE2E4EC)
      : const Color(0xFF303748);
  static Color sidebarFolder(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFFC2C6D1)
      : const Color(0xFF525967);
  static Color sidebarIcon(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFFADB2C0)
      : const Color(0xFF818694);
  static Color sidebarCaption(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFF999EAD)
      : const Color(0xFF797F8C);
  static Color desktopIcon(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFFB1B4C0)
      : const Color(0xFF686D7C);
  static Color readingAccent(Brightness brightness) =>
      brightness == Brightness.dark ? primaryLight : const Color(0xFFF5344B);
  static const Color sidebar = Color(0xFFF0F2F8);
  static const Color surface = Color(0xFFEDEEF4);
  static const Color card = Colors.white;
  static const Color backgroundDark = Color(0xFF191A20);
  static const Color sidebarDark = Color(0xFF1D1E25);
  static const Color cardDark = Color(0xFF23242B);
}
