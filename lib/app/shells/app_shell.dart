import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/files/presentation/providers/privacy_providers.dart';
import '../../features/library/presentation/pages/library_page.dart';
import '../../features/library/presentation/widgets/shelf_continue_reading_visibility.dart';
import '../../platform/platform_providers.dart';
import '../../shared/widgets/app_page_layout.dart';
import '../../shared/widgets/gallery_entry_transition.dart';
import '../router/app_navigation_history.dart';
import '../router/route_names.dart';
import 'desktop_shell.dart';
import 'desktop_toolbar.dart';
import 'mobile_shell.dart';
import 'shell_canvas.dart';

/// 桌面侧栏与窄屏底部导航共用同一组路由分支和布局容器。
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell, required this.uri});

  static bool hasNavigationMenu(BuildContext context) =>
      context.findAncestorWidgetOfExactType<AppShell>() != null;

  final StatefulNavigationShell navigationShell;
  final Uri uri;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with SingleTickerProviderStateMixin {
  late final _tabEntrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  Animation<Offset> _tabSlide = const AlwaysStoppedAnimation(Offset.zero);
  String? _tabDestination;
  _MobileTabPageTransitions? _branchTransitions;
  String _shelf = AppRoutes.library;
  Object? _visibleShelfCard;

  void _onShelfCardVisibility(Object card, bool visible) {
    if (!mounted) return;
    if (visible && _visibleShelfCard != card) {
      setState(() => _visibleShelfCard = card);
    } else if (!visible && _visibleShelfCard == card) {
      setState(() => _visibleShelfCard = null);
    }
  }

  @override
  void didUpdateWidget(AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isShelf(oldWidget.uri.path)) _shelf = oldWidget.uri.toString();
    if (oldWidget.uri == widget.uri) return;
    final destination = _tabDestination;
    if (destination == widget.uri.toString() &&
        !MediaQuery.disableAnimationsOf(context)) {
      _tabEntrance.forward(from: 0);
    } else if (_tabEntrance.isAnimating) {
      _tabEntrance.value = 1;
    }
    if (destination != null) {
      // Keep the intent until the branch Navigator has updated its pages.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_tabDestination == destination) _tabDestination = null;
      });
    }
  }

  @override
  void dispose() {
    _tabEntrance.dispose();
    super.dispose();
  }

  bool _isShelf(String path) =>
      path == AppRoutes.library || path == AppRoutes.collections;

  void _lockPrivacyFolder() =>
      ref.read(privacyFolderUnlockedProvider.notifier).lock();

  void _navigateDesktop(String destination) {
    if (widget.uri.toString() == destination) return;
    _lockPrivacyFolder();
    context.go(destination);
  }

  Future<void> _backDesktop() async {
    if (await ref.read(appNavigationHistoryProvider).back() || !mounted) return;
    final fallback = switch (widget.uri.path) {
      AppRoutes.sync when ref.read(platformCapabilitiesProvider).isMobile =>
        AppRoutes.profile,
      final path when path.startsWith('${AppRoutes.settings}/') =>
        AppRoutes.settings,
      _ => AppRoutes.library,
    };
    _lockPrivacyFolder();
    context.go(fallback);
  }

  void _selectMobileTab(String route) {
    final shelfVisible = _isShelf(widget.uri.path);
    final target = route == AppRoutes.library ? _shelf : route;
    if (widget.uri.toString() == target ||
        (shelfVisible && route == AppRoutes.library)) {
      return;
    }
    _tabDestination = target;
    final toLaterTab =
        MobileTabBar.indexOf(route) > MobileTabBar.indexOf(widget.uri.path);
    _tabSlide = _tabEntrance.drive(
      Tween<Offset>(
        begin: Offset(toLaterTab ? .18 : -.18, 0),
        end: Offset.zero,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    _lockPrivacyFolder();
    final router = GoRouter.of(context);
    final leaf = router.routerDelegate.currentConfiguration.last;
    final openedFromShelf =
        leaf is ImperativeRouteMatch &&
        leaf.matches.extra == AppRouteOrigin.mobileTab;
    if (shelfVisible) {
      context.push(route, extra: AppRouteOrigin.mobileTab);
    } else if (openedFromShelf && route == AppRoutes.library) {
      context.pop();
    } else if (openedFromShelf) {
      context.pushReplacement(route, extra: AppRouteOrigin.mobileTab);
    } else {
      context.go(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mobile = ref.watch(
      platformCapabilitiesProvider.select((platform) => platform.isMobile),
    );
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width > appCompactNavigationWidth;
    final theme = Theme.of(context);
    final uri = widget.uri;
    final path = uri.path;
    final desktopChrome = desktop && path != AppRoutes.librarySearch;
    final hideMobileNavigation =
        path == AppRoutes.librarySearch ||
        path == AppRoutes.settings ||
        path.startsWith('${AppRoutes.settings}/') ||
        path == AppRoutes.sync ||
        path == AppRoutes.folders ||
        (path == AppRoutes.library &&
            uri.queryParameters['section'] == 'folders') ||
        path == AppRoutes.files ||
        path == AppRoutes.privacyFolder;
    final shelf =
        path == AppRoutes.library &&
        (uri.queryParameters['section'] ?? 'all') == 'all';
    final showReading = !shelf || _visibleShelfCard == null;
    final showTabs =
        !desktop &&
        !hideMobileNavigation &&
        MediaQuery.viewInsetsOf(context).bottom == 0;
    final readingEnabled = desktopChrome || showTabs;

    // Keep the branch Navigator under the same parents at every width. Only
    // the peripheral slots change when navigating or crossing a breakpoint.
    final body = Row(
      children: [
        if (desktopChrome)
          DesktopSidebar(
            uri: uri,
            activeBranch: widget.navigationShell.currentIndex,
            extended: width > 1050,
            navigate: _navigateDesktop,
          ),
        Expanded(
          child: ShellCanvas(
            titleStripColor:
                !desktop && (hideMobileNavigation || path == AppRoutes.profile)
                ? theme.colorScheme.surface
                : null,
            child: Column(
              children: [
                if (desktopChrome)
                  DesktopToolbar(
                    uri: uri,
                    onBack:
                        context.canPop() ||
                            uri.toString() != AppRoutes.library ||
                            ref.read(appNavigationHistoryProvider).canGoBack
                        ? _backDesktop
                        : null,
                    onOpenSettings: () => _navigateDesktop(AppRoutes.settings),
                  ),
                Expanded(
                  // Branch route barriers should only hide semantics in the
                  // branch, leaving the surrounding navigation accessible.
                  child: Semantics(
                    container: true,
                    explicitChildNodes: true,
                    child: AppNavigationScope(
                      layout: desktop
                          ? AppNavigationLayout.desktop
                          : AppNavigationLayout.mobile,
                      child: ShelfContinueReadingScope(
                        onVisibilityChanged: _onShelfCardVisibility,
                        child: ClipRect(
                          clipBehavior: desktop ? Clip.none : Clip.hardEdge,
                          child: SlideTransition(
                            position:
                                desktop ||
                                    MediaQuery.disableAnimationsOf(context)
                                ? const AlwaysStoppedAnimation(Offset.zero)
                                : _tabSlide,
                            textDirection: Directionality.of(context),
                            child: GalleryEntryTransition.withEntrance(
                              RepaintBoundary(child: widget.navigationShell),
                              _tabEntrance,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    final shell = Scaffold(
      body: LibraryContinueReadingLayout(
        compact: !desktop,
        enabled: readingEnabled,
        visible: showReading,
        child: Builder(
          builder: (context) => MediaQuery.removePadding(
            context: context,
            removeBottom: readingEnabled,
            child: body,
          ),
        ),
      ),
      bottomNavigationBar: showTabs
          ? MobileTabBar(path: path, onSelect: _selectMobileTab)
          : null,
    );

    // Branch navigators consider their top page current even behind the
    // fullscreen reader. Only the root navigator owns predictive back.
    final platformTransitions = switch (theme.platform) {
      TargetPlatform.android => const FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS || TargetPlatform.macOS =>
        theme.pageTransitionsTheme.builders[theme.platform] ??
            const CupertinoPageTransitionsBuilder(),
      _ =>
        theme.pageTransitionsTheme.builders[theme.platform] ??
            const ZoomPageTransitionsBuilder(),
    };
    // Rebuilding the bottom bar must not notify the branch's themed scrollables.
    if (_branchTransitions?.platform != platformTransitions) {
      _branchTransitions = _MobileTabPageTransitions(
        platformTransitions,
        () => _tabDestination != null,
      );
    }
    final content = Theme(
      data: theme.copyWith(
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {
            ...theme.pageTransitionsTheme.builders,
            theme.platform: _branchTransitions!,
          },
        ),
      ),
      child: shell,
    );
    final backFallback = switch (path) {
      AppRoutes.sync ||
      AppRoutes.folders when mobile || !desktop => AppRoutes.profile,
      AppRoutes.librarySearch || AppRoutes.pageSearch when !desktop => _shelf,
      _ => null,
    };
    return PopScope<void>(
      canPop: backFallback == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || backFallback == null) return;
        final router = GoRouter.of(context);
        if (router.canPop()) {
          router.pop();
        } else {
          router.go(backFallback);
        }
      },
      child: NotificationListener<NavigationNotification>(
        onNotification: (notification) {
          if (backFallback == null || notification.canHandlePop) return false;
          const NavigationNotification(canHandlePop: true).dispatch(context);
          return true;
        },
        child: content,
      ),
    );
  }
}

/// A tab selection uses the shell's slide even when the Navigator replaces
/// or reveals a page. Other pushes, pops, and back gestures use the platform.
class _MobileTabPageTransitions extends PageTransitionsBuilder {
  const _MobileTabPageTransitions(this.platform, this.switchingTab);

  final PageTransitionsBuilder platform;
  final bool Function() switchingTab;

  @override
  Duration get transitionDuration =>
      switchingTab() ? Duration.zero : platform.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      switchingTab() ? Duration.zero : platform.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      platform.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => platform.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    child,
  );
}
