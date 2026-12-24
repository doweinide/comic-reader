import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/thumbnail_scale_provider.dart';
import 'image_hover_preview.dart';

/// Links thumbnails in a gallery to its display controls without rebuilding
/// the grid or list when the hover preference changes.
class ThumbnailHoverScope extends InheritedWidget {
  const ThumbnailHoverScope({
    super.key,
    required this.storageKey,
    required super.child,
  });

  final String storageKey;

  static String? maybeKeyOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ThumbnailHoverScope>()
      ?.storageKey;

  @override
  bool updateShouldNotify(ThumbnailHoverScope oldWidget) =>
      storageKey != oldWidget.storageKey;
}

class ThumbnailHoverPreview extends StatelessWidget {
  const ThumbnailHoverPreview({
    super.key,
    required this.aspectRatio,
    required this.contentIdentity,
    required this.previewBuilder,
    required this.child,
  });

  final double aspectRatio;
  final Object contentIdentity;
  final Widget Function(BuildContext, Size) previewBuilder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final key = ThumbnailHoverScope.maybeKeyOf(context);
    if (key == null) return child;
    return Consumer(
      builder: (_, ref, _) => ImageHoverPreview(
        enabled: ref.watch(thumbnailHoverPreviewProvider(key)),
        aspectRatio: aspectRatio,
        previewKey: const ValueKey('thumbnail-hover-preview'),
        contentIdentity: contentIdentity,
        previewBuilder: previewBuilder,
        child: child,
      ),
    );
  }
}
