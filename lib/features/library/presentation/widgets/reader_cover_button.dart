import 'package:flutter/material.dart';

import '../../../../app/router/reader_search_cover.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_layout_breakpoints.dart';
import '../../../../shared/widgets/app_ui.dart';

class ReaderCoverButton extends StatelessWidget {
  const ReaderCoverButton({
    super.key,
    required this.onPressed,
    this.visible = true,
  });

  final VoidCallback onPressed;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 120),
        child: Tooltip(
          message: '打开阅读器',
          child: UiButton.ghost(
            width: 44,
            height: 44,
            padding: EdgeInsets.zero,
            borderRadius: BorderRadius.circular(22),
            onPressed: onPressed,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: compact
                    ? Colors.black.withValues(alpha: .48)
                    : colors.surface,
                shape: BoxShape.circle,
                boxShadow: compact
                    ? null
                    : const [
                        BoxShadow(color: Color(0x26000000), blurRadius: 8),
                      ],
              ),
              child: SizedBox.square(
                dimension: compact ? 32 : 36,
                child: Icon(
                  AppIcons.bookOpen,
                  size: 19,
                  color: compact ? Colors.white : colors.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A card may be rebuilt or the same book shown in several places at once.
class ReaderCoverSource extends StatefulWidget {
  const ReaderCoverSource({super.key, required this.builder});

  final Widget Function(BuildContext context, Object tag) builder;

  @override
  State<ReaderCoverSource> createState() => _ReaderCoverSourceState();
}

class _ReaderCoverSourceState extends State<ReaderCoverSource> {
  final _tag = Object();

  @override
  Widget build(BuildContext context) => widget.builder(context, _tag);
}

class ReaderSearchSource extends StatefulWidget {
  const ReaderSearchSource({
    super.key,
    required this.thumbnail,
    required this.builder,
  });

  final Widget thumbnail;
  final Widget Function(ReaderSearchCoverCapture capture, Widget thumbnail)
  builder;

  @override
  State<ReaderSearchSource> createState() => _ReaderSearchSourceState();
}

class _ReaderSearchSourceState extends State<ReaderSearchSource> {
  final _thumbnail = GlobalKey();

  ReaderSearchCover? _capture() {
    if (!mounted) return null;
    final background = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ReaderSearchCover.capture(_thumbnail.currentContext, background) ??
        ReaderSearchCover.capture(context, background);
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    _capture,
    SizedBox(key: _thumbnail, child: widget.thumbnail),
  );
}
