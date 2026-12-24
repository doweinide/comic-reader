import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/bookmark_image_palette.dart';

/// Reserves one line beneath the cover while its sampled colors are loading.
class BookmarkPaletteStrip extends StatelessWidget {
  const BookmarkPaletteStrip({
    super.key,
    required this.result,
    required this.onSelected,
    required this.onRetry,
  });

  static const height = ImagePaletteStrip.height;
  final AsyncValue<BookmarkImagePalette?> result;
  final ValueChanged<int> onSelected;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final swatches = result.valueOrNull?.swatches;
    if (swatches != null && swatches.isNotEmpty && !result.isLoading) {
      return _BookmarkSwatches(
        child: ImagePaletteStrip(swatches: swatches, onSelected: onSelected),
      );
    }
    return SizedBox(
      height: height,
      child: result.isLoading
          ? null
          : Align(
              alignment: AlignmentDirectional.centerStart,
              child: Tooltip(
                message: '无法提取主色，点击重试',
                child: UiIconButton.ghost(
                  size: UiControlSize.compact,
                  onPressed: onRetry,
                  foregroundColor: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant,
                  icon: const Icon(AppIcons.refresh),
                ),
              ),
            ),
    );
  }
}

/// Cached palettes can arrive for both the viewport and its prefetch range
/// together. Mount their tooltip, focus and tap targets over successive frames.
class _BookmarkSwatches extends StatefulWidget {
  const _BookmarkSwatches({required this.child});
  final Widget child;

  @override
  State<_BookmarkSwatches> createState() => _BookmarkSwatchesState();
}

class _BookmarkSwatchesState extends State<_BookmarkSwatches> {
  static final _pending = <_BookmarkSwatchesState>{};
  static int? _frame;
  var _ready = false;

  static void _reveal(Duration _) {
    _frame = null;
    for (var count = 0; count < 2 && _pending.isNotEmpty; count++) {
      final strip = _pending.first;
      _pending.remove(strip);
      strip.setState(() => strip._ready = true);
    }
    if (_pending.isNotEmpty) _schedule();
  }

  static void _schedule() {
    _frame ??= SchedulerBinding.instance.scheduleFrameCallback(_reveal);
  }

  @override
  void initState() {
    super.initState();
    _pending.add(this);
    _schedule();
  }

  @override
  void dispose() {
    _pending.remove(this);
    if (_pending.isEmpty && _frame != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(_frame!);
      _frame = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ready ? widget.child : const SizedBox(height: ImagePaletteStrip.height);
}

/// The same measured colors and coverage appear beneath bookmark and page images.
class ImagePaletteStrip extends StatelessWidget {
  const ImagePaletteStrip({super.key, required this.swatches, this.onSelected});

  static const height = 32.0;
  final List<BookmarkImageSwatch> swatches;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    if (swatches.isEmpty) return const SizedBox(height: height);
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const inset = 4.0;
            final cell = math.min(
              MediaQuery.sizeOf(context).width <= 650 ? 21.0 : 17.0,
              math.max(0.0, constraints.maxWidth - inset * 2) / swatches.length,
            );
            return Stack(
              children: [
                Positioned.fill(
                  top: 5,
                  bottom: 5,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: colors.onSurface.withValues(alpha: .12),
                          width: .8,
                        ),
                      ),
                      color: colors.surfaceContainerLow,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: inset),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final swatch in swatches)
                        _PaletteSwatch(
                          swatch: swatch,
                          width: cell,
                          onPressed: onSelected == null
                              ? null
                              : () => onSelected!(swatch.rgb),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PaletteSwatch extends StatelessWidget {
  const _PaletteSwatch({
    required this.swatch,
    required this.width,
    required this.onPressed,
  });

  final BookmarkImageSwatch swatch;
  final double width;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final hex = swatch.rgb.toRadixString(16).padLeft(6, '0').toUpperCase();
    final description =
        '#$hex (${(swatch.fraction * 100).toStringAsFixed(1)}%)';
    return Tooltip(
      message: description,
      excludeFromSemantics: true,
      child: Semantics(
        button: onPressed != null,
        label: onPressed == null ? description : '按 $description 筛选',
        child: InkResponse(
          onTap: onPressed,
          radius: 14,
          child: SizedBox(
            width: width,
            height: ImagePaletteStrip.height,
            child: Center(
              child: Container(
                width: math.min(13.5, width * .82),
                height: math.min(13.5, width * .82),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xff000000 | swatch.rgb),
                  border: Border.all(
                    width: .8,
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: .2),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
