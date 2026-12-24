import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/logger.dart';
import '../../domain/entities/reader_color_tuning.dart';
import '../providers/reader_color_preview.dart';

final readerColorProgramProvider = FutureProvider<ui.FragmentProgram>((
  ref,
) async {
  try {
    return await ui.FragmentProgram.fromAsset(
      'assets/shaders/reader_color.frag',
    );
  } catch (error, stack) {
    AppLogger.w('无法加载阅读调色着色器', error, stack);
    rethrow;
  }
});

/// Uses Image's stream, gapless playback and bitmap cache in both render paths.
class ReaderPageRaster extends ConsumerWidget {
  const ReaderPageRaster({
    super.key,
    required this.image,
    required this.fit,
    required this.alignment,
    required this.tuning,
    required this.errorBuilder,
    this.previewChapterPath,
    this.onFirstFrame,
    this.fadeIn = false,
  });

  final ImageProvider image;
  final BoxFit fit;
  final Alignment alignment;
  final ReaderColorTuning tuning;
  final ImageErrorWidgetBuilder? errorBuilder;
  final String? previewChapterPath;
  final VoidCallback? onFirstFrame;
  final bool fadeIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = previewChapterPath == null
        ? null
        : ref.watch(
            readerColorPreviewProvider.select(
              (value) => value?.chapterPath == previewChapterPath
                  ? value?.tuning
                  : null,
            ),
          );
    final effective = preview ?? tuning;
    final program = effective.isOriginal
        ? null
        : ref.watch(readerColorProgramProvider).valueOrNull;
    return Semantics(
      image: true,
      child: Image(
        image: image,
        fit: fit,
        alignment: alignment,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: errorBuilder,
        excludeFromSemantics: true,
        frameBuilder: program == null && onFirstFrame == null && !fadeIn
            ? null
            : (context, frame, frameNumber, _) {
                if (frameNumber == 0) onFirstFrame?.call();
                // For a locally decoded image, Image exposes its RawImage
                // frame here before adding any semantics or loading builder.
                final raster = program != null && frame is RawImage
                    ? _TunedFrame(frame, program, effective)
                    : frame;
                if (!fadeIn || frame is! RawImage) return raster;
                return AnimatedOpacity(
                  // Gapless playback keeps the preview visible while the
                  // full-quality decode has no frame of its own yet.
                  opacity: frame.image == null ? 0 : 1,
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOut,
                  child: raster,
                );
              },
      ),
    );
  }
}

class _TunedFrame extends RawImage {
  _TunedFrame(RawImage frame, this.program, this.tuning)
    : super(
        image: frame.image,
        debugImageLabel: frame.debugImageLabel,
        fit: frame.fit,
        scale: frame.scale,
        alignment: frame.alignment,
        filterQuality: frame.filterQuality,
        invertColors: frame.invertColors,
      );

  final ui.FragmentProgram program;
  final ReaderColorTuning tuning;

  @override
  RenderImage createRenderObject(BuildContext context) => _RenderTunedFrame(
    program.fragmentShader(),
    tuning,
    image: image?.clone(),
    debugImageLabel: debugImageLabel,
    fit: fit,
    scale: scale,
    alignment: alignment,
    invertColors: invertColors,
    filterQuality: filterQuality,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderTunedFrame renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.tuning = tuning;
  }
}

class _RenderTunedFrame extends RenderImage {
  _RenderTunedFrame(
    this._shader,
    this._tuning, {
    super.image,
    super.debugImageLabel,
    super.fit,
    super.scale,
    super.alignment,
    super.invertColors,
    super.filterQuality,
  });

  final ui.FragmentShader _shader;
  ReaderColorTuning _tuning;

  set tuning(ReaderColorTuning value) {
    if (_tuning == value) return;
    _tuning = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final frame = image;
    if (frame == null || size.isEmpty) return;

    // Match paintImage's alignment and fit; the parent still owns crop, zoom,
    // rotation and clipping for both an intact page and a split half.
    final imageSize = Size(frame.width.toDouble(), frame.height.toDouble());
    final fitted = applyBoxFit(
      fit ?? BoxFit.scaleDown,
      imageSize / scale,
      size,
    );
    final resolvedAlignment = alignment.resolve(textDirection);
    final source = resolvedAlignment.inscribe(
      fitted.source * scale,
      Offset.zero & imageSize,
    );
    final destination = resolvedAlignment.inscribe(
      fitted.destination,
      offset & size,
    );
    if (destination.isEmpty) return;

    final mode = switch (_tuning.mode) {
      ReaderColorMode.color => 0.0,
      ReaderColorMode.grayscale => 1.0,
      ReaderColorMode.invert => 2.0,
      ReaderColorMode.fourTone => 3.0,
    };
    _shader
      ..setFloat(0, destination.width)
      ..setFloat(1, destination.height)
      ..setFloat(2, source.left / imageSize.width)
      ..setFloat(3, source.top / imageSize.height)
      ..setFloat(4, source.width / imageSize.width)
      ..setFloat(5, source.height / imageSize.height)
      ..setFloat(6, _tuning.brightness)
      ..setFloat(7, 1 + _tuning.contrast)
      ..setFloat(8, 1 / _tuning.gamma)
      ..setFloat(9, _tuning.saturation)
      ..setFloat(10, _tuning.hue * math.pi / 180)
      ..setFloat(11, mode)
      ..setImageSampler(0, frame, filterQuality: filterQuality);

    final canvas = context.canvas;
    canvas.save();
    canvas.translate(destination.left, destination.top);
    canvas.drawRect(
      Offset.zero & destination.size,
      Paint()
        ..shader = _shader
        ..invertColors = invertColors
        ..isAntiAlias = false,
    );
    canvas.restore();
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }
}
