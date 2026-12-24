import 'package:flutter/material.dart';

import '../../shared/widgets/app_navigation_icon.dart';
import '../router/route_names.dart';

class MobileTabBar extends StatelessWidget {
  const MobileTabBar({super.key, required this.path, required this.onSelect});

  static const _tabs = [
    (AppRoutes.library, '书架', 'mobile-nav-library', AppNavigationGlyph.shelf),
    (
      AppRoutes.pageSearch,
      '搜页',
      'shelf-page-search',
      AppNavigationGlyph.pageSearch,
    ),
    (
      AppRoutes.bookmarks,
      '书签',
      'shelf-bookmarks',
      AppNavigationGlyph.bookmarks,
    ),
    (AppRoutes.profile, '我的', 'mobile-nav-profile', AppNavigationGlyph.profile),
  ];

  static int indexOf(String path) {
    final index = _tabs.indexWhere((tab) => tab.$1 == path);
    return index < 0 ? 0 : index;
  }

  final String path;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final selected = _tabs[indexOf(path)].$1;
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: Border(
        top: BorderSide(
          color: colors.onSurface.withValues(alpha: .09),
          width: 0,
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          key: const ValueKey('mobile-tabs'),
          children: [
            for (final (route, label, key, glyph) in _tabs)
              Expanded(
                child: _MobileTab(
                  buttonKey: ValueKey(key),
                  label: label,
                  glyph: glyph,
                  selected: selected == route,
                  onTap: () => onSelect(route),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MobileTab extends StatelessWidget {
  const _MobileTab({
    required this.buttonKey,
    required this.label,
    required this.glyph,
    required this.selected,
    required this.onTap,
  });

  final Key buttonKey;
  final String label;
  final AppNavigationGlyph glyph;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = selected ? colors.primary : colors.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: buttonKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                scale: selected ? 1.08 : 1,
                child: AppNavigationIcon(
                  glyph,
                  filled: false,
                  size: 24,
                  color: ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.2,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
