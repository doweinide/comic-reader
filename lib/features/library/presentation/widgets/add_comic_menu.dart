import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/presentation/pages/files_page.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

/// Shared toolbar trigger. The mobile hit area extends beyond the painted disc.
class AddComicButton extends StatelessWidget {
  const AddComicButton({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final dark = theme.brightness == Brightness.dark;
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 120);
    return FTooltip(
      tipBuilder: (_, _) => const Text('添加漫画'),
      child: AddComicMenu(
        builder: (toggle) => FTappable(
          key: const ValueKey('add-comics'),
          semanticsLabel: '添加漫画',
          behavior: HitTestBehavior.opaque,
          onPress: toggle,
          builder: (context, states, child) {
            final pressed = states.contains(FTappableVariant.pressed);
            final hovered = states.contains(FTappableVariant.hovered);
            final focused = states.contains(FTappableVariant.primaryFocused);
            return SizedBox.square(
              dimension: compact
                  ? UiControlSize.prominent.extent
                  : UiControlSize.regular.extent,
              child: Center(
                child: AnimatedScale(
                  duration: motion,
                  scale: pressed ? .93 : 1,
                  curve: Curves.easeOut,
                  child: AnimatedContainer(
                    duration: motion,
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(
                        alpha:
                            (dark ? .16 : .09) +
                            (pressed
                                ? .10
                                : hovered
                                ? .06
                                : 0),
                      ),
                      border: Border.all(
                        color: focused ? accent : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Center(child: child),
                  ),
                ),
              ),
            );
          },
          child: Icon(
            AppIcons.plus,
            size: compact ? 20 : appToolbarIconSize,
            color: accent,
          ),
        ),
      ),
    );
  }
}

enum _AddComicChoice {
  archive('导入漫画文件', 'ZIP / CBZ / TAR / CBT · 复制到当前书库', AppIcons.bookOpen),
  directory('导入漫画文件夹', '图片目录和漫画文件 · 复制到当前书库', AppIcons.folderPlus),
  online('在线漫画', '按来源搜索漫画，直接选章阅读', AppIcons.cloud),
  sync('从其他设备获取', '通过局域网选择漫画并接收', AppIcons.devices);

  const _AddComicChoice(this.title, this.subtitle, this.icon);

  final String title, subtitle;
  final IconData icon;
}

class AddComicMenu extends ConsumerWidget {
  const AddComicMenu({super.key, required this.builder, this.centered = false});
  final Widget Function(VoidCallback toggle) builder;
  final bool centered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = ref.watch(platformCapabilitiesProvider).isDesktop;
    return UiMenu(
      menuAnchor: centered ? Alignment.topCenter : AlignmentDirectional.topEnd,
      childAnchor: centered
          ? Alignment.bottomCenter
          : AlignmentDirectional.bottomEnd,
      items: [
        for (final entry in _AddComicChoice.values)
          if (desktop || entry != _AddComicChoice.directory)
            UiMenuItem(
              dividerBefore: entry == _AddComicChoice.online,
              leading: Icon(entry.icon, size: 17),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.title),
                  Text(
                    entry.subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.theme.colors.mutedForeground,
                    ),
                  ),
                ],
              ),
              onPressed: () => _select(context, ref, entry),
            ),
      ],
      builder: (context, menu) {
        final button = builder(menu.toggle);
        if (Router.maybeOf(context) == null) return button;
        return BackButtonListener(
          onBackButtonPressed: () async {
            if (!menu.status.isForwardOrCompleted) return false;
            menu.hide();
            return true;
          },
          child: button,
        );
      },
    );
  }

  void _select(BuildContext context, WidgetRef ref, _AddComicChoice choice) {
    final actions = AppPageActions.maybeOf(context);
    ref.read(privacyFolderUnlockedProvider.notifier).lock();
    switch (choice) {
      case _AddComicChoice.archive:
        if (actions?.onAddComicFile case final open?) {
          open();
        } else {
          context.push(AppRoutes.files, extra: FilesEntryAction.importArchive);
        }
      case _AddComicChoice.directory:
        if (actions?.onAddComicDirectory case final open?) {
          open();
        } else {
          context.push(AppRoutes.files, extra: FilesEntryAction.addDirectory);
        }
      case _AddComicChoice.online:
        context.push(AppRoutes.online);
      case _AddComicChoice.sync:
        context.push(AppRoutes.sync);
    }
  }
}
