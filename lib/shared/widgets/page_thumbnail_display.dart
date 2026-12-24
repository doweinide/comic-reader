import 'package:flutter/material.dart';

import 'app_switch_row.dart';
import 'thumbnail_gallery_layout.dart';

typedef PageThumbnailLayout = ThumbnailGalleryLayout;

/// Layout and preview policy for original comic pages.
class PageThumbnailDisplay {
  const PageThumbnailDisplay({
    this.layout = PageThumbnailLayout.grid,
    this.limitMasonryHeight = true,
    this.showHoverPreview = false,
    this.minimumMasonryHeightRatio = 0,
    this.cropOnlyLongPagesInGrid = false,
  });

  final PageThumbnailLayout layout;
  final bool limitMasonryHeight, showHoverPreview, cropOnlyLongPagesInGrid;
  final double minimumMasonryHeightRatio;

  bool get usesOriginalHeight =>
      layout == PageThumbnailLayout.masonry && !limitMasonryHeight;

  bool showsWholePage({required bool isLong}) =>
      usesOriginalHeight ||
      layout == PageThumbnailLayout.full ||
      (layout == PageThumbnailLayout.grid &&
          cropOnlyLongPagesInGrid &&
          !isLong);

  double imageHeight(double width, double aspect) => switch (layout) {
    PageThumbnailLayout.masonry =>
      limitMasonryHeight
          ? (width / aspect).clamp(
              width * minimumMasonryHeightRatio,
              width * 1.85,
            )
          : width / aspect,
    PageThumbnailLayout.grid || PageThumbnailLayout.list => width,
    PageThumbnailLayout.full => width * 1.35,
  };
}

/// Rows used inside the shared thumbnail display panel.
class PageThumbnailDisplayOptions extends StatelessWidget {
  const PageThumbnailDisplayOptions({
    super.key,
    required this.keyPrefix,
    required this.display,
    this.onLimitHeightChanged,
  });

  final String keyPrefix;
  final PageThumbnailDisplay display;
  final ValueChanged<bool>? onLimitHeightChanged;

  @override
  Widget build(BuildContext context) {
    final change = onLimitHeightChanged;
    if (change == null || display.layout != PageThumbnailLayout.masonry) {
      return const SizedBox.shrink();
    }
    return AppSwitchRow(
      title: const Text('限制漫画页高度'),
      value: display.limitMasonryHeight,
      onChanged: change,
      switchKey: ValueKey('$keyPrefix-limit-masonry-height'),
      contentPadding: const EdgeInsetsDirectional.only(start: 4),
      borderRadius: BorderRadius.circular(8),
    );
  }
}
