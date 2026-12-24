import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_collection.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';

import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart'
    show comicByIdProvider;
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'library_context_menu_area.dart';
import 'local_removal_action.dart';
import 'favorite_category_dialog.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';

/// 切换漫画收藏（漫画库卡片 / 列表 / 长按右键浮窗共用）
///
/// 已收藏：直接取消；未收藏：先选分类（默认「喜欢」），
/// 收藏同时把漫画加入所选分类（分类不存在则创建）。
/// 提示条均带「撤销」。
Future<void> toggleComicFavorite(
  BuildContext context,
  WidgetRef ref,
  Comic comic,
) async {
  final comicRepo = ref.read(comicRepositoryProvider);
  final collectionRepo = ref.read(collectionRepositoryProvider);

  if (comic.favorite) {
    await removeComicFavorite(context, ref, comic.id);
    return;
  }

  final collections =
      ref.read(collectionsProvider).valueOrNull ??
      const <CollectionWithCount>[];
  final category = await showFavoriteCategoryDialog(
    context,
    collections: collections,
  );
  if (category == null || !context.mounted) return;

  await comicRepo.setFavorite(comic.id, true);

  // 加入所选分类（不存在则创建）
  int? collectionId;
  for (final item in collections) {
    if (item.collection.name == category) {
      collectionId = item.collection.id;
      break;
    }
  }
  collectionId ??= (await collectionRepo.createCollection(
    category,
  )).dataOrNull?.id;
  if (collectionId != null) {
    await collectionRepo.addComic(collectionId, comic.id);
  }

  if (context.mounted) {
    showFavoriteTip(
      context,
      '已收藏到「$category」',
      // 撤销只回退收藏标志；分类关系可能是历史数据，不移除
      onUndo: () async {
        await ref.read(comicRepositoryProvider).setFavorite(comic.id, false);
      },
    );
  }
}

/// 取消收藏（带撤销提示）
Future<void> removeComicFavorite(
  BuildContext context,
  WidgetRef ref,
  int comicId,
) async {
  final result = await ref
      .read(comicRepositoryProvider)
      .setFavorite(comicId, false);
  if (!context.mounted) return;
  result.when(
    onSuccess: (_) => showFavoriteTip(
      context,
      '已取消收藏',
      onUndo: () async {
        await ref.read(comicRepositoryProvider).setFavorite(comicId, true);
      },
    ),
    onFailure: (f) => showFavoriteTip(context, f.displayMessage),
  );
}

/// 收藏操作提示条（可选「撤销」）
void showFavoriteTip(
  BuildContext context,
  String message, {
  Future<void> Function()? onUndo,
}) {
  AppToast.show(
    context,
    message,
    duration: const Duration(milliseconds: 2400),
    actionLabel: '撤销',
    onAction: onUndo == null ? null : () => onUndo(),
  );
}

UiMenuItem copyComicTitleAction(BuildContext context, Comic comic) =>
    UiMenuItem(
      leading: const Icon(AppIcons.copy, size: 16),
      onPressed: () async {
        try {
          await Clipboard.setData(ClipboardData(text: comic.displayTitle));
          if (context.mounted) AppToast.show(context, '已复制书名');
        } on PlatformException {
          if (context.mounted) AppToast.error(context, '复制书名失败');
        }
      },
      child: const Text('复制书名'),
    );

/// 漫画卡片和列表行共用右键、原地长按触发的操作浮框。
class ComicContextMenuArea extends ConsumerWidget {
  const ComicContextMenuArea({
    super.key,
    required this.comicId,
    required this.child,
    this.onAddToCollection,
  });

  final int comicId;
  final Widget child;
  final VoidCallback? onAddToCollection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comic = ref.watch(comicByIdProvider(comicId)).valueOrNull;
    return LibraryContextMenuArea(
      key: ValueKey(comicId),
      items: [
        UiMenuItem(
          leading: const Icon(AppIcons.heart, size: 16),
          enabled: comic != null,
          onPressed: () {
            if (comic != null && !comic.favorite) {
              toggleComicFavorite(context, ref, comic);
            }
          },
          child: const Text('喜欢'),
        ),
        UiMenuItem(
          leading: const AppHeartIcon(filled: true, size: 16),
          enabled: comic != null,
          onPressed: () {
            if (comic?.favorite == true) {
              removeComicFavorite(context, ref, comicId);
            }
          },
          child: const Text('取消喜欢'),
        ),
        if (comic != null) copyComicTitleAction(context, comic),
        if (onAddToCollection case final add?)
          UiMenuItem(
            dividerBefore: true,
            leading: const Icon(AppIcons.folderPlus, size: 16),
            onPressed: add,
            child: const Text('加入收藏夹'),
          ),
        if (comic != null) removeLocalComicAction(context, ref, comic),
      ],
      child: child,
    );
  }
}
