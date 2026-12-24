import 'dart:async' show unawaited;
import 'dart:math' show max;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/router/app_router.dart';
import 'app/router/app_navigation_history.dart';
import 'app/router/route_names.dart';
import 'app/theme/app_theme.dart';
import 'app/theme/theme_provider.dart';
import 'app/widgets/library_search_surface.dart';
import 'app/widgets/app_performance_overlay.dart';
import 'platform/window_chrome.dart';
import 'shared/shortcuts/app_shortcuts.dart';
import 'shared/widgets/app_page_layout.dart';
import 'shared/widgets/app_toast.dart';
import 'core/constants/app_constants.dart';
import 'core/utils/logger.dart';
import 'features/library/presentation/providers/library_watch_providers.dart';
import 'features/library/presentation/providers/library_providers.dart'
    show comicTitleTagsProvider;
import 'features/library/presentation/providers/managed_library_provider.dart';
import 'features/library/presentation/providers/page_color_index_provider.dart';
import 'features/library/presentation/providers/page_ocr_provider.dart';
import 'features/files/presentation/pages/files_page.dart';
import 'features/reader/presentation/providers/reader_cache_providers.dart';
import 'features/library/presentation/providers/scan_controller.dart';
import 'features/sync/presentation/providers/device_providers.dart';
import 'features/sync/presentation/providers/sync_providers.dart';
import 'features/sync/presentation/providers/sync_background_provider.dart';
import 'app/system_file_open_listener.dart';
import 'features/settings/presentation/providers/backup_providers.dart';

/// 应用根 Widget
class App extends ConsumerStatefulWidget {
  const App({super.key});

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> {
  bool _pushingSearch = false;
  bool _reportedLibraryOpenError = false;

  void _search(String query) {
    final router = ref.read(goRouterProvider);
    final state = router.state;
    if (focusActiveLibrarySearch(ref, query) ||
        _pushingSearch ||
        state.name == AppRoutes.librarySearchName ||
        state.name == AppRoutes.readerSearchName) {
      return;
    }
    _pushingSearch = true;
    final readerId = state.matchedLocation.startsWith('/reader/')
        ? state.pathParameters['comicId']
        : null;
    router.push<void>(AppRoutes.librarySearchPath(query, readerId: readerId));
    WidgetsBinding.instance.addPostFrameCallback((_) => _pushingSearch = false);
  }

  KeyEventResult _handleSearchShortcut(
    KeyEvent event,
    AppShortcutSettings shortcuts,
    TargetPlatform platform,
  ) {
    if (event is! KeyDownEvent ||
        !shortcuts.matchesKey(AppShortcut.openSearch, event, platform)) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final focus = FocusManager.instance.primaryFocus?.context;
    final typing =
        !keyboard.isControlPressed &&
        !keyboard.isAltPressed &&
        !keyboard.isMetaPressed &&
        (event.character?.isNotEmpty == true ||
            event.logicalKey.keyLabel.runes.length == 1);
    if (typing &&
        (focus?.widget is EditableText ||
            focus?.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return KeyEventResult.ignored;
    }
    _search('');
    return KeyEventResult.handled;
  }

  KeyEventResult _handleNavigationKey(
    KeyEvent event,
    AppNavigationHistory history,
  ) {
    final back = event.logicalKey == LogicalKeyboardKey.browserBack;
    if (!back && event.logicalKey != LogicalKeyboardKey.browserForward) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      unawaited(back ? history.back() : history.forward());
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final router = ref.watch(goRouterProvider);
    final navigation = ref.watch(appNavigationHistoryProvider);
    final unifiedTitleBar = ref.watch(unifiedMacTitleBarProvider);
    final libraryOpenError = ref.watch(managedLibraryOpenErrorProvider);
    final shortcuts = ref.watch(appShortcutsProvider);

    // 启动即恢复根目录的沙盒访问权（macOS bookmark，其他平台 no-op）
    ref.watch(restoreScopedAccessProvider);

    // 桌面端：根目录文件变化自动增量扫描（Phase 7 文件监听）
    ref.watch(libraryAutoRescanProvider);
    ref.listen(comicTitleTagsProvider, (_, next) {
      if (next.hasError) AppLogger.e('书名标签分类失败', next.error, next.stackTrace);
    });
    ref.watch(libraryResumeRescanProvider);
    ref.watch(automaticBackupAutoStartProvider);
    ref.watch(pageColorIndexProvider.notifier);
    ref.watch(pageOcrIndexProvider.notifier);
    ref.watch(readerCacheMemoryPressureProvider);

    // 局域网设备发现与配对服务（Phase 8；Bonjour 能力缺失时 no-op）
    ref.watch(syncServiceAutoStartProvider);

    // 自动同步调度器（Outbox / 在线 / 网络恢复触发；P0）
    ref.watch(syncSchedulerAutoStartProvider);
    ref.watch(syncBackgroundAutoStartProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        final app = AppPerformanceOverlay(
          child: FTheme(
            data: AppTheme.forui(Theme.of(context).brightness),
            child: FToaster(
              child: AppPageActions(
                onSearch: _search,
                windowDragBuilder: unifiedTitleBar ? buildWindowDragArea : null,
                onAddComicFile: () => router.push<void>(
                  AppRoutes.files,
                  extra: FilesEntryAction.importArchive,
                ),
                onAddComicDirectory: () => router.push<void>(
                  AppRoutes.files,
                  extra: FilesEntryAction.addDirectory,
                ),
                onToggleTheme: () => ref
                    .read(themeModeProvider.notifier)
                    .setThemeMode(
                      Theme.of(context).brightness == Brightness.dark
                          ? ThemeMode.light
                          : ThemeMode.dark,
                    ),
                child: AppShortcutScope(
                  settings: shortcuts,
                  child: Focus(
                    canRequestFocus: false,
                    onKeyEvent: (_, event) {
                      final result = _handleNavigationKey(event, navigation);
                      return result == KeyEventResult.ignored
                          ? _handleSearchShortcut(
                              event,
                              shortcuts,
                              Theme.of(context).platform,
                            )
                          : result;
                    },
                    child: Builder(
                      builder: (context) {
                        if (libraryOpenError != null &&
                            !_reportedLibraryOpenError) {
                          _reportedLibraryOpenError = true;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (context.mounted) {
                              AppToast.show(
                                context,
                                libraryOpenError,
                                type: ToastType.warning,
                                duration: const Duration(seconds: 6),
                              );
                            }
                          });
                        }
                        return SystemFileOpenListener(child: child!);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            if (event.kind != PointerDeviceKind.mouse) return;
            switch (event.buttons) {
              case kBackMouseButton:
                unawaited(navigation.back());
              case kForwardMouseButton:
                unawaited(navigation.forward());
            }
          },
          child: unifiedTitleBar ? _MacTitleBarInsets(child: app) : app,
        );
      },
    );
  }
}

/// Propagate native window metrics without rebuilding the app-wide wrappers.
class _MacTitleBarInsets extends StatelessWidget {
  const _MacTitleBarInsets({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    return MediaQuery(
      data: mediaQuery.copyWith(
        padding: mediaQuery.padding.copyWith(
          top: max(mediaQuery.padding.top, unifiedMacTitleBarInset),
        ),
        viewPadding: mediaQuery.viewPadding.copyWith(
          top: max(mediaQuery.viewPadding.top, unifiedMacTitleBarInset),
        ),
      ),
      child: child,
    );
  }
}
