import 'package:flutter/cupertino.dart' show CupertinoPageTransition;
import 'package:flutter/material.dart';
import 'package:flutter_starter/features/characters/presentation/pages/character_album_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/features/files/presentation/pages/files_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/ai_organization_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/comic_detail_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/comic_list_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/directory_content_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/folders_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/library_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/page_search_page.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/settings/presentation/pages/settings_page.dart';
import 'package:flutter_starter/features/settings/presentation/pages/shortcut_settings_page.dart';
import 'package:flutter_starter/features/settings/presentation/pages/storage_usage_page.dart';
import 'package:flutter_starter/features/settings/presentation/widgets/automatic_backup_panel.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reading_settings_page.dart';
import 'package:flutter_starter/features/sync/presentation/pages/sync_page.dart';
import 'package:go_router/go_router.dart';

import '../shells/app_shell.dart';
import '../widgets/library_search_surface.dart';
import '../../features/settings/presentation/pages/reader_profile_page.dart';
import '../shells/shell_canvas.dart';
import '../../features/library/domain/entities/bookmark.dart';
import '../../shared/widgets/app_layout_breakpoints.dart';
import '../../shared/widgets/ui_selection_area.dart';
import '../../features/online/domain/online_source.dart';
import '../../features/online/data/bt_image_reader.dart';
import '../../features/online/presentation/online_page.dart';
import 'online_reader.dart';
import 'reader_navigation.dart';
import 'reader_opening_motion.dart';
import 'reader_route_page.dart';
import 'route_names.dart';

/// 全局路由配置
///
/// 结构：
/// - **StatefulShellRoute**：书架 / 文件 / 设置三个主入口，
///   由 [AppShell] 组装窄屏书架导航或桌面侧栏，各分支状态独立保留。
/// - 收藏总览和书架同级，收藏列表、标签及自建合集以收藏总览为父页。
/// - 桌面侧栏的收藏夹和页面书签共用页面身份，窄屏书签可独立入栈。
/// - 详情、目录、阅读偏好、设备与同步复用所属分支的导航。
/// - **顶级路由**：reader/:comicId 独立全屏。
///
/// 新增路由时：
/// 1. 在 [AppRoutes] 中定义路径和名称
/// 2. 在下方 routes 列表中添加 GoRoute
final goRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: AppRoutes.library,
    debugLogDiagnostics: true,
    routes: [
      // ---- 主 Tab（Shell Branch）----
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell, uri: state.uri),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.library,
                name: AppRoutes.libraryName,
                redirect: (_, state) {
                  if (state.uri.queryParameters['section'] != 'collections') {
                    return null;
                  }
                  final query = Map.of(state.uri.queryParameters)
                    ..remove('section');
                  return Uri(
                    path: AppRoutes.collections,
                    queryParameters: query.isEmpty ? null : query,
                  ).toString();
                },
                pageBuilder: (_, state) => _libraryPage(
                  state,
                  LibraryPage(
                    initialSection:
                        state.uri.queryParameters['section'] ?? 'all',
                  ),
                ),
              ),
              GoRoute(
                path: AppRoutes.collections,
                name: AppRoutes.collectionsName,
                pageBuilder: (_, state) => _libraryPage(
                  state,
                  const LibraryPage(initialSection: 'collections'),
                ),
                routes: [
                  _contentRoute(
                    path: 'favorites',
                    name: AppRoutes.favoritesName,
                    builder: (context, state) =>
                        const ComicListPage(title: '我的收藏', source: 'favorites'),
                  ),
                  _contentRoute(
                    path: 'tag/:tagId',
                    name: AppRoutes.tagComicsName,
                    builder: (context, state) => ComicListPage(
                      title: state.uri.queryParameters['title'] ?? '标签',
                      source: 'tag',
                      id: int.tryParse(state.pathParameters['tagId'] ?? ''),
                    ),
                  ),
                  _contentRoute(
                    path: 'collection/:collectionId',
                    name: AppRoutes.collectionComicsName,
                    builder: (context, state) => ComicListPage(
                      title: state.uri.queryParameters['title'] ?? '集合',
                      source: 'collection',
                      id: int.tryParse(
                        state.pathParameters['collectionId'] ?? '',
                      ),
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: AppRoutes.bookmarks,
                name: AppRoutes.bookmarksName,
                pageBuilder: (_, state) => _libraryPage(
                  state,
                  const LibraryPage(
                    initialSection: 'collections',
                    bookmarksSelected: true,
                  ),
                ),
              ),
              GoRoute(
                path: AppRoutes.librarySearch,
                name: AppRoutes.librarySearchName,
                builder: (_, state) => UiSelectionArea(
                  child: LibrarySearchPage(
                    initialQuery: state.uri.queryParameters['q'] ?? '',
                  ),
                ),
              ),
              _contentRoute(
                path: AppRoutes.pageSearch,
                name: AppRoutes.pageSearchName,
                redirect: (_, state) {
                  final query = _searchQuery(state);
                  return query.isEmpty
                      ? null
                      : AppRoutes.librarySearchPath(query);
                },
                builder: (context, state) => PageSearchPage(
                  initialRgb: _pageSearchRgb(state),
                  openedFromMobileTab: state.extra == AppRouteOrigin.mobileTab,
                ),
              ),
              GoRoute(
                path: AppRoutes.pageColors,
                name: AppRoutes.pageColorsName,
                redirect: (_, state) => _legacyPageSearchPath(state),
              ),
              GoRoute(
                path: AppRoutes.pageText,
                name: AppRoutes.pageTextName,
                redirect: (_, state) =>
                    AppRoutes.librarySearchPath(_searchQuery(state)),
              ),
              GoRoute(
                path: AppRoutes.comicDetail,
                name: AppRoutes.comicDetailName,
                pageBuilder: (context, state) => _ComicDetailRoutePage(
                  key: state.pageKey,
                  name: state.name,
                  arguments: {
                    ...state.pathParameters,
                    ...state.uri.queryParameters,
                  },
                  restorationId: state.pageKey.value,
                  child: ShellPageSurface(
                    child: ComicDetailPage(
                      comicId: int.tryParse(
                        state.pathParameters['comicId'] ?? '',
                      ),
                      openReaderOnEntry:
                          state.extra == AppRouteOrigin.quickRead,
                    ),
                  ),
                ),
              ),
              _contentRoute(
                path: AppRoutes.comicCharacters,
                name: AppRoutes.comicCharactersName,
                builder: (context, state) => CharacterAlbumPage(
                  comicId:
                      int.tryParse(state.pathParameters['comicId'] ?? '') ?? -1,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              _contentRoute(
                path: AppRoutes.files,
                name: AppRoutes.filesName,
                builder: (context, state) => FilesPage(
                  entryAction: state.extra is FilesEntryAction
                      ? state.extra! as FilesEntryAction
                      : null,
                ),
              ),
              _contentRoute(
                path: AppRoutes.directoryContent,
                name: AppRoutes.directoryContentName,
                builder: (context, state) {
                  final extra = state.extra;
                  if (extra is DirectoryContentPage) return extra;
                  final rootId = int.tryParse(
                    state.pathParameters['rootId'] ?? '',
                  );
                  return DirectoryContentPage(
                    title: '目录',
                    rootId: rootId,
                    onBrowse: browsePublicLibraryRoot,
                  );
                },
              ),
              _contentRoute(
                path: AppRoutes.privacyFolder,
                name: AppRoutes.privacyFolderName,
                builder: (context, state) {
                  final extra = state.extra;
                  if (extra is DirectoryContentPage) return extra;
                  return const DirectoryContentPage(
                    title: '隐私文件夹',
                    privacy: true,
                  );
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              _contentRoute(
                path: AppRoutes.profile,
                name: 'readerProfile',
                builder: (_, _) => const ReaderProfilePage(),
              ),
              _contentRoute(
                path: AppRoutes.folders,
                name: 'folders',
                builder: (_, _) => const FoldersPage(),
              ),
              _contentRoute(
                path: AppRoutes.settings,
                name: AppRoutes.settingsName,
                builder: (context, state) => const SettingsPage(),
              ),
              _contentRoute(
                path: AppRoutes.appearance,
                name: AppRoutes.appearanceName,
                builder: (_, _) => const AppearanceSettingsPage(),
              ),
              _contentRoute(
                path: AppRoutes.readingSettings,
                name: AppRoutes.readingSettingsName,
                builder: (context, state) => const ReadingSettingsPage(),
              ),
              _contentRoute(
                path: AppRoutes.shortcuts,
                name: AppRoutes.shortcutsName,
                builder: (_, _) => const ShortcutSettingsPage(),
              ),
              _contentRoute(
                path: AppRoutes.backups,
                name: AppRoutes.backupsName,
                builder: (context, state) => const BackupSettingsPage(),
              ),
              _contentRoute(
                path: AppRoutes.storageUsage,
                name: AppRoutes.storageUsageName,
                builder: (context, state) => const StorageUsagePage(),
              ),
              _contentRoute(
                path: AppRoutes.aiOrganization,
                name: AppRoutes.aiOrganizationName,
                builder: (_, _) => const AiOrganizationPage(),
              ),
              _contentRoute(
                path: AppRoutes.sync,
                name: AppRoutes.syncName,
                builder: (context, state) => const SyncPage(),
              ),
            ],
          ),
        ],
      ),

      // ---- 兼容重定向与独立全屏阅读 ----
      GoRoute(
        path: AppRoutes.devices,
        name: AppRoutes.devicesName,
        redirect: (_, _) => AppRoutes.sync,
      ),
      GoRoute(
        path: AppRoutes.history,
        name: AppRoutes.historyName,
        redirect: (context, state) => AppRoutes.librarySection('history'),
      ),
      for (final path in [
        'favorites',
        'bookmarks',
        'tag/:tagId',
        'collection/:collectionId',
      ])
        GoRoute(
          path: '${AppRoutes.library}/$path',
          redirect: (_, state) => state.uri
              .replace(
                path: state.uri.path.replaceFirst(
                  AppRoutes.library,
                  AppRoutes.collections,
                ),
              )
              .toString(),
        ),
      GoRoute(
        path: AppRoutes.online,
        builder: (_, state) => ShellPageSurface(
          child: OnlinePage(
            initialQuery: state.extra is String ? state.extra as String : '',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.onlineBt,
        builder: (_, _) => const ShellPageSurface(child: OnlineBtPage()),
      ),
      GoRoute(
        path: AppRoutes.onlineBtRead,
        redirect: (_, state) =>
            state.extra is BtImageReader &&
                !(state.extra as BtImageReader).closed
            ? null
            : AppRoutes.onlineBt,
        builder: (_, state) =>
            BtReaderPage(reader: state.extra as BtImageReader),
      ),
      GoRoute(
        path: AppRoutes.onlineSources,
        builder: (_, _) => const ShellPageSurface(child: OnlineSourcesPage()),
      ),
      GoRoute(
        path: AppRoutes.onlineTitle,
        redirect: (_, state) =>
            state.extra is OnlineBook ? null : AppRoutes.online,
        builder: (_, state) => ShellPageSurface(
          child: OnlineTitlePage(
            book: state.extra as OnlineBook,
            offline: state.uri.queryParameters['offline'] == '1',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.onlineReader,
        redirect: (_, state) =>
            OnlineSite.validKey(state.pathParameters['site']!) &&
                int.tryParse(state.pathParameters['onlineId']!) != null
            ? null
            : AppRoutes.online,
        pageBuilder: (context, state) => _readerPage(
          context,
          state,
          OnlineReader(
            offline: state.uri.queryParameters['offline'] == '1',
            site: OnlineSite.fromKey(state.pathParameters['site']!),
            comicId: int.parse(state.pathParameters['onlineId']!),
            chapterId: int.tryParse(state.uri.queryParameters['chapter'] ?? ''),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.reader,
        name: AppRoutes.readerName,
        // 全屏阅读器位于主壳导航栈上方。搜索与结果在同一栈入栈，以便逐层返回原书。
        routes: [
          GoRoute(
            path: 'search',
            name: AppRoutes.readerSearchName,
            pageBuilder: (_, state) => ReaderSearchRoutePage(
              key: state.pageKey,
              name: state.name,
              child: UiSelectionArea(
                child: LibrarySearchPage(
                  initialQuery: state.uri.queryParameters['q'] ?? '',
                ),
              ),
            ),
            routes: [
              GoRoute(
                path: 'comic/:resultId',
                builder: (_, state) => UiSelectionArea(
                  child: ComicDetailPage(
                    comicId: int.tryParse(
                      state.pathParameters['resultId'] ?? '',
                    ),
                  ),
                ),
              ),
              GoRoute(
                path: 'library/pages',
                redirect: (_, state) => AppRoutes.librarySearchPath(
                  _searchQuery(state),
                  readerId: state.pathParameters['comicId'],
                ),
              ),
            ],
          ),
        ],
        pageBuilder: (context, state) {
          final comicId = int.tryParse(state.pathParameters['comicId'] ?? '');
          final extra = state.extra;
          final search = extra is ReaderSearchEntry ? extra : null;
          final initial = extra is ({int chapterId, int page})
              ? extra
              : search?.location;
          final entry = extra is ReaderCoverEntry ? extra : null;
          final bookmark = extra is Bookmark ? extra : entry?.bookmark;
          return _readerPage(
            context,
            state,
            ReaderPage(
              comicId: comicId,
              initialChapterId: initial?.chapterId,
              initialPage: initial?.page,
              initialBookmark: bookmark?.comicId == comicId ? bookmark : null,
              locationRequest: search?.cover,
            ),
          );
        },
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(child: UiSelectionArea(child: Text('路由错误: ${state.error}'))),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});

class _ComicDetailRoutePage extends MaterialPage<void> {
  const _ComicDetailRoutePage({
    required super.key,
    required super.name,
    required super.arguments,
    required super.restorationId,
    required super.child,
  });

  @override
  Route<void> createRoute(BuildContext context) {
    if (!readerOpeningUsesOwnClock(context) ||
        MediaQuery.sizeOf(context).width > appCompactNavigationWidth) {
      return super.createRoute(context);
    }
    return _AndroidDetailRoute(this);
  }
}

class _AndroidDetailRoute extends PageRoute<void>
    with MaterialRouteTransitionMixin<void> {
  _AndroidDetailRoute(_ComicDetailRoutePage page) : super(settings: page);

  @override
  bool get maintainState => true;

  @override
  Widget buildContent(BuildContext context) =>
      (settings as _ComicDetailRoutePage).child;

  // Keep the shelf still and leave system back handling to the root navigator.
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  Duration get transitionDuration => canPlayReaderOpening(navigator!.context)
      ? const Duration(milliseconds: 400)
      : Duration.zero;

  @override
  Duration get reverseTransitionDuration => transitionDuration;

  @override
  AnimationController createAnimationController() => AnimationController(
    vsync: navigator!,
    duration: transitionDuration,
    reverseDuration: reverseTransitionDuration,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => CupertinoPageTransition(
    primaryRouteAnimation: animation,
    secondaryRouteAnimation: kAlwaysDismissedAnimation,
    linearTransition: false,
    child: child,
  );
}

ReaderRoutePage _readerPage(
  BuildContext context,
  GoRouterState state,
  Widget reader,
) {
  final extra = canPlayReaderOpening(context) ? state.extra : null;
  return ReaderRoutePage(
    key: state.pageKey,
    name: state.name,
    arguments: {...state.pathParameters, ...state.uri.queryParameters},
    restorationId: state.pageKey.value,
    coverTag: extra is ReaderCoverEntry ? extra.coverTag : null,
    searchCover: extra is ReaderSearchEntry ? extra.cover : null,
    reader: reader,
  );
}

// 书架横滑和桌面侧栏切换收藏夹、书签时复用同一页；push 的页面保留独立的返回栈。
MaterialPage<void> _libraryPage(GoRouterState state, Widget child) {
  const sharedRoutes = {
    AppRoutes.library,
    AppRoutes.collections,
    AppRoutes.bookmarks,
  };
  final key = sharedRoutes.contains(state.pageKey.value)
      ? const ValueKey<String>(AppRoutes.library)
      : state.pageKey;
  return MaterialPage<void>(
    key: key,
    name: state.name,
    arguments: state.uri.queryParameters,
    restorationId: key.value,
    child: ShellPageSurface(child: child),
  );
}

GoRoute _contentRoute({
  required String path,
  required String name,
  required GoRouterWidgetBuilder builder,
  GoRouterRedirect? redirect,
}) => GoRoute(
  path: path,
  name: name,
  redirect: redirect,
  builder: (context, state) => ShellPageSurface(child: builder(context, state)),
);

int? _pageSearchRgb(GoRouterState state) {
  final rgb = state.uri.queryParameters['rgb'];
  return rgb == null ? null : int.tryParse(rgb, radix: 16);
}

String _legacyPageSearchPath(GoRouterState state) => AppRoutes.pageSearchPath(
  rgb: state.extra is int ? state.extra as int : _pageSearchRgb(state),
);

String _searchQuery(GoRouterState state) =>
    state.uri.queryParameters['q']?.trim() ?? '';
