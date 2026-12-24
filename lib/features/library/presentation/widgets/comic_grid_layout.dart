import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../providers/library_settings.dart';

/// Uses the same card dimensions for browsing and for shelf drag targets.
class ComicGridMetrics {
  const ComicGridMetrics({required this.tileWidth, required this.delegate});

  final double tileWidth;
  final SliverGridDelegateWithFixedCrossAxisCount delegate;
  double endPaddingFor(double width) => math.max(
    0,
    width -
        tileWidth * delegate.crossAxisCount -
        delegate.crossAxisSpacing * (delegate.crossAxisCount - 1),
  );

  factory ComicGridMetrics.forWidth(
    BuildContext context,
    double contentWidth,
    LibraryViewMode view, {
    double thumbnailScale = 1,
    bool fitWidth = false,
  }) {
    final textScaler = MediaQuery.textScalerOf(context);
    if (view == LibraryViewMode.list) {
      return ComicGridMetrics(
        tileWidth: contentWidth,
        delegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 1,
          mainAxisSpacing: 1,
          mainAxisExtent: math.max(
            math.max(66, AppContentRow.thumbnailSize(thumbnailScale) + 12),
            24 +
                textScaler.scale(13) * 1.35 +
                textScaler.scale(11) * 1.35 +
                textScaler.scale(10) * 1.2,
          ),
        ),
      );
    }

    final dense = view == LibraryViewMode.compact;
    final narrow =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final gap = dense
        ? 8.0
        : narrow
        ? 10.0
        : 18.0;
    final textScale = (textScaler.scale(13) / 13).clamp(1.0, 1.6);
    final int defaultColumns;
    if (dense) {
      final target = (narrow ? 86.0 : 120.0) * textScale;
      final count = (contentWidth + gap) / (target + gap);
      defaultColumns = math.max(1, narrow ? count.round() : count.ceil());
    } else if (contentWidth < 430 || narrow) {
      defaultColumns = ((contentWidth + gap) / (116 * textScale)).floor().clamp(
        contentWidth >= 220 * textScale ? 2 : 1,
        3,
      );
    } else {
      defaultColumns = ((contentWidth + gap) / (180 * textScale + gap)).ceil();
    }
    final (columns: columns, :tileWidth) = scaleThumbnailGrid(
      width: contentWidth,
      defaultTileWidth:
          (contentWidth - (defaultColumns - 1) * gap) / defaultColumns,
      gap: gap,
      scale: thumbnailScale,
      fitWidth: fitWidth,
    );
    final captionHeight =
        16 +
        textScaler.scale(13) * 1.3 +
        textScaler.scale(11) * 1.3 +
        textScaler.scale(10) * 1.2;
    return ComicGridMetrics(
      tileWidth: tileWidth,
      delegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: gap,
        mainAxisSpacing: dense ? 12 : 18,
        mainAxisExtent: tileWidth / .704 + math.max(44, captionHeight),
      ),
    );
  }
}
