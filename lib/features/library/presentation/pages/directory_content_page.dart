import '../widgets/comic_favorite_action.dart' show copyComicTitleAction;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/reader_navigation.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/domain/utils/path_display_utils.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/directory_move.dart';
import 'package:flutter_starter/features/library/domain/entities/library_root.dart';
import 'package:flutter_starter/features/library/presentation/providers/collection_view_mode.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';
import 'package:flutter_starter/shared/providers/thumbnail_scale_provider.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_list_item.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_browse_sliver.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_content_row.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_reading_progress_bar.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_shelf_display_control.dart';
import 'package:flutter_starter/features/library/presentation/widgets/library_context_menu_area.dart';
import 'package:flutter_starter/features/library/presentation/widgets/local_removal_action.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/settings_layout.dart';
import 'package:flutter_starter/shared/widgets/empty_view.dart';
import 'package:flutter_starter/shared/widgets/error_view.dart';
import 'package:flutter_starter/shared/widgets/loading_view.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_gallery_layout.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_resize_region.dart';
import 'package:go_router/go_router.dart';

/// 目录内容页（文件页点击目录项进入）
///
/// 展示某根目录（或隐私文件夹）下的漫画列表：
/// - [rootId] 非空：该根目录下全部漫画
/// - [privacy] 为 true：隐私文件夹（调用方已通过密码验证）
class DirectoryContentPage extends ConsumerStatefulWidget {
  const DirectoryContentPage({
    super.key,
    required this.title,
    this.rootId,
    this.privacy = false,
    this.onBrowse,
  });

  final String title;
  final int? rootId;
  final bool privacy;
  final Future<void> Function(BuildContext, WidgetRef, LibraryRoot)? onBrowse;

  @override
  ConsumerState<DirectoryContentPage> createState() =>
      _DirectoryContentPageState();
}

class _DirectoryContentPageState extends ConsumerState<DirectoryContentPage> {
  PrivacyFolderController? _privacyAccess;
  bool _browsing = false;

  @override
  void initState() {
    super.initState();
    if (widget.privacy) {
      _privacyAccess = ref.read(privacyFolderUnlockedProvider.notifier);
    }
  }

  @override
  void dispose() {
    final access = _privacyAccess;
    if (access != null) {
      // A direct route replacement need not complete the original push.
      Future<void>.microtask(() {
        if (access.mounted) access.lock();
      });
    }
    super.dispose();
  }

  Future<void> _browse(LibraryRoot root) async {
    final onBrowse = widget.onBrowse;
    if (_browsing || onBrowse == null) return;
    setState(() => _browsing = true);
    try {
      await onBrowse(context, ref, root);
    } finally {
      if (mounted) setState(() => _browsing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final privacy = widget.privacy;
    final viewProvider = privacy
        ? privateDirectoryComicsViewProvider
        : directoryComicsViewProvider;
    final sizeKey = privacy
        ? LibraryStorageKeys.privateDirectoryComicsThumbnailScale
        : LibraryStorageKeys.directoryComicsThumbnailScale;
    final view = ref.watch(viewProvider);
    final scale = ref.watch(thumbnailScaleProvider(sizeKey));
    final fitWidth = ref.watch(thumbnailFitWidthProvider(sizeKey));
    final locked = privacy && !ref.watch(privacyFolderUnlockedProvider);
    final AsyncValue<List<ComicListItem>>? comicsAsync = locked
        ? null
        : privacy
        ? ref.watch(privacyComicsProvider)
        : ref.watch(comicsByRootProvider(widget.rootId ?? -1));

    final root = privacy
        ? null
        : ref
              .watch(libraryRootsProvider)
              .valueOrNull
              ?.where(
                (entry) =>
                    entry.id == widget.rootId &&
                    entry.name != LibraryDirectoryNames.privacyRootName,
              )
              .firstOrNull;
    final scanning =
        root != null && ref.watch(scanControllerProvider).isScanning;

    void back() {
      _privacyAccess?.lock();
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppRoutes.librarySection('folders'));
      }
    }

    final gutter = appPageHorizontalGutter(context);
    final body = AppPageBody(
      horizontalPadding: 0,
      child: comicsAsync == null
          ? EmptyView(
              message: '隐私文件夹已锁定',
              icon: AppIcons.lock,
              actionLabel: '返回文件夹',
              onAction: back,
            )
          : comicsAsync.when(
              loading: () => const LoadingView(message: '读取目录…'),
              error: (error, _) => ErrorView(message: '读取失败：$error'),
              data: (comics) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        Text(
                          '${comics.length} 本漫画${privacy ? ' · 已解锁' : ''}',
                          style: theme.textTheme.bodySmall,
                        ),
                        Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (privacy)
                              UiButton.secondary(
                                height: 36,
                                leading: const Icon(AppIcons.lock, size: 14),
                                onPressed: back,
                                child: const Text(
                                  '重新锁定',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            if (root != null) ...[
                              if (widget.onBrowse != null)
                                UiButton.secondary(
                                  height: 36,
                                  enabled: !_browsing,
                                  leading: const Icon(
                                    AppIcons.folderOpen,
                                    size: 14,
                                  ),
                                  child: const Text('浏览文件'),
                                  onPressed: () => _browse(root),
                                ),
                              UiButton.ghost(
                                height: 36,
                                enabled: root.enabled && !scanning,
                                leading: const Icon(AppIcons.refresh, size: 14),
                                child: Text(scanning ? '扫描中…' : '扫描目录'),
                                onPressed: () => ref
                                    .read(scanControllerProvider.notifier)
                                    .scan(root),
                              ),
                            ],
                            ComicShelfDisplayControl(
                              keyPrefix: 'directory-comics',
                              view: view,
                              storageKey: sizeKey,
                              onViewChanged: ref
                                  .read(viewProvider.notifier)
                                  .setView,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (root != null) ...[
                    const SizedBox(height: 10),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      child: Row(
                        children: [
                          Icon(
                            AppIcons.folder,
                            size: 15,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              PathDisplayUtils.displayPath(root.path),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          if (!root.enabled)
                            Text('已停用', style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (!privacy &&
                      comics.isNotEmpty &&
                      view == LibraryViewMode.list)
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      child: const ComicContentListHeader(),
                    ),
                  Expanded(
                    child: comics.isEmpty
                        ? EmptyView(
                            message: privacy ? '隐私文件夹是空的' : '目录下没有漫画',
                            icon: AppIcons.folderOpen,
                          )
                        : CustomScrollView(
                            scrollCacheExtent: thumbnailGalleryCacheExtent,
                            slivers: [
                              SliverPadding(
                                padding: EdgeInsets.fromLTRB(
                                  gutter,
                                  0,
                                  gutter,
                                  20,
                                ),
                                sliver: ComicBrowseSliver(
                                  items: comics,
                                  view: view,
                                  thumbnailScale: scale,
                                  fitWidth: fitWidth,
                                  itemBuilder: privacy
                                      ? (item, index) =>
                                            view == LibraryViewMode.list
                                            ? LibraryContextMenuArea(
                                                items: [
                                                  copyComicTitleAction(
                                                    context,
                                                    item.comic,
                                                  ),
                                                  removeLocalComicAction(
                                                    context,
                                                    ref,
                                                    item.comic,
                                                  ),
                                                ],
                                                child: ComicContentRow(
                                                  item: item,
                                                  index: index,
                                                  thumbnailScale: scale,
                                                  showActions: false,
                                                ),
                                              )
                                            : _PrivateComicCard(item: item)
                                      : null,
                                ),
                              ),
                            ],
                          ),
                  ),
                  if (privacy)
                    Padding(
                      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 16),
                      child: Text(
                        '密码仅控制访问，文件未加密。',
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
    );
    final gallery = locked
        ? body
        : PersistentThumbnailResizeRegion(storageKey: sizeKey, child: body);
    if (privacy) {
      return SettingsScaffold(title: widget.title, onBack: back, body: gallery);
    }
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: back),
        title: Text(
          root?.name ?? widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: const [AppHeaderControls()],
      ),
      body: gallery,
    );
  }
}

class _PrivateComicCard extends ConsumerWidget {
  const _PrivateComicCard({required this.item});
  final ComicListItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comic = item.comic;
    final theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width <= 540;
    return LibraryContextMenuArea(
      key: ValueKey(comic.id),
      items: [
        copyComicTitleAction(context, comic),
        removeLocalComicAction(context, ref, comic),
      ],
      child: UiButton.ghost(
        width: double.infinity,
        height: 0,
        expands: true,
        padding: EdgeInsets.zero,
        hoverBackgroundColor: Colors.transparent,
        onPressed: () => openComicDetail(context, comic.id),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ComicCover(
                comicId: comic.id,
                coverPath: comic.coverPath,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(4),
                  right: Radius.circular(9),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              comic.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 12 : 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '${item.chapterCount} 章 · ${item.hasRead ? '在读' : '未读'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
            ),
            const SizedBox(height: 4),
            ComicReadingProgressBar(item: item),
          ],
        ),
      ),
    );
  }
}
