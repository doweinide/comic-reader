import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_library_provider.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart'
    show
        ensureMissingThumbnailsProvider,
        repairIncomingArchivePageCountsProvider;
import 'package:flutter_starter/shared/providers/thumbnail_scale_provider.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_section_tab.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_resize_region.dart';
import 'package:go_router/go_router.dart';

import '../widgets/add_comic_menu.dart';
import '../widgets/comic_content_row.dart';
import '../widgets/library_continue_reading.dart';
import '../widgets/library_section_tabs.dart';
import '../widgets/library_shelf.dart';
import '../widgets/library_shelf_controls.dart';
import 'bookmark_overview_page.dart';
import 'collections_page.dart';
import 'desktop_collection_page.dart';
import 'folders_page.dart';
import 'history_page.dart';

export '../widgets/add_comic_menu.dart' show AddComicButton, AddComicMenu;
export '../widgets/library_continue_reading.dart'
    show LibraryContinueReadingLayout;

const _librarySections = {'all': '全部', 'collections': '收藏夹', 'history': '阅读足迹'};

const _desktopShelfSections = {'all': '全部漫画', 'folders': '文件夹'};

/// 漫画库页（主 Tab，Phase 3）
///
/// - 普通网格、紧凑网格、列表共用可拖动书架
/// - 搜索入口由应用统一打开，书架独立保留筛选与滚动位置
/// - 排序：标题（自然排序）/ 最近添加 / 最近阅读 / 最近更新，升降序切换
/// - 筛选：全部 / 收藏 / 未读 / 已读（SQL 层过滤）
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({
    super.key,
    this.initialSection = 'all',
    this.bookmarksSelected = false,
  });

  final String initialSection;
  final bool bookmarksSelected;

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  late String _section;

  @override
  void initState() {
    super.initState();
    _section = _normalizeSection(widget.initialSection);
  }

  @override
  void didUpdateWidget(covariant LibraryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      FocusManager.instance.primaryFocus?.unfocus();
      _section = _normalizeSection(widget.initialSection);
    }
  }

  String _normalizeSection(String section) => switch (section) {
    'collections' || 'history' || 'folders' => section,
    _ => 'all',
  };

  void _selectSection(String section) {
    if (_section == section) return;
    FocusManager.instance.primaryFocus?.unfocus();
    ref.read(privacyFolderUnlockedProvider.notifier).lock();
    setState(() => _section = section);
    context.go(AppRoutes.librarySection(section));
  }

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    if (compact && widget.bookmarksSelected) {
      return const BookmarkOverviewPage(rememberFilters: true);
    }
    if (compact && _section == 'folders') {
      // Keep an open desktop folder browser usable after narrowing the window.
      return const FoldersPage();
    }
    if (!compact && _section == 'collections') {
      return DesktopCollectionPage(bookmarksSelected: widget.bookmarksSelected);
    }
    final gutter = appPageHorizontalGutter(context);
    final isShelf = _section == 'all';
    final isDesktopHistory = !compact && _section == 'history';
    return Scaffold(
      body: AppPageBody(
        horizontalPadding: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isShelf) const _ShelfIndexRepair(),
            if (!isDesktopHistory)
              Padding(
                // 按首个标签文字对齐封面，保留按钮两侧的点击范围。
                padding: EdgeInsetsDirectional.only(
                  start: gutter - AppSectionTab.horizontalInset(compact),
                  end: gutter,
                ),
                child: SizedBox(
                  key: const ValueKey('shelf-section-bar'),
                  height: compact ? 52 : 42,
                  child: Row(
                    children: [
                      Expanded(
                        child: LibrarySectionTabs(
                          sections: compact
                              ? _librarySections
                              : _desktopShelfSections,
                          selected: _section,
                          onSelected: _selectSection,
                          keyPrefix: 'shelf-section',
                        ),
                      ),
                      if (compact && isShelf)
                        FTooltip(
                          tipBuilder: (_, _) => const Text('搜索漫画'),
                          child: UiIconButton.ghost(
                            key: const ValueKey('shelf-open-search'),
                            size: UiControlSize.prominent,
                            icon: const Icon(AppIcons.search, size: 20),
                            onPressed: () {
                              final actions = AppPageActions.maybeOf(context);
                              if (actions == null) {
                                context.push(AppRoutes.librarySearch);
                              } else {
                                actions.onSearch('');
                              }
                            },
                          ),
                        ),
                      if (compact) const AddComicButton(compact: true),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: compact
                  ? _LibrarySectionPager(
                      selected: _section,
                      onSelected: _selectSection,
                      horizontalPadding: gutter,
                    )
                  : switch (_section) {
                      'history' => HistoryPage(
                        key: const PageStorageKey('desktop-shelf-history'),
                        embedded: true,
                        horizontalPadding: gutter,
                      ),
                      'folders' => FoldersPage(
                        key: const PageStorageKey('desktop-shelf-folders'),
                        embedded: true,
                        horizontalPadding: gutter,
                      ),
                      _ => const _ShelfBody(
                        key: PageStorageKey('desktop-shelf-all'),
                        compact: false,
                      ),
                    },
            ),
          ],
        ),
      ),
    );
  }
}

/// Only the repair subscription changes when another route covers the shelf.
class _ShelfIndexRepair extends ConsumerWidget {
  const _ShelfIndexRepair();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true)) {
      ref.watch(ensureMissingThumbnailsProvider.future);
      ref.watch(repairIncomingArchivePageCountsProvider.future);
    }
    return const SizedBox.shrink();
  }
}

/// Keep the full catalog subscription inside the page that displays it.
class _ShelfBody extends ConsumerStatefulWidget {
  const _ShelfBody({super.key, required this.compact});

  final bool compact;

  @override
  ConsumerState<_ShelfBody> createState() => _ShelfBodyState();
}

class _ShelfBodyState extends ConsumerState<_ShelfBody> {
  bool _openingBuiltInLibrary = false;

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final gutter = appPageHorizontalGutter(context);
    final settings = ref.watch(librarySettingsProvider);
    final thumbnailScale = ref.watch(
      thumbnailScaleProvider(LibraryStorageKeys.libraryThumbnailScale),
    );
    final fitWidth = ref.watch(
      thumbnailFitWidthProvider(LibraryStorageKeys.libraryThumbnailScale),
    );
    final list = ref.watch(libraryComicListProvider);
    final isManagedLibrary = ref.watch(managedLibraryPathProvider) != null;

    Widget shelfHeader(int? count) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!settings.hasActiveSearch) ShelfContinueReading(compact: compact),
        LibraryShelfControls(settings: settings, count: count),
        if (settings.hasActiveSearch && count != null)
          ShelfSearchResultHeader(count: count, onClear: _clearSearch),
        if (settings.view == LibraryViewMode.list &&
            !settings.grouped &&
            count != null &&
            count > 0)
          const ComicContentListHeader(),
      ],
    );

    Widget shelfState(Widget child, {int? count}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: shelfHeader(count),
        ),
        Expanded(child: child),
      ],
    );

    return list.when(
      loading: () => shelfState(const Center(child: UiLoading())),
      error: (error, _) => shelfState(Center(child: Text('读取漫画库失败：$error'))),
      data: (items) {
        if (items.isNotEmpty) {
          return PersistentThumbnailResizeRegion(
            storageKey: LibraryStorageKeys.libraryThumbnailScale,
            child: LibraryShelf(
              items: items,
              settings: settings,
              thumbnailScale: thumbnailScale,
              fitWidth: fitWidth,
              header: shelfHeader(items.length),
              bottomPadding: 20,
              horizontalPadding: gutter,
              onOpenCollection: (id, name) =>
                  context.push(AppRoutes.collectionPath(id, name)),
            ),
          );
        }
        if (settings.hasActiveSearch) {
          return shelfState(_EmptySearchView(onClear: _clearSearch), count: 0);
        }
        if (settings.filter != ComicFilter.all) {
          return shelfState(
            _EmptySearchView(
              title: '暂无符合筛选条件的漫画',
              actionLabel: '显示全部漫画',
              icon: AppIcons.filter,
              onClear: () => ref
                  .read(librarySettingsProvider.notifier)
                  .setFilter(ComicFilter.all),
            ),
            count: 0,
          );
        }
        return shelfState(
          _EmptyLibraryView(
            isManagedLibrary: isManagedLibrary,
            canAdd: !_openingBuiltInLibrary,
            onOpenBuiltIn: isManagedLibrary && !_openingBuiltInLibrary
                ? _openBuiltInLibrary
                : null,
          ),
          count: 0,
        );
      },
    );
  }

  Future<void> _openBuiltInLibrary() async {
    if (_openingBuiltInLibrary) return;
    setState(() => _openingBuiltInLibrary = true);
    try {
      await ref.read(switchManagedLibraryProvider)(null);
    } catch (error) {
      if (mounted) AppToast.error(context, '无法打开应用内书库：$error');
    } finally {
      if (mounted) setState(() => _openingBuiltInLibrary = false);
    }
  }

  void _clearSearch() =>
      ref.read(librarySettingsProvider.notifier).setSearch(null);
}

class _LibrarySectionPager extends StatefulWidget {
  const _LibrarySectionPager({
    required this.selected,
    required this.onSelected,
    required this.horizontalPadding,
  });

  final String selected;
  final ValueChanged<String> onSelected;
  final double horizontalPadding;

  @override
  State<_LibrarySectionPager> createState() => _LibrarySectionPagerState();
}

class _LibrarySectionPagerState extends State<_LibrarySectionPager> {
  late int _visibleIndex;
  late final PageController _controller;

  @override
  void initState() {
    super.initState();
    _visibleIndex = _librarySections.keys.toList().indexOf(widget.selected);
    _controller = PageController(initialPage: _visibleIndex, keepPage: false);
  }

  @override
  void didUpdateWidget(covariant _LibrarySectionPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = _librarySections.keys.toList().indexOf(widget.selected);
    // A swipe updates the route midway through settling. Do not interrupt it
    // when that route update comes back through LibraryPage.
    if (index != _visibleIndex) {
      _visibleIndex = index;
      _controller.jumpToPage(index);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageView(
    key: const ValueKey('library-section-pager'),
    dragStartBehavior: DragStartBehavior.down,
    controller: _controller,
    scrollBehavior: ScrollConfiguration.of(context).copyWith(
      dragDevices: {
        ...ScrollConfiguration.of(context).dragDevices,
        PointerDeviceKind.mouse,
      },
    ),
    onPageChanged: (index) {
      _visibleIndex = index;
      widget.onSelected(_librarySections.keys.elementAt(index));
    },
    children: [
      _LibrarySectionPage(
        active: widget.selected == 'all',
        child: const _ShelfBody(compact: true),
      ),
      _LibrarySectionPage(
        active: widget.selected == 'collections',
        child: CollectionsPage(
          embedded: true,
          horizontalPadding: widget.horizontalPadding,
        ),
      ),
      _LibrarySectionPage(
        active: widget.selected == 'history',
        child: HistoryPage(
          embedded: true,
          horizontalPadding: widget.horizontalPadding,
        ),
      ),
    ],
  );
}

class _LibrarySectionPage extends StatefulWidget {
  const _LibrarySectionPage({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_LibrarySectionPage> createState() => _LibrarySectionPageState();
}

class _LibrarySectionPageState extends State<_LibrarySectionPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return HeroMode(
      enabled: widget.active,
      child: TickerMode(enabled: widget.active, child: widget.child),
    );
  }
}

class _EmptyLibraryView extends StatelessWidget {
  const _EmptyLibraryView({
    required this.isManagedLibrary,
    required this.canAdd,
    required this.onOpenBuiltIn,
  });

  final bool isManagedLibrary;
  final bool canAdd;
  final VoidCallback? onOpenBuiltIn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Icon(
                    AppIcons.library,
                    size: 32,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text('书架为空', style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                isManagedLibrary ? '当前管理书库暂无公开漫画。' : '导入漫画或从其他设备获取后，就能在这里阅读。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (isManagedLibrary)
                    UiButton.outline(
                      onPressed: onOpenBuiltIn,
                      size: UiControlSize.compact,
                      child: const Text(
                        '切换到应用内书库',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  AddComicMenu(
                    centered: true,
                    builder: (toggle) => UiButton(
                      onPressed: canAdd ? toggle : null,
                      borderRadius: BorderRadius.circular(24),
                      leading: const Icon(AppIcons.plus, size: 16),
                      child: const Text('添加漫画'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 搜索无结果
class _EmptySearchView extends StatelessWidget {
  const _EmptySearchView({
    required this.onClear,
    this.title = '没有找到匹配的漫画',
    this.actionLabel = '清除搜索',
    this.icon = AppIcons.search,
  });

  final VoidCallback onClear;
  final String title;
  final String actionLabel;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIconBadge(icon: icon, size: 32),
              const SizedBox(height: 12),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(fontSize: 13),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              UiButton.ghost(
                onPressed: onClear,
                size: UiControlSize.compact,
                child: Text(actionLabel, style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
