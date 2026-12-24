import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../providers/page_ocr_provider.dart';

Future<void> showPageOcrTextDialog(
  BuildContext context, {
  required int comicId,
  required int chapterId,
  required String chapterTitle,
  required int page,
}) => showUiDialog<void>(
  context: context,
  builder: (_) => _PageOcrTextDialog(
    comicId: comicId,
    chapterId: chapterId,
    chapterTitle: chapterTitle,
    page: page,
  ),
);

class _PageOcrTextDialog extends ConsumerStatefulWidget {
  const _PageOcrTextDialog({
    required this.comicId,
    required this.chapterId,
    required this.chapterTitle,
    required this.page,
  });
  final int comicId, chapterId, page;
  final String chapterTitle;

  @override
  ConsumerState<_PageOcrTextDialog> createState() => _PageOcrTextDialogState();
}

class _PageOcrTextDialogState extends ConsumerState<_PageOcrTextDialog> {
  bool _recognizing = false;

  ({int comicId, int chapterId, int page}) get _target =>
      (comicId: widget.comicId, chapterId: widget.chapterId, page: widget.page);

  Future<void> _recognize() async {
    if (_recognizing) return;
    setState(() => _recognizing = true);
    try {
      await ref.read(pageOcrRefreshPageProvider)(_target);
      if (mounted) AppToast.success(context, '第 ${widget.page + 1} 页识别完成');
    } on PlatformException catch (e) {
      if (mounted) AppToast.error(context, e.message ?? '本页识别失败');
    } catch (_) {
      if (mounted) AppToast.error(context, '本页识别失败，请重试');
    } finally {
      if (mounted) setState(() => _recognizing = false);
    }
  }

  Future<void> _copy(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) AppToast.success(context, '已复制本页台词');
    } on PlatformException {
      if (mounted) AppToast.error(context, '复制失败，可选中文字后复制');
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(pageOcrPageTextProvider(_target));
    final pageText = result.asData?.value;
    final text = pageText?.text ?? '';
    final action = pageText?.status == PageOcrPageStatus.pending
        ? '识别本页'
        : '重新识别';
    final status = switch (pageText?.status) {
      PageOcrPageStatus.pending => '本页尚未识别',
      PageOcrPageStatus.empty => '本页未识别到文字',
      PageOcrPageStatus.outdated =>
        text.isEmpty ? '旧版识别未检出文字，等待更新' : '旧版识别结果，等待更新',
      PageOcrPageStatus.recognized => null,
      null => result.hasError ? '无法读取本页台词' : '正在读取本页台词…',
    };
    return Material(
      type: MaterialType.transparency,
      child: UiDialog(
        title: const Text('本页台词'),
        description: Text(
          [
            if (widget.chapterTitle.isNotEmpty) widget.chapterTitle,
            '第 ${widget.page + 1} 页',
          ].join(' · '),
        ),
        actions: [
          UiButton.outline(
            onPressed: _recognizing || result.isLoading ? null : _recognize,
            child: Text(_recognizing ? '正在识别…' : action),
          ),
          if (text.isNotEmpty)
            UiButton.outline(
              leading: const Icon(AppIcons.copy),
              onPressed: () => _copy(text),
              child: const Text('复制全文'),
            ),
          UiButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (status != null) Text(status),
            if (text.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .5,
                ),
                child: SingleChildScrollView(
                  child: UiSelectionArea(child: Text(text)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
