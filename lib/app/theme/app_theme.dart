import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import '../../shared/widgets/app_icons.dart';
import 'app_colors.dart';

/// 界面文字使用平台原生字体，缺少字形时由系统字体兜底。
String get kAppFontFamily => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.iOS => '.AppleSystemUIFont',
  TargetPlatform.windows => 'Segoe UI',
  TargetPlatform.android => 'Roboto',
  TargetPlatform.linux || TargetPlatform.fuchsia => 'Noto Sans',
};

List<String> get kAppFontFallback => [
  if (defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS)
    'PingFang SC',
  if (defaultTargetPlatform == TargetPlatform.windows) 'Microsoft YaHei UI',
  'sans-serif',
];

/// Forui 和 Material 共用原型的中性表面与红色强调。
class AppTheme {
  const AppTheme._();

  static FColors _colors(Brightness brightness) => brightness == Brightness.dark
      ? FColors.neutralDark.copyWith(
          background: AppColors.backgroundDark,
          card: AppColors.cardDark,
          primary: AppColors.primaryLight,
          primaryForeground: const Color(0xFF211117),
          foreground: const Color(0xFFF2F2F6),
          secondary: const Color(0xFF292B33),
          secondaryForeground: const Color(0xFFF2F2F6),
          muted: const Color(0xFF25262E),
          mutedForeground: const Color(0xFFA7A9B7),
          border: const Color(0xFF30323C),
          destructive: const Color(0xFFFF7D8B),
          destructiveForeground: const Color(0xFF211117),
        )
      : FColors.neutralLight.copyWith(
          background: AppColors.background,
          secondary: AppColors.surface,
          muted: AppColors.surface,
          card: AppColors.card,
          primary: AppColors.primary,
          primaryForeground: Colors.white,
          foreground: AppColors.textPrimary,
          secondaryForeground: AppColors.textPrimary,
          mutedForeground: AppColors.textSecondary,
          border: AppColors.divider,
          destructive: AppColors.error,
          destructiveForeground: Colors.white,
        );

  static FThemeData forui(Brightness brightness, {bool touch = false}) {
    final colors = _colors(brightness);
    final base = FThemeData(colors: colors, touch: touch);
    final font = FTypeface.inherit(
      colors: colors,
      touch: touch,
      fontFamily: kAppFontFamily,
      fontFamilyFallback: kAppFontFallback,
    );
    // 中文留出少量字距；控件不继承标题粗体，正文与展示层级分别定义。
    TextStyle text(double size, double height, {bool heading = false}) =>
        font.md.copyWith(
          fontSize: size,
          fontWeight: heading ? FontWeight.w600 : FontWeight.w400,
          letterSpacing: heading ? 0.15 : 0.25,
          height: height,
          leadingDistribution: TextLeadingDistribution.even,
        );
    final typeface = font.copyWith(
      xs: text(12, 1.4),
      sm: text(13, 1.4),
      md: text(14, 1.5),
      lg: text(16, 1.5),
      xl: text(18, 1.4),
      xl2: text(20, 1.4),
      xl3: text(24, 1.35),
    );
    final display = typeface.copyWith(
      sm: text(13, 1.35, heading: true),
      md: text(14, 1.35, heading: true),
      lg: text(16, 1.35, heading: true),
      xl: text(18, 1.35, heading: true),
      xl2: text(20, 1.35, heading: true),
      xl3: text(24, 1.3, heading: true),
    );
    return FThemeData(
      colors: colors,
      touch: touch,
      style: base.style.copyWith(
        borderRadius: const FBorderRadius(
          md: BorderRadius.all(Radius.circular(8)),
          lg: BorderRadius.all(Radius.circular(12)),
          xl: BorderRadius.all(Radius.circular(13)),
        ),
      ),
      typography: base.typography.copyWith(body: typeface, display: display),
      switchStyle: base.switchStyle.copyWith(
        thumbColor: FVariants(
          const Color(0xFFC8C8C8),
          variants: {
            [FSwitchVariant.selected]: colors.primaryForeground,
          },
        ),
      ),
    );
  }

  static ThemeData light() => _material(Brightness.light);
  static ThemeData dark() => _material(Brightness.dark);

  static ThemeData _material(Brightness brightness) {
    final colors = _colors(brightness);
    final canvas = brightness == Brightness.light
        ? AppColors.background
        : colors.background;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: colors.primary,
      onPrimary: colors.primaryForeground,
      primaryContainer: Color.alphaBlend(
        colors.primary.withValues(alpha: .09),
        colors.background,
      ),
      onPrimaryContainer: colors.primary,
      secondary: colors.secondaryForeground,
      onSecondary: colors.secondary,
      secondaryContainer: colors.secondary,
      onSecondaryContainer: colors.secondaryForeground,
      tertiary: colors.foreground,
      onTertiary: colors.background,
      tertiaryContainer: colors.muted,
      onTertiaryContainer: colors.foreground,
      error: colors.destructive,
      onError: colors.destructiveForeground,
      surface: canvas,
      onSurface: colors.foreground,
      onSurfaceVariant: colors.mutedForeground,
      surfaceContainerLowest: canvas,
      surfaceContainerLow: colors.secondary,
      surfaceContainer: colors.muted,
      surfaceContainerHigh: colors.secondary,
      surfaceContainerHighest: colors.secondary,
      outline: colors.mutedForeground,
      outlineVariant: colors.border,
      surfaceTint: Colors.transparent,
      inverseSurface: colors.foreground,
      onInverseSurface: colors.background,
      inversePrimary: colors.primaryForeground,
      shadow: Colors.black,
      scrim: Colors.black,
    );
    TextStyle style(double size, {bool strong = false, bool muted = false}) =>
        TextStyle(
          fontFamily: kAppFontFamily,
          fontFamilyFallback: kAppFontFallback,
          fontSize: size,
          fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
          color: muted ? colors.mutedForeground : colors.foreground,
          letterSpacing: strong ? 0.15 : 0.25,
          height: strong ? 1.35 : 1.5,
          leadingDistribution: TextLeadingDistribution.even,
        );
    final textTheme = TextTheme(
      displayLarge: style(28, strong: true),
      headlineLarge: style(24, strong: true),
      headlineMedium: style(20, strong: true),
      headlineSmall: style(18, strong: true),
      titleLarge: style(18, strong: true),
      titleMedium: style(15, strong: true),
      titleSmall: style(13, strong: true, muted: true),
      bodyLarge: style(14),
      bodyMedium: style(14),
      bodySmall: style(12, muted: true),
      labelLarge: style(13).copyWith(height: 1.25),
      labelMedium: style(12, muted: true).copyWith(height: 1.25),
      labelSmall: style(11, muted: true),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(13),
      side: BorderSide(color: colors.border),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: colors.border),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: kAppFontFamily,
      fontFamilyFallback: kAppFontFallback,
      textTheme: textTheme,
      scaffoldBackgroundColor: canvas,
      cardColor: colors.card,
      dividerColor: colors.border,
      iconTheme: IconThemeData(size: 18, color: colors.foreground),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => const Icon(AppIcons.arrowLeft),
        closeButtonIconBuilder: (_) => const Icon(AppIcons.close),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: colors.foreground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 16,
        toolbarHeight: 60,
        actionsPadding: const EdgeInsets.only(right: 16),
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontSize: 21,
          fontWeight: FontWeight.w700,
        ),
        iconTheme: IconThemeData(size: 18, color: colors.foreground),
        shape: const Border(),
      ),
      cardTheme: CardThemeData(
        color: colors.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: shape,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.foreground,
        titleTextStyle: textTheme.bodyMedium,
        subtitleTextStyle: textTheme.bodySmall,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        minVerticalPadding: 8,
        horizontalTitleGap: 12,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.secondary,
        selectedColor: colors.primary,
        labelStyle: textTheme.labelMedium?.copyWith(color: colors.foreground),
        deleteIconColor: colors.mutedForeground,
        side: BorderSide(color: colors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: brightness == Brightness.light
            ? AppColors.sidebar
            : AppColors.sidebarDark,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
        ),
        selectedIconTheme: IconThemeData(color: colors.foreground, size: 20),
        unselectedIconTheme: IconThemeData(
          color: colors.mutedForeground,
          size: 20,
        ),
        selectedLabelTextStyle: textTheme.labelLarge,
        unselectedLabelTextStyle: textTheme.bodyMedium?.copyWith(
          color: colors.mutedForeground,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colors.foreground,
          iconSize: 20,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.background,
        isDense: true,
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: colors.mutedForeground,
        ),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: colors.destructive),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: colors.primaryForeground,
          elevation: 0,
          minimumSize: const Size(0, 36),
          textStyle: textTheme.labelLarge,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.foreground,
          side: BorderSide(color: colors.border),
          minimumSize: const Size(0, 36),
          textStyle: textTheme.labelLarge,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: colors.foreground),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.primary,
        foregroundColor: colors.primaryForeground,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: shape,
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        ),
        showDragHandle: true,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.foreground,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: colors.background,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: colors.primary,
        thumbColor: colors.primary,
        inactiveTrackColor: colors.muted,
        trackHeight: 3,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.primaryForeground
              : colors.background,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.primary
              : colors.border,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
          side: WidgetStatePropertyAll(BorderSide(color: colors.border)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          ),
        ),
      ),
    );
  }
}
