import 'dart:math' as math;

import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/page_thumbnail_display.dart';
import '../providers/page_color_display.dart';
import 'bookmark_palette_strip.dart';

/// Card dimensions shared by the full catalog and the search results.
class PageColorGalleryMetrics {
  PageColorGalleryMetrics({
    required double width,
    required double textScale,
    required double thumbnailScale,
    required bool fitWidth,
    required this.reverse,
    required PageColorDisplay display,
    this.showDialogue = false,
  }) : headerHeight = 26 * textScale,
       _thumbnails = display.thumbnails,
       _width = width,
       _textScale = textScale {
    if (display.layout == PageColorLayout.list) {
      columns = 1;
      tileWidth = width;
      _rowHeight =
          12 +
          math.max(
            AppContentRow.thumbnailSize(thumbnailScale),
            captionHeight(textScale) + 3 + ImagePaletteStrip.height,
          );
      return;
    }
    final target = (width < 560 ? 145 : 176) * textScale;
    final defaultColumns = math.max(
      1,
      ((width + gap) / (target + gap)).floor(),
    );
    final size = scaleThumbnailGrid(
      width: width,
      defaultTileWidth: (width - (defaultColumns - 1) * gap) / defaultColumns,
      gap: gap,
      scale: thumbnailScale,
      fitWidth: fitWidth,
    );
    columns = size.columns;
    tileWidth = size.tileWidth;
  }

  static const gap = 10.0;
  static const headerGap = 8.0;
  static const defaultAspectRatio = .78;

  static double captionHeight(double textScale, {bool showDialogue = false}) =>
      (showDialogue ? 84 : 48) * textScale;

  final bool reverse;
  final PageThumbnailDisplay _thumbnails;
  final bool showDialogue;
  final double headerHeight;
  final double _width;
  final double _textScale;
  double? _rowHeight;
  late final int columns;
  late final double tileWidth;

  double tileHeight(double aspectRatio) =>
      _rowHeight ??
      captionHeight(_textScale, showDialogue: showDialogue) +
          (showDialogue ? 0 : ImagePaletteStrip.height) +
          _thumbnails.imageHeight(tileWidth, aspectRatio);

  double left(int column) {
    final offset = column * (tileWidth + gap);
    return reverse ? math.max(0.0, _width - tileWidth - offset) : offset;
  }
}
