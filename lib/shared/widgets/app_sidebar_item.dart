import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import 'app_navigation_icon.dart';
import 'app_ui.dart';

/// 导航和收藏夹分别对齐图标与封面，复用选中态和悬停提示。
class AppSidebarItem extends StatelessWidget {
  const AppSidebarItem({
    super.key,
    required this.glyph,
    this.artwork,
    required this.label,
    required this.selected,
    required this.extended,
    required this.onPressed,
  });

  final AppNavigationGlyph glyph;
  final Widget? artwork;
  final String label;
  final bool selected;
  final bool extended;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final folder = extended && glyph == AppNavigationGlyph.folder;
    final labelColor = folder
        ? AppColors.sidebarFolder(colors.brightness)
        : AppColors.sidebarLabel(colors.brightness);
    final iconSlot = SizedBox.square(
      dimension: folder ? 32 : 20,
      child:
          artwork ??
          Center(
            child: AppNavigationIcon(
              glyph,
              filled: true,
              size: folder ? 21 : 18,
              color: selected
                  ? Colors.white
                  : AppColors.sidebarIcon(colors.brightness),
            ),
          ),
    );
    final button = UiButton.ghost(
      expands: true,
      height: !extended
          ? 40
          : folder
          ? 42
          : 36,
      padding: EdgeInsets.symmetric(horizontal: extended ? 8 : 0),
      borderRadius: BorderRadius.circular(6),
      backgroundColor: selected
          ? AppColors.sidebarSelected
          : Colors.transparent,
      hoverBackgroundColor: selected
          ? AppColors.primary
          : colors.foreground.withValues(alpha: .055),
      foregroundColor: selected ? Colors.white : labelColor,
      onPressed: onPressed,
      child: extended
          ? Row(
              spacing: 8,
              children: [
                iconSlot,
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: folder ? 13 : 14,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : iconSlot,
    );
    final tooltip = FTooltip(tipBuilder: (_, _) => Text(label), child: button);
    return MergeSemantics(
      child: Semantics(
        label: label,
        selected: selected,
        button: true,
        child: extended
            ? tooltip
            : Center(child: SizedBox(width: 42, child: tooltip)),
      ),
    );
  }
}
