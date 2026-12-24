import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'reader_opening_motion.dart';

typedef ReaderSearchCoverCapture = ReaderSearchCover? Function();

typedef OpenPageSearchHit<T> =
    void Function(T hit, ReaderSearchCoverCapture capture);

/// Each flight owns its own image handle. Only the key survives the opening,
/// so the route can find a still-mounted thumbnail without retaining its image.
class ReaderSearchCover {
  ReaderSearchCover._(this.bounds, this._artwork, this._bitmap, this._source);

  final GlobalKey? _source;

  bool get hasSource => _source?.currentContext != null;

  ReaderSearchCover? captureReturn() {
    final context = _source?.currentContext;
    if (context == null) return null;
    return capture(
      context,
      Theme.of(context).colorScheme.surfaceContainerHighest,
    );
  }

  final Rect bounds;
  Widget? _artwork;
  ui.Image? _bitmap;
  bool _claimed = false;

  bool get available => !_claimed && _artwork != null;

  Widget? takeArtwork() {
    if (!available) return null;
    _claimed = true;
    return _artwork;
  }

  void discardIfUnclaimed() {
    if (!_claimed) dispose();
  }

  void dispose() {
    _artwork = null;
    _bitmap?.dispose();
    _bitmap = null;
  }

  static ReaderSearchCover? capture(BuildContext? context, Color background) {
    if (context == null || !context.mounted || !canPlayReaderOpening(context)) {
      return null;
    }
    final source = context.findRenderObject();
    final root = Navigator.maybeOf(
      context,
      rootNavigator: true,
    )?.overlay?.context.findRenderObject();
    if (source is! RenderBox ||
        !source.attached ||
        !source.hasSize ||
        root is! RenderBox ||
        !root.hasSize) {
      return null;
    }
    Rect boundsOf(RenderBox box) => MatrixUtils.transformRect(
      box.getTransformTo(root),
      Offset.zero & box.size,
    );

    var bounds = boundsOf(source).intersect(Offset.zero & root.size);
    final scroll = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (scroll is RenderBox && scroll.hasSize) {
      bounds = bounds.intersect(boundsOf(scroll));
    }
    if (bounds.isEmpty || !bounds.isFinite) return null;

    // Reuse the already decoded artwork without pixel readback or file IO.
    RenderImage? renderImage;
    void findImage(RenderObject node) {
      if (renderImage != null) return;
      if (node is RenderImage && node.hasSize && node.image != null) {
        renderImage = node;
      } else {
        node.visitChildren(findImage);
      }
    }

    findImage(source);
    final image = renderImage;
    final bitmap = image?.image?.clone();
    return ReaderSearchCover._(
      bounds,
      ColoredBox(
        color: background,
        child: image == null
            ? const SizedBox.expand()
            : Stack(
                children: [
                  Positioned.fromRect(
                    rect: boundsOf(image).shift(-bounds.topLeft),
                    child: RawImage(
                      image: bitmap,
                      fit: image.fit,
                      scale: image.scale,
                      alignment: image.alignment,
                      filterQuality: image.filterQuality,
                      invertColors: image.invertColors,
                    ),
                  ),
                ],
              ),
      ),
      bitmap,
      switch (context.widget.key) {
        final GlobalKey key => key,
        _ => null,
      },
    );
  }
}
