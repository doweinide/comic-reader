import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/files/presentation/pages/files_page.dart';
import '../../features/files/presentation/providers/file_system_providers.dart';
import '../../features/library/presentation/pages/collections_page.dart';
import '../../features/library/presentation/providers/library_settings.dart'
    show collectionsProvider;
import '../../features/library/presentation/providers/managed_library_provider.dart';
import '../../features/library/presentation/widgets/collection_artwork.dart';
import '../../features/library/presentation/widgets/library_location_action.dart';
import '../../features/settings/domain/managed_library_export_name.dart';
import '../../platform/window_chrome.dart';
import '../../shared/widgets/app_brand.dart';
import '../../shared/widgets/app_navigation_icon.dart';
import '../../shared/widgets/app_icons.dart';
import '../../shared/widgets/app_sidebar_item.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/app_ui.dart';
import '../router/route_names.dart';
import '../theme/app_colors.dart';
import 'shell_canvas.dart';

class _DesktopLibraryMenu extends ConsumerWidget {
  const _DesktopLibraryMenu({required this.extended});

  final bool extended;

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    String? managedPath,
  ) async {
    final String name;
    try {
      name = await ref.read(managedLibraryNameProvider.future);
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, '无法读取当前书库名称，请重试。');
      }
      return;
    }
    if (!context.mounted) return;
    final rename = ref.read(renameManagedLibraryProvider);
    final folderName = managedPath == null
        ? null
        : defaultManagedLibraryDisplayName(managedPath);
    await showUiDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (_) => _RenameLibraryDialog(
        name: name,
        folderName: folderName,
        rename: rename,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final managedPath = ref.watch(managedLibraryPathProvider);
    final location =
        managedPath ?? ref.watch(builtInLibraryStorageDirProvider).path;
    final activeName =
        ref.watch(managedLibraryNameProvider).valueOrNull ??
        defaultManagedLibraryDisplayName(managedPath);
    void openFiles(FilesEntryAction action) =>
        context.push<void>(AppRoutes.files, extra: action);

    return UiMenu(
      menuAnchor: Alignment.topLeft,
      childAnchor: Alignment.bottomLeft,
      items: [
        UiMenuItem(
          leading: const Icon(AppIcons.folderOpen, size: 15),
          child: const Text('打开当前书库位置'),
          onPressed: () => openCurrentLibraryLocation(context, ref, location),
        ),
        UiMenuItem(
          leading: const Icon(AppIcons.library, size: 15),
          child: const Text('切换书库'),
          onPressed: () => openFiles(FilesEntryAction.openLibrary),
        ),
        UiMenuItem(
          leading: const Icon(AppIcons.folderPlus, size: 15),
          child: const Text('创建书库'),
          onPressed: () => openFiles(FilesEntryAction.createLibrary),
        ),
        UiMenuItem(
          leading: const Icon(AppIcons.edit, size: 15),
          child: const Text('重命名书库'),
          onPressed: () => _rename(context, ref, managedPath),
        ),
        UiMenuItem(
          leading: const Icon(AppIcons.download, size: 15),
          child: const Text('导出书库'),
          onPressed: () => openFiles(FilesEntryAction.exportLibrary),
        ),
        UiMenuItem(
          dividerBefore: true,
          leading: const Icon(AppIcons.settings, size: 15),
          child: const Text('管理书库'),
          onPressed: () => context.push<void>(AppRoutes.files),
        ),
      ],
      builder: (_, menu) => FTooltip(
        tipAnchor: Alignment.centerLeft,
        childAnchor: Alignment.centerRight,
        tipBuilder: (_, _) => Text(activeName),
        child: UiButton.ghost(
          key: const ValueKey('desktop-library-menu'),
          onPressed: menu.toggle,
          expands: true,
          size: UiControlSize.prominent,
          foregroundColor: AppColors.sidebarLabel(
            context.theme.colors.brightness,
          ),
          padding: EdgeInsets.zero,
          child: Row(
            mainAxisAlignment: extended
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              Semantics(
                label: extended ? null : '$activeName，书库菜单',
                child: AppBrandMark(size: extended ? 22 : 26),
              ),
              if (extended) ...[
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    activeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(AppIcons.chevronDown, size: 14),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RenameLibraryDialog extends StatefulWidget {
  const _RenameLibraryDialog({
    required this.name,
    required this.folderName,
    required this.rename,
  });

  final String name;
  final String? folderName;
  final Future<void> Function(String) rename;

  @override
  State<_RenameLibraryDialog> createState() => _RenameLibraryDialogState();
}

class _RenameLibraryDialogState extends State<_RenameLibraryDialog> {
  late final _name = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.name,
      selection: TextSelection(baseOffset: 0, extentOffset: widget.name.length),
    ),
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? get _validationError {
    if (widget.folderName != null) {
      return validateManagedLibraryExportName(_name.text);
    }
    return _name.text.trim().isEmpty ? '请输入书库名称' : null;
  }

  bool get _canSave {
    final name = _name.text.trim();
    final folderName = widget.folderName;
    return !_saving &&
        _validationError == null &&
        (name != widget.name || (folderName != null && name != folderName));
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final name = _name.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.rename(name);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = switch (error) {
          FormatException(:final message) ||
          StateError(:final message) => message,
          _ => '保存书库名称失败，请重试。',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _validationError ?? _error;
    final isManaged = widget.folderName != null;
    return PopScope(
      canPop: !_saving,
      child: Material(
        type: MaterialType.transparency,
        child: UiDialog(
          title: const Text('重命名书库'),
          constraints: const BoxConstraints(maxWidth: 400),
          actions: [
            UiButton.outline(
              enabled: !_saving,
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            UiButton(
              enabled: _canSave,
              onPressed: _save,
              child: Text(_saving ? '正在保存…' : '保存'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              ExcludeFocus(
                excluding: _saving,
                child: UiInput(
                  controller: _name,
                  label: Text(isManaged ? '书库名称' : '显示名称'),
                  autofocus: true,
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) => _save(),
                ),
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (isManaged)
                Text(
                  '保存时会同步重命名磁盘文件夹。系统可能要求授权上一级文件夹。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class DesktopSidebar extends ConsumerStatefulWidget {
  const DesktopSidebar({
    super.key,
    required this.uri,
    required this.activeBranch,
    required this.extended,
    required this.navigate,
  });

  final Uri uri;
  final int activeBranch;
  final bool extended;
  final ValueChanged<String> navigate;

  @override
  ConsumerState<DesktopSidebar> createState() => _SidebarState();
}

class _SidebarState extends ConsumerState<DesktopSidebar> {
  bool _foldersExpanded = true;

  @override
  Widget build(BuildContext context) {
    final DesktopSidebar(:uri, :activeBranch, :extended, :navigate) = widget;
    final motionDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    final path = uri.path;
    final history =
        path == AppRoutes.library &&
        uri.queryParameters['section'] == 'history';
    final foldersOverview =
        path == AppRoutes.collections ||
        path.startsWith('${AppRoutes.collections}/tag/');
    final customFolder = path.startsWith(
      '${AppRoutes.collections}/collection/',
    );
    final inShelf =
        (path == AppRoutes.library && !history) ||
        path.startsWith('/comic/') ||
        (activeBranch == 1 && path != AppRoutes.files);
    final unifiedTitleBar = ref.watch(unifiedMacTitleBarProvider);
    final folders = extended
        ? ref.watch(collectionsProvider).asData?.value
        : null;
    return SizedBox(
      key: const ValueKey('desktop-sidebar'),
      width: extended
          ? 214
          : unifiedTitleBar
          ? unifiedMacCompactSidebarWidth
          : 68,
      child: ShellCanvas(
        sidebar: true,
        child: SafeArea(
          child: Padding(
            padding: extended
                ? const EdgeInsets.fromLTRB(26, 2, 24, 16)
                : const EdgeInsets.fromLTRB(6, 8, 6, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DesktopLibraryMenu(extended: extended),
                const SizedBox(height: 16),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverList.list(
                        children: [
                          AppSidebarItem(
                            extended: extended,
                            key: const ValueKey('desktop-nav-shelf'),
                            glyph: AppNavigationGlyph.shelf,
                            label: '书架',
                            selected: inShelf,
                            onPressed: () => navigate(AppRoutes.library),
                          ),
                          SizedBox(height: extended ? 4 : 3),
                          AppSidebarItem(
                            extended: extended,
                            key: const ValueKey('desktop-nav-page-search'),
                            glyph: AppNavigationGlyph.pageSearch,
                            label: '搜页',
                            selected: path == AppRoutes.pageSearch,
                            onPressed: () => navigate(AppRoutes.pageSearch),
                          ),
                          _SidebarGroupDivider(extended: extended),
                          if (extended)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 8, 10, 13),
                              child: Text(
                                '我的',
                                style: _sectionLabelStyle(context),
                              ),
                            ),
                          AppSidebarItem(
                            extended: extended,
                            key: const ValueKey('desktop-nav-favorites'),
                            glyph: AppNavigationGlyph.favorites,
                            label: '我的收藏',
                            selected: path == AppRoutes.favorites,
                            onPressed: () => navigate(AppRoutes.favorites),
                          ),
                          SizedBox(height: extended ? 4 : 3),
                          AppSidebarItem(
                            extended: extended,
                            key: const ValueKey('desktop-nav-history'),
                            glyph: AppNavigationGlyph.history,
                            label: '最近浏览',
                            selected: history,
                            onPressed: () =>
                                navigate(AppRoutes.librarySection('history')),
                          ),
                          SizedBox(height: extended ? 4 : 3),
                          AppSidebarItem(
                            extended: extended,
                            key: const ValueKey('desktop-nav-bookmarks'),
                            glyph: AppNavigationGlyph.bookmarks,
                            label: '页面书签',
                            selected: path == AppRoutes.bookmarks,
                            onPressed: () => navigate(AppRoutes.bookmarks),
                          ),
                          _SidebarGroupDivider(extended: extended),
                          if (extended)
                            _folderHeader(
                              context,
                              overview: foldersOverview,
                              motionDuration: motionDuration,
                            )
                          else
                            AppSidebarItem(
                              extended: extended,
                              key: const ValueKey('desktop-nav-collections'),
                              glyph: AppNavigationGlyph.folder,
                              label: '创建的收藏夹',
                              selected: foldersOverview || customFolder,
                              onPressed: () => navigate(AppRoutes.collections),
                            ),
                        ],
                      ),
                      if (extended && folders != null)
                        TweenAnimationBuilder<double>(
                          tween: Tween(end: _foldersExpanded ? 1 : 0),
                          curve: Curves.easeOutCubic,
                          duration: motionDuration,
                          builder: (context, opacity, child) {
                            if (opacity == 0) {
                              return const SliverToBoxAdapter();
                            }
                            return SliverIgnorePointer(
                              ignoring: !_foldersExpanded,
                              sliver: SliverOpacity(
                                opacity: opacity,
                                sliver: child,
                              ),
                            );
                          },
                          child: SliverList.separated(
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 4),
                            itemCount: folders.length,
                            itemBuilder: (context, index) {
                              final folder = folders[index].collection;
                              final target = AppRoutes.collectionPath(
                                folder.id,
                              );
                              final selected = path == target;
                              return AppSidebarItem(
                                extended: extended,
                                key: ValueKey(
                                  'desktop-nav-folder-${folder.id}',
                                ),
                                glyph: AppNavigationGlyph.folder,
                                artwork: folders[index].cover == null
                                    ? null
                                    : CollectionArtwork(
                                        cover: folders[index].cover,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                label: folder.name,
                                selected: selected,
                                onPressed: () => navigate(target),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _folderHeader(
    BuildContext context, {
    required bool overview,
    required Duration motionDuration,
  }) {
    final colors = context.theme.colors;
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Semantics(
                  key: const ValueKey('desktop-nav-collections'),
                  selected: overview,
                  child: UiButton.ghost(
                    expands: true,
                    size: UiControlSize.compact,
                    mainAxisAlignment: MainAxisAlignment.start,
                    padding: const EdgeInsetsDirectional.only(start: 10),
                    onPressed: () => widget.navigate(AppRoutes.collections),
                    backgroundColor: overview
                        ? colors.primary.withValues(alpha: .09)
                        : null,
                    child: Text(
                      '创建的收藏夹',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _sectionLabelStyle(
                        context,
                      )?.copyWith(color: overview ? colors.primary : null),
                    ),
                  ),
                ),
              ),
              _FolderHeaderAction(
                key: const ValueKey('desktop-toggle-folders'),
                label: _foldersExpanded ? '收起收藏夹列表' : '展开收藏夹列表',
                expanded: _foldersExpanded,
                onPressed: () =>
                    setState(() => _foldersExpanded = !_foldersExpanded),
                child: AnimatedRotation(
                  turns: _foldersExpanded ? 0 : .5,
                  duration: motionDuration,
                  curve: Curves.easeOutCubic,
                  child: const Icon(AppIcons.chevronUp, size: 12),
                ),
              ),
            ],
          ),
        ),
        _FolderHeaderAction(
          key: const ValueKey('desktop-create-folder'),
          label: '新建收藏夹',
          onPressed: () => CollectionsPage.createFolder(context, ref),
          child: const Icon(AppIcons.plus, size: 12),
        ),
      ],
    );
  }
}

TextStyle? _sectionLabelStyle(BuildContext context) =>
    Theme.of(context).textTheme.labelSmall?.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
      color: AppColors.sidebarCaption(context.theme.colors.brightness),
    );

class _SidebarGroupDivider extends StatelessWidget {
  const _SidebarGroupDivider({required this.extended});

  final bool extended;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return Center(
      child: SizedBox(
        width: extended ? double.infinity : 22,
        child: Divider(
          height: extended ? 29 : 21,
          thickness: 1,
          indent: extended ? 2 : 0,
          endIndent: extended ? 2 : 0,
          color: colors.foreground.withValues(
            alpha: colors.brightness == Brightness.dark ? .09 : .055,
          ),
        ),
      ),
    );
  }
}

class _FolderHeaderAction extends StatelessWidget {
  const _FolderHeaderAction({
    super.key,
    required this.label,
    required this.child,
    required this.onPressed,
    this.expanded,
  });

  final String label;
  final Widget child;
  final VoidCallback onPressed;
  final bool? expanded;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final isAdd = expanded == null;
    return FTooltip(
      tipBuilder: (_, _) => Text(label),
      child: FTappable.static(
        semanticsLabel: label,
        semanticsExpanded: expanded,
        style: const FTappableStyleDelta.delta(
          cursor: FVariants.all(SystemMouseCursors.click),
        ),
        onPress: onPressed,
        builder: (_, states, child) {
          final focused = states.contains(FTappableVariant.focused);
          final active = focused || states.contains(FTappableVariant.hovered);
          final pressed = states.contains(FTappableVariant.pressed);
          return SizedBox(
            width: isAdd ? 32 : 26,
            height: 32,
            child: Center(
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 120),
                width: active ? 21 : 15,
                height: active ? 21 : 15,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: pressed
                      ? colors.muted
                      : active
                      ? colors.background
                      : isAdd
                      ? colors.foreground.withValues(alpha: .055)
                      : Colors.transparent,
                  border: focused ? Border.all(color: colors.primary) : null,
                  boxShadow: isAdd && active && !pressed
                      ? [
                          BoxShadow(
                            color: Theme.of(
                              context,
                            ).shadowColor.withValues(alpha: .18),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: IconTheme(
                  data: IconThemeData(
                    color: active || pressed
                        ? colors.foreground
                        : AppColors.sidebarCaption(colors.brightness),
                  ),
                  child: child!,
                ),
              ),
            ),
          );
        },
        child: child,
      ),
    );
  }
}
