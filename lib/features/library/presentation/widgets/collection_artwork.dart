import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../files/presentation/providers/privacy_providers.dart';
import '../../domain/entities/comic_collection.dart';
import '../../../../shared/widgets/app_icons.dart';
import 'comic_cover.dart';

/// 收藏夹在侧栏、详情和总览共用的首页封面。
class CollectionArtwork extends ConsumerWidget {
  const CollectionArtwork({
    super.key,
    required this.cover,
    required this.borderRadius,
  });

  final CollectionCover? cover;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final member = cover;
    if (member != null &&
        (!member.isPrivate || ref.watch(privacyFolderUnlockedProvider))) {
      return ComicCover(
        key: ValueKey(member.comicId),
        comicId: member.comicId,
        coverPath: member.path,
        borderRadius: borderRadius,
        showMissingSourceBadge: false,
      );
    }
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: borderRadius,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => Center(
          child: Icon(
            AppIcons.folderOpen,
            size: (constraints.biggest.shortestSide * .46).clamp(12.0, 42.0),
            color: colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
