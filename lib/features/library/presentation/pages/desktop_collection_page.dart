import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/gallery_entry_transition.dart';
import '../widgets/gallery_display_controls.dart';
import 'bookmark_overview_page.dart';
import 'collections_page.dart';

/// 桌面侧栏切换收藏夹与书签时，仅替换标题和下方的内容。
class DesktopCollectionPage extends StatelessWidget {
  const DesktopCollectionPage({super.key, required this.bookmarksSelected});

  final bool bookmarksSelected;

  @override
  Widget build(BuildContext context) {
    final gutter = appPageHorizontalGutter(context);
    return Scaffold(
      body: AppPageBody(
        horizontalPadding: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (AppNavigationScope.maybeOf(context) == null)
              LayoutBuilder(
                builder: (context, constraints) =>
                    bookmarksSelected &&
                        useCompactGalleryToolbar(
                          context,
                          constraints.maxWidth - 2 * gutter,
                        )
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: EdgeInsets.symmetric(horizontal: gutter),
                        child: AppPageHeader(
                          title: bookmarksSelected ? '页面书签' : '创建的收藏夹',
                        ),
                      ),
              ),
            const SizedBox(height: 12),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                switchInCurve: Curves.easeOut,
                transitionBuilder: GalleryEntryTransition.fadeIn,
                layoutBuilder: (current, _) => SizedBox.expand(child: current),
                child: bookmarksSelected
                    ? const BookmarkOverviewPage(embedded: true)
                    : CollectionsPage(
                        embedded: true,
                        includeFavorites: false,
                        horizontalPadding: gutter,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
