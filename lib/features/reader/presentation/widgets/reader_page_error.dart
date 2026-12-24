import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_ui.dart';
import '../providers/reader_controller.dart';

class ReaderPageError extends ConsumerStatefulWidget {
  const ReaderPageError({
    super.key,
    required this.path,
    required this.pageIndex,
    required this.message,
    required this.onRetry,
  });
  final String path;
  final int pageIndex;
  final String message;
  final Future<void> Function() onRetry;

  @override
  ConsumerState<ReaderPageError> createState() => _ReaderPageErrorState();
}

class _ReaderPageErrorState extends ConsumerState<ReaderPageError> {
  bool _busy = false;

  Future<void> _retry() async {
    setState(() => _busy = true);
    try {
      await widget.onRetry();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(readerControllerProvider.notifier);
    final session = ref.watch(
      readerControllerProvider.select(
        (s) => (
          s.currentChapter?.path,
          s.pageIndex,
          s.pageFraction,
          s.pages.length,
          s.hasNextChapter,
        ),
      ),
    );
    final position = controller.currentViewportPosition;
    final fraction =
        session.$1 == widget.path && position?.pageIndex == widget.pageIndex
        ? position!.pageFraction
        : 0.0;
    final content = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '第 ${widget.pageIndex + 1} 页${widget.message}',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              UiButton.outline(
                onPressed: _busy ? null : _retry,
                child: Text(_busy ? '重试中…' : '重试本页'),
              ),
              UiButton.ghost(
                onPressed:
                    _busy ||
                        session.$1 != widget.path ||
                        (widget.pageIndex + 1 >= session.$4 && !session.$5)
                    ? null
                    : () => controller.skipFailedPage(
                        widget.path,
                        widget.pageIndex,
                      ),
                child: const Text('跳过本页'),
              ),
            ],
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Preserve the original row extent while placing controls near the current
        // long-page anchor, instead of far beyond the visible portion of the page.
        if (constraints.hasBoundedHeight && constraints.maxHeight > 180) {
          return Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: (constraints.maxHeight * fraction).clamp(
                  0.0,
                  constraints.maxHeight - 160,
                ),
                child: content,
              ),
            ],
          );
        }
        return Center(child: content);
      },
    );
  }
}
