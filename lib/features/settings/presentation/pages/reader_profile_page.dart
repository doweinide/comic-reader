import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/settings_layout.dart';

class ReaderProfilePage extends StatelessWidget {
  const ReaderProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: '我的',
      backRoute: AppRoutes.library,
      body: AppPageList(
        scrollKey: const PageStorageKey('reader-profile-list'),
        children: [
          const SizedBox(height: 8),
          _ProfileGroup(
            title: '我的阅读',
            entries: [
              ('最近浏览', AppIcons.history, AppRoutes.librarySection('history')),
              ('我的收藏', AppIcons.heart, AppRoutes.favorites),
              ('创建的收藏夹', AppIcons.folder, AppRoutes.collections),
              ('文件夹', AppIcons.folderOpen, AppRoutes.folders),
            ],
          ),
          const SizedBox(height: 16),
          const _ProfileGroup(
            title: '设备与同步',
            entries: [('同步中心', AppIcons.sync, AppRoutes.sync)],
          ),
          const SizedBox(height: 16),
          const _ProfileGroup(
            title: '通用',
            entries: [('设置', AppIcons.settings, AppRoutes.settings)],
          ),
        ],
      ),
    );
  }
}

class _ProfileGroup extends StatelessWidget {
  const _ProfileGroup({required this.title, required this.entries});
  final String title;
  final List<(String, IconData, String)> entries;

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroupHeader(title),
          for (final (label, icon, route) in entries)
            SettingsMenuRow(
              key: route == AppRoutes.settings
                  ? const ValueKey('profile-settings')
                  : null,
              icon: icon,
              label: label,
              onTap: () => context.push(route),
            ),
        ],
      ),
    );
  }
}
