import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/comic_collection.dart';
import '../providers/library_providers.dart';
import '../providers/library_settings.dart';
import 'collection_choice_list.dart';
import 'collection_name_dialog.dart';

/// Shared by the comic detail page and list quick actions.
Future<void> showAddToCollectionDialog(
  BuildContext context,
  WidgetRef ref,
  int comicId,
) async {
  final repository = ref.read(collectionRepositoryProvider);
  final selected = await showUiDialog<ComicCollection>(
    context: context,
    useRootNavigator: true,
    builder: (dialogContext) => Consumer(
      builder: (context, ref, _) {
        final folders = ref.watch(collectionsProvider);
        return Material(
          type: MaterialType.transparency,
          child: UiDialog(
            title: const Text('加入收藏夹'),
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                folders.when(
                  data: (items) => CollectionChoiceList(
                    folders: items,
                    onSelected: (folder) =>
                        Navigator.pop(dialogContext, folder),
                  ),
                  loading: () => const UiLoading(),
                  error: (_, _) => UiButton.ghost(
                    onPressed: () => ref.invalidate(collectionsProvider),
                    child: const Text('读取收藏夹失败，重试'),
                  ),
                ),
                AppContentRow(
                  leading: const Icon(AppIcons.plus, size: 20),
                  title: const Text('新建收藏夹…'),
                  onTap: () async {
                    final saved = await showCollectionNameDialog(
                      dialogContext,
                      repository,
                      showSuccessMessage: false,
                    );
                    if (dialogContext.mounted && saved != null) {
                      Navigator.pop(dialogContext, saved);
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (selected == null) return;
  final result = await repository.addComic(selected.id, comicId);
  if (!context.mounted) return;
  result.when(
    onSuccess: (_) => AppToast.success(context, '已加入收藏夹「${selected.name}」'),
    onFailure: (failure) => AppToast.error(context, failure.displayMessage),
  );
}
