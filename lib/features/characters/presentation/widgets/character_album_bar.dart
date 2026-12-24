import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../library/domain/entities/comic.dart';
import '../../../library/presentation/widgets/comic_cover.dart';

AppBar characterAlbumBar(
  BuildContext context, {
  required Comic comic,
  required double width,
  required bool wide,
  required bool short,
  required Widget? analysis,
  required VoidCallback onBack,
  required VoidCallback onLibrary,
  required VoidCallback onBook,
  String? compactGroupName,
  List<Widget> groupActions = const [],
}) {
  final theme = Theme.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  final pageActions = AppPageActions.maybeOf(context);
  final mobile = width <= appCompactNavigationWidth;
  final toolbarHeight = short
      ? 48.0
      : wide
      ? math.max(88.0, scaler.scale(48) + 24)
      : math.max(mobile ? 60.0 : 54.0, scaler.scale(39) + 12);
  final bookTitle = Text(
    comic.displayTitle,
    key: const ValueKey('character-album-book-title'),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    ),
  );
  final bookHint = [
    comic.displayTitle,
    if (comic.author?.trim() case final author? when author.isNotEmpty) author,
  ].join(' · ');
  return AppBar(
    automaticallyImplyLeading: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    centerTitle: false,
    leading: wide ? null : BackButton(onPressed: onBack),
    leadingWidth: 44,
    titleSpacing: wide ? appPageHorizontalGutter(context) : 0,
    toolbarHeight: toolbarHeight,
    title: short
        ? Text(
            compactGroupName ?? comic.displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          )
        : Row(
            spacing: 16,
            children: [
              if (wide)
                Container(
                  width: 50,
                  height: 66,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: theme.shadowColor.withValues(alpha: .13),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ComicCover(
                    comicId: comic.id,
                    coverPath: comic.coverPath,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: wide
                      ? 0
                      : mobile
                      ? 3
                      : 2,
                  children: [
                    Text(
                      '角色相册',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: wide ? 24 : 18,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    if (wide)
                      Row(
                        children: [
                          _breadcrumb(context, const Text('书架'), onLibrary),
                          Icon(
                            AppIcons.chevronRight,
                            color: theme.colorScheme.outline,
                            size: 11,
                          ),
                          Flexible(
                            child: Tooltip(
                              message: bookHint,
                              child: _breadcrumb(context, bookTitle, onBook),
                            ),
                          ),
                        ],
                      )
                    else
                      Tooltip(message: bookHint, child: bookTitle),
                  ],
                ),
              ),
            ],
          ),
    actionsPadding: EdgeInsetsDirectional.only(
      start: 4,
      end: wide ? appPageHorizontalGutter(context) : 12,
    ),
    actions: [
      ...groupActions,
      ?analysis,
      if (width >= 720 &&
          !short &&
          pageActions != null &&
          AppNavigationScope.maybeOf(context) !=
              AppNavigationLayout.desktop) ...[
        const SizedBox(width: 8),
        AppHeaderControls(availableWidth: width - 260),
      ],
    ],
    flexibleSpace: wide && pageActions?.windowDragBuilder != null
        ? Align(
            alignment: Alignment.topCenter,
            child: pageActions!.windowDragBuilder!(
              SizedBox(height: toolbarHeight, width: double.infinity),
            ),
          )
        : null,
  );
}

Widget _breadcrumb(BuildContext context, Widget label, VoidCallback onTap) {
  final theme = Theme.of(context);
  return UiButton.ghost(
    size: UiControlSize.compact,
    padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
    onPressed: onTap,
    foregroundColor: theme.colorScheme.onSurfaceVariant,
    child: DefaultTextStyle.merge(
      style: theme.textTheme.bodySmall,
      child: label,
    ),
  );
}
