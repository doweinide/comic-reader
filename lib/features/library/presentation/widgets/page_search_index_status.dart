import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../providers/page_color_index_provider.dart';
import '../providers/page_ocr_provider.dart';
import '../providers/page_search_providers.dart';

class PageSearchIndexStatus extends StatelessWidget {
  const PageSearchIndexStatus({super.key});

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(context).textTheme.titleSmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Text('颜色索引', style: titleStyle),
        const PageColorIndexStatus(),
        const Divider(height: 12),
        const PageOcrIndexStatus(),
      ],
    );
  }
}

class PageColorIndexStatus extends ConsumerWidget {
  const PageColorIndexStatus({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(pageColorIndexProvider.select((state) => state.running), (
      wasRunning,
      running,
    ) {
      if (wasRunning == true && !running) {
        ref.invalidate(pageColorCoverageProvider);
      }
    });
    final task = ref.watch(pageColorIndexProvider);
    final coverage = ref.watch(pageColorCoverageProvider);
    final progress = coverage.valueOrNull;
    final controller = ref.read(pageColorIndexProvider.notifier);
    final phase = task.phaseFor(progress);
    final active = phase == PageColorIndexPhase.running;
    final paused = phase == PageColorIndexPhase.paused;
    final status = coverage.hasError && progress == null
        ? '索引进度读取失败'
        : switch (phase) {
            PageColorIndexPhase.checking => '正在读取索引进度',
            PageColorIndexPhase.waiting => '等待建立索引',
            PageColorIndexPhase.running => '正在建立索引',
            PageColorIndexPhase.paused => '索引已暂停',
            PageColorIndexPhase.suspended => '返回应用后继续',
            PageColorIndexPhase.complete => '索引已完成',
            PageColorIndexPhase.empty => '暂无可索引的漫画页',
            PageColorIndexPhase.failed => '索引未完成',
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 5,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(status, style: Theme.of(context).textTheme.titleSmall),
            if (progress != null)
              Text(
                '已索引 ${progress.indexedPages} / ${progress.totalPages} 页',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (progress != null && progress.failedPages > 0)
              Text('${progress.failedPages} 页未完成')
            else if (phase == PageColorIndexPhase.failed &&
                task.failedSources > 0)
              Text('${task.failedSources} 个章节未完成'),
            if (active || paused)
              UiButton.outline(
                key: const ValueKey('page-color-index-action'),
                leading: Icon(
                  active ? AppIcons.pauseCircle : AppIcons.playCircle,
                ),
                onPressed: active ? controller.pause : controller.start,
                child: Text(active ? '暂停索引' : '继续索引'),
              ),
            if (phase == PageColorIndexPhase.failed ||
                (task.error != null && !task.running))
              UiButton.ghost(
                onPressed: controller.retry,
                child: const Text('重试未完成项'),
              ),
          ],
        ),
        if (task.error != null)
          Text(task.error!, style: Theme.of(context).textTheme.bodySmall),
        if (coverage.hasError)
          Align(
            alignment: Alignment.centerLeft,
            child: UiButton.ghost(
              onPressed: () => ref.invalidate(pageColorCoverageProvider),
              child: const Text('重新读取进度'),
            ),
          ),
        if (active && progress != null && progress.totalPages > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: LinearProgressIndicator(
              value:
                  ((progress.indexedPages + progress.failedPages) /
                          progress.totalPages)
                      .clamp(0, 1),
              minHeight: 2,
            ),
          ),
      ],
    );
  }
}

class PageOcrIndexStatus extends ConsumerWidget {
  const PageOcrIndexStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final task = ref.watch(pageOcrIndexProvider);
    final coverage = ref.watch(pageOcrCoverageProvider);
    final progress = coverage.valueOrNull;
    final indexed = progress?.indexedPages ?? 0;
    final total = progress?.totalPages ?? 0;
    final hasPending = (progress?.pendingChapters ?? 0) > 0 || indexed < total;
    final complete =
        progress != null && !hasPending && total > 0 && indexed >= total;
    // A peer can supply the missing pages after the local recognizer failed.
    final failed = !complete && (task.failed > 0 || task.error != null);
    final controller = ref.read(pageOcrIndexProvider.notifier);
    final canPause = task.running || (task.enabled && !failed && hasPending);
    final action = canPause
        ? '暂停识别'
        : failed
        ? '重试识别'
        : '继续识别';
    final pageCount = total > 0 ? ' · $indexed / $total 页' : '';
    final description = task.running
        ? '正在识别$pageCount'
        : coverage.hasError
        ? '无法读取识别进度'
        : progress == null
        ? '正在读取识别进度'
        : total == 0 && !hasPending
        ? '暂无可识别的漫画'
        : complete
        ? '已处理 $indexed / $total 页'
        : !task.enabled
        ? '识别已暂停$pageCount'
        : task.suspended
        ? '返回应用后继续识别$pageCount'
        : failed
        ? '识别未完成$pageCount'
        : '等待自动识别$pageCount';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '台词识别',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Tooltip(
              message: '重新识别全部台词',
              child: UiIconButton.ghost(
                icon: const Icon(AppIcons.refresh),
                onPressed: total > 0 || hasPending
                    ? () async {
                        final confirmed = await AppDialog.confirm(
                          context,
                          title: '重新识别全部台词？',
                          content: '将从头识别书库中所有可访问的公开漫画页。每页更新前仍可搜索已有台词。',
                          confirmText: '开始重新识别',
                        );
                        if (confirmed) await controller.restart();
                      }
                    : null,
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (task.running || failed || hasPending)
              UiButton.outline(
                onPressed: canPause ? controller.pause : controller.start,
                child: Text(action),
              )
            else if (coverage.hasError)
              UiButton.ghost(
                onPressed: () => ref.invalidate(pageOcrCoverageProvider),
                child: const Text('重新读取'),
              ),
          ],
        ),
        if (task.running) ...[
          const SizedBox(height: 5),
          LinearProgressIndicator(
            value: total > 0 ? (indexed / total).clamp(0, 1) : null,
            minHeight: 2,
            semanticsLabel: '文字识别进度',
          ),
        ],
        if (failed)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              task.error ??
                  ['${task.failed} 项识别失败', ?task.lastFailure].join(' · '),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}
