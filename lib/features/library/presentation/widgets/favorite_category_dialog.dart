import 'package:flutter/material.dart';
import 'package:flutter_starter/features/library/domain/entities/comic_collection.dart';
import 'package:flutter_starter/features/library/presentation/widgets/collection_choice_list.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

/// 收藏默认分类名
const String kDefaultFavoriteCategory = '喜欢';

/// 收藏分类选择对话框（漫画库卡片 / 列表收藏入口共用）
///
/// - 首项固定为默认分类「喜欢」，直接点选即完成收藏
/// - 其余为已有集合（排除「喜欢」，避免重复）
/// - 支持新建分类
///
/// 返回所选分类名；取消返回 null。
///
/// 注意：所有 pop 必须使用 **dialog builder 的 context**，
/// 否则会 pop 到 GoRouter 页面栈，触发
/// `currentConfiguration.isNotEmpty` 断言失败。
Future<String?> showFavoriteCategoryDialog(
  BuildContext context, {
  required List<CollectionWithCount> collections,
}) {
  final others = collections
      .where((c) => c.collection.name != kDefaultFavoriteCategory)
      .toList();

  return showUiDialog<String>(
    context: context,
    barrierDismissible: true,
    builder: (_) => Material(
      type: MaterialType.transparency,
      child: UiDialog(
        title: Text('收藏到分类'),
        constraints: const BoxConstraints(maxWidth: 400),
        actions: const [],
        child: Builder(
          builder: (dialogContext) {
            final theme = Theme.of(dialogContext);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppContentRow(
                  leading: const AppHeartIcon(filled: true, size: 20),
                  title: const Text(kDefaultFavoriteCategory),
                  trailing: Text(
                    '默认',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                  onTap: () =>
                      Navigator.pop(dialogContext, kDefaultFavoriteCategory),
                ),
                CollectionChoiceList(
                  folders: others,
                  onSelected: (folder) =>
                      Navigator.pop(dialogContext, folder.name),
                ),
                AppContentRow(
                  leading: const Icon(AppIcons.plus, size: 20),
                  title: const Text('新建分类…'),
                  onTap: () async {
                    final name = await _createNew(dialogContext);
                    if (!dialogContext.mounted) return;
                    if (name != null && name.isNotEmpty) {
                      Navigator.pop(dialogContext, name);
                    }
                  },
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// 新建分类；返回输入的名称，取消返回 null。
/// [parentDialogContext] 必须是外层分类对话框的 context。
Future<String?> _createNew(BuildContext parentDialogContext) {
  final controller = TextEditingController();
  return showUiDialog<String>(
    context: parentDialogContext,
    barrierDismissible: true,
    builder: (_) => Material(
      type: MaterialType.transparency,
      child: UiDialog(
        title: Text('新建分类'),
        constraints: const BoxConstraints(maxWidth: 400),
        actions: [
          // builder context 保证只关掉「新建分类」这一层
          Builder(
            builder: (createContext) => UiButton.secondary(
              onPressed: () => Navigator.pop(createContext),
              height: 0,
              child: const Text('取消'),
            ),
          ),
          Builder(
            builder: (createContext) => UiButton(
              onPressed: () =>
                  Navigator.pop(createContext, controller.text.trim()),
              height: 0,
              child: const Text('创建'),
            ),
          ),
        ],
        child: UiInput(
          controller: controller,
          autofocus: true,
          label: Text('分类名称'),
        ),
      ),
    ),
  );
}
