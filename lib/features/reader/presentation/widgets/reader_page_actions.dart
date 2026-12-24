import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../platform/platform_file_bridge.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/contracts/page_exporter.dart';
import '../providers/page_export_providers.dart';
import '../bars/reader_chrome.dart';
import '../providers/reader_controller.dart';

/// Always carries the selected physical page through asynchronous picker/share UI.
class ReaderPageActions extends ConsumerStatefulWidget {
  const ReaderPageActions({super.key});

  @override
  ConsumerState<ReaderPageActions> createState() => _ReaderPageActionsState();
}

class _ReaderPageActionsState extends ConsumerState<ReaderPageActions> {
  bool _busy = false;

  Future<void> _export(PageExportRequest request, {required bool share}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final exporter = ref.read(pageExporterProvider);
    final bridge = ref.read(platformFileBridgeProvider);
    try {
      if (share) {
        final file = await exporter.prepareShare(request);
        final shown = await bridge.shareFile(
          file.path,
          mimeType: file.mimeType,
        );
        if (mounted && !shown) {
          AppToast.info(context, '当前平台未打开分享面板，可选择“导出原图”保存');
        }
      } else if (await exporter.save(request) && mounted) {
        AppToast.success(context, '已导出第 ${request.pageIndex + 1} 页原图');
      }
    } catch (error) {
      if (mounted) AppToast.error(context, '页面${share ? '分享' : '导出'}失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(readerControllerProvider);
    final chapter = session.currentChapter;
    final pages = session.visiblePageIndices;
    final enabled =
        chapter != null &&
        pages.isNotEmpty &&
        !session.loading &&
        !session.isPreviewing &&
        !_busy;
    List<UiMenuItem> pageActions(int page) {
      final request = chapter == null
          ? null
          : PageExportRequest(
              chapterPath: chapter.path,
              pageIndex: page,
              title: '${session.comic?.title ?? 'comic'}-${chapter.title}',
            );
      return [
        UiMenuItem(
          child: Text('导出第 ${page + 1} 页原图'),
          leading: const Icon(AppIcons.download),
          onPressed: enabled && request != null
              ? () => _export(request, share: false)
              : null,
        ),
        UiMenuItem(
          child: Text('分享第 ${page + 1} 页原图'),
          leading: const Icon(AppIcons.share),
          onPressed: enabled && request != null
              ? () => _export(request, share: true)
              : null,
        ),
      ];
    }

    return UiMenu(
      menuAnchor: Alignment.topRight,
      childAnchor: Alignment.bottomRight,
      itemsBuilder: () => [
        if (session.navigationOrigin != null)
          UiMenuItem(
            child: const Text('返回跳转前位置'),
            leading: const Icon(AppIcons.history),
            onPressed: () => ref
                .read(readerControllerProvider.notifier)
                .returnToNavigationOrigin(),
          ),
        if (pages.length == 1)
          ...pageActions(pages.single)
        else
          for (final page in pages)
            UiMenuItem(
              enabled: enabled,
              child: Text('第 ${page + 1} 页原图'),
              leading: const Icon(AppIcons.image),
              children: pageActions(page),
            ),
        UiMenuItem(
          dividerBefore: pages.isNotEmpty || session.navigationOrigin != null,
          child: const Text('隐藏控制栏'),
          leading: const Icon(AppIcons.eyeOff),
          onPressed: () =>
              ref.read(readerControllerProvider.notifier).toggleMenu(),
        ),
      ],
      builder: (context, menu) => Tooltip(
        message: '更多阅读操作',
        child: ReaderControlButton(
          key: const ValueKey('reader-page-actions'),
          label: '更多阅读操作',
          icon: _busy
              ? const UiLoading(size: UiLoadingSize.small)
              : const Icon(AppIcons.more, size: 17),
          onPressed: menu.toggle,
        ),
      ),
    );
  }
}
