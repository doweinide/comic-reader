import 'package:flutter/widgets.dart';

import 'app_icons.dart';

/// 字形由导航位置决定，选中状态由所在导航行的颜色和动效表达。
enum AppNavigationGlyph {
  shelf(AppIcons.library),
  pageSearch(AppIcons.search),
  favorites(AppIcons.heart),
  history(AppIcons.history),
  bookmarks(AppIcons.bookMarked),
  folder(AppIcons.folder),
  profile(AppIcons.person);

  const AppNavigationGlyph(this.outline);
  final IconData outline;
  IconData get filled => AppIcons.menuIcons[outline]!;
}

class AppNavigationIcon extends StatelessWidget {
  const AppNavigationIcon(
    this.glyph, {
    super.key,
    required this.filled,
    this.size = 21,
    this.color,
  });

  final AppNavigationGlyph glyph;
  final bool filled;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Icon(
      filled ? glyph.filled : glyph.outline,
      size: size,
      color: color,
    ),
  );
}
