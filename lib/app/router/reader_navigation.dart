import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../features/library/domain/entities/bookmark.dart';
import '../../shared/widgets/app_page_layout.dart';
import 'reader_opening_motion.dart';
import 'reader_search_cover.dart';
import 'route_names.dart';

Future<void> openComicDetail(BuildContext context, int comicId) =>
    _pushOnce(GoRouter.of(context), AppRoutes.comicDetailPath(comicId));

/// Opens a book from a library play button.
void openComicReader(BuildContext context, int comicId) {
  final router = GoRouter.of(context);
  final reader = AppRoutes.readerPath(comicId);
  if (_isOpening(router, reader)) return;

  final detail = AppRoutes.comicDetailPath(comicId);
  final compact = switch (AppNavigationScope.maybeOf(context)) {
    AppNavigationLayout.mobile => true,
    AppNavigationLayout.desktop => false,
    null => MediaQuery.sizeOf(context).width <= appCompactNavigationWidth,
  };
  if (compact && router.state.uri.path != detail) {
    _pushOnce(router, detail, extra: AppRouteOrigin.quickRead);
  } else {
    _pushOnce(router, reader);
  }
}

void pushComicReader(BuildContext context, int comicId, {Object? extra}) {
  _pushOnce(GoRouter.of(context), AppRoutes.readerPath(comicId), extra: extra);
}

/// The tag identifies one mounted cover, even when a book has several cards.
typedef ReaderCoverEntry = ({Object coverTag, Bookmark? bookmark});

typedef ReaderSearchEntry = ({
  ReaderSearchCover cover,
  ({int chapterId, int page}) location,
});

Future<void> openReaderFromSearch(
  GoRouter router,
  int comicId, {
  required ({int chapterId, int page}) location,
  required ReaderSearchCover? cover,
  bool replaceReader = false,
}) async {
  final path = AppRoutes.readerPath(comicId);
  final extra = cover == null ? location : (cover: cover, location: location);
  try {
    if (replaceReader) {
      router.pop();
      await router.replace<void>(path, extra: extra);
    } else {
      await _pushOnce(router, path, extra: extra);
    }
  } finally {
    cover?.discardIfUnclaimed();
  }
}

void openReaderFromCover(
  BuildContext context,
  int comicId, {
  required Object coverTag,
  Bookmark? bookmark,
}) {
  final ReaderCoverEntry entry = (coverTag: coverTag, bookmark: bookmark);
  pushComicReader(
    context,
    comicId,
    extra: canPlayReaderOpening(context) ? entry : bookmark,
  );
}

Future<void> _pushOnce(GoRouter router, String path, {Object? extra}) async {
  if (!_isOpening(router, path)) {
    await router.push<void>(path, extra: extra);
  }
}

bool _isOpening(GoRouter router, String path) {
  // A shell control stays mounted across pushes. Match both the visible
  // route and a push requested before the Router has committed its new stack.
  final requested = router.routeInformationProvider.value;
  return router.state.uri.path == path ||
      (requested.state is RouteInformationState && requested.uri.path == path);
}
