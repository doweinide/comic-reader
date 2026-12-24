import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

const readerCompactWidth = 650.0;
const readerWideWidth = 840.0;
const readerScrubImageHeight = 210.0;
const readerCompactScrubImageHeight = 84.0;

UiControlSize readerToolbarControlSize(double width) =>
    width <= readerCompactWidth
    ? UiControlSize.prominent
    : UiControlSize.regular;

double readerChromeInset(double width) => width <= readerCompactWidth
    ? 8
    : width < readerWideWidth
    ? 12
    : 18;

/// 控制条浮在漫画上方，画布始终使用完整视口。
class ReaderChrome extends StatelessWidget {
  const ReaderChrome({
    super.key,
    required this.child,
    this.top = false,
    this.preview,
    this.previewFraction = 0,
    this.trailingWidth = 0,
    this.twoRows = false,
  });
  final Widget child;
  final bool top;
  final Widget? preview;
  final double previewFraction;

  /// Progress counter and any actions sharing the slider row.
  final double trailingWidth;
  final bool twoRows;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width <= readerCompactWidth;
    final inset = readerChromeInset(width);
    final dockPadding = compact ? 8.0 : 10.0;
    final controlHeight = readerToolbarControlSize(width).extent;
    return Theme(
      data: AppTheme.dark(),
      child: FTheme(
        data: AppTheme.forui(Brightness.dark),
        child: Align(
          alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
          child: TweenAnimationBuilder<double>(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            tween: Tween(begin: 0, end: 1),
            builder: (context, value, child) => Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, (top ? -6 : 6) * (1 - value)),
                child: child,
              ),
            ),
            child: top
                ? Stack(
                    children: [
                      const Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0xED101116),
                                  Color(0xC4101116),
                                  Color(0x00101116),
                                ],
                                stops: [0, .62, 1],
                              ),
                            ),
                          ),
                        ),
                      ),
                      SafeArea(
                        bottom: false,
                        minimum: EdgeInsets.symmetric(horizontal: inset),
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: compact ? 4 : 10,
                            bottom: 28,
                          ),
                          child: UiSelectionArea(child: child),
                        ),
                      ),
                    ],
                  )
                : SafeArea(
                    top: false,
                    minimum: EdgeInsets.fromLTRB(inset, 0, inset, inset),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final dockWidth = constraints.maxWidth;
                          // AppSlider adds 8dp padding and an 8dp thumb radius.
                          final trackStart = dockPadding + 16;
                          final trackEnd =
                              dockWidth - trackStart - trailingWidth;
                          final previewWidth = (compact ? 104.0 : 176.0).clamp(
                            0.0,
                            dockWidth,
                          );
                          final previewBottom = twoRows
                              ? controlHeight * 2 + 27
                              : controlHeight + 24;
                          final captionHeight =
                              MediaQuery.textScalerOf(context).scale(11) * 1.4;
                          final imageHeight = compact
                              ? readerCompactScrubImageHeight
                              : readerScrubImageHeight;
                          final topBarHeight =
                              controlHeight + (compact ? 10 : 24);
                          final previewMaxHeight =
                              (constraints.maxHeight -
                                      previewBottom -
                                      topBarHeight -
                                      MediaQuery.paddingOf(context).top -
                                      8)
                                  .clamp(0.0, imageHeight + captionHeight + 16);
                          final thumb =
                              trackStart +
                              (trackEnd - trackStart) * previewFraction;
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ReaderGlass(
                                color: const Color(0xDF18191F),
                                radius: twoRows ? 22 : 32,
                                padding: EdgeInsets.fromLTRB(
                                  dockPadding,
                                  twoRows ? 4 : 6,
                                  dockPadding,
                                  6,
                                ),
                                child: UiSelectionArea(child: child),
                              ),
                              if (preview != null &&
                                  previewMaxHeight >= captionHeight + 40)
                                Positioned(
                                  width: previewWidth,
                                  left: (thumb - previewWidth / 2).clamp(
                                    0.0,
                                    (dockWidth - previewWidth).clamp(
                                      0.0,
                                      dockWidth,
                                    ),
                                  ),
                                  bottom: previewBottom,
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: previewMaxHeight,
                                    ),
                                    child: preview!,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// 阅读器专用炭黑玻璃，圆角裁剪与点击范围保持一致。
class ReaderGlass extends StatelessWidget {
  const ReaderGlass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(3),
    this.color = const Color(0xE822232B),
    this.radius = 10,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: const [
        BoxShadow(
          color: Color(0x44000000),
          blurRadius: 24,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: const Color(0x14FFFFFF)),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    ),
  );
}

class ReaderControlButton extends StatelessWidget {
  const ReaderControlButton({
    super.key,
    required this.icon,
    required this.label,
    this.onPressed,
    this.selected = false,
    this.size,
    this.height,
  });

  final Widget icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;
  final double? size;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final controlSize = readerToolbarControlSize(
      MediaQuery.sizeOf(context).width,
    );
    final accent = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        selected: selected,
        button: true,
        child: UiIconButton.ghost(
          size: controlSize,
          width: size,
          height: height ?? size,
          foregroundColor: selected ? accent : const Color(0xFFF2F2F5),
          backgroundColor: selected
              ? accent.withValues(alpha: .13)
              : Colors.transparent,
          hoverBackgroundColor: const Color(0x14FFFFFF),
          onPressed: onPressed,
          icon: icon,
        ),
      ),
    );
  }
}
