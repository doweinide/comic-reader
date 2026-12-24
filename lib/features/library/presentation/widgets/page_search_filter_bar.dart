import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/thumbnail_layout_control.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_ui.dart';
import 'bookmark_image_color_picker.dart';
import 'gallery_display_controls.dart';
import 'page_color_gallery.dart';
import 'page_search_index_status.dart';

class PageSearchFilterBar extends StatelessWidget {
  const PageSearchFilterBar({
    super.key,
    required this.gutter,
    required this.color,
    required this.onColorChanged,
    required this.visibleCount,
    this.catalogPageCount,
    this.standalone = false,
    this.backButton,
    this.onRefresh,
  });

  final double gutter;
  final BookmarkImageColorFilter? color;
  final ValueChanged<BookmarkImageColorFilter?> onColorChanged;
  final int? visibleCount;
  final int? catalogPageCount;
  final bool standalone;
  final Widget? backButton;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = thumbnailControlSize(context);
    final colorFilter = BookmarkImageColorPicker(
      value: color,
      onChanged: onColorChanged,
    );
    final refresh = onRefresh == null
        ? null
        : UiButton.ghost(
            size: size,
            onPressed: onRefresh,
            child: const Text('刷新结果'),
          );
    final wide = Wrap(
      spacing: 12,
      runSpacing: 6,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            colorFilter,
            if (visibleCount case final count?)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Text('已显示 $count 页', style: theme.textTheme.bodySmall),
              ),
            ?refresh,
          ],
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const PageColorDisplayControls(),
            _IndexMenu(size: size),
          ],
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (useCompactGalleryToolbar(
          context,
          constraints.maxWidth - 2 * gutter,
        )) {
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: GalleryCompactToolbar(
              title: '搜页',
              count: visibleCount != null
                  ? '已显示 $visibleCount 页'
                  : catalogPageCount != null
                  ? '$catalogPageCount 页'
                  : null,
              leading: backButton,
              filters: colorFilter,
              actions: [
                _IndexMenu(size: size, compact: true),
                const PageColorDisplayControls(compact: true),
              ],
              additionalAction: refresh,
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (standalone)
                AppPageHeader(
                  title: '搜页',
                  showSearch: false,
                  leading: backButton,
                )
              else if (backButton != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: backButton!,
                ),
              const SizedBox(height: 3),
              wide,
            ],
          ),
        );
      },
    );
  }
}

class _IndexMenu extends StatelessWidget {
  const _IndexMenu({required this.size, this.compact = false});

  final UiControlSize size;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = math.min(360.0, media.size.width - 24);
    return UiPanelPopover(
      popoverAnchor: Alignment.topRight,
      childAnchor: Alignment.bottomRight,
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: math.max(
          120,
          media.size.height - media.padding.vertical - 72,
        ),
      ),
      builder: (_, controller, _) => UiButton.ghost(
        key: const ValueKey('page-search-index-menu'),
        size: size,
        leading: compact ? null : const Icon(AppIcons.inbox),
        onPressed: controller.toggle,
        child: const Text('索引'),
      ),
      popoverBuilder: (_, _) => const SingleChildScrollView(
        padding: EdgeInsets.all(14),
        child: PageSearchIndexStatus(),
      ),
    );
  }
}
