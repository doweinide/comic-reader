import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/domain/utils/path_display_utils.dart';
import 'package:flutter_starter/features/files/presentation/widgets/privacy_folder_access.dart';
import 'package:flutter_starter/features/library/domain/directory_move.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';
import 'package:flutter_starter/features/library/presentation/providers/local_source_removal_provider.dart';
import 'package:flutter_starter/features/library/presentation/widgets/library_context_menu_area.dart';
import 'package:flutter_starter/features/library/presentation/widgets/local_removal_action.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/empty_view.dart';
import 'package:flutter_starter/shared/widgets/error_view.dart';
import 'package:flutter_starter/shared/widgets/loading_view.dart';
import 'package:flutter_starter/shared/widgets/settings_layout.dart';
import 'package:go_router/go_router.dart';

/// Browses indexed comics by authorized source directory.
class FoldersPage extends ConsumerWidget {
  const FoldersPage({
    super.key,
    this.embedded = false,
    this.horizontalPadding = 0,
  });

  final bool embedded;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final gutter = embedded
        ? horizontalPadding
        : appPageHorizontalGutter(context);
    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final roots = ref.watch(libraryRootsProvider);
    final counts = ref.watch(publicComicCountsByRootProvider).valueOrNull;

    void manage() => context.push(AppRoutes.files);

    final mobile = compact && !embedded;
    final privacy = _FolderLocationRow(
      key: const ValueKey('folder-privacy'),
      menu: mobile,
      icon: AppIcons.lock,
      title: '隐私文件夹',
      description: '访问需验证隐私密码',
      onTap: () => openPrivacyFolder(context, ref),
    );
    final sources = roots.when(
      loading: () => const SliverToBoxAdapter(
        child: SizedBox(height: 96, child: LoadingView(size: 20)),
      ),
      error: (error, _) => SliverToBoxAdapter(
        child: ErrorView(
          message: '读取目录失败：$error',
          onRetry: () => ref.invalidate(libraryRootsProvider),
        ),
      ),
      data: (items) {
        final publicRoots = [
          for (final root in items)
            if (root.name != LibraryDirectoryNames.privacyRootName) root,
        ];
        if (publicRoots.isEmpty) {
          return const SliverToBoxAdapter(
            child: EmptyView(message: '暂无授权目录', icon: AppIcons.folder),
          );
        }
        return SliverList.builder(
          itemCount: publicRoots.length,
          itemBuilder: (context, index) {
            final root = publicRoots[index];
            void open() => context.pushNamed(
              AppRoutes.directoryContentName,
              pathParameters: {'rootId': '${root.id}'},
            );
            return LibraryContextMenuArea(
              key: ValueKey(root.id),
              items: [
                UiMenuItem(
                  leading: const Icon(AppIcons.folderOpen),
                  onPressed: open,
                  child: const Text('打开文件夹'),
                ),
                if (ref.read(localSourceRemovalProvider).canDeleteRoot(root))
                  deleteLocalRootAction(context, ref, root),
              ],
              child: _FolderLocationRow(
                menu: mobile,
                key: ValueKey('folder-root-${root.id}'),
                icon: AppIcons.folder,
                title: root.name,
                description: _compactPath(root.path),
                fullPath: PathDisplayUtils.displayPath(root.path),
                detail: !root.enabled
                    ? '已停用'
                    : counts != null
                    ? '${counts[root.id] ?? 0} 本漫画'
                    : '正在读取书库…',
                onTap: open,
              ),
            );
          },
        );
      },
    );
    final list = CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, mobile ? 8 : 2, gutter, 24),
          sliver: SliverMainAxisGroup(
            slivers: [
              if (embedded && compact)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: UiButton.outline(
                        height: 36,
                        onPressed: manage,
                        child: const Text('管理目录'),
                      ),
                    ),
                  ),
                ),
              if (mobile) ...[
                DecoratedSliver(
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      const SliverToBoxAdapter(
                        child: SettingsGroupHeader('来源目录'),
                      ),
                      sources,
                    ],
                  ),
                ),
                SliverToBoxAdapter(
                  child: SettingsGroup(
                    margin: const EdgeInsets.only(top: 16),
                    child: Column(
                      children: [
                        const SettingsGroupHeader('管理'),
                        SettingsMenuRow(
                          icon: AppIcons.folderTree,
                          label: '管理目录',
                          onTap: manage,
                        ),
                        privacy,
                      ],
                    ),
                  ),
                ),
              ] else ...[
                sources,
                SliverToBoxAdapter(child: privacy),
              ],
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    '同一本漫画只在当前使用的来源目录中显示。书架分组只调整分类。',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (embedded) return list;
    if (mobile) {
      return SettingsScaffold(
        title: '文件夹',
        backRoute: GoRouterState.of(context).uri.path == AppRoutes.library
            ? AppRoutes.library
            : AppRoutes.profile,
        body: AppPageBody(horizontalPadding: 0, child: list),
      );
    }
    return Scaffold(
      body: AppPageBody(
        horizontalPadding: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: AppPageHeader(
                title: '文件夹',
                actions: [
                  UiButton.outline(
                    height: 36,
                    onPressed: manage,
                    child: const Text('管理目录'),
                  ),
                ],
              ),
            ),
            Expanded(child: list),
          ],
        ),
      ),
    );
  }

  static String _compactPath(String path) {
    final display = PathDisplayUtils.displayPath(path);
    final parts = display
        .split(RegExp(r'[/\\]'))
        .where((part) => part.isNotEmpty);
    if (display.length <= 48 || parts.length < 3) return display;
    return '…/${parts.skip(parts.length - 2).join('/')}';
  }
}

class _FolderLocationRow extends StatelessWidget {
  const _FolderLocationRow({
    super.key,
    required this.menu,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    this.detail,
    this.fullPath,
  });

  final bool menu;
  final IconData icon;
  final String title, description;
  final String? detail;
  final String? fullPath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final path = Text(
      description,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final descriptionLine = fullPath == null
        ? path
        : FTooltip(tipBuilder: (_, _) => Text(fullPath!), child: path);
    if (menu) {
      return SettingsMenuRow(
        icon: icon,
        label: title,
        onTap: onTap,
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [descriptionLine, if (detail != null) Text(detail!)],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth <
            480 * (MediaQuery.textScalerOf(context).scale(14) / 14);
        return AppContentRow(
          leading: AppIconBadge(icon: icon, size: 36),
          title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: compact && detail != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [descriptionLine, Text(detail!)],
                )
              : descriptionLine,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact && detail != null) ...[
                Text(detail!, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(width: 16),
              ],
              const Icon(AppIcons.chevronRight, size: 15),
            ],
          ),
          onTap: onTap,
        );
      },
    );
  }
}
