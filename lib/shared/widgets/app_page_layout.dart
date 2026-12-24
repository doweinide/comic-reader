import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../shortcuts/app_shortcuts.dart';
import 'app_icons.dart';
import 'app_layout_breakpoints.dart';

export 'app_layout_breakpoints.dart';

const double appToolbarIconSize = 18;

double appPageHorizontalGutter(BuildContext context) {
  final viewport = MediaQuery.sizeOf(context).width;
  return viewport <= appCompactNavigationWidth
      ? 16.0
      : (viewport * .03).clamp(20.0, 42.0);
}

/// App 层注入搜索、外观和导入入口，共享布局不访问业务 Provider。
class AppPageActions extends InheritedWidget {
  const AppPageActions({
    super.key,
    required this.onSearch,
    required this.onToggleTheme,
    this.onAddComicFile,
    this.onAddComicDirectory,
    this.windowDragBuilder,
    required super.child,
  });

  final ValueChanged<String> onSearch;
  final VoidCallback onToggleTheme;
  final VoidCallback? onAddComicFile, onAddComicDirectory;
  final Widget Function(Widget)? windowDragBuilder;

  static AppPageActions? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppPageActions>();

  @override
  bool updateShouldNotify(AppPageActions oldWidget) =>
      onSearch != oldWidget.onSearch ||
      onToggleTheme != oldWidget.onToggleTheme ||
      onAddComicFile != oldWidget.onAddComicFile ||
      onAddComicDirectory != oldWidget.onAddComicDirectory ||
      windowDragBuilder != oldWidget.windowDragBuilder;
}

/// 壳层的导航类型，用于决定页面是否需要自己的顶栏操作。
enum AppNavigationLayout { desktop, mobile }

class AppNavigationScope extends InheritedWidget {
  const AppNavigationScope({
    super.key,
    required this.layout,
    required super.child,
  });
  final AppNavigationLayout layout;

  static AppNavigationLayout? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppNavigationScope>()?.layout;

  @override
  bool updateShouldNotify(AppNavigationScope oldWidget) =>
      layout != oldWidget.layout;
}

/// 各页面共用的响应式留白；滚动区域仍由页面自己管理。
class AppPageBody extends StatelessWidget {
  const AppPageBody({
    super.key,
    required this.child,
    this.maxWidth = double.infinity,
    this.horizontalPadding,
  });

  final Widget child;
  final double maxWidth;
  final double? horizontalPadding;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: maxWidth,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding ?? appPageHorizontalGutter(context),
          ),
          child: child,
        ),
      ),
    ),
  );
}

/// 管理页的纵向列表。留白属于内容，滚动条贴近安全区边缘。
class AppPageList extends StatelessWidget {
  const AppPageList({
    super.key,
    this.scrollKey,
    this.bottomPadding = 20,
    this.topPadding = 0,
    this.maxContentWidth = double.infinity,
    required this.children,
  });

  final Key? scrollKey;
  final double bottomPadding, topPadding, maxContentWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final gutter = appPageHorizontalGutter(context);
    return AppPageBody(
      horizontalPadding: 0,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inset = ((constraints.maxWidth - maxContentWidth) / 2).clamp(
            gutter,
            double.infinity,
          );
          return ListView(
            key: scrollKey,
            padding: EdgeInsets.fromLTRB(
              inset,
              topPadding,
              inset,
              bottomPadding,
            ),
            children: children,
          );
        },
      ),
    );
  }
}

/// 紧凑标题栏，操作与标题始终同排，保留内容空间。
class AppPageHeader extends StatelessWidget {
  const AppPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.eyebrow,
    this.actions,
    this.leading,
    this.showSubtitle = false,
    this.showSearch = true,
    this.showTheme = true,
  });

  final String title;
  final String? subtitle, eyebrow;
  final List<Widget>? actions;
  final Widget? leading;
  final bool showSubtitle;
  final bool showSearch;
  final bool showTheme;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pageActions = AppPageActions.maybeOf(context);
    final hasSharedActions =
        pageActions != null &&
        (showSearch || showTheme) &&
        AppNavigationScope.maybeOf(context) != AppNavigationLayout.desktop;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
        final headerHeight = compact ? 58.0 : 60.0;
        final heading = ConstrainedBox(
          constraints: BoxConstraints(minHeight: headerHeight),
          child: Align(
            alignment: Alignment.centerLeft,
            heightFactor: 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: compact ? 21 : 23,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                if (showSubtitle && subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
        );
        return Padding(
          padding: EdgeInsets.zero,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: headerHeight),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 8)],
                Expanded(
                  child:
                      pageActions?.windowDragBuilder?.call(heading) ?? heading,
                ),
                if ((actions?.isNotEmpty ?? false) || hasSharedActions) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * (compact ? .72 : .75),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: compact ? 4 : 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ...?actions,
                        if (hasSharedActions)
                          AppHeaderControls(
                            showSearch: showSearch,
                            showTheme: showTheme,
                            availableWidth: constraints.maxWidth,
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 顶栏与原生 AppBar 共用的搜索、外观和附加操作。
class AppHeaderControls extends StatelessWidget {
  const AppHeaderControls({
    super.key,
    this.showSearch = true,
    this.showTheme = true,
    this.availableWidth,
  });

  final bool showSearch;
  final bool showTheme;
  final double? availableWidth;

  @override
  Widget build(BuildContext context) {
    final actions = AppPageActions.maybeOf(context);
    if (actions == null ||
        AppNavigationScope.maybeOf(context) == AppNavigationLayout.desktop) {
      return const SizedBox.shrink();
    }
    final wide =
        (availableWidth ?? MediaQuery.sizeOf(context).width - 214) >= 700;
    final shortcut = AppShortcutScope.of(
      context,
    ).labelFor(AppShortcut.openSearch, Theme.of(context).platform);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (showSearch)
          if (wide)
            SizedBox(
              width: 190,
              child: UiSearchField(
                hint: '搜索漫画',
                trailing: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 84),
                    child: Text(
                      shortcut,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10),
                    ),
                  ),
                ),
                onSubmitted: actions.onSearch,
              ),
            )
          else
            FTooltip(
              tipBuilder: (_, _) => const Text('搜索书架'),
              child: UiIconButton.ghost(
                icon: const Icon(AppIcons.search, size: appToolbarIconSize),
                foregroundColor: context.theme.colors.mutedForeground,
                onPressed: () => actions.onSearch(''),
              ),
            ),
        if (showTheme)
          FTooltip(
            tipBuilder: (_, _) => const Text('切换外观'),
            child: UiIconButton.ghost(
              icon: Icon(
                Theme.of(context).brightness == Brightness.dark
                    ? AppIcons.sun
                    : AppIcons.moon,
                size: appToolbarIconSize,
              ),
              foregroundColor: context.theme.colors.mutedForeground,
              onPressed: actions.onToggleTheme,
            ),
          ),
      ],
    );
  }
}

class AppIconBadge extends StatelessWidget {
  const AppIconBadge({
    super.key,
    required this.icon,
    this.size = 34,
    this.inverted = false,
  });

  final IconData icon;
  final double size;
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: inverted ? colors.primary : colors.secondary,
        borderRadius: BorderRadius.circular(size * .25),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        size: size * .48,
        color: inverted ? colors.primaryForeground : colors.foreground,
      ),
    );
  }
}

/// 细描边面板，为内容分组提供安静的背景。
class AppSurface extends StatelessWidget {
  const AppSurface({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.margin = EdgeInsets.zero,
    this.color,
    this.borderRadius = const BorderRadius.all(Radius.circular(13)),
    this.clipBehavior = Clip.antiAlias,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? color;
  final BorderRadius borderRadius;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: FCard(
      style: FCardStyleDelta.delta(
        decoration: DecorationDelta.boxDelta(
          color: color ?? context.theme.colors.card,
          border: Border.all(color: context.theme.colors.border),
          borderRadius: borderRadius,
          boxShadow: const [],
        ),
      ),
      clipBehavior: clipBehavior,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

/// 宽屏并排展示完整分区，手机按阅读顺序排列。
class AppSectionGrid extends StatelessWidget {
  const AppSectionGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 760 ? 2 : 1;
      final width = (constraints.maxWidth - (columns - 1) * 16) / columns;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}
