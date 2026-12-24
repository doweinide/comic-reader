import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/theme_provider.dart';
import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/settings_layout.dart';
import '../../../files/presentation/widgets/privacy_folder_access.dart';
import '../widgets/frame_rate_setting.dart';

String _themeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => '跟随系统',
  ThemeMode.light => '浅色',
  ThemeMode.dark => '深色',
};

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return SettingsScaffold(
      title: '设置',
      backRoute: AppRoutes.profile,
      body: AppPageList(
        maxContentWidth: 760,
        topPadding: 8,
        children: [
          SettingsGroup(
            child: SettingsLink(
              '外观',
              value: _themeLabel(themeMode),
              onTap: () => context.push(AppRoutes.appearance),
            ),
          ),
          const SizedBox(height: 16),
          SettingsGroup(
            child: Column(
              children: [
                SettingsLink(
                  '阅读偏好',
                  onTap: () => context.push(AppRoutes.readingSettings),
                ),
                SettingsLink(
                  '快捷键',
                  onTap: () => context.push(AppRoutes.shortcuts),
                ),
                SettingsLink(
                  '漫画来源',
                  onTap: () => context.push(AppRoutes.files),
                ),
                SettingsLink(
                  'AI 整理',
                  onTap: () => context.push(AppRoutes.aiOrganization),
                ),
                SettingsLink(
                  '隐私文件夹',
                  onTap: () => openPrivacyFolder(context, ref),
                ),
                SettingsLink(
                  '存储使用情况',
                  onTap: () => context.push(AppRoutes.storageUsage),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SettingsGroup(
            child: Column(
              children: [
                SettingsLink('同步中心', onTap: () => context.push(AppRoutes.sync)),
                SettingsLink(
                  '备份与恢复',
                  onTap: () => context.push(AppRoutes.backups),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SettingsGroup(child: FrameRateSetting()),
        ],
      ),
    );
  }
}

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(themeModeProvider);
    final theme = Theme.of(context);
    return SettingsScaffold(
      title: '外观',
      backRoute: AppRoutes.settings,
      body: AppPageList(
        maxContentWidth: 760,
        topPadding: 8,
        children: [
          SettingsGroup(
            child: Column(
              children: [
                for (final mode in ThemeMode.values)
                  Semantics(
                    selected: selected == mode,
                    inMutuallyExclusiveGroup: true,
                    child: AppContentRow(
                      borderRadius: BorderRadius.zero,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      title: Text(
                        _themeLabel(mode),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 15,
                          height: 1.4,
                        ),
                      ),
                      trailing: selected == mode
                          ? Icon(
                              AppIcons.check,
                              color: theme.colorScheme.primary,
                              size: 18,
                            )
                          : null,
                      onTap: () => ref
                          .read(themeModeProvider.notifier)
                          .setThemeMode(mode),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
