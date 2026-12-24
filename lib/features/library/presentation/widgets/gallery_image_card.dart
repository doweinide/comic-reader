import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router/reader_navigation.dart';
import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../providers/library_providers.dart';

/// Shared image, palette and caption layout for bookmarks and original pages.
class GalleryImageCard extends StatelessWidget {
  const GalleryImageCard({
    super.key,
    required this.image,
    this.imageHeight,
    this.listThumbnailScale,
    this.palette,
    required this.footer,
    required this.onOpen,
    this.publicComicId,
    this.extraMenuItems = const [],
    this.focusNode,
  });

  final Widget image;
  final double? imageHeight;
  final double? listThumbnailScale;
  final Widget? palette;
  final Widget footer;
  final VoidCallback? onOpen;
  final int? publicComicId;
  final List<UiMenuItem> extraMenuItems;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(listThumbnailScale == null ? 12 : 5);
    final thumbnail = ClipRRect(
      borderRadius: radius,
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: image,
      ),
    );
    final Widget card;
    if (listThumbnailScale case final scale?) {
      card = AppContentRow(
        leadingThumbnailScale: scale,
        leading: thumbnail,
        title: footer,
        subtitle: palette,
        dense: true,
        focusNode: focusNode,
        onTap: onOpen,
      );
    } else {
      card = Material(
        type: MaterialType.transparency,
        child: InkWell(
          focusNode: focusNode,
          onTap: onOpen,
          borderRadius: radius,
          child: Column(
            mainAxisSize: imageHeight == null
                ? MainAxisSize.max
                : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (imageHeight case final height?)
                SizedBox(height: height, child: thumbnail)
              else
                Expanded(child: thumbnail),
              ?palette,
              footer,
            ],
          ),
        ),
      );
    }
    return switch (publicComicId) {
      final comicId? => _GalleryImageMenu(
        comicId: comicId,
        extraItems: extraMenuItems,
        child: card,
      ),
      null => card,
    };
  }
}

class _GalleryImageMenu extends ConsumerStatefulWidget {
  const _GalleryImageMenu({
    required this.comicId,
    required this.extraItems,
    required this.child,
  });

  final int comicId;
  final List<UiMenuItem> extraItems;
  final Widget child;

  @override
  ConsumerState<_GalleryImageMenu> createState() => _GalleryImageMenuState();
}

class _GalleryImageMenuState extends ConsumerState<_GalleryImageMenu> {
  final _menu = UiPopoverController();
  Offset _position = Offset.zero;
  ScrollPosition? _scroll;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _menu.addListener(_onMenuChanged);
  }

  void _onMenuChanged() {
    if (_menu.value) {
      _scroll = Scrollable.maybeOf(context)?.position;
      _scroll?.addListener(_menu.hide);
    } else {
      _stopListeningToScroll();
    }
  }

  void _stopListeningToScroll() {
    _scroll?.removeListener(_menu.hide);
    _scroll = null;
  }

  @override
  void dispose() {
    _stopListeningToScroll();
    _menu.dispose();
    super.dispose();
  }

  Future<void> _openDetails() async {
    if (_opening) return;
    _opening = true;
    final comicId = widget.comicId;
    try {
      final result = await ref.read(comicRepositoryProvider).getComic(comicId);
      if (!mounted ||
          widget.comicId != comicId ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      final comic = result.dataOrNull;
      if (result.isFailure) {
        AppToast.error(context, '无法打开书籍详情，请重试');
      } else if (comic == null || comic.isPrivate) {
        AppToast.error(context, '此书籍已移除或不可公开访问');
      } else {
        await openComicDetail(context, comicId);
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => UiContextMenu(
    controller: _menu,
    anchor: UiGlobalAnchor(_position),
    items: [
      UiMenuItem(
        leading: const Icon(AppIcons.bookOpen, size: 16),
        onPressed: _openDetails,
        child: const Text('打开书籍详情'),
      ),
      ...widget.extraItems,
    ],
    onSecondaryTapUp: (details) {
      setState(() => _position = details.globalPosition);
      _menu.show();
    },
    child: widget.child,
  );
}
