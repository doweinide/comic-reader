import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/widgets/app_page_layout.dart';
import '../../shared/widgets/ui_selection_area.dart';
import '../theme/app_colors.dart';

/// 每个业务页面独立绘制底色，路由动画期间仍能遮住下层页面。
class ShellPageSurface extends StatelessWidget {
  const ShellPageSurface({super.key, required this.child});

  final Widget child;

  static LinearGradient gradientOf(ThemeData theme) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: const [0, .46],
    colors: [
      theme.brightness == Brightness.dark
          ? AppColors.canvasTopDark
          : AppColors.canvasTop,
      theme.colorScheme.surface,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: gradientOf(theme)),
      child: Theme(
        data: theme.copyWith(
          scaffoldBackgroundColor: Colors.transparent,
          appBarTheme: theme.appBarTheme.copyWith(
            backgroundColor: Colors.transparent,
            actionsPadding: EdgeInsetsDirectional.only(
              end: appPageHorizontalGutter(context),
            ),
          ),
        ),
        // The reader flies from the current page of a nested navigator.
        // Avoid walking covered galleries for unrelated branch transitions.
        child: _BranchHeroes(child: UiSelectionArea(child: child)),
      ),
    );
  }
}

class _BranchHeroes extends StatelessWidget {
  const _BranchHeroes({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => HeroMode(
    enabled:
        AppNavigationScope.maybeOf(context) == null ||
        ModalRoute.isCurrentOf(context) != false,
    child: child,
  );
}

/// 各导航分支从同一条基线开始，系统顶部安全区仅在此消费一次。
class ShellCanvas extends StatelessWidget {
  const ShellCanvas({
    super.key,
    required this.child,
    this.sidebar = false,
    this.titleStripColor,
  });

  final Widget child;
  final bool sidebar;
  final Color? titleStripColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final systemTop = MediaQuery.paddingOf(context).top;
    final topInset = compact ? systemTop : math.max(24.0, systemTop);
    final titleStrip = SizedBox(width: double.infinity, height: topInset);
    final drag = AppPageActions.maybeOf(context)?.windowDragBuilder;
    final dark = theme.brightness == Brightness.dark;
    final gradient = sidebar
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              dark ? AppColors.sidebarTopDark : AppColors.sidebarTop,
              dark ? AppColors.sidebarBottomDark : AppColors.sidebarBottom,
            ],
          )
        : ShellPageSurface.gradientOf(theme);
    return ColoredBox(
      color: titleStripColor ?? gradient.colors.first,
      child: Column(
        children: [
          drag?.call(titleStrip) ?? titleStrip,
          Expanded(
            child: DecoratedBox(
              key: ValueKey(sidebar ? 'sidebar-canvas' : 'shell-canvas'),
              decoration: BoxDecoration(gradient: gradient),
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
