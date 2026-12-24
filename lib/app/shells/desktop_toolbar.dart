import 'package:flutter/material.dart';

import '../../features/library/presentation/pages/library_page.dart';
import '../../shared/widgets/app_icons.dart';
import '../../shared/widgets/app_page_layout.dart';
import '../../shared/widgets/app_ui.dart';
import '../router/route_names.dart';
import '../theme/app_colors.dart';
import '../widgets/library_search_surface.dart';

class DesktopToolbar extends StatelessWidget {
  const DesktopToolbar({
    super.key,
    required this.uri,
    required this.onBack,
    required this.onOpenSettings,
  });
  final Uri uri;
  final VoidCallback? onBack;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final actions = AppPageActions.maybeOf(context);
    final theme = Theme.of(context);
    final colors = context.theme.colors;
    final gutter = appPageHorizontalGutter(context);
    final settingsSelected = const {
      AppRoutes.settings,
      AppRoutes.files,
      AppRoutes.readingSettings,
      AppRoutes.shortcuts,
      AppRoutes.appearance,
      AppRoutes.storageUsage,
      AppRoutes.aiOrganization,
      AppRoutes.backups,
      AppRoutes.sync,
    }.contains(uri.path);
    const space = SizedBox.expand();
    return ColoredBox(
      color: theme.brightness == Brightness.dark
          ? AppColors.canvasTopDark
          : AppColors.canvasTop,
      child: Padding(
        key: const ValueKey('desktop-toolbar'),
        padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Row(
              children: [
                IconButton(
                  tooltip: '返回',
                  onPressed: onBack,
                  icon: const Icon(
                    AppIcons.chevronLeft,
                    size: appToolbarIconSize,
                  ),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.zero,
                    foregroundColor: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: (constraints.maxWidth * .36).clamp(172.0, 336.0),
                  child: LibrarySearchAnchor(key: ValueKey(uri)),
                ),
                Expanded(
                  child: SizedBox(
                    height: 36,
                    child: actions?.windowDragBuilder?.call(space) ?? space,
                  ),
                ),
                const AppHeaderControls(showSearch: false),
                const SizedBox(width: 4),
                FTooltip(
                  tipBuilder: (_, _) => const Text('设置'),
                  child: UiIconButton.ghost(
                    key: const ValueKey('desktop-nav-settings'),
                    icon: const Icon(
                      AppIcons.settings,
                      size: appToolbarIconSize,
                      semanticLabel: '设置',
                    ),
                    foregroundColor: settingsSelected
                        ? colors.primary
                        : colors.mutedForeground,
                    onPressed: onOpenSettings,
                  ),
                ),
                Container(
                  width: 1,
                  height: 18,
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  color: theme.colorScheme.onSurface.withValues(alpha: .14),
                ),
                const AddComicButton(),
              ],
            );
          },
        ),
      ),
    );
  }
}
