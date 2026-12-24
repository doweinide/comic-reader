import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/thumbnail_layout_provider.dart';
import '../providers/thumbnail_scale_provider.dart';
import 'app_icons.dart';
import 'app_switch_row.dart';
import 'app_toast.dart';
import 'app_ui.dart';
import 'thumbnail_gallery_layout.dart';

UiControlSize thumbnailControlSize(BuildContext context) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.fuchsia => UiControlSize.prominent,
      _ => UiControlSize.regular,
    };

typedef ThumbnailLayoutOption = ({
  String id,
  String label,
  IconData icon,
  bool selected,
  VoidCallback onPressed,
});

/// 同一布局在不同入口使用同一名称、图标和控件标识。保存方式由页面决定。
List<ThumbnailLayoutOption> thumbnailLayoutOptions({
  required List<ThumbnailGalleryLayout> modes,
  required String selectedId,
  required ValueChanged<String> onSelected,
}) => [
  for (final mode in modes)
    (
      id: mode.name,
      label: mode.label,
      icon: mode.icon,
      selected: mode.name == selectedId,
      onPressed: () => onSelected(mode.name),
    ),
];

List<ThumbnailLayoutOption> storedThumbnailLayoutOptions(
  BuildContext context,
  WidgetRef ref, {
  required String storageKey,
  required ThumbnailGalleryLayout selected,
  required List<ThumbnailGalleryLayout> modes,
}) => thumbnailLayoutOptions(
  modes: modes,
  selectedId: selected.name,
  onSelected: (id) async {
    try {
      await ref.read(thumbnailLayoutProvider(storageKey).notifier).save(id);
    } catch (_) {
      if (context.mounted) AppToast.error(context, '保存缩略图布局失败');
    }
  },
);

/// Display settings for a browsable collection of books or images.
class ThumbnailLayoutControl extends StatelessWidget {
  const ThumbnailLayoutControl({
    super.key,
    required this.keyPrefix,
    required this.layouts,
    this.thumbnailSize,
    this.fitWidthStorageKey,
    this.hoverPreviewStorageKey,
    this.hoverPreview,
    this.layoutSetting,
    this.grouped,
    this.onGroupingChanged,
    this.groupingLabel = '按漫画分组',
    this.groupId,
    this.triggerSize,
    this.footer,
  }) : assert((grouped == null) == (onGroupingChanged == null)),
       assert(hoverPreview == null || hoverPreviewStorageKey == null);

  final String keyPrefix;
  final bool? grouped;
  final ValueChanged<bool>? onGroupingChanged;
  final String groupingLabel;
  final Object? groupId;
  final UiControlSize? triggerSize;
  final List<ThumbnailLayoutOption> layouts;
  final Widget? thumbnailSize;

  /// The scale preference key for an active multi-column layout.
  final String? fitWidthStorageKey;
  final String? hoverPreviewStorageKey;
  final ({bool value, ValueChanged<bool> onChanged})? hoverPreview;
  final Widget? layoutSetting;
  final Widget? footer;

  Widget _hoverSwitch(bool value, ValueChanged<bool> onChanged) => Column(
    children: [
      AppSwitchRow(
        title: const Text('悬停放大预览'),
        value: value,
        onChanged: onChanged,
        switchKey: ValueKey('$keyPrefix-show-hover-preview'),
        contentPadding: const EdgeInsetsDirectional.only(start: 4),
        borderRadius: BorderRadius.circular(8),
      ),
      if (value) const _HoverDelayControl(),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = math.min(268.0, math.max(0.0, media.size.width - 24));
    final size = thumbnailControlSize(context);
    final availableHeight =
        media.size.height - media.padding.vertical - media.viewInsets.vertical;
    return UiPanelPopover(
      semanticsLabel: '显示设置',
      groupId: groupId,
      popoverAnchor: Alignment.topRight,
      childAnchor: Alignment.bottomRight,
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: math.max(
          88,
          footer == null ? availableHeight - 24 : availableHeight * .8,
        ),
      ),
      builder: (_, controller, _) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final opened = controller.status.isForwardOrCompleted;
          final colors = Theme.of(context).colorScheme;
          return Semantics(
            label: '显示设置',
            expanded: opened,
            child: FTooltip(
              tipBuilder: (_, _) => const Text('显示设置'),
              child: UiIconButton.ghost(
                key: ValueKey('$keyPrefix-display-options'),
                size: triggerSize ?? size,
                foregroundColor: opened ? colors.primary : null,
                backgroundColor: opened ? colors.primaryContainer : null,
                icon: const Icon(AppIcons.sliders),
                onPressed: controller.toggle,
              ),
            ),
          );
        },
      ),
      popoverBuilder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        const padding = EdgeInsets.fromLTRB(12, 12, 12, 4);
        const gap = 4.0;
        final optionWidth = layouts.length == 4 && width >= 240
            ? (width - padding.horizontal - gap) / 2
            : null;
        return SingleChildScrollView(
          padding: padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('布局方式', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final layout in layouts)
                    Semantics(
                      selected: layout.selected,
                      inMutuallyExclusiveGroup: true,
                      child: UiButton.ghost(
                        key: ValueKey('$keyPrefix-layout-${layout.id}'),
                        size: size,
                        width: optionWidth,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        foregroundColor: layout.selected
                            ? colors.primary
                            : null,
                        backgroundColor: layout.selected
                            ? colors.primaryContainer
                            : null,
                        leading: Icon(layout.icon, size: 14),
                        onPressed: layout.onPressed,
                        child: Text(layout.label),
                      ),
                    ),
                ],
              ),
              if (thumbnailSize != null) ...[
                const SizedBox(height: 8),
                const Divider(height: 1),
                const SizedBox(height: 12),
                Text('缩略图大小', style: theme.textTheme.titleSmall),
                thumbnailSize!,
              ],
              if (fitWidthStorageKey != null ||
                  hoverPreviewStorageKey != null ||
                  hoverPreview != null ||
                  layoutSetting != null ||
                  grouped != null) ...[
                if (thumbnailSize == null) const SizedBox(height: 8),
                const Divider(height: 1),
                if (fitWidthStorageKey case final storageKey?)
                  Consumer(
                    builder: (context, ref, _) {
                      final preference = thumbnailFitWidthProvider(storageKey);
                      return AppSwitchRow(
                        title: const Text('自动填满宽度'),
                        value: ref.watch(preference),
                        onChanged: (enabled) async {
                          try {
                            await ref.read(preference.notifier).save(enabled);
                          } catch (_) {
                            if (context.mounted) {
                              AppToast.error(context, '未能保存缩略图宽度设置');
                            }
                          }
                        },
                        switchKey: ValueKey('$keyPrefix-fit-width-toggle'),
                        contentPadding: const EdgeInsetsDirectional.only(
                          start: 4,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      );
                    },
                  ),
                ?layoutSetting,
                if (hoverPreview case final option?)
                  _hoverSwitch(option.value, option.onChanged),
                if (hoverPreviewStorageKey case final key?)
                  Consumer(
                    builder: (context, ref, _) {
                      final preference = thumbnailHoverPreviewProvider(key);
                      return _hoverSwitch(ref.watch(preference), (
                        enabled,
                      ) async {
                        try {
                          await ref.read(preference.notifier).save(enabled);
                        } catch (_) {
                          if (context.mounted) {
                            AppToast.error(context, '未能保存悬停放大预览设置');
                          }
                        }
                      });
                    },
                  ),
                if (grouped case final value?)
                  AppSwitchRow(
                    title: Text(groupingLabel),
                    value: value,
                    onChanged: onGroupingChanged,
                    switchKey: ValueKey('$keyPrefix-grouping-toggle'),
                    contentPadding: const EdgeInsetsDirectional.only(start: 4),
                    borderRadius: BorderRadius.circular(8),
                  ),
              ],
              if (footer case final content?) ...[
                const SizedBox(height: 8),
                const Divider(height: 1),
                const SizedBox(height: 12),
                content,
                const SizedBox(height: 8),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _HoverDelayControl extends ConsumerWidget {
  const _HoverDelayControl();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = thumbnailControlSize(context);
    final ms = ref.watch(hoverDelayProvider);
    const choices = HoverDelayNotifier.choices;
    final index = choices.indexOf(ms);
    Future<void> step(int delta) async {
      try {
        await ref
            .read(hoverDelayProvider.notifier)
            .save(choices[index + delta]);
      } catch (_) {
        if (context.mounted) {
          AppToast.error(context, '未能保存预览等待时间');
        }
      }
    }

    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4),
      child: Row(
        children: [
          const Expanded(child: Text('预览等待时间')),
          Tooltip(
            message: '缩短等待时间',
            child: UiIconButton.ghost(
              size: size,
              icon: const Icon(AppIcons.minus),
              onPressed: index > 0 ? () => step(-1) : null,
            ),
          ),
          SizedBox(
            width: 56,
            child: Center(
              child: Text(
                ms == 0 ? '立即' : '${ms % 1000 == 0 ? ms ~/ 1000 : ms / 1000} 秒',
              ),
            ),
          ),
          Tooltip(
            message: '延长等待时间',
            child: UiIconButton.ghost(
              size: size,
              icon: const Icon(AppIcons.plus),
              onPressed: index < choices.length - 1 ? () => step(1) : null,
            ),
          ),
        ],
      ),
    );
  }
}
