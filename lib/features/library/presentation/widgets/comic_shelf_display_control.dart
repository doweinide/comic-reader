import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/forui_controls.dart';
import '../../../../shared/widgets/thumbnail_layout_control.dart';
import '../../../../shared/widgets/thumbnail_size_control.dart';
import '../providers/library_settings.dart';

class ComicShelfDisplayControl extends StatelessWidget {
  const ComicShelfDisplayControl({
    super.key,
    required this.keyPrefix,
    required this.view,
    required this.onViewChanged,
    required this.storageKey,
    this.triggerSize,
    this.grouped,
    this.onGroupingChanged,
  });

  final String keyPrefix;
  final LibraryViewMode view;
  final Future<void> Function(LibraryViewMode) onViewChanged;
  final String storageKey;
  final UiControlSize? triggerSize;
  final bool? grouped;
  final Future<void> Function(bool)? onGroupingChanged;

  @override
  Widget build(BuildContext context) {
    Future<void> save(Future<void> Function() change) async {
      try {
        await change();
      } catch (error) {
        if (context.mounted) AppToast.error(context, '保存展示设置失败：$error');
      }
    }

    final grouping = onGroupingChanged;
    return ThumbnailLayoutControl(
      keyPrefix: keyPrefix,
      triggerSize: triggerSize,
      fitWidthStorageKey: view == LibraryViewMode.list ? null : storageKey,
      hoverPreviewStorageKey: storageKey,
      layouts: [
        for (final (mode, label, icon) in const [
          (LibraryViewMode.grid, '网格', AppIcons.grid),
          (LibraryViewMode.compact, '紧凑网格', AppIcons.compactGrid),
          (LibraryViewMode.list, '列表', AppIcons.list),
        ])
          (
            id: mode.name,
            label: label,
            icon: icon,
            selected: view == mode,
            onPressed: () => save(() => onViewChanged(mode)),
          ),
      ],
      thumbnailSize: PersistentThumbnailSizeControl(storageKey: storageKey),
      grouped: grouped,
      groupingLabel: '按收藏夹分组',
      onGroupingChanged: grouping == null
          ? null
          : (value) => save(() => grouping(value)),
    );
  }
}
