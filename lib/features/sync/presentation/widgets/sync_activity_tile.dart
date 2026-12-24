import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/sync_activity.dart';
import 'sync_status_badge.dart';

/// Metadata and planning report real stages and event counts, without a byte
/// progress percentage that these operations cannot provide.
class SyncActivityTile extends StatelessWidget {
  const SyncActivityTile({super.key, required this.activity});

  final SyncActivity activity;

  @override
  Widget build(BuildContext context) {
    final device =
        _nonEmpty(activity.deviceName) ?? _nonEmpty(activity.deviceId);
    final detail = _nonEmpty(activity.detail);
    final error = _nonEmpty(activity.error);
    final entitySummary = _entitySummary(activity.entityCounts);
    final hasEvents =
        activity.pulledCount > 0 ||
        activity.pushedCount > 0 ||
        entitySummary.isNotEmpty;
    final metadata = activity.kind == SyncActivityKind.metadata;
    final completed = activity.phase == SyncActivityPhase.completed;
    final emptyPlan =
        completed &&
        activity.kind == SyncActivityKind.filePlanning &&
        activity.fileCount == 0;
    final filesCreated = '已创建 ${activity.fileCount} 个文件任务';

    return AppContentRow(
      dense: true,
      leading: activity.isActive
          ? const SizedBox.square(
              dimension: 34,
              child: Center(child: UiLoading(size: UiLoadingSize.small)),
            )
          : AppIconBadge(
              icon: activity.phase == SyncActivityPhase.failed
                  ? AppIcons.circleAlert
                  : switch (activity.kind) {
                      SyncActivityKind.merge => AppIcons.merge,
                      SyncActivityKind.metadata => AppIcons.sync,
                      SyncActivityKind.filePlanning => AppIcons.download,
                    },
            ),
      title: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(switch (activity.kind) {
            SyncActivityKind.merge => '同步所选内容',
            SyncActivityKind.metadata => '阅读数据同步',
            SyncActivityKind.filePlanning => '文件规划',
          }),
          SyncStatusBadge(
            _phaseLabel(activity.phase),
            tone: activity.isActive
                ? SyncStatusTone.active
                : activity.phase == SyncActivityPhase.failed
                ? SyncStatusTone.failed
                : activity.phase == SyncActivityPhase.canceled
                ? SyncStatusTone.neutral
                : SyncStatusTone.positive,
          ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (device != null) Text(device),
          if (detail != null && !(completed && metadata) && !emptyPlan)
            Text(detail),
          if (metadata && (!completed || hasEvents))
            Text('接收 ${activity.pulledCount} 条 · 发送 ${activity.pushedCount} 条'),
          if (entitySummary.isNotEmpty) Text('收发合计：$entitySummary'),
          if (activity.fileCount > 0 && detail?.contains(filesCreated) != true)
            Text(filesCreated),
          if (activity.phase == SyncActivityPhase.completed &&
              metadata &&
              !hasEvents)
            const Text('阅读进度、收藏、书签等检查完成，无需收发数据'),
          if (emptyPlan) const Text('文件规划完成，无需新增传输任务'),
          if (error != null)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }

  static String? _nonEmpty(String? text) {
    final value = text?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  static String _phaseLabel(SyncActivityPhase phase) => switch (phase) {
    SyncActivityPhase.queued => '排队中',
    SyncActivityPhase.connecting => '连接中',
    SyncActivityPhase.readingProgress => '同步阅读进度',
    SyncActivityPhase.pulling => '接收阅读数据',
    SyncActivityPhase.applying => '应用阅读数据',
    SyncActivityPhase.pushing => '发送阅读数据',
    SyncActivityPhase.planningFiles => '规划漫画文件',
    SyncActivityPhase.completed => '已完成',
    SyncActivityPhase.failed => '失败',
    SyncActivityPhase.canceled => '已取消',
  };

  static String _entitySummary(Map<String, int> counts) {
    const labels = {
      'reading_progress': '阅读进度',
      'favorite': '收藏',
      'favorite_page': '书签',
      'page_color_index': '页面颜色索引',
      'page_ocr_index': '漫画页台词',
      'bookmark': '书签',
      'bookmark_entry': '书签',
      'tag': '标签',
      'comic_tag': '漫画标签',
      'tag_relation': '漫画标签',
      'collection': '合集',
      'collection_comic': '合集成员',
      'privacy_placement': '隐私归档',
      'collection_member': '合集成员',
    };
    final byLabel = <String, int>{};
    for (final entry in labels.entries) {
      final count = counts[entry.key] ?? 0;
      if (count > 0) {
        byLabel.update(
          entry.value,
          (value) => value + count,
          ifAbsent: () => count,
        );
      }
    }
    final other = counts.entries
        .where((entry) => !labels.containsKey(entry.key) && entry.value > 0)
        .fold(0, (total, entry) => total + entry.value);
    if (other > 0) byLabel['其他数据'] = other;
    return byLabel.entries
        .map((entry) {
          final unit = entry.key == '漫画页台词' || entry.key == '页面颜色索引'
              ? '页'
              : '条';
          return '${entry.key} ${entry.value} $unit';
        })
        .join(' · ');
  }
}
